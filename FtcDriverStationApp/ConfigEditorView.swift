import SwiftUI

private enum ConfigEditorMode: String, CaseIterable {
    case tree = "Device Tree"
    case xml = "Raw XML"
}

private struct EditingNodeContext: Identifiable {
    let id = UUID()
    let parent: RobotDeviceNode?
    let existingNode: RobotDeviceNode?
}

public struct ConfigEditorView: View {
    @ObservedObject var vm: DriverStationViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var mode: ConfigEditorMode = .tree
    @State private var editorContext: EditingNodeContext?
    @State private var showSavePrompt = false
    @State private var saveNameInput = "RobotConfig"

    public init(vm: DriverStationViewModel) {
        self.vm = vm
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                savedConfigsSection
                editorHeaderSection
                if mode == .tree {
                    deviceTreeSection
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
            .sheet(item: $editorContext) { ctx in
                DeviceNodeSheet(
                    parentNode: ctx.parent,
                    existingNode: ctx.existingNode,
                    onSave: { tag, attrs in
                        if let existing = ctx.existingNode {
                            existing.tag = tag
                            existing.attributes = attrs
                        } else {
                            let newNode = RobotDeviceNode(tag: tag, attributes: attrs)
                            if let parent = ctx.parent {
                                parent.children.append(newNode)
                            } else {
                                vm.configTree.children.append(newNode)
                            }
                        }
                        vm.syncTreeToXML()
                    }
                )
            }
            .alert("Save Configuration", isPresented: $showSavePrompt) {
                TextField("Name (without .xml)", text: $saveNameInput)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    vm.saveConfiguration(named: saveNameInput, fromRawXML: mode == .xml)
                }
            } message: {
                Text("Enter a configuration name to save on the Robot Controller.")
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

    private var editorHeaderSection: some View {
        Picker("Editor Mode", selection: $mode) {
            ForEach(ConfigEditorMode.allCases, id: \.self) { m in
                Text(m.rawValue).tag(m)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
    }

    private var deviceTreeSection: some View {
        List {
            Section {
                Button {
                    editorContext = EditingNodeContext(parent: nil, existingNode: nil)
                } label: {
                    Label("Add Top-Level Controller / Webcam", systemImage: "plus.circle")
                }

                ForEach(vm.configTree.children) { node in
                    DeviceTreeNodeView(
                        node: node,
                        parent: nil,
                        onAddChild: { target in
                            editorContext = EditingNodeContext(parent: target, existingNode: nil)
                        },
                        onEdit: { target, parent in
                            editorContext = EditingNodeContext(parent: parent, existingNode: target)
                        },
                        onDelete: { target, parent in
                            if let parent {
                                parent.children.removeAll { $0.id == target.id }
                            } else {
                                vm.configTree.children.removeAll { $0.id == target.id }
                            }
                            vm.syncTreeToXML()
                        }
                    )
                }
            } header: {
                Text("Robot (\(vm.configTree.robotType))")
            }
        }
        .listStyle(.insetGrouped)
    }

    private var rawXMLSection: some View {
        VStack(spacing: 8) {
            TextEditor(text: $vm.configXMLText)
                .font(.system(.caption, design: .monospaced))
                .padding(6)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal)

            HStack {
                Button("Apply XML to Tree") {
                    vm.applyXMLToTree()
                }
                .buttonStyle(.bordered)

                Button("Regenerate XML from Tree") {
                    vm.syncTreeToXML()
                }
                .buttonStyle(.bordered)
            }
        }
    }
}

private struct DeviceTreeNodeView: View {
    @ObservedObject var node: RobotDeviceNode
    let parent: RobotDeviceNode?
    let onAddChild: (RobotDeviceNode) -> Void
    let onEdit: (RobotDeviceNode, RobotDeviceNode?) -> Void
    let onDelete: (RobotDeviceNode, RobotDeviceNode?) -> Void

    var body: some View {
        DisclosureGroup {
            ForEach(node.children) { child in
                DeviceTreeNodeView(
                    node: child,
                    parent: node,
                    onAddChild: onAddChild,
                    onEdit: onEdit,
                    onDelete: onDelete
                )
            }
        } label: {
            HStack {
                Text(node.summary)
                    .font(.subheadline)
                Spacer()
            }
            .contentShape(Rectangle())
            .onTapGesture {
                onEdit(node, parent)
            }
            .contextMenu {
                Button("Edit") { onEdit(node, parent) }
                Button("Add Child Device") { onAddChild(node) }
                Button("Delete", role: .destructive) { onDelete(node, parent) }
            }
            .swipeActions(edge: .trailing) {
                Button("Delete", role: .destructive) {
                    onDelete(node, parent)
                }
                Button("Add Child") {
                    onAddChild(node)
                }
                .tint(.blue)
            }
        }
    }
}

private struct DeviceNodeSheet: View {
    @Environment(\.dismiss) private var dismiss

    let parentNode: RobotDeviceNode?
    let existingNode: RobotDeviceNode?
    let onSave: (String, [String: String]) -> Void

    @State private var tag: String = "Motor"
    @State private var name: String = ""
    @State private var port: String = ""
    @State private var bus: String = ""
    @State private var serialNumber: String = ""
    @State private var baseAttrs: [String: String] = [:]

    var body: some View {
        NavigationStack {
            Form {
                Picker("Device Tag", selection: $tag) {
                    ForEach(RobotConfigTags.commonDeviceTags, id: \.self) { t in
                        Text(t).tag(t)
                    }
                }
                TextField("Name", text: $name)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                TextField("Port (optional)", text: $port)
                    .keyboardType(.numberPad)
                TextField("I2C Bus (optional)", text: $bus)
                    .keyboardType(.numberPad)
                TextField("Serial Number (hubs/webcams)", text: $serialNumber)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            .navigationTitle(existingNode == nil ? "Add Device" : "Edit \(existingNode?.tag ?? "Device")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Apply") {
                        var attrs = baseAttrs
                        if name.isEmpty { attrs.removeValue(forKey: "name") } else { attrs["name"] = name }
                        if port.isEmpty { attrs.removeValue(forKey: "port") } else { attrs["port"] = port }
                        if bus.isEmpty { attrs.removeValue(forKey: "bus") } else { attrs["bus"] = bus }
                        if serialNumber.isEmpty {
                            attrs.removeValue(forKey: "serialNumber")
                        } else {
                            attrs["serialNumber"] = serialNumber
                        }
                        onSave(tag, attrs)
                        dismiss()
                    }
                    .disabled(tag.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let existing = existingNode {
                    tag = existing.tag
                    baseAttrs = existing.attributes
                    name = existing.attributes["name"] ?? ""
                    port = existing.attributes["port"] ?? ""
                    bus = existing.attributes["bus"] ?? ""
                    serialNumber = existing.attributes["serialNumber"] ?? ""
                } else if let parentNode {
                    tag = (parentNode.tag == "LynxUsbDevice") ? "LynxModule" : "Motor"
                } else {
                    tag = "LynxUsbDevice"
                }
            }
        }
    }
}
