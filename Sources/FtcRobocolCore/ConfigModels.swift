import Combine
import Foundation

public struct DeviceChoice: Hashable, Sendable, Identifiable {
    public var id: String { "\(xmlTag):\(displayName)" }
    public let displayName: String
    public let xmlTag: String // Empty string = "Nothing" (unconfigured port)

    public init(displayName: String, xmlTag: String) {
        self.displayName = displayName
        self.xmlTag = xmlTag
    }
}

public enum ConfigFlavorCategory: String, CaseIterable, Identifiable, Sendable {
    case motors = "Motors"
    case servos = "Servos"
    case digital = "Digital"
    case analog = "Analog"
    case i2c0 = "I2C Bus 0"
    case i2c1 = "I2C Bus 1"
    case i2c2 = "I2C Bus 2"
    case i2c3 = "I2C Bus 3"

    public var id: String { rawValue }

    public var portCount: Int {
        switch self {
        case .motors: return 4
        case .servos: return 6
        case .digital: return 8
        case .analog: return 4
        case .i2c0, .i2c1, .i2c2, .i2c3: return 0
        }
    }

    public var i2cBus: Int? {
        switch self {
        case .i2c0: return 0
        case .i2c1: return 1
        case .i2c2: return 2
        case .i2c3: return 3
        default: return nil
        }
    }

    public var defaultPrefix: String {
        switch self {
        case .motors: return "motor"
        case .servos: return "servo"
        case .digital: return "digital"
        case .analog: return "analog"
        case .i2c0, .i2c1, .i2c2, .i2c3: return "i2c"
        }
    }
}

public enum RobotConfigTags {
    public static let nothingChoice = DeviceChoice(displayName: "Nothing", xmlTag: "")

    public static let motorChoices: [DeviceChoice] = [
        nothingChoice,
        DeviceChoice(displayName: "Unspecified Motor", xmlTag: "Motor"),
        DeviceChoice(displayName: "REV Robotics 20:1 HD Hex Motor", xmlTag: "RevRobotics20HDHexMotor"),
        DeviceChoice(displayName: "REV Robotics 40:1 HD Hex Motor", xmlTag: "RevRobotics40HDHexMotor"),
        DeviceChoice(displayName: "REV Robotics Core Hex Motor", xmlTag: "RevRoboticsCoreHexMotor"),
        DeviceChoice(displayName: "REV Robotics UltraPlanetary HD Hex", xmlTag: "RevRoboticsUltraplanetaryHDHexMotor"),
        DeviceChoice(displayName: "REV Robotics HD Hex Motor (Legacy)", xmlTag: "RevRoboticsHDHexMotor"),
        DeviceChoice(displayName: "goBILDA 5201 Series Motor", xmlTag: "goBILDA5201SeriesMotor"),
        DeviceChoice(displayName: "goBILDA 5202/5203/5204 Series Motor", xmlTag: "goBILDA5202SeriesMotor"),
        DeviceChoice(displayName: "NeveRest 3.7 v1 Gearmotor", xmlTag: "NeveRest3.7v1Gearmotor"),
        DeviceChoice(displayName: "NeveRest 20 Gearmotor", xmlTag: "NeveRest20Gearmotor"),
        DeviceChoice(displayName: "NeveRest 40 Gearmotor", xmlTag: "NeveRest40Gearmotor"),
        DeviceChoice(displayName: "NeveRest 60 Gearmotor", xmlTag: "NeveRest60Gearmotor"),
        DeviceChoice(displayName: "Tetrix Motor", xmlTag: "TetrixMotor"),
        DeviceChoice(displayName: "Matrix 12V Motor", xmlTag: "Matrix12vMotor"),
        DeviceChoice(displayName: "Studica Maverick", xmlTag: "StudicaMaverick"),
    ]

