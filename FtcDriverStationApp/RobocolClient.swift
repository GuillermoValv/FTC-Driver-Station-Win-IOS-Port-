import Darwin
import Foundation

public enum RobocolTelemetryKeys {
    public static let robotBatteryLevel = "$Robot$Battery$Level$"
    public static let rcBatteryStatus = "$RobotController$Battery$Status$"
    public static let systemError = "$System$Error$"
    public static let systemWarning = "$System$Warning$"
    public static let systemNone = "$System$None$"
}

public protocol RobocolClientDelegate: AnyObject {
    func robocolClient(_ client: RobocolClient, didConnectToHost host: String)
    func robocolClientDidDisconnect(_ client: RobocolClient)
    func robocolClient(_ client: RobocolClient, didUpdateRobotState state: RobotState)
    func robocolClient(_ client: RobocolClient, didUpdatePingMs pingMs: Int, bytesPerSecond: Int)
    func robocolClient(_ client: RobocolClient, didReceiveTelemetry packet: TelemetryMessagePacket)
    func robocolClient(_ client: RobocolClient, didReceiveCommand command: CommandPacket)
    func robocolClient(_ client: RobocolClient, didEncounterError message: String)
}

private struct PendingCommand {
    var packet: CommandPacket
    var lastSentNs: UInt64 = 0
    let retryIntervalNs: UInt64 = 200_000_000
    let maxAttempts: Int = 10
}

public final class RobocolClient {
    public weak var delegate: RobocolClientDelegate?
    public var gamepadSupplier: (() -> [GamepadPacket])?

    private let disconnectTimeoutSec: TimeInterval = 2.0
    private let batchIntervalSec: TimeInterval = 0.040
    private let heartbeatIntervalSec: TimeInterval = 0.100
    private let discoveryIntervalSec: TimeInterval = 1.000
    private let keepAliveIntervalSec: TimeInterval = 0.020
    private let gamepadIdleThresholdMs: Int64 = 1000

    private let lock = NSLock()
    private var sockFD: Int32 = -1
    private var running = false
    private var targetHost: String = RobocolConstants.defaultRCHost
    private var targetPort: UInt16 = RobocolConstants.port
    private var bindPort: UInt16 = RobocolConstants.port
    private var targetAddr: sockaddr_in?
    private var peerAddr: sockaddr_in?
    private var peerHostString: String?
    private var peerConnected = false

    private var lastRecvMono: TimeInterval = 0
    private var lastHeartbeatMono: TimeInterval = 0
    private var lastDiscoveryMono: TimeInterval = 0
    private var lastKeepAliveMono: TimeInterval = 0

    private var pingSamples: [Int] = []
    private var rxBytesWindow: Int = 0
    private var lastBpsCheckMono: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var currentBps: Int = 0

    private var pendingCommands: [PendingCommand] = []
    private var keepAlivesEnabled = false
    private var robotState: RobotState = .unknown

    private var recvThread: Thread?
    private var sendThread: Thread?

    public init() {}

