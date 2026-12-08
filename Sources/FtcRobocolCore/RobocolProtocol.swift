import Foundation

public enum RobocolConstants {
    public static let port: UInt16 = 20884
    public static let robocolVersion: UInt8 = 124
    public static let headerLength: Int = 5
    public static let gamepadVersion: UInt8 = 5
    public static let gamepadPayloadSize: UInt16 = 60
    public static let gamepadBufferSize: Int = 65
    public static let defaultRCHost: String = "192.168.43.1"
    public static let defaultOpModeName: String = "$Stop$Robot$"
}

private final class SequenceGenerator {
    private let lock = NSLock()
    private var current: UInt16 = 0

    func next() -> UInt16 {
        lock.lock()
        defer { lock.unlock() }
        current &+= 1
        return current
    }
}

private let sharedSequence = SequenceGenerator()

public func nextSequenceNumber() -> UInt16 {
    sharedSequence.next()
}

public enum RobocolProtocolError: Error, LocalizedError {
    case packetTooShort(expected: Int, actual: Int)
    case incompatibleVersion(remote: UInt8, local: UInt8)
    case malformedPayload(String)

    public var errorDescription: String? {
        switch self {
        case .packetTooShort(let expected, let actual):
            return "Robocol packet too short: expected >= \(expected) bytes, got \(actual)"
        case .incompatibleVersion(let remote, let local):
            return "Incompatible Robocol version: remote=\(remote), local=\(local)"
        case .malformedPayload(let msg):
            return "Malformed Robocol payload: \(msg)"
        }
    }
}

public enum MsgType: UInt8, Sendable {
    case empty = 0
    case heartbeat = 1
    case gamepad = 2
    case peerDiscovery = 3
    case command = 4
    case telemetry = 5
    case keepAlive = 6
}

public enum RobotState: Int8, Sendable {
    case unknown = -1
    case notStarted = 0
    case initializing = 1
    case running = 2
    case stopped = 3
    case emergencyStop = 4

    public var displayName: String {
        switch self {
        case .unknown: return "Unknown"
        case .notStarted: return "Not Started"
        case .initializing: return "Init"
        case .running: return "Running"
        case .stopped: return "Stopped"
        case .emergencyStop: return "Emergency Stop"
        }
    }
}

public enum PeerType: UInt8, Sendable {
    case notSet = 0
    case peer = 1
    case groupOwner = 2
    case notConnectedDueToPreexistingConnection = 3
}

public enum GamepadUser: Int8, Sendable, CaseIterable {
    case unassigned = -1
    case one = 1
    case two = 2
}

public enum GamepadLegacyType: UInt8, Sendable {
    case unknown = 0
    case logitechF310 = 1
    case xbox360 = 2
    case sonyPS4 = 3
}

public enum GamepadType: UInt8, Sendable {
    case unknown = 0
    case logitechF310 = 1
    case xbox360 = 2
    case sonyPS4 = 3
    case sonyPS4SupportedByKernel = 4

    public var legacyType: GamepadLegacyType {
        switch self {
        case .unknown: return .unknown
        case .logitechF310: return .logitechF310
        case .xbox360: return .xbox360
        case .sonyPS4, .sonyPS4SupportedByKernel: return .sonyPS4
        }
    }
}

// MARK: - Big-Endian Byte Helpers (alignment-safe)

private extension Data {
    mutating func appendUInt8(_ value: UInt8) {
        append(value)
    }

    mutating func appendInt8(_ value: Int8) {
        append(UInt8(bitPattern: value))
    }

    mutating func appendUInt16BE(_ value: UInt16) {
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8(value & 0xFF))
    }

    mutating func appendInt16BE(_ value: Int16) {
        appendUInt16BE(UInt16(bitPattern: value))
    }

    mutating func appendUInt32BE(_ value: UInt32) {
        append(UInt8((value >> 24) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8(value & 0xFF))
    }

    mutating func appendInt32BE(_ value: Int32) {
        appendUInt32BE(UInt32(bitPattern: value))
    }

    mutating func appendInt64BE(_ value: Int64) {
        let u = UInt64(bitPattern: value)
        for shift in stride(from: 56, through: 0, by: -8) {
            append(UInt8((u >> shift) & 0xFF))
        }
    }

    mutating func appendFloat32BE(_ value: Float) {
        appendUInt32BE(value.bitPattern)
    }
}

