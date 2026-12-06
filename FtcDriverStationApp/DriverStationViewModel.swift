import Foundation
import SwiftUI

public enum OpModePhase: Equatable {
    case disconnected
    case select
    case initReady
    case startReady
    case running
}

public struct BannerMessage: Identifiable, Equatable {
    public let id = UUID()
    public let text: String
    public let isError: Bool
}

public struct DialogAlert: Identifiable, Equatable {
    public let id = UUID()
    public let title: String
    public let message: String
}

@MainActor
public final class DriverStationViewModel: ObservableObject {
    public static let matchDurationMs = 150_000
    public static let autoDurationMs = 30_000
    public static let endgameThresholdMs = 30_000

    // Connection
    @Published public var hostInput: String = RobocolConstants.defaultRCHost
    @Published public var isSearching: Bool = false
    @Published public var isConnected: Bool = false
    @Published public var connectedHost: String = ""
    @Published public var pingMs: Int = 0
    @Published public var bytesPerSecond: Int = 0
    @Published public var connectionError: String?

    // Robot & Battery
    @Published public var robotState: RobotState = .unknown
    @Published public var opModePhase: OpModePhase = .disconnected
    @Published public var robotVoltage: Double?
    @Published public var minVoltage: Double?
    @Published public var rcBatteryPercent: Int?
    @Published public var activeConfigName: String = "<No Config Set>"

    // OpModes & Match
    @Published public var allOpModes: [OpModeMeta] = []
    @Published public var selectedAutoName: String = "Select Autonomous..."
    @Published public var selectedTeleopName: String = "Select TeleOp..."
    @Published public var queuedOpMode: OpModeMeta = OpModeMeta(
        name: RobocolConstants.defaultOpModeName,
        flavor: "SYSTEM",
        systemOpModeBaseDisplayName: "Stop Robot"
    )
    @Published public var preselectedTeleop: OpModeMeta?
    @Published public var autoQueueTeleop: Bool = true
    @Published public var matchNumberText: String = "0"

    // Timer
    @Published public var useMatchTimer: Bool = false
    @Published public var timerRunning: Bool = false
    @Published public var timerRemainingMs: Int = DriverStationViewModel.matchDurationMs

    // Gamepads
    @Published public var gamepadSnapshot = GamepadSlotSnapshot(
        connectedNames: [],
        user1Index: nil,
        user2Index: nil,
        user1Name: nil,
        user2Name: nil,
        user1Packet: GamepadPacket(user: .one),
        user2Packet: GamepadPacket(user: .two)
    )

    // Telemetry & Alerts
    @Published public var telemetryText: String = ""
    @Published public var telemetryPaused: Bool = false
    @Published public var telemetryFormat: String = "CLASSIC"
    @Published public var systemBanner: BannerMessage?
    @Published public var dialogAlert: DialogAlert?

    // Config Editor State
    @Published public var configFiles: [RobotConfigFile] = []
    @Published public var selectedConfigFile: RobotConfigFile?
    @Published public var configTree = RobotConfigTree()
    @Published public var configXMLText: String = RobotXMLCodec.serialize(RobotConfigTree())
    @Published public var configStatusMessage: String = "Ready."

    private let client = RobocolClient()
    private let gamepadManager = IOSGamepadManager()
    private var uiTimer: Timer?
    private var lastTimerTickUptime: TimeInterval = ProcessInfo.processInfo.systemUptime

    public init() {
        client.delegate = self
        client.gamepadSupplier = { [weak self] in
            self?.gamepadManager.getGamepadsForTransmission() ?? []
        }
        startUITimer()
    }

    deinit {
        uiTimer?.invalidate()
        client.stop()
        gamepadManager.stopRumble()
    }

    // MARK: - Computed Properties

    public var autonomousNames: [String] {
        ["Select Autonomous..."] + allOpModes.filter { $0.flavor == "AUTONOMOUS" }.map(\.displayName)
    }

    public var teleopNames: [String] {
        ["Select TeleOp..."] + allOpModes.filter { $0.flavor == "TELEOP" }.map(\.displayName)
    }