    public static let servoChoices: [DeviceChoice] = [
        nothingChoice,
        DeviceChoice(displayName: "Servo", xmlTag: "Servo"),
        DeviceChoice(displayName: "Servo (Full Range 500-2500us)", xmlTag: "ServoFullRange"),
        DeviceChoice(displayName: "Continuous Rotation Servo", xmlTag: "ContinuousRotationServo"),
        DeviceChoice(displayName: "REV Blinkin LED Driver", xmlTag: "RevBlinkinLedDriver"),
        DeviceChoice(displayName: "REV SPARK Mini", xmlTag: "RevSPARKMini"),
    ]

    public static let digitalChoices: [DeviceChoice] = [
        nothingChoice,
        DeviceChoice(displayName: "Digital Device", xmlTag: "DigitalDevice"),
        DeviceChoice(displayName: "REV Touch Sensor", xmlTag: "RevTouchSensor"),
        DeviceChoice(displayName: "Touch Sensor (Legacy)", xmlTag: "TouchSensor"),
        DeviceChoice(displayName: "LED", xmlTag: "LED"),
    ]

    public static let analogChoices: [DeviceChoice] = [
        nothingChoice,
        DeviceChoice(displayName: "Analog Input", xmlTag: "AnalogInput"),
        DeviceChoice(displayName: "Optical Distance Sensor", xmlTag: "OpticalDistanceSensor"),
        DeviceChoice(displayName: "MR Analog Touch Sensor", xmlTag: "ModernRoboticsAnalogTouchSensor"),
    ]

    public static let i2cChoices: [DeviceChoice] = [
        nothingChoice,
        DeviceChoice(displayName: "Control Hub IMU (BHI260AP)", xmlTag: "ControlHubImuBHI260AP"),
        DeviceChoice(displayName: "REV Embedded IMU (BNO055)", xmlTag: "LynxEmbeddedIMU"),
        DeviceChoice(displayName: "REV Color Sensor V3", xmlTag: "RevColorSensorV3"),
        DeviceChoice(displayName: "REV Color/Range Sensor", xmlTag: "LynxColorSensor"),
        DeviceChoice(displayName: "REV 2m Distance Sensor", xmlTag: "REV_VL53L0X_RANGE_SENSOR"),
        DeviceChoice(displayName: "REV 9-Axis IMU", xmlTag: "RevExternalImu"),
        DeviceChoice(displayName: "goBILDA Pinpoint Odometry", xmlTag: "goBILDAPinpoint"),
        DeviceChoice(displayName: "SparkFun OTOS", xmlTag: "SparkFunOTOS"),
        DeviceChoice(displayName: "SparkFun Qwiic LED Stick", xmlTag: "QWIIC_LED_STICK"),
        DeviceChoice(displayName: "OctoQuad FTC", xmlTag: "OctoQuadFTC"),
        DeviceChoice(displayName: "DFRobot HuskyLens", xmlTag: "HuskyLens"),
        DeviceChoice(displayName: "AndyMark 9-Axis IMU", xmlTag: "AndyMarkIMU"),
        DeviceChoice(displayName: "AndyMark Proximity & Color", xmlTag: "AndyMarkColor"),
        DeviceChoice(displayName: "AndyMark TOF Lidar", xmlTag: "AndyMarkTOF"),
        DeviceChoice(displayName: "Adafruit BNO055 IMU", xmlTag: "AdafruitBNO055IMU"),
        DeviceChoice(displayName: "KauaiLabs navX-Micro", xmlTag: "KauaiLabsNavxMicro"),
        DeviceChoice(displayName: "MR I2C Range Sensor", xmlTag: "ModernRoboticsI2cRangeSensor"),
        DeviceChoice(displayName: "MR I2C Compass Sensor", xmlTag: "ModernRoboticsI2cCompassSensor"),
        DeviceChoice(displayName: "I2C Device (Synchronous)", xmlTag: "I2cDeviceSynch"),
        DeviceChoice(displayName: "I2C Device", xmlTag: "I2cDevice"),
        DeviceChoice(displayName: "Color Sensor", xmlTag: "ColorSensor"),
        DeviceChoice(displayName: "Gyro", xmlTag: "Gyro"),
    ]
}

