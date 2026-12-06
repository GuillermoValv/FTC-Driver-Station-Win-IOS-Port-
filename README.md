# FTC Driver Station — iOS Port (Swift / SwiftUI)

Native Swift / SwiftUI port of the FTC Driver Station (`com.qualcomm.ftcdriverstation` v12.0, Robocol protocol `124`), matching the features of the Windows port (`FtcDriverStation-Windows`).

## Feature Parity
- **Robocol v124 Protocol & UDP Client** (`Sources/FtcRobocolCore/RobocolProtocol.swift`, `FtcDriverStationApp/RobocolClient.swift`): POSIX BSD UDP socket on port `20884`, Peer Discovery, Heartbeat & RTT ping, KeepAlive, Command ACK/retry, Gamepad streaming, and Telemetry decoding.
- **iOS Gamepads & Haptics** (`FtcDriverStationApp/IOSGamepadManager.swift`): `GameController` (`GCController`) support for Xbox, PlayStation DualShock/DualSense, Switch Pro, and MFi controllers with `Start + A` (User 1), `Start + B` (User 2), manual port override, and `CoreHaptics` rumble (`CMD_RUMBLE_EFFECT`).
- **SwiftUI Driver Station UI** (`FtcDriverStationApp/DriverStationView.swift`, `DriverStationViewModel.swift`): Connection bar (`host` or `host:port`), Robot 12V & RC battery gauges, Robot State badge, Autonomous/TeleOp pickers + TeleOp preselection, Match Number, Init / Start / Stop buttons, Match/Practice Timer (`02:30` / `00:30` Auto), Gamepad 1 & 2 monitor, and Telemetry + Error/Warning console.
- **Robot Configuration Editor** (`Sources/FtcRobocolCore/ConfigModels.swift`, `FtcDriverStationApp/ConfigEditorView.swift`): Remote config list (`CMD_REQUEST_CONFIGURATIONS`), activate, delete, scan USB & Lynx modules (`CMD_SCAN`, `CMD_DISCOVER_LYNX_MODULES`), interactive Device Tree + Raw XML editor, and save back to the Robot Controller (`CMD_SAVE_CONFIGURATION`).

## Building & Running (Requires macOS + Xcode)
1. Copy `FtcDriverStation-iOS` to a Mac with Xcode 15+ installed.
2. Open `FtcDriverStation.xcodeproj` in Xcode (or regenerate it with `xcodegen generate` from `project.yml`).
3. Select your signing team under **Signing & Capabilities** and run on an iPhone/iPad or iOS Simulator.
4. On first connect, accept the **Local Network** permission prompt (`NSLocalNetworkUsageDescription` in `Info.plist`).

## Running Core Unit Tests
On macOS (or any machine with Swift 5.9+):
```bash
swift test
```

## Testing Without a Control Hub
Run the simulator from `FtcDriverStation-Windows` on your PC:
- **From iOS Simulator on the same machine** (if ported/run locally): connect to `127.0.0.1:20885`.
- **From a physical iPhone/iPad on the same Wi-Fi network as your Windows PC**:
  ```powershell
  python mock_rc.py --host 0.0.0.0 --port 20885
  ```
  Allow UDP port `20885` in Windows Firewall if prompted, then enter `<YOUR-PC-LAN-IP>:20885` in the iOS app's RC IP field and tap **Connect**.

> **Note:** iOS does not support Android Wi-Fi Direct (`WifiP2pManager`), so this app connects to a REV Control Hub (or Android RC in AP mode / shared Wi-Fi) over standard Wi-Fi IP (`192.168.43.1`).
