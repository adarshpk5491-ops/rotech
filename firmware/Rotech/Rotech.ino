// Rotech • classic ESP32 DevKit, Arduino-ESP32 3.x
#include <Arduino.h>
#include <Update.h>
#include <BLEDevice.h>
#include <BLE2902.h>
#include <BLEServer.h>
#include <esp_arduino_version.h>

constexpr char SERVICE[] = "927a1000-6e3c-46f3-8175-741212ae7200";
constexpr char CONTROL[] = "927a1001-6e3c-46f3-8175-741212ae7200";
constexpr char BATTERY[] = "927a1002-6e3c-46f3-8175-741212ae7200";
constexpr int motors[] = {25,26,27,14}; // left IN1/2, right IN1/2
constexpr int joints[] = {18,19,21}; // left arm, right arm, head
constexpr int sense = 34;
constexpr float divider = 4.0f; // 30k above GPIO34 and 10k below, 2S pack
int angle[] = {90,90,90};
BLECharacteristic *battery;
portMUX_TYPE guard = portMUX_INITIALIZER_UNLOCKED;
bool connected = false, advertiseAgain = false;
char action = 'S';
int powerPct = 0;
uint32_t received = 0;

constexpr char OTA[] = "927a1003-6e3c-46f3-8175-741212ae7200";
constexpr char VERSION[] = "1.1.0";
SemaphoreHandle_t updateLock;
volatile bool updating = false;
uint32_t lastPacket=0, rebootAt=0;
uint8_t resultCode=0; // 1 receiving, 2 verified, 3 error, 4 BOOT not held
uint32_t remaining=0;
void cancelTransfer() {
  if (Update.isRunning()) Update.abort();
  resultCode=3;
  updating=false;
}
class Firmware : public BLECharacteristicCallbacks {
  void onRead(BLECharacteristic *c) override {
    xSemaphoreTake(updateLock,portMAX_DELAY);
    c->setValue(&resultCode,1);
    xSemaphoreGive(updateLock);
  }
  void onWrite(BLECharacteristic *c) override {
    xSemaphoreTake(updateLock,portMAX_DELAY);
    uint8_t *b=c->getData();
    size_t n=c->getLength();
    if(rebootAt) { xSemaphoreGive(updateLock); return; }
    if(n==69 && b[0]==1 && !updating) {
      if(digitalRead(0)!=LOW) resultCode=4;
      else {
        portENTER_CRITICAL(&guard);
        action='S'; updating=true;
        portEXIT_CRITICAL(&guard);
        memcpy(&remaining,b+1,4);
        char hash[65]={};
        memcpy(hash,b+5,64);
        if(remaining<1024 || remaining>0x1E0000 || !Update.begin(remaining)
            || !Update.setSHA256(hash)) cancelTransfer();
        else resultCode=1;
      }
    } else if(n>1 && b[0]==2 && updating && n-1<=remaining) {
      if(Update.write(b+1,n-1)!=n-1) cancelTransfer();
      else remaining-=n-1;
    } else if(n==1 && b[0]==3 && updating && remaining==0 && Update.end()) {
      resultCode=2;
      rebootAt=millis()+2500;
    } else cancelTransfer();
    lastPacket=millis();
    xSemaphoreGive(updateLock);
  }
};