public final class DeviceCatalog {
    public var motors: [DeviceChoice] = RobotConfigTags.motorChoices
    public var servos: [DeviceChoice] = RobotConfigTags.servoChoices
    public var digital: [DeviceChoice] = RobotConfigTags.digitalChoices
    public var analog: [DeviceChoice] = RobotConfigTags.analogChoices
    public var i2c: [DeviceChoice] = RobotConfigTags.i2cChoices

    public init() {}

    public func choices(for category: ConfigFlavorCategory) -> [DeviceChoice] {
        switch category {
        case .motors: return motors
        case .servos: return servos
        case .digital: return digital
        case .analog: return analog
        case .i2c0, .i2c1, .i2c2, .i2c3: return i2c
        }
    }

    public func choicesWithTag(_ base: [DeviceChoice], xmlTag: String) -> [DeviceChoice] {
        guard !xmlTag.isEmpty else { return base }
        if base.contains(where: { $0.xmlTag.caseInsensitiveCompare(xmlTag) == .orderedSame }) {
            return base
        }
        return base + [DeviceChoice(displayName: xmlTag, xmlTag: xmlTag)]
    }

    public func updateFromUserDeviceList(_ rawJSON: String) {
        struct RawUserDevice: Decodable {
            let xmlTag: String?
            let name: String?
            let flavor: String?
        }
        guard let list = try? JSONDecoder().decode([RawUserDevice].self, from: Data(rawJSON.utf8)) else {
            return
        }
        for item in list {
            let tag = (item.xmlTag ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tag.isEmpty else { continue }
            let name = (item.name ?? tag).trimmingCharacters(in: .whitespacesAndNewlines)
            let choice = DeviceChoice(displayName: name.isEmpty ? tag : name, xmlTag: tag)
            switch (item.flavor ?? "").uppercased() {
            case "MOTOR":
                if !motors.contains(where: { $0.xmlTag.caseInsensitiveCompare(tag) == .orderedSame }) {
                    motors.append(choice)
                }
            case "SERVO":
                if !servos.contains(where: { $0.xmlTag.caseInsensitiveCompare(tag) == .orderedSame }) {
                    servos.append(choice)
                }
            case "DIGITAL_IO":
                if !digital.contains(where: { $0.xmlTag.caseInsensitiveCompare(tag) == .orderedSame }) {
                    digital.append(choice)
                }
            case "ANALOG_SENSOR":
                if !analog.contains(where: { $0.xmlTag.caseInsensitiveCompare(tag) == .orderedSame }) {
                    analog.append(choice)
                }
            case "I2C":
                if !i2c.contains(where: { $0.xmlTag.caseInsensitiveCompare(tag) == .orderedSame }) {
                    i2c.append(choice)
                }
            default:
                break
            }
        }
    }

    public func tagSet(for category: ConfigFlavorCategory) -> Set<String> {
        Set(choices(for: category).compactMap { $0.xmlTag.isEmpty ? nil : $0.xmlTag.lowercased() })
    }
}

public struct RobotConfigFile: Codable, Hashable, Identifiable, Sendable {
    public var id: String { "\(location):\(name)" }
    public var name: String
    public var location: String
    public var resourceId: Int
    public var isDirty: Bool

    public init(
        name: String,
        location: String = "LOCAL_STORAGE",
        resourceId: Int = 0,
        isDirty: Bool = false
    ) {
        self.name = name
        self.location = location
        self.resourceId = resourceId
        self.isDirty = isDirty
    }

    public var isReadOnly: Bool {
        location == "RESOURCE" || location == "NONE"
    }

    public func toJSONString() throws -> String {
        let data = try JSONEncoder().encode(self)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    public static func fromJSONString(_ json: String) throws -> RobotConfigFile {
        try JSONDecoder().decode(RobotConfigFile.self, from: Data(json.utf8))
    }

    public static func listFromJSONString(_ json: String) throws -> [RobotConfigFile] {
        try JSONDecoder().decode([RobotConfigFile].self, from: Data(json.utf8))
    }
}

public struct ScannedDevice: Hashable, Identifiable, Sendable {
    public var id: String { "\(serialNumber):\(deviceType)" }
    public let serialNumber: String
    public let deviceType: String