    deinit {
        stop()
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    public var isConnected: Bool {
        lock.lock()
        defer { lock.unlock() }
        return peerConnected
    }

    public var currentTargetDescription: String {
        lock.lock()
        defer { lock.unlock() }
        return "\(targetHost):\(targetPort)"
    }

    public func setKeepAlivesEnabled(_ enabled: Bool) {
        lock.lock()
        keepAlivesEnabled = enabled
        lock.unlock()
    }

    public func start(
        targetHost: String = RobocolConstants.defaultRCHost,
        targetPort: UInt16 = RobocolConstants.port,
        bindPort: UInt16 = RobocolConstants.port
    ) throws {
        stop()

        let resolvedTarget = try Self.resolveIPv4(host: targetHost, port: targetPort)

        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [
                NSLocalizedDescriptionKey: "Failed to create UDP socket: \(String(cString: strerror(errno)))"
            ])
        }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))

        var timeout = timeval(tv_sec: 0, tv_usec: 300_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var localAddr = sockaddr_in()
        localAddr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        localAddr.sin_family = sa_family_t(AF_INET)
        localAddr.sin_port = bindPort.bigEndian
        localAddr.sin_addr = in_addr(s_addr: INADDR_ANY.bigEndian)

        let bindResult = withUnsafePointer(to: &localAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if bindResult < 0 {
            let err = errno
            Darwin.close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(err), userInfo: [
                NSLocalizedDescriptionKey: "Failed to bind UDP port \(bindPort): \(String(cString: strerror(err)))"
            ])
        }

        lock.lock()
        self.sockFD = fd
        self.targetHost = targetHost.trimmingCharacters(in: .whitespacesAndNewlines)
        self.targetPort = targetPort
        self.bindPort = bindPort
        self.targetAddr = resolvedTarget
        self.peerAddr = nil
        self.peerHostString = nil
        self.peerConnected = false
        self.lastRecvMono = 0
        self.lastHeartbeatMono = 0
        self.lastDiscoveryMono = 0
        self.lastKeepAliveMono = 0
        self.pingSamples.removeAll()
        self.pendingCommands.removeAll()
        self.robotState = .unknown
        self.running = true
        lock.unlock()

        let rt = Thread { [weak self] in self?.recvLoop() }
        rt.name = "RobocolRecv"
        let st = Thread { [weak self] in self?.sendLoop() }
        st.name = "RobocolSend"
        self.recvThread = rt
        self.sendThread = st
        rt.start()
        st.start()
    }

    public func stop() {
        lock.lock()
        let wasConnected = peerConnected
        let fd = sockFD
        running = false
        sockFD = -1
        peerConnected = false
        peerAddr = nil
        peerHostString = nil
        pendingCommands.removeAll()
        lock.unlock()

        if fd >= 0 {
            Darwin.close(fd)
        }
        recvThread = nil
        sendThread = nil

        if wasConnected {
            delegate?.robocolClientDidDisconnect(self)
        }
    }

    @discardableResult
    public func sendCommand(name: String, extra: String = "") -> CommandPacket {
        let cmd = CommandPacket(
            name: name,
            extra: extra,
            acknowledged: false,
            timestamp: Int64(DispatchTime.now().uptimeNanoseconds),
            sequenceNumber: nextSequenceNumber()
        )
        lock.lock()
        pendingCommands.append(PendingCommand(packet: cmd))
        lock.unlock()
        return cmd
    }

    // MARK: - Loops

    private func sendLoop() {
        while isRunning {
            let nowMono = ProcessInfo.processInfo.systemUptime
            let nowNs = DispatchTime.now().uptimeNanoseconds

            lock.lock()
            let tAddr = targetAddr
            let shouldDiscover = (nowMono - lastDiscoveryMono) >= discoveryIntervalSec
            if shouldDiscover { lastDiscoveryMono = nowMono }
            var pAddr = peerAddr
            var connected = peerConnected
            let lastRecv = lastRecvMono
            lock.unlock()

            if shouldDiscover, let tAddr {
                let discovery = PeerDiscoveryPacket(peerType: .peer)
                sendRaw(discovery.toData(), to: tAddr)
            }

            if connected && (nowMono - lastRecv > disconnectTimeoutSec) {
                handleDisconnect()
                pAddr = nil
                connected = false
            }

            if connected, let pAddr {
                var sentAnything = false

                lock.lock()
                let shouldHB = (nowMono - lastHeartbeatMono) >= heartbeatIntervalSec
                if shouldHB { lastHeartbeatMono = nowMono }
                lock.unlock()

                if shouldHB {
                    let hb = HeartbeatPacket(
                        timestamp: Int64(nowNs),
                        robotState: .notStarted,
                        t0: Int64(Date().timeIntervalSince1970 * 1000),
                        timezoneId: TimeZone.current.identifier
                    )
                    sendRaw(hb.toData(), to: pAddr)
                    sentAnything = true
                }

                if let supplier = gamepadSupplier {
                    let nowMs = Int64(ProcessInfo.processInfo.systemUptime * 1000)
                    for var gp in supplier() {
                        if (nowMs - gp.timestamp <= gamepadIdleThresholdMs) || !gp.atRest {
                            gp.sequenceNumber = nextSequenceNumber()
                            sendRaw(gp.toData(), to: pAddr)
                            sentAnything = true
                        }
                    }
                }

                lock.lock()
                let kaEnabled = keepAlivesEnabled
                let shouldKA = !sentAnything && kaEnabled && ((nowMono - lastKeepAliveMono) >= keepAliveIntervalSec)
                if shouldKA { lastKeepAliveMono = nowMono }
                lock.unlock()

                if shouldKA {
                    sendRaw(KeepAlivePacket().toData(), to: pAddr)
                }

                flushCommands(to: pAddr, nowNs: nowNs)
            }

            Thread.sleep(forTimeInterval: batchIntervalSec)
        }
    }

    private func flushCommands(to addr: sockaddr_in, nowNs: UInt64) {
        lock.lock()
        var remaining: [PendingCommand] = []
        var toSend: [Data] = []
        for var pending in pendingCommands {
            if pending.packet.acknowledged {
                toSend.append(pending.packet.toData())
                continue
            }
            if pending.packet.attempts >= pending.maxAttempts {
                continue
            }
            if pending.lastSentNs == 0 || (nowNs - pending.lastSentNs >= pending.retryIntervalNs) {
                pending.packet.attempts += 1
                pending.lastSentNs = nowNs
                toSend.append(pending.packet.toData())
            }
            remaining.append(pending)
        }
        pendingCommands = remaining
        lock.unlock()

        for data in toSend {
            sendRaw(data, to: addr)
        }
    }

    private func recvLoop() {
        var buffer = [UInt8](repeating: 0, count: 65535)
        while isRunning {
            lock.lock()
            let fd = sockFD
            lock.unlock()
            guard fd >= 0 else { break }

            var storage = sockaddr_storage()
            var addrLen = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let received = withUnsafeMutablePointer(to: &storage) { storagePtr in
                storagePtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.recvfrom(fd, &buffer, buffer.count, 0, sockPtr, &addrLen)
                }
            }

            if received < 0 {
                if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
                    continue
                }
                if !isRunning { break }
                continue
            }
            guard received > 0 else { continue }

            let senderAddr = withUnsafePointer(to: &storage) { ptr in
                ptr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
            }
            let senderIP = Self.ipString(from: senderAddr)

            lock.lock()
            let expectedIP = targetAddr.map { Self.ipString(from: $0) }
            let isBroadcast = expectedIP == "255.255.255.255" || (expectedIP?.hasSuffix(".255") == true)
            lock.unlock()

            if let expectedIP, !isBroadcast, senderIP != expectedIP {
                continue
            }

            let data = Data(buffer[0..<received])
            let nowMono = ProcessInfo.processInfo.systemUptime
            let nowNs = DispatchTime.now().uptimeNanoseconds

            do {
                let packet = try RobocolPacket.decode(data)
                if case .peerDiscovery(let pd) = packet {
                    handlePeerDiscovery(pd, from: senderAddr)
                    continue
                }

                lock.lock()
                let isActivePeer = peerConnected && peerHostString == senderIP && peerAddr?.sin_port == senderAddr.sin_port
                if isActivePeer {
                    lastRecvMono = nowMono
                    rxBytesWindow += received
                    if nowMono - lastBpsCheckMono >= 0.5 {
                        let elapsed = max(0.001, nowMono - lastBpsCheckMono)
                        currentBps = Int(Double(rxBytesWindow) / elapsed)
                        rxBytesWindow = 0
                        lastBpsCheckMono = nowMono
                    }
                }
                lock.unlock()

                guard isActivePeer else { continue }

                switch packet {
                case .peerDiscovery:
                    break
                case .heartbeat(let hb):
                    handleHeartbeat(hb, nowNs: nowNs)
                case .command(let cmd):
                    handleCommand(cmd)
                case .telemetry(let telem):
                    if telem.robotState != .unknown {
                        updateRobotState(telem.robotState)
                    }
                    delegate?.robocolClient(self, didReceiveTelemetry: telem)
                case .gamepad, .keepAlive, .empty:
                    break
                }
            } catch let protoErr as RobocolProtocolError {
                if case .incompatibleVersion = protoErr {
                    delegate?.robocolClient(self, didEncounterError: protoErr.localizedDescription)
                }
            } catch {
                // Ignore transient malformed datagrams
            }
        }
    }

    private func handlePeerDiscovery(_ pkt: PeerDiscoveryPacket, from addr: sockaddr_in) {
        if pkt.peerType == .notConnectedDueToPreexistingConnection {
            delegate?.robocolClient(self, didEncounterError: "Another Driver Station is already connected to the Robot Controller.")
            return
        }

        let hostStr = Self.ipString(from: addr)
        lock.lock()
        let changed = !peerConnected || peerHostString != hostStr
        peerAddr = addr
        peerHostString = hostStr
        peerConnected = true
        lastRecvMono = ProcessInfo.processInfo.systemUptime
        lock.unlock()

        if changed {
            delegate?.robocolClient(self, didConnectToHost: hostStr)
        }
    }

    private func handleHeartbeat(_ hb: HeartbeatPacket, nowNs: UInt64) {
        updateRobotState(hb.robotState)
        let diffNs = nowNs > UInt64(max(0, hb.timestamp)) ? (nowNs - UInt64(max(0, hb.timestamp))) : 0
        let rttMs = Int(diffNs / 1_000_000)

        lock.lock()
        pingSamples.append(rttMs)
        if pingSamples.count > 10 {
            pingSamples.removeFirst(pingSamples.count - 10)
        }
        let avgPing = pingSamples.reduce(0, +) / max(1, pingSamples.count)
        let bps = currentBps
        lock.unlock()

        delegate?.robocolClient(self, didUpdatePingMs: avgPing, bytesPerSecond: bps)
    }

    private func handleCommand(_ cmd: CommandPacket) {
        if cmd.acknowledged {
            lock.lock()
            pendingCommands.removeAll {
                $0.packet.name == cmd.name && $0.packet.timestamp == cmd.timestamp
            }
            lock.unlock()
            return
        }

        let ack = CommandPacket(
            name: cmd.name,
            extra: "",
            acknowledged: true,
            timestamp: cmd.timestamp,
            sequenceNumber: cmd.sequenceNumber
        )
        lock.lock()
        pendingCommands.append(PendingCommand(packet: ack))
        lock.unlock()

        delegate?.robocolClient(self, didReceiveCommand: cmd)
    }

    private func updateRobotState(_ newState: RobotState) {
        lock.lock()
        let changed = robotState != newState
        robotState = newState
        lock.unlock()
        if changed {
            delegate?.robocolClient(self, didUpdateRobotState: newState)
        }
    }

    private func handleDisconnect() {
        lock.lock()
        let was = peerConnected
        peerConnected = false
        peerAddr = nil
        peerHostString = nil
        pendingCommands.removeAll()
        robotState = .unknown
        lock.unlock()
        if was {
            delegate?.robocolClientDidDisconnect(self)
        }
    }

    private func sendRaw(_ data: Data, to addr: sockaddr_in) {
        lock.lock()
        let fd = sockFD
        lock.unlock()
        guard fd >= 0 else { return }

        var dest = addr
        _ = data.withUnsafeBytes { rawBuf in
            withUnsafePointer(to: &dest) { destPtr in
                destPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.sendto(fd, rawBuf.baseAddress, data.count, 0, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
    }

    // MARK: - Address Utilities

    private static func resolveIPv4(host: String, port: UInt16) throws -> sockaddr_in {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        hints.ai_protocol = IPPROTO_UDP

        var resultPtr: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(trimmed, "\(port)", &hints, &resultPtr)
        guard status == 0, let first = resultPtr else {
            let msg = String(cString: gai_strerror(status))
            throw NSError(domain: "RobocolClient", code: Int(status), userInfo: [
                NSLocalizedDescriptionKey: "Cannot resolve '\(trimmed):\(port)': \(msg)"
            ])
        }
        defer { freeaddrinfo(resultPtr) }

        return first.pointee.ai_addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
            $0.pointee
        }
    }

    private static func ipString(from addr: sockaddr_in) -> String {
        var copy = addr.sin_addr
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        inet_ntop(AF_INET, &copy, &buf, socklen_t(INET_ADDRSTRLEN))
        return String(cString: buf)
    }
}
