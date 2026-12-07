# IQOS Remote · Control your IQOS ILUMA from an iPhone

[中文](README.md) · **English** · [日本語](README.ja.md)

Web-based IQOS control tools rely on Web Bluetooth, which **no browser on iPhone supports**, so they only work on Android.
IQOS Remote is a native iOS app that talks to an IQOS ILUMA directly over Bluetooth:

- **Battery**: charger level, holder level, charger voltage
- **Total sticks** (the device counts heating sessions, including ones you didn't finish)
- **Find my IQOS**: make it vibrate for 10 seconds
- **Device lock**: lock / unlock with one tap
- **LED brightness**: high / low
- **FlexBattery**: Performance / ECO, plus Pause Mode
- **FlexPuff**, **AutoStart** (heat on insert), **SmartGesture** (lift to wake)
- **Vibration alerts**: heating start, ready to use, almost finished, manually stopped, charging start, each switched separately
- Remembers your device, reconnects automatically when it's in range
- Debug tab: live raw traffic, send hex commands by hand, export the log

Every setting is read back from the device after writing, to confirm it took effect. No internet, no account.

> ⚠️ **Unofficial project.** Not affiliated with Philip Morris International. IQOS and ILUMA are their trademarks.
> The protocol is community reverse-engineered, and writing settings could make the device misbehave. **Use at your own risk.** Intended only for adult IQOS users managing their own device.

## Supported devices

| Model | Status |
|---|---|
| ILUMA i PRIME | ✅ Tested (all features) |
| ILUMA i / ILUMA i ONE | Should work, not tested |
| ILUMA / ILUMA PRIME / ILUMA ONE | Basic features should work, not tested |
| Pre-ILUMA models (IQOS 3 DUO etc.) | ❌ Not supported |

The app hides switches your model doesn't support (for example, ONE models have no separate holder battery, and ONE and original ILUMA models have no FlexBattery).
If you try it on another model, please open an Issue and tell me how it went.

Requires **iOS 17 or later**.

## Installing on your iPhone

It isn't on the App Store (tobacco-related apps rarely pass review), so you sign and install it yourself. Pick either method:

### Method 1: Sideloadly + IPA (Windows or Mac, no Xcode)

1. Download the latest `IQOSRemote-unsigned.ipa` from [Releases](../../releases).
2. Install [Sideloadly](https://sideloadly.io) on your computer (on Windows, first install the **web-download** versions of iTunes and iCloud, not the Microsoft Store versions).
3. Connect your iPhone with a cable, open Sideloadly, drag the IPA in, enter your **Apple ID** and click Start.
   A secondary Apple ID is a good idea; Sideloadly only uses it to request a signing certificate from Apple.
4. After the first install, turn on **Developer Mode** in Settings → Privacy & Security on the iPhone (it restarts).
5. On the iPhone, go to Settings → General → VPN & Device Management, tap your Apple ID and choose **Trust**.

### Method 2: Build with Xcode (Mac)

1. Install **Xcode** (16 or later) from the Mac App Store. On first launch accept the license and install the iOS platform under Settings → Components.
2. Sign in with your Apple ID in Xcode → Settings → Accounts.
3. Download this repository and create your own signing config:
   ```bash
   cp Config/Local.example.xcconfig Config/Local.xcconfig
   ```
   Set `DEVELOPMENT_TEAM` to your personal team ID, and `BUNDLE_ID_PREFIX` to any unique prefix (e.g. `com.yourname`).
   Don't know your team ID? Open `IQOSRemote.xcodeproj` in Xcode and pick your Personal Team under Signing & Capabilities.
4. Connect your iPhone with a cable and turn on **Developer Mode** in Settings → Privacy & Security (it restarts).
5. Select your iPhone at the top of Xcode and press Run ▶︎. Before opening the app the first time, trust your developer certificate in Settings → General → VPN & Device Management.

### About the 7-day expiry

**Apps signed with a free Apple ID expire after 7 days** and then refuse to open. Just install again (drag the IPA into Sideloadly again, or press Run in Xcode); your settings are kept.
A paid Apple Developer account ($99/year) lasts a year per install.

## Connecting the first time

1. Open the app and allow Bluetooth.
2. **Open the IQOS charger lid** (or press its button) to wake it. A sleeping IQOS doesn't advertise and can't be found.
3. Tap "搜索 IQOS" (Search) and pick your device in the list.
4. If the iPhone shows a Bluetooth pairing request, tap Pair.

The app remembers the device after that. Next time, open the app and wake the IQOS, and it connects on its own.

> The app UI is currently Chinese only. Main labels: 设备 = Device, 控制 = Controls, 调试 = Debug, 搜索 = Search, 断开 = Disconnect, 刷新 = Refresh.

## FAQ

**The device doesn't show up**: the IQOS is asleep, so open the lid and search again. Or it's connected to another phone, so disconnect it there first.

**A paired IQOS only accepts that phone**: after pairing, other devices (such as a Mac) can see it but can't connect. To move to a new phone, first "Forget This Device" for the IQOS in Settings → Bluetooth on the old phone.

**Total sticks is higher than what I actually smoked**: the device counts heating sessions, including ones stopped halfway, ones started automatically on insert (AutoStart), and sticks heated for someone else. Pausing during one stick doesn't count twice.

**A switch flips back after I change it**: the device didn't accept the setting, and the read-back still shows the old value. Export the log from the Debug tab and attach it to an Issue.

## How it works

IQOS ILUMA communicates over Bluetooth Low Energy (BLE):

- Core service `DAEBB240-B041-11E4-9E45-0002A5D5C51B`
- Control channel `E16C6E20-B041-11E4-A4C3-0002A5D5C51B`: write command frames, the device replies via notify
- Battery `F8A54120-B041-11E4-9BE7-0002A5D5C51B`: `[2]` charger %, `[4..5]` charger voltage in mV (little-endian), `[6]` holder %

Command and reply formats are in [`IQOSRemote/IQOSProtocol.swift`](IQOSRemote/IQOSProtocol.swift).
Of the usage counters, only `0x8E` is confirmed so far (total sticks, +1 per stick). The meaning of `0x20`, `0x17` and `0x18` is unknown; the app shows them on the home tab under "原始计数器（实验）" (raw counters, experimental).

| File | Purpose |
|---|---|
| `IQOSProtocol.swift` | UUIDs, command bytes, reply parsers |
| `IQOSManager.swift` | CoreBluetooth connection, auto-reconnect, serial request queue (matches replies by header) |
| `Views.swift` | UI: Device / Controls / Debug tabs |

## Credits

Protocol details come from these open-source reverse-engineering projects:

- [okhsunrog/iqos](https://github.com/okhsunrog/iqos) (Rust)
- [hauntedfail/iqos_cli](https://github.com/hauntedfail/iqos_cli) (Rust)

The battery field layout and the meaning of counter `0x8E` were worked out in this project by testing on a real device.

## License

[GPL-3.0](LICENSE). This project uses protocol data from the GPL-3.0 projects above, so it is released under GPL-3.0 as well.