    public init(serialNumber: String, deviceType: String) {
        self.serialNumber = serialNumber
        self.deviceType = deviceType
    }

    private struct RawEntry: Decodable {
        let key: String
        let value: String
    }

    private struct RawScanResponse: Decodable {
        let map: [RawEntry]?
        let errorMessage: String?
    }

    public static func listFromJSONString(_ json: String) throws -> (devices: [ScannedDevice], errorMessage: String?) {
        let decoded = try JSONDecoder().decode(RawScanResponse.self, from: Data(json.utf8))
        let devices = (decoded.map ?? []).map { ScannedDevice(serialNumber: $0.key, deviceType: $0.value) }
        return (devices, decoded.errorMessage)
    }
}

public struct LynxModuleMeta: Codable, Hashable, Sendable {
    public let moduleAddress: Int
    public let isParent: Bool
    public let imuType: String?
    public let revProductNumber: Int?

    public init(
        moduleAddress: Int,
        isParent: Bool,
        imuType: String? = "NONE",
        revProductNumber: Int? = 0
    ) {
        self.moduleAddress = moduleAddress
        self.isParent = isParent
        self.imuType = imuType
        self.revProductNumber = revProductNumber
    }
}

public struct LynxModuleMetaList: Codable, Hashable, Sendable {
    public let serialNumber: String
    public let modules: [LynxModuleMeta]

    public init(serialNumber: String, modules: [LynxModuleMeta]) {
        self.serialNumber = serialNumber
        self.modules = modules
    }

    public static func fromJSONString(_ json: String) throws -> LynxModuleMetaList {
        try JSONDecoder().decode(LynxModuleMetaList.self, from: Data(json.utf8))
    }
}

public final class RobotDeviceNode: Identifiable, ObservableObject {
    public let id = UUID()
    @Published public var tag: String
    @Published public var attributes: [String: String]
    @Published public var children: [RobotDeviceNode]

    public init(tag: String, attributes: [String: String] = [:], children: [RobotDeviceNode] = []) {
        self.tag = tag
        self.attributes = attributes
        self.children = children
    }

    public var name: String {
        get { attributes["name"] ?? "" }
        set { attributes["name"] = newValue }
    }

    public var summary: String {
        var parts = [tag]
        if let name = attributes["name"], !name.isEmpty {
            parts.append("\"\(name)\"")
        }
        if let port = attributes["port"], !port.isEmpty {
            parts.append("port=\(port)")
        }
        if let bus = attributes["bus"], !bus.isEmpty {
            parts.append("bus=\(bus)")
        }
        if let sn = attributes["serialNumber"], !sn.isEmpty {
            parts.append("sn=\(sn)")
        }
        return parts.joined(separator: " | ")
    }
}

public struct RobotConfigTree {
    public var robotType: String
    public var robotName: String?
    public var children: [RobotDeviceNode]

    public init(
        robotType: String = "FirstInspires-FTC",
        robotName: String? = nil,
        children: [RobotDeviceNode] = []
    ) {
        self.robotType = robotType
        self.robotName = robotName
        self.children = children
    }
}

public enum RobotConfigPortHelper {
    public static func portNode(
        in module: RobotDeviceNode,
        category: ConfigFlavorCategory,
        port: Int,
        catalog: DeviceCatalog
    ) -> RobotDeviceNode? {
        let tags = catalog.tagSet(for: category)
        let portStr = "\(port)"
        return module.children.first { child in
            child.attributes["port"] == portStr
                && tags.contains(child.tag.lowercased())
                && child.attributes["bus"] == nil
        }
    }