class Link : public BLEServerCallbacks {
  void onConnect(BLEServer*) override {
    portENTER_CRITICAL(&guard);
    connected = true;
    action = 'S';
    portEXIT_CRITICAL(&guard);
  }
  void onDisconnect(BLEServer*) override {
    portENTER_CRITICAL(&guard);
    connected = false;
    action = 'S';
    advertiseAgain = true;
    portEXIT_CRITICAL(&guard);
  }
};
class Commands : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic *c) override {
    auto data = c->getValue();
    char code = 'S';
    int speed = 0;
    // Extended frames carry the user's letter and a fallback for new aliases.
    if(data.length()==3 && data[0]>=33 && data[0]<=126 && data[0]!='S' &&
       data[2] && strchr("FBLRUDIJ<>",data[2]) && uint8_t(data[1])<=100) {
      code=strchr("FBLRUDIJ<>",data[0]) ? data[0] : data[2];
      speed=uint8_t(data[1]);
    } else if (data.length()==2 && data[0] && strchr("FBLRUDIJ<>S", data[0]) &&
        uint8_t(data[1]) <= 100) {
      code = data[0];
      speed = uint8_t(data[1]);
    }
    portENTER_CRITICAL(&guard);
    action = updating ? 'S' : code;
    powerPct = speed;
    received = millis();
    portEXIT_CRITICAL(&guard);
  }
};
void positionJoint(int i) {
  // 1000..2000 us pulses at 50 Hz
  ledcWrite(joints[i], map(angle[i],0,180,3277,6554));
}
void drive(int i, int speed) {
  ledcWrite(motors[i+(speed>=0)],0);
  ledcWrite(motors[i+(speed<0)],abs(speed));
}
void setup() {
  for(int i=0;i<4;i++) {
    pinMode(motors[i],OUTPUT);
    digitalWrite(motors[i],LOW);
  }
  for(int i=0;i<4;i++)
    if(!ledcAttachChannel(motors[i],18000,8,4+i)) return;
  for(int i=0;i<3;i++) {
    if(!ledcAttachChannel(joints[i],50,16,i)) return;
    positionJoint(i);
  }
  pinMode(0,INPUT_PULLUP);
  updateLock=xSemaphoreCreateMutex();
  if(!updateLock) return;
  BLEDevice::init("Rotech");
  BLEDevice::setMTU(247); // Allow the 69-byte OTA header and 240-byte chunks.
  auto server = BLEDevice::createServer();
  server->setCallbacks(new Link());
  auto service = server->createService(SERVICE);
  auto rx = service->createCharacteristic(CONTROL,BLECharacteristic::PROPERTY_WRITE);
  rx->setCallbacks(new Commands());
  battery = service->createCharacteristic(BATTERY,
    BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_NOTIFY);
  battery->addDescriptor(new BLE2902());
  auto ota=service->createCharacteristic(OTA,
    BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_READ);
  ota->setCallbacks(new Firmware());
  service->start();
  auto adv = BLEDevice::getAdvertising();
  adv->addServiceUUID(SERVICE);
  adv->setScanResponse(true);
  adv->start();
}
void loop() {
  if(!battery) { delay(50); return; }
  portENTER_CRITICAL(&guard);
  bool online = connected, restart = advertiseAgain;
  advertiseAgain = false;
  uint32_t now = millis();
  if(updating || !online || now-received>=350) action='S';
  char cmd = action;
  int pct = powerPct;
  portEXIT_CRITICAL(&guard);
  int pwm = pct*255/100;
  drive(0, cmd=='F'||cmd=='R'?pwm:cmd=='B'||cmd=='L'?-pwm:0);
  drive(2, cmd=='F'||cmd=='L'?pwm:cmd=='B'||cmd=='R'?-pwm:0);
  static uint32_t step=0, sample=0;
  if(now-step>=20) {
    step=now;
    const char *codes="UDIJ<>";
    const char *p=strchr(codes,cmd);
    if(p && pct) {
      int index=(p-codes)/2;
      int delta=((p-codes)%2 ? -1:1)*(1+pct/50);
      angle[index]=constrain(angle[index]+delta,30,150);
      positionJoint(index);
    }
  }
  if(xSemaphoreTake(updateLock,0)==pdTRUE) {
    if(rebootAt && int32_t(millis()-rebootAt)>=0 && digitalRead(0)==HIGH)
      ESP.restart();
    if(updating && !rebootAt && (!online || millis()-lastPacket>15000))
      cancelTransfer();
    xSemaphoreGive(updateLock);
  }
  if(restart) BLEDevice::startAdvertising();
  if(now-sample>=1000) {
    sample=now;
    uint32_t sum=0;
    for(int i=0;i<16;i++) sum+=analogReadMilliVolts(sense);
    int mv=round(sum*divider/16);
    uint8_t level=mv<4000 || mv>8700 ? 255 : constrain((mv-6400)/20,0,100);
    uint8_t telemetry[sizeof(VERSION)]={level};
    memcpy(telemetry+1,VERSION,sizeof(VERSION)-1);
    battery->setValue(telemetry,sizeof(telemetry));
    if(online) battery->notify();
  }
  delay(5);
}
