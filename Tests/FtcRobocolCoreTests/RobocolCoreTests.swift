import XCTest
#if canImport(FtcRobocolCore)
@testable import FtcRobocolCore
#else
@testable import FtcDriverStation
#endif

final class RobocolCoreTests: XCTestCase {
    func testPeerDiscoveryRoundTrip() throws {
        let pkt = PeerDiscoveryPacket(
            peerType: .peer,
            sequenceNumber: 42,
            sdkBuildMonth: 9,
            sdkBuildYear: 2026,
            sdkMajorVersion: 12,
            sdkMinorVersion: 0
        )
        let data = pkt.toData()
        XCTAssertEqual(data.count, 13)
        let decoded = try RobocolPacket.decode(data)
        XCTAssertEqual(decoded, .peerDiscovery(pkt))
    }

    func testPeerDiscoveryVersionMismatchThrows() throws {
        var bytes = [UInt8](PeerDiscoveryPacket().toData())
        bytes[3] = 99
        XCTAssertThrowsError(try RobocolPacket.decode(Data(bytes)))
    }

    func testHeartbeatAndKeepAliveRoundTrip() throws {
        let hb = HeartbeatPacket(
            timestamp: 123_456_789,
            robotState: .running,
            t0: 1000,
            t1: 1005,
            t2: 1006,
            timezoneId: "America/Chicago",
            sequenceNumber: 7
        )
        XCTAssertEqual(try RobocolPacket.decode(hb.toData()), .heartbeat(hb))

        let ka = KeepAlivePacket(id: 3, sequenceNumber: 9)
        XCTAssertEqual(try RobocolPacket.decode(ka.toData()), .keepAlive(ka))
    }

    func testCommandRoundTrip() throws {
        let cmd = CommandPacket(
            name: "CMD_INIT_OP_MODE",
            extra: "TeleOpDrive",
            acknowledged: false,
            timestamp: 99_999,
            sequenceNumber: 11
        )
        XCTAssertEqual(try RobocolPacket.decode(cmd.toData()), .command(cmd))

        let ack = CommandPacket(
            name: "CMD_INIT_OP_MODE",
            extra: "",
            acknowledged: true,
            timestamp: 99_999,
            sequenceNumber: 11
        )
        XCTAssertEqual(try RobocolPacket.decode(ack.toData()), .command(ack))
    }

    func testTelemetryRoundTrip() throws {
        let telem = TelemetryMessagePacket(
            timestamp: 1_700_000_000,
            isSorted: false,
            robotState: .initializing,
            tag: "TELEMETRY_DATA",
            dataStrings: ["Status": "Initialized", "$Robot$Battery$Level$": "12.84"],
            dataNumbers: ["Heading": 90.25],
            sequenceNumber: 15
        )
        let decoded = try RobocolPacket.decode(telem.toData())
        guard case .telemetry(let out) = decoded else {
            return XCTFail("Expected telemetry packet")
        }
        XCTAssertFalse(out.isSorted)
        XCTAssertEqual(out.robotState, .initializing)
        XCTAssertEqual(out.dataStrings["Status"], "Initialized")
        XCTAssertEqual(out.dataNumbers["Heading"] ?? 0, 90.25, accuracy: 0.001)
    }

    func testGamepadRoundTrip() throws {
        var gp = GamepadPacket(user: .one, gamepadType: .xbox360)
        gp.timestamp = 555_123
        gp.leftStickX = -0.75
        gp.leftStickY = 0.5
        gp.rightStickX = 0.25
        gp.rightStickY = -1.0
        gp.leftTrigger = 0.8
        gp.rightTrigger = 0.35
        gp.dpadUp = true
        gp.a = true
        gp.x = true
        gp.leftBumper = true
        gp.start = true
        gp.touchpadFinger1 = true
        gp.touchpadFinger1X = 0.12
        gp.touchpadFinger1Y = -0.34

        let data = gp.toData()
        XCTAssertEqual(data.count, RobocolConstants.gamepadBufferSize)
        let decoded = try RobocolPacket.decode(data)
        XCTAssertEqual(decoded, .gamepad(gp))
    }

    func testRobotConfigXMLAndJSONModels() throws {
        let sample = """
        <?xml version="1.0" encoding="utf-8" standalone="yes"?>
        <Robot type="FirstInspires-FTC">
            <LynxUsbDevice name="Control Hub Portal" parentModuleAddress="173" serialNumber="DQ2E1234">
                <LynxModule name="Control Hub" port="173">
                    <RevRoboticsHDHexMotor name="left_drive" port="0" />
                    <Servo name="claw" port="1" />
                    <LynxEmbeddedIMU name="imu" bus="0" port="0" />
                </LynxModule>
            </LynxUsbDevice>
        </Robot>
        """
        let tree = try RobotXMLCodec.parse(sample)
        XCTAssertEqual(tree.children.count, 1)
        XCTAssertEqual(tree.children[0].children[0].children[0].name, "left_drive")

        let xmlOut = RobotXMLCodec.serialize(tree)
        let reparsed = try RobotXMLCodec.parse(xmlOut)
        XCTAssertEqual(reparsed.children[0].attributes["serialNumber"], "DQ2E1234")

        let scanJSON = """
        {"map":[{"key":"DQ2E9999","value":"LYNX_USB_DEVICE"},{"key":"WEBCAM1","value":"WEBCAMERA"}],"errorMessage":null}
        """
        let (devices, err) = try ScannedDevice.listFromJSONString(scanJSON)
        XCTAssertNil(err)
        XCTAssertEqual(devices.count, 2)
        XCTAssertEqual(devices[0].serialNumber, "DQ2E9999")

        let catalog = DeviceCatalog()
        let mod = RobotDeviceNode(tag: "LynxModule", attributes: ["name": "Control Hub", "port": "173"])
        RobotConfigPortHelper.setPortNode(
            in: mod, category: .motors, port: 0, xmlTag: "RevRobotics20HDHexMotor", name: "left_drive", catalog: catalog
        )
        XCTAssertEqual(
            RobotConfigPortHelper.portNode(in: mod, category: .motors, port: 0, catalog: catalog)?.name,
            "left_drive"
        )
        RobotConfigPortHelper.setPortNode(in: mod, category: .motors, port: 0, xmlTag: "", name: "", catalog: catalog)
        XCTAssertNil(RobotConfigPortHelper.portNode(in: mod, category: .motors, port: 0, catalog: catalog))
    }
}