    public var canInit: Bool {
        isConnected
            && queuedOpMode.name != RobocolConstants.defaultOpModeName
            && (opModePhase == .select || opModePhase == .initReady)
    }

    public var canStart: Bool {
        isConnected && opModePhase == .startReady
    }

    public var canStop: Bool {
        isConnected && (opModePhase == .startReady || opModePhase == .running)
    }

    public var batteryCardColor: Color {
        guard let v = robotVoltage else { return Color(white: 0.16) }
        let clamped = max(10.0, min(14.0, v))
        let hue = ((clamped - 10.0) / 4.0) * (128.0 / 360.0)
        return Color(hue: hue, saturation: 0.85, brightness: 0.55)
    }

    public var formattedTimer: String {
        let totalSec = (timerRemainingMs + 999) / 1000
        let mins = totalSec / 60
        let secs = totalSec % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    public var timerTextColor: Color {
        guard timerRunning, timerRemainingMs <= Self.endgameThresholdMs else {
            return .primary
        }
        return timerRemainingMs > 0 ? .orange : .red
    }

    // MARK: - Connection & OpMode Actions

    public func toggleConnection() {
        if client.isRunning {
            client.stop()
            isSearching = false
            resetDisconnectedState()
            return
        }

        let raw = hostInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let host: String
        let port: UInt16
        if raw.contains(":") {
            let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
            host = parts[0].isEmpty ? RobocolConstants.defaultRCHost : parts[0]
            guard let parsedPort = UInt16(parts[1]), parsedPort > 0 else {
                connectionError = "Invalid port number in '\(raw)'."
                return
            }
            port = parsedPort
        } else {
            host = raw.isEmpty ? RobocolConstants.defaultRCHost : raw
            port = RobocolConstants.port
        }

        do {
            try client.start(targetHost: host, targetPort: port, bindPort: RobocolConstants.port)
            isSearching = true
            connectionError = nil
        } catch {
            connectionError = error.localizedDescription
        }
    }

    public func restartRobot() {
        guard isConnected else { return }
        client.sendCommand(name: "CMD_RESTART_ROBOT")
    }

    public func selectAutonomous(displayName: String) {
        selectedAutoName = displayName
        if let op = allOpModes.first(where: { $0.flavor == "AUTONOMOUS" && $0.displayName == displayName }) {
            queueOpMode(op)
        }
    }

    public func selectTeleop(displayName: String) {
        selectedTeleopName = displayName
        if let op = allOpModes.first(where: { $0.flavor == "TELEOP" && $0.displayName == displayName }) {
            queueOpMode(op)
        }
    }

    public func initOpMode() {
        guard isConnected, queuedOpMode.name != RobocolConstants.defaultOpModeName else { return }
        let matchNum = max(0, min(1000, Int(matchNumberText.trimmingCharacters(in: .whitespaces)) ?? 0))
        client.sendCommand(name: "CMD_SET_MATCH_NUMBER", extra: "\(matchNum)")
        client.sendCommand(name: "CMD_INIT_OP_MODE", extra: queuedOpMode.name)
    }

    public func startOpMode() {
        guard isConnected else { return }
        client.sendCommand(name: "CMD_RUN_OP_MODE", extra: queuedOpMode.name)
    }

    public func stopOpMode() {
        guard isConnected else { return }
        client.sendCommand(name: "CMD_INIT_OP_MODE", extra: RobocolConstants.defaultOpModeName)
    }

    // MARK: - Gamepads & Timer

    public func assignGamepad(index: Int?, to user: GamepadUser) {
        gamepadManager.assignController(at: index, to: user)
        gamepadSnapshot = gamepadManager.poll()
    }

    public func testRumble(user: GamepadUser) {
        gamepadManager.rumble(user: user, intensity: 0.6, sharpness: 0.5, durationMs: 250)
    }

    public func togglePracticeTimer() {
        if timerRunning {
            timerRunning = false
        } else {
            if timerRemainingMs <= 0 {
                timerRemainingMs = Self.matchDurationMs
            }
            lastTimerTickUptime = ProcessInfo.processInfo.systemUptime
            timerRunning = true
        }
    }

    public func resetTimer() {
        timerRunning = false
        timerRemainingMs = Self.matchDurationMs
    }

    public func clearTelemetry() {
        telemetryText = ""
    }

    public func dismissBanner() {
        systemBanner = nil
    }

    // MARK: - Config Editor Actions

    public func requestConfigurations() {
        configStatusMessage = "Requesting configuration list..."
        client.sendCommand(name: "CMD_REQUEST_CONFIGURATIONS")
    }

    public func fetchConfiguration(_ file: RobotConfigFile) {
        selectedConfigFile = file
        configStatusMessage = "Fetching \(file.name).xml..."
        if let json = try? file.toJSONString() {
            client.sendCommand(name: "CMD_REQUEST_PARTICULAR_CONFIGURATION", extra: json)
        }
    }

    public func createNewConfiguration() {
        selectedConfigFile = nil
        configTree = RobotConfigTree()
        configXMLText = RobotXMLCodec.serialize(configTree)
        configStatusMessage = "Created blank configuration."
    }

    public func scanUsbDevices() {
        selectedConfigFile = nil
        configStatusMessage = "Scanning USB bus on Robot Controller..."
        client.sendCommand(name: "CMD_SCAN")
    }

    public func activateSelectedConfiguration() {
        guard let file = selectedConfigFile, let json = try? file.toJSONString() else { return }
        client.sendCommand(name: "CMD_ACTIVATE_CONFIGURATION", extra: json)
        configStatusMessage = "Sent activate request for \(file.name)."
    }

    public func deleteSelectedConfiguration() {
        guard let file = selectedConfigFile, !file.isReadOnly, let json = try? file.toJSONString() else { return }
        client.sendCommand(name: "CMD_DELETE_CONFIGURATION", extra: json)
        selectedConfigFile = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.requestConfigurations()
        }
    }

