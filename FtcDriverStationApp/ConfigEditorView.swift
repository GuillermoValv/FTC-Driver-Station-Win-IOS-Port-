import SwiftUI

private enum ConfigEditorTab: String, CaseIterable {
    case hardware = "Configure Hardware"
    case xml = "Raw XML"
}

public struct ConfigEditorView: View {
    @ObservedObject var vm: DriverStationViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var tab: ConfigEditorTab = .hardware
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
            VStack(spacing: 10) {
                savedConfigsSection
                tabPickerSection
                if tab == .hardware {
                    hardwareConfiguratorSection
                } else {
                    rawXMLSection
                }
                Text(vm.configStatusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom, 6)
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
        }
    }

    private var savedConfigsSection: some View {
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

    private var tabPickerSection: some View {
        Picker("Editor Mode", selection: $tab) {
            ForEach(ConfigEditorTab.allCases, id: \.self) { m in
                Text(m.rawValue).tag(m)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .onChange(of: tab) { newTab in
            if newTab == .xml {
                vm.syncTreeToXML()
            } else {
                vm.applyXMLToTree()
            }
        }
    }

    private var hardwareConfiguratorSection: some View {
        VStack(spacing: 10) {
            // Hubs & Webcams bar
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

            if let mod = vm.selectedModule {
                // Category picker bar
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

                // Port rows list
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
                                I2CPortDropdownRow(module: mod, node: node, bus: bus, vm: vm)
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
                    vm.applyXMLToTree()
                }
                .buttonStyle(.bordered)

                Button("Regenerate XML") {
                    vm.syncTreeToXML()
                }
                .buttonStyle(.bordered)
            }
        }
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
                Button("Remove Hub", role: .destructive) {
                    vm.removeModule(module)
                }
                .font(.caption)
            }
        }
    }
}

private struct FixedPortDropdownRow: View {
    @ObservedObject var module: RobotDeviceNode
    let category: ConfigFlavorCategory
    let port: Int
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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Port \(port)")
                    .font(.headline.monospacedDigit())
                    .frame(width: 64, alignment: .leading)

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

            if !currentTag.isEmpty {
                TextField(
                    "hardwareMap name...",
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
            }
        }
        .padding(.vertical, 2)
    }
}

private struct I2CPortDropdownRow: View {
    @ObservedObject var module: RobotDeviceNode
    @ObservedObject var node: RobotDeviceNode
    let bus: Int
    @ObservedObject var vm: DriverStationViewModel

    private var choices: [DeviceChoice] {
        vm.deviceCatalog.choicesWithTag(vm.deviceCatalog.i2c, xmlTag: node.tag)
            .filter { !$0.xmlTag.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Bus \(bus)")
                    .font(.headline.monospacedDigit())
                    .frame(width: 56, alignment: .leading)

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

                Spacer()
                Button(role: .destructive) {
                    vm.removeI2CDevice(node, from: module)
                } label: {
                    Image(systemName: "trash")
                }
            }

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
        .padding(.vertical, 2)
    }
}