private struct ByteReader {
    private let bytes: [UInt8]
    private(set) var offset: Int = 0

    init(_ data: Data) {
        self.bytes = [UInt8](data)
    }

    var remaining: Int {
        bytes.count - offset
    }

    mutating func readUInt8() throws -> UInt8 {
        guard remaining >= 1 else {
            throw RobocolProtocolError.packetTooShort(expected: offset + 1, actual: bytes.count)
        }
        let v = bytes[offset]
        offset += 1
        return v
    }

    mutating func readInt8() throws -> Int8 {
        Int8(bitPattern: try readUInt8())
    }

    mutating func readUInt16BE() throws -> UInt16 {
        guard remaining >= 2 else {
            throw RobocolProtocolError.packetTooShort(expected: offset + 2, actual: bytes.count)
        }
        let v = (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
        offset += 2
        return v
    }

    mutating func readInt16BE() throws -> Int16 {
        Int16(bitPattern: try readUInt16BE())
    }

    mutating func readUInt32BE() throws -> UInt32 {
        guard remaining >= 4 else {
            throw RobocolProtocolError.packetTooShort(expected: offset + 4, actual: bytes.count)
        }
        let v = (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
        offset += 4
        return v
    }

    mutating func readInt32BE() throws -> Int32 {
        Int32(bitPattern: try readUInt32BE())
    }

    mutating func readInt64BE() throws -> Int64 {
        guard remaining >= 8 else {
            throw RobocolProtocolError.packetTooShort(expected: offset + 8, actual: bytes.count)
        }
        var u: UInt64 = 0
        for i in 0..<8 {
            u = (u << 8) | UInt64(bytes[offset + i])
        }
        offset += 8
        return Int64(bitPattern: u)
    }

    mutating func readFloat32BE() throws -> Float {
        Float(bitPattern: try readUInt32BE())
    }

    mutating func readBytes(_ count: Int) throws -> Data {
        guard count >= 0, remaining >= count else {
            throw RobocolProtocolError.packetTooShort(expected: offset + max(0, count), actual: bytes.count)
        }
        let slice = Data(bytes[offset..<(offset + count)])
        offset += count
        return slice
    }

    mutating func readUTF8(_ count: Int) throws -> String {
        let data = try readBytes(count)
        return String(data: data, encoding: .utf8) ?? ""
    }
}

private func makeHeader(msgType: MsgType, payloadLength: UInt16, sequenceNumber: UInt16) -> Data {
    var data = Data(capacity: RobocolConstants.headerLength)
    data.appendUInt8(msgType.rawValue)
    data.appendUInt16BE(payloadLength)
    data.appendUInt16BE(sequenceNumber)
    return data
}

// MARK: - Packets

public struct PeerDiscoveryPacket: Sendable, Equatable {
    public var peerType: PeerType
    public var sequenceNumber: UInt16
    public var sdkBuildMonth: Int8
    public var sdkBuildYear: Int16
    public var sdkMajorVersion: UInt8
    public var sdkMinorVersion: UInt8
    public var robocolVersion: UInt8

    public init(
        peerType: PeerType = .peer,
        sequenceNumber: UInt16 = nextSequenceNumber(),
        sdkBuildMonth: Int8 = 9,
        sdkBuildYear: Int16 = 2026,
        sdkMajorVersion: UInt8 = 12,
        sdkMinorVersion: UInt8 = 0,
        robocolVersion: UInt8 = RobocolConstants.robocolVersion
    ) {
        self.peerType = peerType
        self.sequenceNumber = sequenceNumber
        self.sdkBuildMonth = sdkBuildMonth
        self.sdkBuildYear = sdkBuildYear
        self.sdkMajorVersion = sdkMajorVersion
        self.sdkMinorVersion = sdkMinorVersion
        self.robocolVersion = robocolVersion
    }

    public func toData() -> Data {
        var data = Data(capacity: 13)
        data.appendUInt8(MsgType.peerDiscovery.rawValue)
        data.appendUInt16BE(10)
        data.appendUInt8(robocolVersion)
        data.appendUInt8(peerType.rawValue)
        data.appendUInt16BE(sequenceNumber)
        data.appendInt8(sdkBuildMonth)
        data.appendInt16BE(sdkBuildYear)
        data.appendUInt8(sdkMajorVersion)
        data.appendUInt8(sdkMinorVersion)
        data.appendUInt8(0) // trailing byte to match Java 13-byte buffer
        return data
    }

    public static func fromData(_ data: Data) throws -> PeerDiscoveryPacket {
        guard data.count >= 13 else {
            throw RobocolProtocolError.packetTooShort(expected: 13, actual: data.count)
        }
        var r = ByteReader(data)
        let rawType = try r.readUInt8()
        let payloadLen = try r.readUInt16BE()
        guard rawType == MsgType.peerDiscovery.rawValue, payloadLen == 10 else {
            throw RobocolProtocolError.malformedPayload("Invalid PeerDiscovery header")
        }
        let ver = try r.readUInt8()
        guard ver == RobocolConstants.robocolVersion else {
            throw RobocolProtocolError.incompatibleVersion(remote: ver, local: RobocolConstants.robocolVersion)
        }
        let rawPeer = try r.readUInt8()
        let seq = try r.readUInt16BE()
        let month = try r.readInt8()
        let year = try r.readInt16BE()
        let maj = try r.readUInt8()
        let min = try r.readUInt8()
        return PeerDiscoveryPacket(
            peerType: PeerType(rawValue: rawPeer) ?? .notSet,
            sequenceNumber: seq,
            sdkBuildMonth: month,
            sdkBuildYear: year,
            sdkMajorVersion: maj,
            sdkMinorVersion: min,
            robocolVersion: ver
        )
    }
}

public struct HeartbeatPacket: Sendable, Equatable {
    public var timestamp: Int64
    public var robotState: RobotState
    public var t0: Int64
    public var t1: Int64
    public var t2: Int64
    public var timezoneId: String
    public var sequenceNumber: UInt16

    public init(
        timestamp: Int64 = Int64(DispatchTime.now().uptimeNanoseconds),
        robotState: RobotState = .notStarted,
        t0: Int64 = 0,
        t1: Int64 = 0,
        t2: Int64 = 0,
        timezoneId: String = TimeZone.current.identifier,
        sequenceNumber: UInt16 = nextSequenceNumber()
    ) {
        self.timestamp = timestamp
        self.robotState = robotState
        self.t0 = t0
        self.t1 = t1
        self.t2 = t2
        self.timezoneId = timezoneId
        self.sequenceNumber = sequenceNumber
    }

    public func toData() -> Data {
        let tzData = Data(timezoneId.utf8.prefix(127))
        var payload = Data(capacity: 34 + tzData.count)
        payload.appendInt64BE(timestamp)
        payload.appendInt8(robotState.rawValue)
        payload.appendInt64BE(t0)
        payload.appendInt64BE(t1)
        payload.appendInt64BE(t2)
        payload.appendUInt8(UInt8(tzData.count))
        payload.append(tzData)
        return makeHeader(msgType: .heartbeat, payloadLength: UInt16(payload.count), sequenceNumber: sequenceNumber) + payload
    }

    public static func fromData(_ data: Data) throws -> HeartbeatPacket {
        var r = ByteReader(data)
        _ = try r.readUInt8()
        _ = try r.readUInt16BE()
        let seq = try r.readUInt16BE()
        let ts = try r.readInt64BE()
        let rawState = try r.readInt8()
        let t0 = try r.readInt64BE()
        let t1 = try r.readInt64BE()
        let t2 = try r.readInt64BE()
        let tzLen = Int(try r.readUInt8())
        let tz = try r.readUTF8(tzLen)
        return HeartbeatPacket(
            timestamp: ts,
            robotState: RobotState(rawValue: rawState) ?? .unknown,
            t0: t0,
            t1: t1,
            t2: t2,
            timezoneId: tz,
            sequenceNumber: seq
        )
    }
}

public struct KeepAlivePacket: Sendable, Equatable {
    public var id: UInt8
    public var sequenceNumber: UInt16

    public init(id: UInt8 = 0, sequenceNumber: UInt16 = nextSequenceNumber()) {
        self.id = id
        self.sequenceNumber = sequenceNumber
    }

    public func toData() -> Data {
        var out = makeHeader(msgType: .keepAlive, payloadLength: 1, sequenceNumber: sequenceNumber)
        out.appendUInt8(id)
        return out
    }

    public static func fromData(_ data: Data) throws -> KeepAlivePacket {
        var r = ByteReader(data)
        _ = try r.readUInt8()
        _ = try r.readUInt16BE()
        let seq = try r.readUInt16BE()
        let kid = try r.readUInt8()
        return KeepAlivePacket(id: kid, sequenceNumber: seq)
    }
}

public struct CommandPacket: Sendable, Equatable {
    public var name: String
    public var extra: String
    public var acknowledged: Bool
    public var timestamp: Int64
    public var sequenceNumber: UInt16
    public var attempts: Int = 0

    public init(
        name: String,
        extra: String = "",
        acknowledged: Bool = false,
        timestamp: Int64 = Int64(DispatchTime.now().uptimeNanoseconds),
        sequenceNumber: UInt16 = nextSequenceNumber(),
        attempts: Int = 0
    ) {
        self.name = name
        self.extra = extra
        self.acknowledged = acknowledged
        self.timestamp = timestamp
        self.sequenceNumber = sequenceNumber
        self.attempts = attempts
    }

    public func toData() -> Data {
        let nameData = Data(name.utf8)
        var payload = Data()
        payload.appendInt64BE(timestamp)
        payload.appendUInt8(acknowledged ? 1 : 0)
        payload.appendUInt16BE(UInt16(nameData.count))
        payload.append(nameData)
        if !acknowledged {
            let extraData = Data(extra.utf8)
            payload.appendUInt16BE(UInt16(extraData.count))
            payload.append(extraData)
        }
        return makeHeader(msgType: .command, payloadLength: UInt16(payload.count), sequenceNumber: sequenceNumber) + payload
    }

    public static func fromData(_ data: Data) throws -> CommandPacket {
        var r = ByteReader(data)
        _ = try r.readUInt8()
        _ = try r.readUInt16BE()
        let seq = try r.readUInt16BE()
        let ts = try r.readInt64BE()
        let ack = (try r.readUInt8()) != 0
        let nameLen = Int(try r.readUInt16BE())
        let name = try r.readUTF8(nameLen)
        var extra = ""
        if !ack {
            let extraLen = Int(try r.readUInt16BE())
            extra = try r.readUTF8(extraLen)
        }
        return CommandPacket(
            name: name,
            extra: extra,
            acknowledged: ack,
            timestamp: ts,
            sequenceNumber: seq
        )
    }
}

public struct TelemetryMessagePacket: Sendable, Equatable {
    public var timestamp: Int64
    public var isSorted: Bool
    public var robotState: RobotState
    public var tag: String
    public var dataStrings: [String: String]
    public var dataNumbers: [String: Float]
    public var sequenceNumber: UInt16

    public init(
        timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        isSorted: Bool = true,
        robotState: RobotState = .unknown,
        tag: String = "",
        dataStrings: [String: String] = [:],
        dataNumbers: [String: Float] = [:],
        sequenceNumber: UInt16 = nextSequenceNumber()
    ) {
        self.timestamp = timestamp
        self.isSorted = isSorted
        self.robotState = robotState
        self.tag = tag
        self.dataStrings = dataStrings
        self.dataNumbers = dataNumbers
        self.sequenceNumber = sequenceNumber
    }

    public func toData() -> Data {
        let tagData = Data(tag.utf8.prefix(255))
        var payload = Data()
        payload.appendInt64BE(timestamp)
        payload.appendUInt8(isSorted ? 1 : 0)
        payload.appendInt8(robotState.rawValue)
        payload.appendUInt8(UInt8(tagData.count))
        payload.append(tagData)

        let strItems = Array(dataStrings.prefix(255))
        payload.appendUInt8(UInt8(strItems.count))
        for (k, v) in strItems {
            let kb = Data(k.utf8.prefix(65535))
            let vb = Data(v.utf8.prefix(65535))
            payload.appendUInt16BE(UInt16(kb.count))
            payload.append(kb)
            payload.appendUInt16BE(UInt16(vb.count))
            payload.append(vb)
        }

        let numItems = Array(dataNumbers.prefix(255))
        payload.appendUInt8(UInt8(numItems.count))
        for (k, num) in numItems {
            let kb = Data(k.utf8.prefix(65535))
            payload.appendUInt16BE(UInt16(kb.count))
            payload.append(kb)
            payload.appendFloat32BE(num)
        }

        return makeHeader(msgType: .telemetry, payloadLength: UInt16(payload.count), sequenceNumber: sequenceNumber) + payload
    }

    public static func fromData(_ data: Data) throws -> TelemetryMessagePacket {
        var r = ByteReader(data)
        _ = try r.readUInt8()
        _ = try r.readUInt16BE()
        let seq = try r.readUInt16BE()
        let ts = try r.readInt64BE()
        let sorted = (try r.readUInt8()) != 0
        let rawState = try r.readInt8()
        let tagLen = Int(try r.readUInt8())
        let tag = try r.readUTF8(tagLen)

        let strCount = Int(try r.readUInt8())
        var strings: [String: String] = [:]
        strings.reserveCapacity(strCount)
        for _ in 0..<strCount {
            let kLen = Int(try r.readUInt16BE())
            let key = try r.readUTF8(kLen)
            let vLen = Int(try r.readUInt16BE())
            let val = try r.readUTF8(vLen)
            strings[key] = val
        }

        let numCount = Int(try r.readUInt8())
        var numbers: [String: Float] = [:]
        numbers.reserveCapacity(numCount)
        for _ in 0..<numCount {
            let kLen = Int(try r.readUInt16BE())
            let key = try r.readUTF8(kLen)
            let val = try r.readFloat32BE()
            numbers[key] = val
        }

        return TelemetryMessagePacket(
            timestamp: ts,
            isSorted: sorted,
            robotState: RobotState(rawValue: rawState) ?? .unknown,
            tag: tag,
            dataStrings: strings,
            dataNumbers: numbers,
            sequenceNumber: seq
        )
    }
}

public struct GamepadPacket: Sendable, Equatable {
    public var id: Int32 = -1
    public var timestamp: Int64 = 0
    public var leftStickX: Float = 0
    public var leftStickY: Float = 0
    public var rightStickX: Float = 0
    public var rightStickY: Float = 0
    public var leftTrigger: Float = 0
    public var rightTrigger: Float = 0

    public var dpadUp: Bool = false
    public var dpadDown: Bool = false
    public var dpadLeft: Bool = false
    public var dpadRight: Bool = false
    public var a: Bool = false
    public var b: Bool = false
    public var x: Bool = false
    public var y: Bool = false
    public var guide: Bool = false
    public var start: Bool = false
    public var back: Bool = false
    public var leftBumper: Bool = false
    public var rightBumper: Bool = false
    public var leftStickButton: Bool = false
    public var rightStickButton: Bool = false
    public var touchpad: Bool = false
    public var touchpadFinger1: Bool = false
    public var touchpadFinger2: Bool = false

    public var touchpadFinger1X: Float = 0
    public var touchpadFinger1Y: Float = 0
    public var touchpadFinger2X: Float = 0
    public var touchpadFinger2Y: Float = 0

    public var user: GamepadUser = .unassigned
    public var gamepadType: GamepadType = .xbox360
    public var sequenceNumber: UInt16 = nextSequenceNumber()

    public init(user: GamepadUser = .unassigned, gamepadType: GamepadType = .xbox360) {
        self.user = user
        self.gamepadType = gamepadType
        if user != .unassigned {
            self.id = Int32(user.rawValue)
        }
    }

    public var atRest: Bool {
        leftStickX == 0 && leftStickY == 0 && rightStickX == 0 && rightStickY == 0
            && leftTrigger == 0 && rightTrigger == 0
            && !dpadUp && !dpadDown && !dpadLeft && !dpadRight
            && !a && !b && !x && !y && !guide && !start && !back
            && !leftBumper && !rightBumper && !leftStickButton && !rightStickButton
            && !touchpad && !touchpadFinger1 && !touchpadFinger2
    }

    private var buttonBitmask: UInt32 {
        var mask: UInt32 = 0
        if touchpadFinger1 { mask |= 1 << 17 }
        if touchpadFinger2 { mask |= 1 << 16 }
        if touchpad { mask |= 1 << 15 }
        if leftStickButton { mask |= 1 << 14 }
        if rightStickButton { mask |= 1 << 13 }
        if dpadUp { mask |= 1 << 12 }
        if dpadDown { mask |= 1 << 11 }
        if dpadLeft { mask |= 1 << 10 }
        if dpadRight { mask |= 1 << 9 }
        if a { mask |= 1 << 8 }
        if b { mask |= 1 << 7 }
        if x { mask |= 1 << 6 }
        if y { mask |= 1 << 5 }
        if guide { mask |= 1 << 4 }
        if start { mask |= 1 << 3 }
        if back { mask |= 1 << 2 }
        if leftBumper { mask |= 1 << 1 }
        if rightBumper { mask |= 1 << 0 }
        return mask
    }

    public func toData() -> Data {
        var payload = Data(capacity: Int(RobocolConstants.gamepadPayloadSize))
        payload.appendUInt8(RobocolConstants.gamepadVersion)
        payload.appendInt32BE(id)
        payload.appendInt64BE(timestamp)
        payload.appendFloat32BE(leftStickX)
        payload.appendFloat32BE(leftStickY)
        payload.appendFloat32BE(rightStickX)
        payload.appendFloat32BE(rightStickY)
        payload.appendFloat32BE(leftTrigger)
        payload.appendFloat32BE(rightTrigger)
        payload.appendUInt32BE(buttonBitmask)
        payload.appendInt8(user.rawValue)
        payload.appendUInt8(gamepadType.legacyType.rawValue)
        payload.appendUInt8(gamepadType.rawValue)
        payload.appendFloat32BE(touchpadFinger1X)
        payload.appendFloat32BE(touchpadFinger1Y)
        payload.appendFloat32BE(touchpadFinger2X)
        payload.appendFloat32BE(touchpadFinger2Y)
        return makeHeader(
            msgType: .gamepad,
            payloadLength: RobocolConstants.gamepadPayloadSize,
            sequenceNumber: sequenceNumber
        ) + payload
    }

    public static func fromData(_ data: Data) throws -> GamepadPacket {
        guard data.count >= RobocolConstants.gamepadBufferSize else {
            throw RobocolProtocolError.packetTooShort(
                expected: RobocolConstants.gamepadBufferSize,
                actual: data.count
            )
        }
        var r = ByteReader(data)
        _ = try r.readUInt8()
        _ = try r.readUInt16BE()
        let seq = try r.readUInt16BE()
        let version = try r.readUInt8()

        var pkt = GamepadPacket()
        pkt.sequenceNumber = seq
        if version >= 1 {
            pkt.id = try r.readInt32BE()
            pkt.timestamp = try r.readInt64BE()
            pkt.leftStickX = try r.readFloat32BE()
            pkt.leftStickY = try r.readFloat32BE()
            pkt.rightStickX = try r.readFloat32BE()
            pkt.rightStickY = try r.readFloat32BE()
            pkt.leftTrigger = try r.readFloat32BE()
            pkt.rightTrigger = try r.readFloat32BE()
            let mask = try r.readUInt32BE()
            pkt.touchpadFinger1 = (mask & (1 << 17)) != 0
            pkt.touchpadFinger2 = (mask & (1 << 16)) != 0
            pkt.touchpad = (mask & (1 << 15)) != 0
            pkt.leftStickButton = (mask & (1 << 14)) != 0
            pkt.rightStickButton = (mask & (1 << 13)) != 0
            pkt.dpadUp = (mask & (1 << 12)) != 0
            pkt.dpadDown = (mask & (1 << 11)) != 0
            pkt.dpadLeft = (mask & (1 << 10)) != 0
            pkt.dpadRight = (mask & (1 << 9)) != 0
            pkt.a = (mask & (1 << 8)) != 0
            pkt.b = (mask & (1 << 7)) != 0
            pkt.x = (mask & (1 << 6)) != 0
            pkt.y = (mask & (1 << 5)) != 0
            pkt.guide = (mask & (1 << 4)) != 0
            pkt.start = (mask & (1 << 3)) != 0
            pkt.back = (mask & (1 << 2)) != 0
            pkt.leftBumper = (mask & (1 << 1)) != 0
            pkt.rightBumper = (mask & (1 << 0)) != 0
        }
        if version >= 2 {
            pkt.user = GamepadUser(rawValue: try r.readInt8()) ?? .unassigned
        }
        var typeVal: UInt8 = 0
        if version >= 3 {
            typeVal = try r.readUInt8()
        }
        if version >= 4 {
            typeVal = try r.readUInt8()
        }
        pkt.gamepadType = GamepadType(rawValue: typeVal) ?? .unknown
        if version >= 5 {
            pkt.touchpadFinger1X = try r.readFloat32BE()
            pkt.touchpadFinger1Y = try r.readFloat32BE()
            pkt.touchpadFinger2X = try r.readFloat32BE()
            pkt.touchpadFinger2Y = try r.readFloat32BE()
        }
        return pkt
    }
}

public struct OpModeMeta: Codable, Sendable, Hashable, Identifiable {
    public var id: String { name }
    public let name: String
    public let flavor: String
    public let group: String
    public let source: String
    public let autoTransition: String?
    public let systemOpModeBaseDisplayName: String?

    public var displayName: String {
        if let base = systemOpModeBaseDisplayName, !base.isEmpty {
            return base
        }
        return name
    }

    public init(
        name: String,
        flavor: String = "TELEOP",
        group: String = "$$$$$$$",
        source: String = "ANDROID_STUDIO",
        autoTransition: String? = nil,
        systemOpModeBaseDisplayName: String? = nil
    ) {
        self.name = name
        self.flavor = flavor.uppercased()
        self.group = group
        self.source = source.uppercased()
        self.autoTransition = autoTransition
        self.systemOpModeBaseDisplayName = systemOpModeBaseDisplayName
    }

    enum CodingKeys: String, CodingKey {
        case name, flavor, group, source, autoTransition, systemOpModeBaseDisplayName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.flavor = (try c.decodeIfPresent(String.self, forKey: .flavor) ?? "TELEOP").uppercased()
        self.group = try c.decodeIfPresent(String.self, forKey: .group) ?? "$$$$$$$"
        self.source = (try c.decodeIfPresent(String.self, forKey: .source) ?? "ANDROID_STUDIO").uppercased()
        self.autoTransition = try c.decodeIfPresent(String.self, forKey: .autoTransition)
        self.systemOpModeBaseDisplayName = try c.decodeIfPresent(String.self, forKey: .systemOpModeBaseDisplayName)
    }
}

public enum RobocolPacket: Sendable, Equatable {
    case peerDiscovery(PeerDiscoveryPacket)
    case heartbeat(HeartbeatPacket)
    case gamepad(GamepadPacket)
    case command(CommandPacket)
    case telemetry(TelemetryMessagePacket)
    case keepAlive(KeepAlivePacket)
    case empty

    public static func decode(_ data: Data) throws -> RobocolPacket {
        guard data.count >= RobocolConstants.headerLength else {
            throw RobocolProtocolError.packetTooShort(
                expected: RobocolConstants.headerLength,
                actual: data.count
            )
        }
        guard let msgType = MsgType(rawValue: data[data.startIndex]) else {
            throw RobocolProtocolError.malformedPayload("Unknown MsgType \(data[data.startIndex])")
        }
        let payloadLen = Int((UInt16(data[data.startIndex + 1]) << 8) | UInt16(data[data.startIndex + 2]))
        if msgType != .peerDiscovery && data.count < RobocolConstants.headerLength + payloadLen {
            throw RobocolProtocolError.packetTooShort(
                expected: RobocolConstants.headerLength + payloadLen,
                actual: data.count
            )
        }
        switch msgType {
        case .empty:
            return .empty
        case .peerDiscovery:
            return .peerDiscovery(try PeerDiscoveryPacket.fromData(data))
        case .heartbeat:
            return .heartbeat(try HeartbeatPacket.fromData(data))
        case .gamepad:
            return .gamepad(try GamepadPacket.fromData(data))
        case .command:
            return .command(try CommandPacket.fromData(data))
        case .telemetry:
            return .telemetry(try TelemetryMessagePacket.fromData(data))
        case .keepAlive:
            return .keepAlive(try KeepAlivePacket.fromData(data))
        }
    }
}
