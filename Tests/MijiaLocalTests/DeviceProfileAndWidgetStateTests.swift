import XCTest
@testable import MijiaLocal

final class DeviceProfileAndWidgetStateTests: XCTestCase {
    func testDetectsMCN02AndV3Profiles() {
        XCTAssertEqual(DeviceProfile.detect(from: "lumi.acpartner.mcn02"), .airCompanionMCN02)
        XCTAssertEqual(DeviceProfile.detect(from: "lumi-mcn02"), .airCompanionMCN02)
        XCTAssertEqual(DeviceProfile.detect(from: "lumi.acpartner.v3"), .airCompanionV3)
        XCTAssertEqual(DeviceProfile.detect(from: "chuangmi.plug.hmi206"), .smartPlug)
        XCTAssertEqual(DeviceProfile.detect(from: "qmi.powerstrip.v1"), .powerStrip)
        XCTAssertEqual(DeviceProfile.detect(from: "yeelink.light.color1"), .yeelight)
        XCTAssertEqual(DeviceProfile.detect(from: "philips.light.sread1"), .philipsEyecare)
        XCTAssertEqual(DeviceProfile.detect(from: "philips.light.moonlight"), .philipsMoonlight)
        XCTAssertEqual(DeviceProfile.detect(from: "philips.light.ceiling"), .philipsCeiling)
        XCTAssertEqual(DeviceProfile.detect(from: "xiaomi.wifispeaker.v2"), .wifiSpeaker)
        XCTAssertEqual(DeviceProfile.detect(from: "unknown.vendor.device"), .genericMiot)
        XCTAssertTrue(DeviceProfile.airCompanion.capabilities.contains(.mode))
        XCTAssertTrue(DeviceProfile.airCompanion.capabilities.contains(.targetTemperature))
        XCTAssertTrue(DeviceProfile.airCompanion.capabilities.contains(.fanSpeed))
        XCTAssertTrue(DeviceProfile.airCompanion.capabilities.contains(.swing))
        XCTAssertTrue(DeviceProfile.airCompanionMCN02.capabilities.contains(.mode))
        XCTAssertTrue(DeviceProfile.airCompanionMCN02.capabilities.contains(.targetTemperature))
        XCTAssertTrue(DeviceProfile.airCompanionMCN02.capabilities.contains(.fanSpeed))
        XCTAssertTrue(DeviceProfile.airCompanionMCN02.capabilities.contains(.swing))
    }

    func testProfileDetectionDoesNotReplaceAccountName() {
        var device = MiioDevice(
            id: "account:1",
            name: "办公室空调",
            ip: "192.168.31.238",
            type: DeviceProfile.automatic.rawValue,
            discoveredType: nil,
            model: "lumi.acpartner.mcn02",
            accountDeviceID: "1"
        )

        device.profile = .airCompanionMCN02

        XCTAssertEqual(device.name, "办公室空调")
        XCTAssertEqual(device.profile, .airCompanionMCN02)
    }

    func testAdHocWidgetStateContainsDisplayOnlyData() throws {
        let directory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0].appendingPathComponent("MijiaLocal", isDirectory: true)
        let url = directory.appendingPathComponent("widget-state.json", isDirectory: false)
        let previousData = try? Data(contentsOf: url)
        defer {
            if let previousData {
                try? previousData.write(to: url, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
        try? FileManager.default.removeItem(at: url)

        var device = MiioDevice(
            id: "widget-state-test",
            name: "办公室空调",
            ip: "192.168.31.238",
            type: DeviceProfile.airCompanionMCN02.rawValue,
            discoveredType: nil,
            model: "lumi.acpartner.mcn02"
        )
        device.status = DeviceStatus(
            model: "lumi.acpartner.mcn02",
            power: true,
            mode: "cool",
            temperature: 28,
            humidity: nil,
            filterRemaining: nil,
            updatedAt: Date(),
            error: nil,
            raw: "[\"on\", \"cool\", 28]"
        )

        WidgetStateStore().write(device: device)

        let deadline = Date().addingTimeInterval(1)
        var object: [String: String]?
        while Date() < deadline {
            if let data = try? Data(contentsOf: url),
               let candidate = try? JSONSerialization.jsonObject(with: data) as? [String: String],
               candidate["deviceName"] == "办公室空调" {
                object = candidate
                break
            }
            Thread.sleep(forTimeInterval: 0.02)
        }

        let writtenObject = try XCTUnwrap(object)
        XCTAssertEqual(writtenObject["deviceName"], "办公室空调")
        XCTAssertEqual(writtenObject["power"], "开启")
        XCTAssertEqual(writtenObject["actionTitle"], "关闭空调")
        XCTAssertNil(writtenObject["token"])
    }
}