    @discardableResult
    public static func setPortNode(
        in module: RobotDeviceNode,
        category: ConfigFlavorCategory,
        port: Int,
        xmlTag: String,
        name: String,
        catalog: DeviceCatalog
    ) -> RobotDeviceNode? {
        let existing = portNode(in: module, category: category, port: port, catalog: catalog)
        if xmlTag.isEmpty {
            if let existing {
                module.children.removeAll { $0.id == existing.id }
            }
            return nil
        }
        if let existing {
            existing.tag = xmlTag
            existing.attributes["name"] = name
            existing.attributes["port"] = "\(port)"
            return existing
        }
        let created = RobotDeviceNode(tag: xmlTag, attributes: ["name": name, "port": "\(port)"])
        module.children.append(created)
        return created
    }

    public static func i2cBusNodes(
        in module: RobotDeviceNode,
        bus: Int,
        catalog: DeviceCatalog
    ) -> [RobotDeviceNode] {
        let tags = catalog.tagSet(for: .i2c0)
        let busStr = "\(bus)"
        return module.children.filter { child in
            child.attributes["bus"] == busStr
                || (tags.contains(child.tag.lowercased()) && (child.attributes["bus"] ?? "0") == busStr)
        }
    }
}

public enum RobotXMLCodec {
    public static func parse(_ xmlText: String) throws -> RobotConfigTree {
        let helper = RobotXMLParserDelegate()
        let parser = XMLParser(data: Data(xmlText.trimmingCharacters(in: .whitespacesAndNewlines).utf8))
        parser.delegate = helper
        guard parser.parse(), let tree = helper.resultTree else {
            throw parser.parserError ?? RobocolProtocolError.malformedPayload("Failed to parse Robot XML")
        }
        return tree
    }

    public static func serialize(_ tree: RobotConfigTree) -> String {
        var lines = ["<?xml version=\"1.0\" encoding=\"utf-8\" standalone=\"yes\"?>"]
        var rootAttrs = "type=\"\(escapeXML(tree.robotType.isEmpty ? "FirstInspires-FTC" : tree.robotType))\""
        if let robotName = tree.robotName, !robotName.isEmpty {
            rootAttrs += " name=\"\(escapeXML(robotName))\""
        }
        if tree.children.isEmpty {
            lines.append("<Robot \(rootAttrs) />")
        } else {
            lines.append("<Robot \(rootAttrs)>")
            for child in tree.children {
                appendNode(child, indent: 1, to: &lines)
            }
            lines.append("</Robot>")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func appendNode(_ node: RobotDeviceNode, indent: Int, to lines: inout [String]) {
        let pad = String(repeating: "    ", count: indent)
        let sortedKeys = node.attributes.keys.sorted()
        let attrStr = sortedKeys.map { key in
            "\(key)=\"\(escapeXML(node.attributes[key] ?? ""))\""
        }.joined(separator: " ")
        let openTag = attrStr.isEmpty ? "<\(node.tag)" : "<\(node.tag) \(attrStr)"
        if node.children.isEmpty {
            lines.append("\(pad)\(openTag) />")
        } else {
            lines.append("\(pad)\(openTag)>")
            for child in node.children {
                appendNode(child, indent: indent + 1, to: &lines)
            }
            lines.append("\(pad)</\(node.tag)>")
        }
    }

    private static func escapeXML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

private final class RobotXMLParserDelegate: NSObject, XMLParserDelegate {
    var resultTree: RobotConfigTree?
    private var stack: [RobotDeviceNode] = []

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        if elementName == "Robot" && resultTree == nil {
            resultTree = RobotConfigTree(
                robotType: attributeDict["type"] ?? "FirstInspires-FTC",
                robotName: attributeDict["name"]
            )
            return
        }
        let node = RobotDeviceNode(tag: elementName, attributes: attributeDict)
        if let parent = stack.last {
            parent.children.append(node)
        } else {
            resultTree?.children.append(node)
        }
        stack.append(node)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName != "Robot", !stack.isEmpty {
            stack.removeLast()
        }
    }
}
