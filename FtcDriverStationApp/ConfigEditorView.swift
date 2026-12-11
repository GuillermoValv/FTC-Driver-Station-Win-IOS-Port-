import SwiftUI

private enum ConfigEditorTab: String, CaseIterable {
    case hardware = "Configure Hardware"
    case xml = "Raw XML"
}

public struct ConfigEditorView: View {
    @ObservedObject var vm: DriverStationViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var tab: ConfigEditorTab = .hardware
    @State private var lastTab: ConfigEditorTab = .hardware
    @State private var showSavePrompt = false
    @State private var saveNameInput = "RobotConfig"
    @State private var showAddPortalPrompt = false
    @State private var portalSerialInput = "(embedded)"
    @State private var showAddWebcamPrompt = false
    @State private var webcamNameInput = "Webcam 1"
    @State private var webcamSerialInput = ""

    public init(vm: DriverStationViewModel) {
        self.vm = vm
    }

    public var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let isPadLayout = horizontalSizeClass == .regular && geo.size.width >= 720
                Group {
                    if isPadLayout {
                        iPadBody(sidebarWidth: min(310, max(250, geo.size.width * 0.28)))
                    } else {
                        compactBody
                    }
                }
            }
            .navigationTitle("Configure Robot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Scan USB") {
                        vm.scanUsbDevices()
                    }
                    Button("Save") {
                        if let sel = vm.selectedConfigFile, !sel.isReadOnly {
                            saveNameInput = sel.name
                        }
                        showSavePrompt = true
                    }
                }
            }
            .onAppear {
                vm.requestConfigurations()
            }
            .alert("Save Configuration", isPresented: $showSavePrompt) {
                TextField("Name (without .xml)", text: $saveNameInput)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    vm.saveConfiguration(named: saveNameInput, fromRawXML: tab == .xml)
                }
            } message: {
                Text("Enter a configuration name to save on the Robot Controller.")
            }
            .alert("Add REV Hub Portal", isPresented: $showAddPortalPrompt) {
                TextField("Serial (or '(embedded)' for Control Hub)", text: $portalSerialInput)
                Button("Cancel", role: .cancel) {}
                Button("Add") {
                    vm.addHubPortal(serialNumber: portalSerialInput)
                }
            }
            .alert("Add Webcam", isPresented: $showAddWebcamPrompt) {
                TextField("Webcam Name", text: $webcamNameInput)
                TextField("Serial Number (optional)", text: $webcamSerialInput)
                Button("Cancel", role: .cancel) {}
                Button("Add") {
                    vm.addWebcam(name: webcamNameInput, serialNumber: webcamSerialInput)
                }
            }
            .alert(
                "Configuration Error",
                isPresented: Binding(
                    get: { vm.configErrorMessage != nil },
                    set: { if !$0 { vm.configErrorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) { vm.configErrorMessage = nil }
            } message: {
                Text(vm.configErrorMessage ?? "")
            }
        }
    }

    // MARK: - Compact (iPhone) vs Split (iPad) Layouts

    private var compactBody: some View {
        VStack(spacing: 10) {
            savedConfigsStrip
            tabPickerSection
            if tab == .hardware {
                VStack(spacing: 10) {
                    hubsStrip
                    portEditorPane(isWideRow: false)
                }
            } else {
                rawXMLSection
            }
            statusFooter
        }
    }

    private func iPadBody(sidebarWidth: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                iPadSidebar
                    .frame(width: sidebarWidth)
                    .background(Color(uiColor: .secondarySystemGroupedBackground))

                Divider()

                VStack(spacing: 10) {
                    tabPickerSection
                        .padding(.top, 10)
                    if tab == .hardware {
                        portEditorPane(isWideRow: true)
                    } else {
                        rawXMLSection
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            statusFooter
                .padding(.vertical, 6)
        }
    }

    private var iPadSidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Configurations on Robot")
                            .font(.subheadline.bold())
                        Spacer()
                        Button("Refresh") { vm.requestConfigurations() }
                            .font(.caption)
                        Button("New") { vm.createNewConfiguration() }
                            .font(.caption)
                    }
                    Text("Active: \(vm.activeConfigName)")
                        .font(.caption)
                        .foregroundStyle(.cyan)

                    ForEach(vm.configFiles) { cfg in
                        let isSelected = vm.selectedConfigFile?.id == cfg.id
                        Button {
                            vm.fetchConfiguration(cfg)
                        } label: {
                            HStack {
                                Text(cfg.name)
                                    .font(.subheadline)
                                    .lineLimit(1)
                                Spacer()
                                if cfg.isReadOnly {
                                    Text("[RO]").font(.caption2).foregroundStyle(.secondary)
                                }
                                if cfg.name == vm.activeConfigName {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                isSelected ? Color.blue.opacity(0.35) : Color(uiColor: .tertiarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    if let sel = vm.selectedConfigFile {
                        HStack(spacing: 8) {
                            Button("Activate") {
                                vm.activateSelectedConfiguration()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.green)
                            .controlSize(.small)

                            if !sel.isReadOnly {
                                Button("Delete", role: .destructive) {
                                    vm.deleteSelectedConfiguration()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        .padding(.top, 2)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Hubs & USB Devices")
                            .font(.subheadline.bold())
                        Spacer()
                        Button("+ Hub") {
                            portalSerialInput = "(embedded)"
                            showAddPortalPrompt = true
                        }
                        .font(.caption)
                        Button("+ Cam") {
                            webcamNameInput = "Webcam 1"
                            webcamSerialInput = ""
                            showAddWebcamPrompt = true
                        }
                        .font(.caption)
                    }

                    ForEach(vm.allLynxModules) { mod in
                        let isSel = vm.selectedModule?.id == mod.id
                        let addr = mod.attributes["port"] ?? "?"
                        Button {
                            vm.selectedModuleID = mod.id
                        } label: {
                            HStack {
                                Text(mod.name.isEmpty ? "Hub \(addr)" : mod.name)
                                    .font(.subheadline)
                                Spacer()
                                Text("Addr \(addr)")
                                    .font(.caption2)
                                    .foregroundStyle(isSel ? .white.opacity(0.9) : .secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                isSel ? Color.blue : Color(uiColor: .tertiarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .foregroundStyle(isSel ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(vm.webcamNodes) { wc in
                        HStack {
                            Text("Webcam: \(wc.name)")
                                .font(.caption)
                            Spacer()
                            Button(role: .destructive) {
                                vm.removeWebcam(wc)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.green.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .padding(14)
        }
    }

    private var savedConfigsStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Saved Configurations (Active: \(vm.activeConfigName))")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Refresh") { vm.requestConfigurations() }
                    .font(.caption)
                Button("New") { vm.createNewConfiguration() }
                    .font(.caption)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(vm.configFiles) { cfg in
                        let isSelected = vm.selectedConfigFile?.id == cfg.id
                        Button {
                            vm.fetchConfiguration(cfg)
                        } label: {
                            HStack(spacing: 4) {
                                Text(cfg.name)
                                if cfg.name == vm.activeConfigName {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                }
                                if cfg.isReadOnly {
                                    Text("[RO]").font(.caption2)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                isSelected ? Color.blue.opacity(0.35) : Color(uiColor: .tertiarySystemGroupedBackground),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let sel = vm.selectedConfigFile {
                HStack(spacing: 10) {
                    Button("Activate") {
                        vm.activateSelectedConfiguration()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .controlSize(.small)

                    if !sel.isReadOnly {
                        Button("Delete", role: .destructive) {
                            vm.deleteSelectedConfiguration()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    private var hubsStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Hubs & USB Devices")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button("+ Hub Portal") {
                    portalSerialInput = "(embedded)"
                    showAddPortalPrompt = true
                }
                .font(.caption)
                Button("+ Webcam") {
                    webcamNameInput = "Webcam 1"
                    webcamSerialInput = ""
                    showAddWebcamPrompt = true
                }
                .font(.caption)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(vm.allLynxModules) { mod in
                        let isSel = vm.selectedModule?.id == mod.id
                        let addr = mod.attributes["port"] ?? "?"
                        Button {
                            vm.selectedModuleID = mod.id
                        } label: {
                            Text("\(mod.name.isEmpty ? "Hub \(addr)" : mod.name) (Addr \(addr))")
                                .font(.caption.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    isSel ? Color.blue : Color(uiColor: .tertiarySystemGroupedBackground),
                                    in: RoundedRectangle(cornerRadius: 8)
                                )
                                .foregroundStyle(isSel ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(vm.webcamNodes) { wc in
                        HStack(spacing: 4) {
                            Text("Webcam: \(wc.name)")
                                .font(.caption)
                            Button {
                                vm.removeWebcam(wc)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.green.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .padding(.horizontal)
    }

    private var tabPickerSection: some View {
        Picker("Editor Mode", selection: $tab) {
            ForEach(ConfigEditorTab.allCases, id: \.self) { m in
                Text(m.rawValue).tag(m)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .onChange(of: tab) { newTab in
            guard newTab != lastTab else { return }
            if newTab == .xml {
                vm.syncTreeToXML()
                lastTab = .xml
            } else {
                if vm.applyXMLToTree() {
                    lastTab = .hardware
                } else {
                    vm.configErrorMessage = vm.configStatusMessage
                    tab = .xml
                    lastTab = .xml
                }
            }
        }
    }

    @ViewBuilder
    private func portEditorPane(isWideRow: Bool) -> some View {
        if let mod = vm.selectedModule {
            VStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(ConfigFlavorCategory.allCases) { cat in
                            let count = vm.configuredCount(in: mod, category: cat)
                            let isSel = vm.selectedConfigCategory == cat
                            Button {
                                vm.selectedConfigCategory = cat
                            } label: {
                                Text(count > 0 ? "\(cat.rawValue) (\(count))" : cat.rawValue)
                                    .font(.caption.bold())
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        isSel ? Color.accentColor : Color(uiColor: .tertiarySystemGroupedBackground),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(isSel ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }

                List {
                    Section {
                        ModuleHeaderRow(module: mod, vm: vm)
                    }

                    if let bus = vm.selectedConfigCategory.i2cBus {
                        Section {
                            Button {
                                vm.addI2CDevice(in: mod, bus: bus)
                            } label: {
                                Label("Add I2C Device on Bus \(bus)", systemImage: "plus.circle.fill")
                            }

                            let busNodes = RobotConfigPortHelper.i2cBusNodes(in: mod, bus: bus, catalog: vm.deviceCatalog)
                            ForEach(busNodes) { node in
                                I2CPortDropdownRow(module: mod, node: node, bus: bus, isWideRow: isWideRow, vm: vm)
                            }
                        } header: {
                            Text("I2C Bus \(bus)")
                        }
                    } else {
                        Section {
                            ForEach(0..<vm.selectedConfigCategory.portCount, id: \.self) { port in
                                FixedPortDropdownRow(
                                    module: mod,
                                    category: vm.selectedConfigCategory,
                                    port: port,
                                    isWideRow: isWideRow,
                                    vm: vm
                                )
                            }
                        } header: {
                            Text("\(vm.selectedConfigCategory.rawValue) Ports")
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .id("\(mod.id)-\(vm.selectedConfigCategory.rawValue)")
            }
        } else {
            Spacer()
            VStack(spacing: 8) {
                Text("No Control Hub or Expansion Hub in this configuration.")
                    .foregroundStyle(.secondary)
                Button("Create Control Hub Template") {
                    vm.createNewConfiguration()
                }
                .buttonStyle(.borderedProminent)
            }
            Spacer()
        }
    }

    private var rawXMLSection: some View {
        VStack(spacing: 8) {
            TextEditor(text: $vm.configXMLText)
                .font(.system(.caption, design: .monospaced))
                .padding(6)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal)

            HStack {
                Button("Apply XML to Configurator") {
                    if vm.applyXMLToTree() {
                        lastTab = .hardware
                        tab = .hardware
                    } else {
                        vm.configErrorMessage = vm.configStatusMessage
                    }
                }
                .buttonStyle(.bordered)

                Button("Regenerate XML") {
                    vm.syncTreeToXML()
                }
                .buttonStyle(.bordered)
            }
            .padding(.bottom, 4)
        }
    }

    private var statusFooter: some View {
        Text(vm.configStatusMessage)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.bottom, 6)
    }
}

private struct ModuleHeaderRow: View {
    @ObservedObject var module: RobotDeviceNode
    @ObservedObject var vm: DriverStationViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Hub Name")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(
                    "Hub Name",
                    text: Binding(
                        get: { module.name },
                        set: { newVal in
                            module.name = newVal
                            vm.syncTreeToXML()
                        }
                    )
                )
                .textFieldStyle(.roundedBorder)
            }

            HStack {
                Text("Address: \(module.attributes["port"] ?? "?")")
                    .font(.caption)
                    .foregroundStyle(.cyan)
                Spacer()
                Button("+ Expansion Hub") {
                    vm.addExpansionHub(nextTo: module, address: 2)
                }
                .font(.caption)
                .buttonStyle(.borderless)
                Button("Remove Hub", role: .destructive) {
                    vm.removeModule(module)
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }
        }
    }
}

private struct FixedPortDropdownRow: View {
    @ObservedObject var module: RobotDeviceNode
    let category: ConfigFlavorCategory
    let port: Int
    let isWideRow: Bool
    @ObservedObject var vm: DriverStationViewModel

    private var existing: RobotDeviceNode? {
        RobotConfigPortHelper.portNode(in: module, category: category, port: port, catalog: vm.deviceCatalog)
    }

    private var currentTag: String {
        existing?.tag ?? ""
    }

    private var choices: [DeviceChoice] {
        vm.deviceCatalog.choicesWithTag(vm.deviceCatalog.choices(for: category), xmlTag: currentTag)
    }

    private var typePicker: some View {
        Picker(
            "Type",
            selection: Binding(
                get: { currentTag },
                set: { newTag in
                    vm.setPortDevice(in: module, category: category, port: port, xmlTag: newTag)
                }
            )
        ) {
            ForEach(choices) { choice in
                Text(choice.displayName).tag(choice.xmlTag)
            }
        }
        .pickerStyle(.menu)
    }

    private var nameField: some View {
        TextField(
            currentTag.isEmpty ? "Disabled" : "hardwareMap name...",
            text: Binding(
                get: { existing?.name ?? "" },
                set: { newName in
                    vm.setPortDevice(
                        in: module,
                        category: category,
                        port: port,
                        xmlTag: currentTag,
                        name: newName
                    )
                }
            )
        )
        .textFieldStyle(.roundedBorder)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .disabled(currentTag.isEmpty)
    }

    var body: some View {
        if isWideRow {
            HStack(spacing: 12) {
                Text("Port \(port)")
                    .font(.headline.monospacedDigit())
                    .frame(width: 64, alignment: .leading)
                typePicker
                    .frame(minWidth: 230, alignment: .leading)
                nameField
            }
            .padding(.vertical, 2)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Port \(port)")
                        .font(.headline.monospacedDigit())
                        .frame(width: 64, alignment: .leading)
                    typePicker
                }
                if !currentTag.isEmpty {
                    nameField
                }
            }
            .padding(.vertical, 2)
        }
    }
}

private struct I2CPortDropdownRow: View {
    @ObservedObject var module: RobotDeviceNode
    @ObservedObject var node: RobotDeviceNode
    let bus: Int
    let isWideRow: Bool
    @ObservedObject var vm: DriverStationViewModel

    private var choices: [DeviceChoice] {
        vm.deviceCatalog.choicesWithTag(vm.deviceCatalog.i2c, xmlTag: node.tag)
            .filter { !$0.xmlTag.isEmpty }
    }

    private var typePicker: some View {
        Picker(
            "I2C Type",
            selection: Binding(
                get: { node.tag },
                set: { newTag in
                    node.tag = newTag
                    vm.syncTreeToXML()
                }
            )
        ) {
            ForEach(choices) { choice in
                Text(choice.displayName).tag(choice.xmlTag)
            }
        }
        .pickerStyle(.menu)
    }

    private var nameField: some View {
        TextField(
            "Sensor name...",
            text: Binding(
                get: { node.name },
                set: { newName in
                    node.name = newName
                    vm.syncTreeToXML()
                }
            )
        )
        .textFieldStyle(.roundedBorder)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }

    var body: some View {
        if isWideRow {
            HStack(spacing: 12) {
                Text("Bus \(bus)")
                    .font(.headline.monospacedDigit())
                    .frame(width: 56, alignment: .leading)
                typePicker
                    .frame(minWidth: 230, alignment: .leading)
                nameField
                Button(role: .destructive) {
                    vm.removeI2CDevice(node, from: module)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }
            .padding(.vertical, 2)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Bus \(bus)")
                        .font(.headline.monospacedDigit())
                        .frame(width: 56, alignment: .leading)
                    typePicker
                    Spacer()
                    Button(role: .destructive) {
                        vm.removeI2CDevice(node, from: module)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                }
                nameField
            }
            .padding(.vertical, 2)
        }
    }
}
