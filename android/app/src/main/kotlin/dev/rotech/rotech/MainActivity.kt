@file:Suppress("DEPRECATION")
package dev.rotech.rotech

import android.Manifest.permission.*
import android.annotation.SuppressLint
import android.bluetooth.*
import android.bluetooth.le.*
import android.content.*
import android.content.pm.PackageManager
import android.net.Uri
import android.os.*
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

@SuppressLint("MissingPermission")
class MainActivity : FlutterActivity() {
    private val ui = Handler(Looper.getMainLooper())
    private lateinit var bridge: MethodChannel
    private val prefs by lazy { getSharedPreferences("remote", MODE_PRIVATE) }
    private fun uuid(n:Int) = UUID.fromString("927a100$n-6e3c-46f3-8175-741212ae7200")
    private var scan: ScanCallback? = null
    private var scanner: BluetoothLeScanner? = null
    private var link: BluetoothGatt? = null
    private var tx: BluetoothGattCharacteristic? = null
    private var busy = false
    private var pending: ByteArray? = null
    private val timeout = Runnable { close("Connection timed out") }
    private val stalled = Runnable { close("Robot stopped responding") }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        bridge = MethodChannel(engine.dartExecutor.binaryMessenger,"rotech")
        bridge.setMethodCallHandler { call, result ->
            try {
                when(call.method) {
                    "load" -> return@setMethodCallHandler result.success(mapOf(
                        "config" to prefs.getString("config",null),
                        "version" to packageManager.getPackageInfo(packageName,0).versionName))
                    "save" -> prefs.edit().putString("config",call.arguments as String).apply()
                    "icon" -> {
                        val id = call.arguments as Int
                        require(id in 0..2)
                        for(i in listOf(id) + (0..2).filter { it!=id }) {
                            packageManager.setComponentEnabledSetting(
                                ComponentName(this,"$packageName.Icon$i"),
                                if(i==id) 1 else 2, PackageManager.DONT_KILL_APP)
                        }
                    }
                    "open" -> startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(call.arguments as String)))
                    "connect" -> {
                        val required = if(Build.VERSION.SDK_INT>=31)
                            arrayOf(BLUETOOTH_SCAN,BLUETOOTH_CONNECT) else arrayOf(ACCESS_FINE_LOCATION)
                        if(required.any { checkSelfPermission(it)!=0 }) requestPermissions(required,71)
                        else search()
                    }
                    "disconnect" -> close("Offline")
                    "send" -> send(call.arguments as ByteArray)
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(null)
            } catch(e: Exception) {
                close("Check Bluetooth permissions")
                result.error("android",e.message,null)
            }
        }
    }
    override fun onRequestPermissionsResult(code:Int, names:Array<out String>, grants:IntArray) {
        super.onRequestPermissionsResult(code,names,grants)
        if(code==71) {
            if(grants.isNotEmpty() && grants.all { it==0 }) search()
            else close("Bluetooth permission needed")
        }
    }
    private fun state(value:String) = bridge.invokeMethod("status",value)
    private fun stopScan() {
        scan?.let { runCatching { scanner?.stopScan(it) } }
        scan=null
    }
    private fun close(message:String) {
        ui.removeCallbacks(timeout)
        ui.removeCallbacks(stalled)
        stopScan()
        val old=link
        link=null
        tx=null
        pending=null
        busy=false
        runCatching { old?.disconnect() }
        runCatching { old?.close() }
        state(message)
    }
    private fun search() {
        close("Scanning")
        try {
            scanner=getSystemService(BluetoothManager::class.java)?.adapter?.bluetoothLeScanner
                ?: return close("Turn on Bluetooth")
            scan=object : ScanCallback() {
                override fun onScanFailed(errorCode:Int) {
                    if(scan===this) close("Scan failed ($errorCode)")
                }
                override fun onScanResult(type:Int,r:ScanResult) {
                    if(scan!==this) return
                    stopScan()
                    state("Connecting")
                    try {
                        link=r.device.connectGatt(this@MainActivity,false,callbacks,BluetoothDevice.TRANSPORT_LE)
                    } catch(e:Exception) { close("Connection failed") }
                }
            }
            scanner?.startScan(listOf(ScanFilter.Builder().setServiceUuid(ParcelUuid(uuid(0))).build()),
                ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(),scan)
            ui.postDelayed(timeout,15000)
        } catch(e:Exception) { close("Bluetooth unavailable") }
    }
    private fun send(bytes:ByteArray) {
        val c=tx ?: return
        if(busy) { pending=bytes; return }
        c.value=bytes
        busy=true
        if(link?.writeCharacteristic(c)!=true) close("Write failed")
        else ui.postDelayed(stalled,800)
    }
    private fun onLink(g:BluetoothGatt, block:()->Unit) {
        ui.post {
            if(link===g) try { block() } catch(e:Exception) { close("Bluetooth error") }
        }
    }
    private val callbacks=object: BluetoothGattCallback() {
        override fun onConnectionStateChange(g:BluetoothGatt,s:Int,newState:Int) = onLink(g) {
            if(s!=0 || newState!=BluetoothProfile.STATE_CONNECTED || !g.discoverServices())
                close("Disconnected")
        }
        override fun onServicesDiscovered(g:BluetoothGatt,s:Int) = onLink(g) {
            val service=g.getService(uuid(0))
            val level=service?.getCharacteristic(uuid(2))
            val d=level?.getDescriptor(UUID.fromString("00002902-0000-1000-8000-00805f9b34fb"))
            if(s!=0 || level==null || d==null || service?.getCharacteristic(uuid(1))==null ||
                !g.setCharacteristicNotification(level,true)) close("Incompatible robot")
            else {
                d.value=BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                if(!g.writeDescriptor(d)) close("Subscription failed")
            }
        }
        override fun onDescriptorWrite(g:BluetoothGatt,d:BluetoothGattDescriptor,s:Int) = onLink(g) {
            if(s!=0) close("Subscription failed") else {
                tx=g.getService(uuid(0))?.getCharacteristic(uuid(1))
                ui.removeCallbacks(timeout)
                state("Connected")
            }
        }
        override fun onCharacteristicWrite(g:BluetoothGatt,c:BluetoothGattCharacteristic,s:Int) = onLink(g) {
            ui.removeCallbacks(stalled)
            busy=false
            if(s!=0) close("Write failed")
            else pending?.let { pending=null; send(it) }
        }
        override fun onCharacteristicChanged(g:BluetoothGatt,c:BluetoothGattCharacteristic) = onLink(g) {
            bridge.invokeMethod("battery",c.value[0].toInt() and 255)
        }
    }
    override fun onPause() {
        if(tx!=null) runCatching { send(byteArrayOf(83,0)) }
        super.onPause()
    }
    override fun onDestroy() {
        if(::bridge.isInitialized) close("Offline")
        super.onDestroy()
    }
}
