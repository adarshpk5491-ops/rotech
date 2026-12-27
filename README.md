# Rotech

Android Flutter remote and Arduino ESP32 firmware for a differential-drive robot with two arms and a rotating head. The Android implementation uses a Kotlin platform channel for BLE, app preferences and launcher icons. The Flutter UI supports portrait and landscape.

## First run

For a classic 4 MB ESP32, the merged Rotech-USB-ESP32-1.1.0.bin can be flashed at offset 0x0 instead of compiling the sketch. This overwrites the partition table and stored settings. Back up first. Never use the merged image for OTA.


1. Open firmware/Rotech/Rotech.ino in Arduino IDE with Arduino-ESP32 3.3.12 and a classic ESP32 Dev Module with 4 MB flash. Use Minimal SPIFFS with two 1.875 MiB OTA slots. Alternatively run pio run -t upload in firmware with PlatformIO espressif32 8.0.0. Back up board data and flash by USB including the partition table. The previous Huge APP layout cannot accept OTA.
2. Review the pin table and servo limits before flashing. Test with wheels lifted, linkages disconnected and an accessible physical power cutoff. Servos center at startup.
3. Use Flutter 3.50.4 and the Android SDK. Run flutter pub get, flutter test and flutter run on a physical Android phone. The command flutter build apk --debug creates build/app/outputs/flutter-apk/app-debug.apk.
4. Enable Bluetooth, grant Nearby devices access and press Connect. On Android 11 and earlier enable Location and grant location access for BLE scanning. The app connects to the first advertiser with the Rotech service UUID. Use one robot at a time. The sketch has no pairing requirement. Only operate in a controlled environment.
5. Hold a control to move. Release or slide out to stop. STOP cancels the active control. The firmware stops the wheels and holds servo position when packets stop for 350 ms. This is a software control, not a physical emergency cutoff.

## Default wiring

| ESP32 GPIO | Connection |
| --- | --- |
| 25, 26 | Dual H-bridge left motor inputs 1, 2 |
| 27, 14 | Dual H-bridge right motor inputs 1, 2 |
| 18, 19 | Left and right servo signals |
| 21 | Head servo signal |
| 34 | Battery divider midpoint |

Use a driver with 3.3 V logic and two PWM-capable inputs per motor, such as a compatible DRV8833 module. Enable its sleep pin per its board instructions. Use a separate regulated servo supply rated for stall current, share ground, and never power motors from ESP32 GPIO. Check the driver's current rating against your motors. Set mechanical limits in the sketch before attaching arms. Adjust direction by swapping assignments in Settings.

Battery sensing assumes a 2S lithium-ion pack. Connect pack positive through 30 kΩ to GPIO34 and 10 kΩ from GPIO34 to ground. Never connect pack voltage directly. At 8.4 V the sense pin sees 2.1 V. The display estimates charge linearly from 6.4 to 8.4 V. A missing or implausible reading shows a dash. Check against a meter and adjust divider and thresholds for your hardware. Use independent battery protection.

## Settings and releases

Create and confirm a 4 to 8 digit PIN on first entering Settings. Each entry requires it. Changing the PIN requires the current PIN. Five failed attempts trigger a 30-second pause. Clearing Android app data resets the PIN and all preferences. This lock guards settings only.

Choose a built-in drawer icon or a gallery photo for the dashboard. Pin to home screen requests a custom shortcut. Remove pinned shortcuts separately on the home screen.

Type one printable non-space ASCII character per control. Uppercase S is reserved for STOP. A built-in character selects its original action. For example B means backward. Other characters such as z alias the physical button on the 1.1.0 firmware. Older stock firmware only handles built-in codes.

### Updates

[Get the latest release](https://github.com/adarshpk5491-ops/rotech/releases/latest). Startup checks prompt when the app is older. The APK downloads through the browser and Android requires installation approval. Use the same signing key. These are debug builds for bench testing.

Connect the robot and choose Check ESP32 firmware. A newer image downloads to the phone. Stop the robot and keep power stable. Hold BOOT when tapping Install, release as soon as progress starts and keep the screen open. The phone and board check SHA-256 against the GitHub digest. Reconnect after restart. Use a trusted environment and control physical access to BOOT as firmware is not independently signed.

Attach Rotech-1.1.0-debug.apk and Rotech-ESP32-1.1.0.bin to each stable release, substituting actual versions. The release tag tracks Android. The firmware asset name tracks VERSION in the sketch. Use only firmware.bin for BLE.

## BLE protocol

Service 927a1000-6e3c-46f3-8175-741212ae7200. Replace 1000 with 1001 for writes with response and 1002 for battery notifications. Commands contain an ASCII action byte followed by a binary speed percentage. F/B/L/R drive, U/D left arm, I/J right arm, < and > head, S stop. The phone repeats every 100 ms. For custom aliases on v1.1.0 a third byte supplies the original action. Battery notifications contain percent (0–100 or 255 for unavailable) followed by the ASCII firmware version. Characteristic 1003 uses acknowledged writes for OTA.