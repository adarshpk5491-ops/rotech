# Rotech

Android Flutter remote and Arduino ESP32 firmware for a differential-drive robot with two arms and a rotating head. The Android implementation uses a Kotlin platform channel for BLE, app preferences and launcher icons. The Flutter UI supports portrait and landscape.

## First run

1. Open firmware/Rotech/Rotech.ino in Arduino IDE with Arduino-ESP32 3.x and the classic ESP32 Dev Module board. Select a large application partition such as Huge APP. Alternatively run pio run in firmware with a PlatformIO installation that provides Arduino-ESP32 3.x.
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

Choose a mint, violet or amber launcher icon and interface accent. Button assignments map each of the ten controls to a firmware action. STOP stays fixed. Speed adjusts motor PWM and servo step size. Settings persist locally.

New builds default to adarshpk5491-ops/rotech. For the [v1.0.0 Android test build](https://github.com/adarshpk5491-ops/rotech/releases/tag/v1.0.0), enter adarshpk5491-ops/rotech in Settings. Override the repository in Settings or build with --dart-define=GITHUB_REPO=owner/repository. Publish a stable GitHub Release tagged v1.0.1 or 1.0.1 for example. Increment both version fields in pubspec.yaml and attach the corresponding signed APK. Use a consistent private signing key for distribution. The generated Android template uses debug signing for local builds. The app compares three numeric version components on startup or on demand and offers to open the release page. No automatic installation or firmware update occurs.

## BLE protocol

Service 927a1000-6e3c-46f3-8175-741212ae7200. Replace 1000 with 1001 for writes with response and 1002 for battery notifications. Commands contain an ASCII action byte followed by a binary speed percentage. F/B/L/R drive, U/D left arm, I/J right arm, < and > head, S stop. The phone repeats every 100 ms. Battery reports one byte every second, 0–100 or 255 for unavailable.