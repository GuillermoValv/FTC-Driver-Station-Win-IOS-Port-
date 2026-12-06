import Foundation

public enum RobotConfigTags {
    public static let commonDeviceTags: [String] = [
        "Motor",
        "RevRoboticsCoreHexMotor",
        "RevRoboticsHDHexMotor",
        "RevRobotics20HdHexMotor",
        "RevRobotics40HdHexMotor",
        "GoBILDA5201SeriesMotor",
        "GoBILDA5202SeriesMotor",
        "NeveRest20Gearmotor",
        "NeveRest40Gearmotor",
        "NeveRest60Gearmotor",
        "NeveRest3.7v1Gearmotor",
        "Servo",
        "ContinuousRotationServo",
        "DigitalDevice",
        "TouchSensor",
        "LED",
        "AnalogInput",
        "OpticalDistanceSensor",
        "LynxEmbeddedIMU",
        "BNO055IMU",
        "RevBlinkinLedDriver",
        "RevColorSensorV3",
        "LynxI2cColorRangeSensor",
        "Rev2mDistanceSensor",
        "I2cDeviceSynch",
        "Webcam",
        "LynxUsbDevice",
        "LynxModule",
        "MotorController",
        "ServoController",
    ].sorted()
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

    public var optionalChildren: [RobotDeviceNode]? {
        children.isEmpty ? nil : children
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
