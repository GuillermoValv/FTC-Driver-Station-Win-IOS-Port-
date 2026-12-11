import SwiftUI

public struct DriverStationView: View {
    @ObservedObject var vm: DriverStationViewModel
    @State private var showConfigSheet = false
    @State private var showConfigFullScreen = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    public init(vm: DriverStationViewModel) {
        self.vm = vm
    }

    public var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let isPadLayout = horizontalSizeClass == .regular && geo.size.width >= 760
                Group {
                    if isPadLayout {
                        iPadBody(totalWidth: geo.size.width)
                    } else {
                        compactBody
                    }
                }
                .background(Color(uiColor: .systemGroupedBackground))
            }
            .navigationTitle("FTC Driver Station")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        if horizontalSizeClass == .regular {
                            showConfigFullScreen = true
                        } else {
                            showConfigSheet = true
                        }
                    } label: {
                        Label("Configure", systemImage: "slider.horizontal.3")
                    }
                    .disabled(!vm.isConnected)

                    Button(role: .destructive) {
                        vm.restartRobot()
                    } label: {
                        Label("Restart", systemImage: "arrow.clockwise.circle")
                    }
                    .disabled(!vm.isConnected)
                }
            }
            .sheet(isPresented: $showConfigSheet) {
                ConfigEditorView(vm: vm)
            }
            .fullScreenCover(isPresented: $showConfigFullScreen) {
                ConfigEditorView(vm: vm)
            }
            .alert(
                vm.dialogAlert?.title ?? "Robot Controller",
                isPresented: Binding(
                    get: { vm.dialogAlert != nil },
                    set: { if !$0 { vm.dialogAlert = nil } }
                )
            ) {
                Button("OK", role: .cancel) { vm.dialogAlert = nil }
            } message: {
                Text(vm.dialogAlert?.message ?? "")
            }
        }
    }

    // MARK: - Responsive Root Bodies

    private var compactBody: some View {
        ScrollView {
            VStack(spacing: 12) {
                connectionSection(isWide: false)
                statusCardsSection(isWide: false)
                opModeSection
                telemetrySection(expandVertically: false)
                gamepadSection
            }
            .padding()
        }
    }

    private func iPadBody(totalWidth: CGFloat) -> some View {
        let leftWidth = min(430, max(340, totalWidth * 0.40))
        return VStack(spacing: 12) {
            connectionSection(isWide: true)
            statusCardsSection(isWide: true)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: 14) {
                ScrollView {
                    VStack(spacing: 12) {
                        opModeSection
                        gamepadSection
                    }
                }
                .frame(width: leftWidth)

                telemetrySection(expandVertically: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(16)
    }

    // MARK: - Sections

    @ViewBuilder
    private func connectionSection(isWide: Bool) -> some View {
        if isWide {
            VStack(spacing: 6) {
                HStack(spacing: 12) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 11, height: 11)
                    Text(connectionLabel)
                        .font(.subheadline.bold())
                        .lineLimit(1)

                    TextField("RC IP (e.g. 192.168.43.1 or 192.168.1.50:20885)", text: $vm.hostInput)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .disabled(vm.isSearching || vm.isConnected)
                        .frame(maxWidth: 260)

                    Button(vm.isSearching || vm.isConnected ? "Disconnect" : "Connect") {
                        vm.toggleConnection()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(vm.isSearching || vm.isConnected ? .red : .blue)

                    Spacer()

                    Text("Config: \(vm.activeConfigName)")
                        .font(.caption.bold())
                        .foregroundStyle(.cyan)
                        .lineLimit(1)

                    Text("Ping: \(vm.isConnected ? "\(vm.pingMs) ms" : "--") • \(String(format: "%.1f", Double(vm.bytesPerSecond) / 1024.0)) KB/s")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if let err = vm.connectionError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        } else {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 11, height: 11)
                    Text(connectionLabel)
                        .font(.subheadline.bold())
                        .lineLimit(1)
                    Spacer()
                    Text("Ping: \(vm.isConnected ? "\(vm.pingMs) ms" : "--") • \(String(format: "%.1f", Double(vm.bytesPerSecond) / 1024.0)) KB/s")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    TextField("RC IP (e.g. 192.168.43.1 or 192.168.1.50:20885)", text: $vm.hostInput)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .disabled(vm.isSearching || vm.isConnected)

                    Button(vm.isSearching || vm.isConnected ? "Disconnect" : "Connect") {
                        vm.toggleConnection()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(vm.isSearching || vm.isConnected ? .red : .blue)
                }

                if let err = vm.connectionError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack {
                    Text("Config: \(vm.activeConfigName)")
                        .font(.caption)
                        .foregroundStyle(.cyan)
                    Spacer()
                }
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func statusCardsSection(isWide: Bool) -> some View {
        let columns: [GridItem] = isWide
            ? Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)
            : [GridItem(.adaptive(minimum: 155), spacing: 10)]
        return LazyVGrid(columns: columns, spacing: 10) {
            // 12V Battery
            VStack(alignment: .leading, spacing: 4) {
                Text("ROBOT 12V BATTERY")
                    .font(.caption2.bold())
                    .foregroundStyle(.white.opacity(0.85))
                Text(vm.robotVoltage.map { String(format: "%.2f V", $0) } ?? "-- V")
                    .font(.title2.bold().monospacedDigit())
                    .foregroundStyle(.white)
                Text("Min: \(vm.minVoltage.map { String(format: "%.2f V", $0) } ?? "--") | RC: \(vm.rcBatteryPercent.map { "\($0)%" } ?? "--")")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(12)
            .background(vm.batteryCardColor, in: RoundedRectangle(cornerRadius: 12))

            // Robot State
            VStack(alignment: .leading, spacing: 4) {
                Text("ROBOT STATUS")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                Text(vm.isConnected ? vm.robotState.displayName : "Disconnected")
                    .font(.title3.bold())
                    .foregroundStyle(robotStateColor)
                Text("OpMode: \(vm.queuedOpMode.displayName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

            // Match / Practice Timer
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("TIMER")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Toggle("Auto", isOn: $vm.useMatchTimer)
                        .labelsHidden()
                        .scaleEffect(0.8)
                }
                HStack {
                    Text(vm.formattedTimer)
                        .font(.title2.bold().monospacedDigit())
                        .foregroundStyle(vm.timerTextColor)
                    Spacer()
                    Button(vm.timerRunning ? "Stop" : "Start") {
                        vm.togglePracticeTimer()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button("Reset") {
                        vm.resetTimer()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

            // Match Number & Preselect
            VStack(alignment: .leading, spacing: 6) {
                Text("MATCH #")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                HStack {
                    TextField("0", text: $vm.matchNumberText)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.numberPad)
                        .frame(width: 64)
                    Toggle("Preselect", isOn: $vm.autoQueueTeleop)
                        .font(.caption)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var opModeSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Autonomous")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("Autonomous", selection: Binding(
                        get: { vm.selectedAutoName },
                        set: { vm.selectAutonomous(displayName: $0) }
                    )) {
                        ForEach(vm.autonomousNames, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("TeleOp")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("TeleOp", selection: Binding(
                        get: { vm.selectedTeleopName },
                        set: { vm.selectTeleop(displayName: $0) }
                    )) {
                        ForEach(vm.teleopNames, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            HStack(spacing: 10) {
                Button {
                    vm.initOpMode()
                } label: {
                    Text("INIT")
                        .font(.headline.bold())
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .disabled(!vm.canInit)

                Button {
                    vm.startOpMode()
                } label: {
                    Text("START")
                        .font(.headline.bold())
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(!vm.canStart)

                Button {
                    vm.stopOpMode()
                } label: {
                    Text("STOP")
                        .font(.headline.bold())
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(!vm.canStop)
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private var gamepadSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("GAMEPADS (Start+A / Options+Cross = P1, Start+B = P2)")
                .font(.caption.bold())
                .foregroundStyle(.secondary)

            gamepadCard(
                title: "Driver 1 (User 1)",
                user: .one,
                assignedIndex: vm.gamepadSnapshot.user1Index,
                assignedName: vm.gamepadSnapshot.user1Name,
                packet: vm.gamepadSnapshot.user1Packet
            )

            gamepadCard(
                title: "Driver 2 (User 2)",
                user: .two,
                assignedIndex: vm.gamepadSnapshot.user2Index,
                assignedName: vm.gamepadSnapshot.user2Name,
                packet: vm.gamepadSnapshot.user2Packet
            )
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private func gamepadCard(
        title: String,
        user: GamepadUser,
        assignedIndex: Int?,
        assignedName: String?,
        packet: GamepadPacket
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.bold())
                Spacer()
                Text(assignedIndex.map { "Port \($0): \(assignedName ?? "")" } ?? "Unassigned")
                    .font(.caption)
                    .foregroundStyle(assignedIndex != nil ? .green : .secondary)
            }

            HStack {
                Menu("Assign Port") {
                    Button("None") { vm.assignGamepad(index: nil, to: user) }
                    ForEach(Array(vm.gamepadSnapshot.connectedNames.enumerated()), id: \.offset) { idx, name in
                        Button("Port \(idx): \(name)") {
                            vm.assignGamepad(index: idx, to: user)
                        }
                    }
                }
                .font(.caption)

                Spacer()

                Button("Rumble") {
                    vm.testRumble(user: user)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(assignedIndex == nil)
            }

            Text(gamepadReadout(packet))
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
    }

    private func telemetrySection(expandVertically: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("TELEMETRY")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button(vm.telemetryPaused ? "Resume" : "Pause") {
                    vm.telemetryPaused.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button("Clear") {
                    vm.clearTelemetry()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let banner = vm.systemBanner {
                HStack {
                    Text((banner.isError ? "ERROR: " : "WARNING: ") + banner.text)
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                    Spacer()
                    Button {
                        vm.dismissBanner()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding(8)
                .background(banner.isError ? Color.red.opacity(0.85) : Color.orange.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
            }

            ScrollView {
                Text(vm.telemetryText.isEmpty ? "No telemetry received yet." : vm.telemetryText)
                    .font(.system(expandVertically ? .subheadline : .caption, design: .monospaced))
                    .foregroundStyle(vm.telemetryText.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(minHeight: 220, maxHeight: expandVertically ? .infinity : 360)
            .padding(12)
            .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(12)
        .frame(maxHeight: expandVertically ? .infinity : nil)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Formatting Helpers

    private var statusDotColor: Color {
        if vm.isConnected { return .green }
        if vm.isSearching { return .orange }
        return .red
    }

    private var connectionLabel: String {
        if vm.isConnected { return "CONNECTED (\(vm.connectedHost))" }
        if vm.isSearching { return "SEARCHING..." }
        return "DISCONNECTED"
    }

    private var robotStateColor: Color {
        guard vm.isConnected else { return .secondary }
        switch vm.robotState {
        case .running: return .green
        case .initializing: return .teal
        case .stopped: return .orange
        case .emergencyStop: return .red
        default: return .secondary
        }
    }

    private func gamepadReadout(_ p: GamepadPacket) -> String {
        var btns: [String] = []
        if p.a { btns.append("A") }
        if p.b { btns.append("B") }
        if p.x { btns.append("X") }
        if p.y { btns.append("Y") }
        if p.leftBumper { btns.append("LB") }
        if p.rightBumper { btns.append("RB") }
        if p.dpadUp { btns.append("DU") }
        if p.dpadDown { btns.append("DD") }
        if p.dpadLeft { btns.append("DL") }
        if p.dpadRight { btns.append("DR") }
        if p.start { btns.append("START") }
        if p.back { btns.append("BACK") }
        let btnStr = btns.isEmpty ? "-" : btns.joined(separator: ",")
        return String(
            format: "LS:(%+.2f, %+.2f) RS:(%+.2f, %+.2f)\nLT:%.2f RT:%.2f Btns: %@",
            p.leftStickX, p.leftStickY, p.rightStickX, p.rightStickY, p.leftTrigger, p.rightTrigger, btnStr
        )
    }
}