    public func saveConfiguration(named rawName: String, fromRawXML: Bool) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if fromRawXML {
            guard applyXMLToTree() else { return }
        } else {
            syncTreeToXML()
        }
        let file = RobotConfigFile(name: name, location: "LOCAL_STORAGE", resourceId: 0, isDirty: false)
        guard let json = try? file.toJSONString() else { return }
        let xml = configXMLText.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        client.sendCommand(name: "CMD_SAVE_CONFIGURATION", extra: "\(json);\(xml)")
        selectedConfigFile = file
        configStatusMessage = "Saved '\(name)' to Robot Controller."
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.requestConfigurations()
        }
    }

    public func syncTreeToXML() {
        configXMLText = RobotXMLCodec.serialize(configTree)
    }

    @discardableResult
    public func applyXMLToTree() -> Bool {
        do {
            configTree = try RobotXMLCodec.parse(configXMLText)
            configStatusMessage = "Applied XML to device tree."
            return true
        } catch {
            configStatusMessage = "XML error: \(error.localizedDescription)"
            return false
        }
    }

    // MARK: - Private Helpers

    private func startUITimer() {
        uiTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick50ms()
            }
        }
    }

    private func tick50ms() {
        gamepadSnapshot = gamepadManager.poll()
        if timerRunning {
            let now = ProcessInfo.processInfo.systemUptime
            let elapsedMs = max(0, Int((now - lastTimerTickUptime) * 1000.0))
            lastTimerTickUptime = now
            timerRemainingMs = max(0, timerRemainingMs - elapsedMs)
            if timerRemainingMs == 0 {
                timerRunning = false
                if isConnected && opModePhase == .running {
                    stopOpMode()
                }
            }
        }
    }

    private func queueOpMode(_ op: OpModeMeta) {
        queuedOpMode = op
        if op.flavor == "AUTONOMOUS", let autoTrans = op.autoTransition,
           let tele = allOpModes.first(where: { $0.flavor == "TELEOP" && $0.displayName == autoTrans }) {
            preselectedTeleop = tele
            selectedTeleopName = tele.displayName
        } else if op.flavor == "TELEOP" {
            preselectedTeleop = op
        }
        opModePhase = .initReady
    }

    private func resetDisconnectedState() {
        isConnected = false
        connectedHost = ""
        opModePhase = .disconnected
        robotState = .unknown
        robotVoltage = nil
        minVoltage = nil
        rcBatteryPercent = nil
        pingMs = 0
        bytesPerSecond = 0
    }

    private func handleCommand(_ cmd: CommandPacket) {
        switch cmd.name {
        case "CMD_NOTIFY_OP_MODE_LIST":
            if let list = try? JSONDecoder().decode([OpModeMeta].self, from: Data(cmd.extra.utf8)) {
                allOpModes = list
                if !autonomousNames.contains(selectedAutoName) {
                    selectedAutoName = autonomousNames.first ?? "Select Autonomous..."
                }
                if !teleopNames.contains(selectedTeleopName) {
                    selectedTeleopName = teleopNames.first ?? "Select TeleOp..."
                }
                opModePhase = .select
            }

        case "CMD_NOTIFY_ACTIVE_CONFIGURATION":
            if let cfg = try? RobotConfigFile.fromJSONString(cmd.extra) {
                activeConfigName = cfg.name
            }

        case "CMD_NOTIFY_ROBOT_STATE":
            if let raw = Int8(cmd.extra), let st = RobotState(rawValue: raw) {
                robotState = st
            }

        case "CMD_NOTIFY_INIT_OP_MODE":
            handleOpModeEvent(name: cmd.extra, isInit: true)

        case "CMD_NOTIFY_RUN_OP_MODE":
            handleOpModeEvent(name: cmd.extra, isInit: false)

        case "CMD_SET_TELEM_DISPL_FORMAT":
            telemetryFormat = cmd.extra.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        case "CMD_SHOW_TOAST":
            struct ToastPayload: Decodable { let message: String }
            let msg = (try? JSONDecoder().decode(ToastPayload.self, from: Data(cmd.extra.utf8)))?.message ?? cmd.extra
            systemBanner = BannerMessage(text: msg, isError: false)

        case "CMD_SHOW_DIALOG":
            struct DialogPayload: Decodable { let title: String?; let message: String? }
            if let d = try? JSONDecoder().decode(DialogPayload.self, from: Data(cmd.extra.utf8)) {
                dialogAlert = DialogAlert(title: d.title ?? "Robot Controller", message: d.message ?? "")
            }

        case "CMD_RUMBLE_EFFECT":
            handleRumbleEffect(cmd.extra)

        case "CMD_REQUEST_CONFIGURATIONS_RESP":
            if let files = try? RobotConfigFile.listFromJSONString(cmd.extra) {
                configFiles = files
                configStatusMessage = "Loaded \(files.count) configuration(s)."
            }

        case "CMD_REQUEST_PARTICULAR_CONFIGURATION_RESP":
            do {
                configTree = try RobotXMLCodec.parse(cmd.extra)
                configXMLText = RobotXMLCodec.serialize(configTree)
                configStatusMessage = "Configuration XML loaded."
            } catch {
                configXMLText = cmd.extra
                configStatusMessage = "XML parse warning: \(error.localizedDescription)"
            }

        case "CMD_SCAN_RESP":
            handleScanResponse(cmd.extra)

        case "CMD_DISCOVER_LYNX_MODULES_RESP":
            handleLynxDiscoverResponse(cmd.extra)

        default:
            break
        }
    }

    private func handleOpModeEvent(name opName: String, isInit: Bool) {
        if opName == RobocolConstants.defaultOpModeName {
            client.setKeepAlivesEnabled(false)
            timerRunning = false
            if autoQueueTeleop, let tele = preselectedTeleop, queuedOpMode.flavor == "AUTONOMOUS" {
                queueOpMode(tele)
            } else if queuedOpMode.name != RobocolConstants.defaultOpModeName {
                opModePhase = .initReady
            } else {
                opModePhase = .select
            }
            return
        }

        let meta = allOpModes.first(where: { $0.name == opName }) ?? OpModeMeta(name: opName)
        queuedOpMode = meta
        if isInit {
            client.setKeepAlivesEnabled(true)
            clearTelemetry()
            timerRunning = false
            timerRemainingMs = (meta.flavor == "AUTONOMOUS") ? Self.autoDurationMs : Self.matchDurationMs
            opModePhase = .startReady
        } else {
            opModePhase = .running
            if useMatchTimer {
                lastTimerTickUptime = ProcessInfo.processInfo.systemUptime
                timerRunning = true
            }
        }
    }

    private func handleRumbleEffect(_ json: String) {
        struct Step: Decodable { let large: Float?; let small: Float?; let duration: Int? }
        struct Payload: Decodable { let user: Int?; let steps: [Step]? }
        guard let p = try? JSONDecoder().decode(Payload.self, from: Data(json.utf8)),
              let first = p.steps?.first else { return }
        let user: GamepadUser = (p.user == 2) ? .two : .one
        let intensity = max(first.large ?? 0.5, first.small ?? 0.5)
        gamepadManager.rumble(user: user, intensity: intensity, sharpness: 0.5, durationMs: first.duration ?? 250)
    }

    private func handleTelemetry(_ pkt: TelemetryMessagePacket) {
        if let vStr = pkt.dataStrings[RobocolTelemetryKeys.robotBatteryLevel] {
            if vStr == "no voltage sensor" {
                robotVoltage = nil
            } else if let v = Double(vStr) {
                robotVoltage = v
                if minVoltage == nil || v < (minVoltage ?? v) {
                    minVoltage = v
                }
            }
        }

        let tag = pkt.tag.isEmpty ? "TELEMETRY_DATA" : pkt.tag
        if tag == RobocolTelemetryKeys.systemNone {
            systemBanner = nil
            return
        }
        if tag == RobocolTelemetryKeys.systemError {
            systemBanner = BannerMessage(text: pkt.dataStrings[tag] ?? "Robot Error", isError: true)
            return
        }
        if tag == RobocolTelemetryKeys.systemWarning {
            systemBanner = BannerMessage(text: pkt.dataStrings[tag] ?? "Robot Warning", isError: false)
            return
        }
        if tag == RobocolTelemetryKeys.rcBatteryStatus {
            if let raw = pkt.dataStrings[tag], let pctStr = raw.split(separator: "|").first, let pct = Double(pctStr) {
                rcBatteryPercent = Int(pct.rounded())
            }
            return
        }
        if tag == RobocolTelemetryKeys.robotBatteryLevel || telemetryPaused {
            return
        }

        var lines: [String] = []
        let strKeys = pkt.isSorted ? pkt.dataStrings.keys.sorted() : Array(pkt.dataStrings.keys)
        for k in strKeys where k != RobocolTelemetryKeys.robotBatteryLevel {
            var val = pkt.dataStrings[k] ?? ""
            if telemetryFormat == "HTML" {
                val = val.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            }
            if !k.isEmpty && !k.hasPrefix("\0") {
                lines.append("\(k): \(val)")
            } else {
                lines.append(val)
            }
        }

        let numKeys = pkt.isSorted ? pkt.dataNumbers.keys.sorted() : Array(pkt.dataNumbers.keys)
        for k in numKeys {
            let num = pkt.dataNumbers[k] ?? 0
            let formatted = String(format: "%.4g", num)
            if !k.isEmpty && !k.hasPrefix("\0") {
                lines.append("\(k): \(formatted)")
            } else {
                lines.append(formatted)
            }
        }

        if !lines.isEmpty {
            telemetryText = lines.joined(separator: "\n")
        }
    }

    private func handleScanResponse(_ json: String) {
        guard let (devices, err) = try? ScannedDevice.listFromJSONString(json) else { return }
        if let err, !err.isEmpty {
            configStatusMessage = "Scan error: \(err)"
            return
        }
        configTree = RobotConfigTree()
        var lynxCount = 0
        for dev in devices {
            let upper = dev.deviceType.uppercased()
            if upper.contains("LYNX") {
                lynxCount += 1
                client.sendCommand(name: "CMD_DISCOVER_LYNX_MODULES", extra: dev.serialNumber)
            } else if upper.contains("WEBCAM") {
                configTree.children.append(
                    RobotDeviceNode(tag: "Webcam", attributes: ["name": "Webcam 1", "serialNumber": dev.serialNumber])
                )
            } else if upper.contains("MOTOR") {
                configTree.children.append(
                    RobotDeviceNode(tag: "MotorController", attributes: ["name": "Motor Controller", "serialNumber": dev.serialNumber])
                )
            } else if upper.contains("SERVO") {
                configTree.children.append(
                    RobotDeviceNode(tag: "ServoController", attributes: ["name": "Servo Controller", "serialNumber": dev.serialNumber])
                )
            }
        }
        syncTreeToXML()
        if lynxCount > 0 {
            configStatusMessage = "Found \(devices.count) USB device(s); discovering \(lynxCount) Lynx hub(s)..."
        } else {
            configStatusMessage = "Scan complete: found \(devices.count) device(s)."
        }
    }

    private func handleLynxDiscoverResponse(_ json: String) {
        guard let metaList = try? LynxModuleMetaList.fromJSONString(json) else { return }
        let parentAddr = metaList.modules.first(where: \.isParent)?.moduleAddress ?? 173
        let usbNode = RobotDeviceNode(
            tag: "LynxUsbDevice",
            attributes: [
                "name": parentAddr == 173 ? "Control Hub Portal" : "Expansion Hub Portal \(parentAddr)",
                "parentModuleAddress": "\(parentAddr)",
                "serialNumber": metaList.serialNumber,
            ]
        )
        for mod in metaList.modules {
            let label = (mod.isParent && mod.moduleAddress == 173) ? "Control Hub" : "Expansion Hub \(mod.moduleAddress)"
            let modNode = RobotDeviceNode(tag: "LynxModule", attributes: ["name": label, "port": "\(mod.moduleAddress)"])
            if let imu = mod.imuType, imu.uppercased() != "NONE" {
                modNode.children.append(
                    RobotDeviceNode(tag: "LynxEmbeddedIMU", attributes: ["name": "imu", "bus": "0", "port": "0"])
                )
            }
            usbNode.children.append(modNode)
        }
        configTree.children.append(usbNode)
        syncTreeToXML()
        configStatusMessage = "Discovered \(metaList.modules.count) Lynx module(s) on \(metaList.serialNumber)."
    }
}

