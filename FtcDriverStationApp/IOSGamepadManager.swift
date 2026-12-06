import CoreHaptics
import Foundation
import GameController

public struct GamepadSlotSnapshot: Sendable {
    public let connectedNames: [String]
    public let user1Index: Int?
    public let user2Index: Int?
    public let user1Name: String?
    public let user2Name: String?
    public let user1Packet: GamepadPacket
    public let user2Packet: GamepadPacket
}

public final class IOSGamepadManager {
    private let lock = NSLock()
    private let stickDeadzone: Float = 0.08
    private let triggerThreshold: Float = 0.05

    private var userToController: [GamepadUser: ObjectIdentifier] = [:]
    private var lastPackets: [GamepadUser: GamepadPacket] = [
        .one: GamepadPacket(user: .one, gamepadType: .xbox360),
        .two: GamepadPacket(user: .two, gamepadType: .xbox360),
    ]
    private var hapticEngines: [ObjectIdentifier: CHHapticEngine] = [:]
    private var observers: [NSObjectProtocol] = []

    public init() {
        let nc = NotificationCenter.default
        observers.append(
            nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
                _ = self?.poll()
            }
        )
        observers.append(
            nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] note in
                guard let controller = note.object as? GCController else { return }
                self?.handleDisconnect(controller)
            }
        )
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
    }

    deinit {
        for obs in observers {
            NotificationCenter.default.removeObserver(obs)
        }
        stopRumble()
    }

    public func assignController(at index: Int?, to user: GamepadUser) {
        let controllers = GCController.controllers().filter { $0.extendedGamepad != nil }
        lock.lock()
        defer { lock.unlock() }

        let other: GamepadUser = (user == .one) ? .two : .one
        guard let index, index >= 0, index < controllers.count else {
            userToController.removeValue(forKey: user)
            lastPackets[user] = GamepadPacket(user: user, gamepadType: .xbox360)
            return
        }
        let oid = ObjectIdentifier(controllers[index])
        if userToController[other] == oid {
            userToController.removeValue(forKey: other)
            lastPackets[other] = GamepadPacket(user: other, gamepadType: .xbox360)
        }
        userToController[user] = oid
    }

    public func poll() -> GamepadSlotSnapshot {
        let controllers = GCController.controllers().filter { $0.extendedGamepad != nil }
        let nowMs = Int64(ProcessInfo.processInfo.systemUptime * 1000)

        lock.lock()
        defer { lock.unlock() }

        let activeIDs = Set(controllers.map { ObjectIdentifier($0) })
        for user in [GamepadUser.one, GamepadUser.two] {
            if let oid = userToController[user], !activeIDs.contains(oid) {
                userToController.removeValue(forKey: user)
                lastPackets[user] = GamepadPacket(user: user, gamepadType: .xbox360)
            }
        }

        // Check Start + A / Start + B binding (matches FTC Driver Station)
        for controller in controllers {
            guard let gp = controller.extendedGamepad else { continue }
            let oid = ObjectIdentifier(controller)
            if gp.buttonMenu.isPressed && gp.buttonA.isPressed {
                if userToController[.one] != oid {
                    bindLocked(controller: controller, to: .one)
                }
            } else if gp.buttonMenu.isPressed && gp.buttonB.isPressed {
                if userToController[.two] != oid {
                    bindLocked(controller: controller, to: .two)
                }
            }
        }

        // Auto-assign single connected controller to User 1 if nothing is bound yet
        if controllers.count == 1 && userToController[.one] == nil && userToController[.two] == nil {
            userToController[.one] = ObjectIdentifier(controllers[0])
        }

        var idxByUser: [GamepadUser: Int] = [:]
        var nameByUser: [GamepadUser: String] = [:]

        for (idx, controller) in controllers.enumerated() {
            let oid = ObjectIdentifier(controller)
            for user in [GamepadUser.one, GamepadUser.two] where userToController[user] == oid {
                idxByUser[user] = idx
                nameByUser[user] = controller.vendorName ?? "Controller \(idx)"
                if let gp = controller.extendedGamepad {
                    lastPackets[user] = buildPacket(
                        controller: controller,
                        gamepad: gp,
                        user: user,
                        index: idx,
                        nowMs: nowMs,
                        previousTimestamp: lastPackets[user]?.timestamp ?? 0
                    )
                }
            }
        }

        return GamepadSlotSnapshot(
            connectedNames: controllers.enumerated().map { idx, c in c.vendorName ?? "Port \(idx)" },
            user1Index: idxByUser[.one],
            user2Index: idxByUser[.two],
            user1Name: nameByUser[.one],
            user2Name: nameByUser[.two],
            user1Packet: lastPackets[.one] ?? GamepadPacket(user: .one),
            user2Packet: lastPackets[.two] ?? GamepadPacket(user: .two)
        )
    }

    public func getGamepadsForTransmission() -> [GamepadPacket] {
        let snap = poll()
        var out: [GamepadPacket] = []
        if snap.user1Index != nil { out.append(snap.user1Packet) }
        if snap.user2Index != nil { out.append(snap.user2Packet) }
        return out
    }

    public func rumble(user: GamepadUser, intensity: Float, sharpness: Float = 0.5, durationMs: Int = 250) {
        let controllers = GCController.controllers().filter { $0.extendedGamepad != nil }
        lock.lock()
        let oid = userToController[user]
        lock.unlock()

        guard let oid, let controller = controllers.first(where: { ObjectIdentifier($0) == oid }) else {
            return
        }
        playHaptics(on: controller, intensity: intensity, sharpness: sharpness, durationSec: Double(max(50, durationMs)) / 1000.0)
    }

    public func stopRumble() {
        lock.lock()
        let engines = Array(hapticEngines.values)
        lock.unlock()
        for engine in engines {
            engine.stop(completionHandler: nil)
        }
    }

    private func handleDisconnect(_ controller: GCController) {
        let oid = ObjectIdentifier(controller)
        lock.lock()
        for user in [GamepadUser.one, GamepadUser.two] where userToController[user] == oid {
            userToController.removeValue(forKey: user)
            lastPackets[user] = GamepadPacket(user: user, gamepadType: .xbox360)
        }
        hapticEngines.removeValue(forKey: oid)
        lock.unlock()
    }

    private func bindLocked(controller: GCController, to user: GamepadUser) {
        let oid = ObjectIdentifier(controller)
        let other: GamepadUser = (user == .one) ? .two : .one
        if userToController[other] == oid {
            userToController.removeValue(forKey: other)
            lastPackets[other] = GamepadPacket(user: other, gamepadType: .xbox360)
        }
        userToController[user] = oid
        playHaptics(on: controller, intensity: 0.45, sharpness: 0.4, durationSec: 0.18)
    }

    private func buildPacket(
        controller: GCController,
        gamepad: GCExtendedGamepad,
        user: GamepadUser,
        index: Int,
        nowMs: Int64,
        previousTimestamp: Int64
    ) -> GamepadPacket {
        var pkt = GamepadPacket(user: user, gamepadType: detectType(controller))
        pkt.id = Int32(index + 1)

        // GCController thumbstick Y is +1 up / -1 down; FTC Robocol expects +1 down / -1 up.
        pkt.leftStickX = normalizeStick(gamepad.leftThumbstick.xAxis.value)
        pkt.leftStickY = normalizeStick(-gamepad.leftThumbstick.yAxis.value)
        pkt.rightStickX = normalizeStick(gamepad.rightThumbstick.xAxis.value)
        pkt.rightStickY = normalizeStick(-gamepad.rightThumbstick.yAxis.value)
        pkt.leftTrigger = normalizeTrigger(gamepad.leftTrigger.value)
        pkt.rightTrigger = normalizeTrigger(gamepad.rightTrigger.value)

        pkt.dpadUp = gamepad.dpad.up.isPressed
        pkt.dpadDown = gamepad.dpad.down.isPressed
        pkt.dpadLeft = gamepad.dpad.left.isPressed
        pkt.dpadRight = gamepad.dpad.right.isPressed

        pkt.a = gamepad.buttonA.isPressed
        pkt.b = gamepad.buttonB.isPressed
        pkt.x = gamepad.buttonX.isPressed
        pkt.y = gamepad.buttonY.isPressed
        pkt.leftBumper = gamepad.leftShoulder.isPressed
        pkt.rightBumper = gamepad.rightShoulder.isPressed
        pkt.leftStickButton = gamepad.leftThumbstickButton?.isPressed ?? false
        pkt.rightStickButton = gamepad.rightThumbstickButton?.isPressed ?? false
        pkt.start = gamepad.buttonMenu.isPressed
        pkt.back = gamepad.buttonOptions?.isPressed ?? false
        pkt.guide = gamepad.buttonHome?.isPressed ?? false

        if let touchpadBtn = controller.physicalInputProfile.buttons[GCInputDualShockTouchpadButton] {
            pkt.touchpad = touchpadBtn.isPressed
        }

        pkt.timestamp = pkt.atRest ? previousTimestamp : nowMs
        return pkt
    }

    private func detectType(_ controller: GCController) -> GamepadType {
        let name = (controller.vendorName ?? "").lowercased()
        if name.contains("dualshock") || name.contains("dualsense") || name.contains("sony") || name.contains("playstation") {
            return .sonyPS4
        }
        return .xbox360
    }

    private func normalizeStick(_ value: Float) -> Float {
        if abs(value) <= stickDeadzone { return 0 }
        return max(-1, min(1, value))
    }

    private func normalizeTrigger(_ value: Float) -> Float {
        if value <= triggerThreshold { return 0 }
        return max(0, min(1, value))
    }

    private func playHaptics(on controller: GCController, intensity: Float, sharpness: Float, durationSec: TimeInterval) {
        guard let haptics = controller.haptics else { return }
        let oid = ObjectIdentifier(controller)
        let engine: CHHapticEngine
        if let existing = hapticEngines[oid] {
            engine = existing
        } else {
            guard let created = haptics.createEngine(withLocality: .default) else { return }
            hapticEngines[oid] = created
            engine = created
        }

        do {
            try engine.start()
            let clampedIntensity = max(0.05, min(1.0, intensity))
            let clampedSharpness = max(0.0, min(1.0, sharpness))
            let event = CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: clampedIntensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: clampedSharpness),
                ],
                relativeTime: 0,
                duration: durationSec
            )
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            // Ignore transient CoreHaptics failures on unsupported controllers
        }
    }
}