extension DriverStationViewModel: RobocolClientDelegate {
    public nonisolated func robocolClient(_ client: RobocolClient, didConnectToHost host: String) {
        Task { @MainActor in
            self.isConnected = true
            self.isSearching = false
            self.connectedHost = host
            self.connectionError = nil
            client.sendCommand(name: "CMD_REQUEST_ACTIVE_CONFIG")
            client.sendCommand(name: "CMD_REQUEST_USER_DEVICE_TYPES")
            client.sendCommand(name: "CMD_REQUEST_OP_MODE_LIST")
        }
    }

    public nonisolated func robocolClientDidDisconnect(_ client: RobocolClient) {
        Task { @MainActor in
            self.resetDisconnectedState()
        }
    }

    public nonisolated func robocolClient(_ client: RobocolClient, didUpdateRobotState state: RobotState) {
        Task { @MainActor in
            self.robotState = state
        }
    }

    public nonisolated func robocolClient(_ client: RobocolClient, didUpdatePingMs pingMs: Int, bytesPerSecond: Int) {
        Task { @MainActor in
            self.pingMs = pingMs
            self.bytesPerSecond = bytesPerSecond
        }
    }

    public nonisolated func robocolClient(_ client: RobocolClient, didReceiveTelemetry packet: TelemetryMessagePacket) {
        Task { @MainActor in
            self.handleTelemetry(packet)
        }
    }

    public nonisolated func robocolClient(_ client: RobocolClient, didReceiveCommand command: CommandPacket) {
        Task { @MainActor in
            self.handleCommand(command)
        }
    }

    public nonisolated func robocolClient(_ client: RobocolClient, didEncounterError message: String) {
        Task { @MainActor in
            self.systemBanner = BannerMessage(text: message, isError: true)
        }
    }
}
