import XCTest
@testable import MijiaLocal

final class MiioClientTests: XCTestCase {
    func testClassicAirConditionConfigurationArgumentsAreMapped() throws {
        let arguments = try MiioClient.makeAirConditionConfigurationArguments(
            ip: "192.168.31.238",
            token: String(repeating: "a", count: 32),
            profile: .airCompanion,
            deviceModel: "lumi.acpartner.v2",
            modelHex: "010500978022222102",
            power: true,
            mode: "dry",
            temperature: 26,
            fanSpeed: "medium",
            swing: "0",
            led: false
        )

        XCTAssertEqual(
            arguments,
            [
                "airconditioningcompanion",
                "--ip", "192.168.31.238",
                "--token", String(repeating: "a", count: 32),
                "--model", "lumi.acpartner.v2",
                "send_configuration",
                "010500978022222102",
                "on",
                "dehumidify",
                "26",
                "medium",
                "on",
                "off"
            ]
        )
    }

    func testV3FallsBackToV3CommandModel() throws {
        let arguments = try MiioClient.makeAirConditionConfigurationArguments(
            ip: "192.168.31.238",
            token: String(repeating: "b", count: 32),
            profile: .airCompanionV3,
            deviceModel: nil,
            modelHex: "010500978022222102",
            power: false,
            mode: "fan",
            temperature: 24,
            fanSpeed: "auto_fan",
            swing: "off",
            led: true
        )

        XCTAssertEqual(arguments[0], "airconditioningcompanion")
        XCTAssertEqual(Array(arguments.suffix(6)), ["off", "ventilate", "24", "auto", "off", "on"])
        XCTAssertEqual(arguments[6], "lumi.acpartner.v3")
    }

    func testMCN02AirConditionConfigurationUsesDocumentedRawCommands() throws {
        let commands = try MiioClient.makeMCN02AirConditionConfigurationArguments(
            ip: "192.168.31.238",
            token: String(repeating: "d", count: 32),
            mode: "fan",
            temperature: 28,
            fanSpeed: "low",
            swing: "on"
        )

        XCTAssertEqual(commands.count, 4)
        XCTAssertEqual(Array(commands[0].suffix(2)), ["set_mode", "[\"wind\"]"])
        XCTAssertEqual(Array(commands[1].suffix(2)), ["set_tar_temp", "[28]"])
        XCTAssertEqual(Array(commands[2].suffix(2)), ["set_fan_level", "[\"small_fan\"]"])
        XCTAssertEqual(Array(commands[3].suffix(2)), ["set_ver_swing", "[\"on\"]"])
    }

    func testUnknownAirConditionValuesAreRejectedWithoutSending() {
        XCTAssertThrowsError(try MiioClient.makeAirConditionConfigurationArguments(
            ip: "192.168.31.238",
            token: String(repeating: "c", count: 32),
            profile: .airCompanion,
            deviceModel: "lumi.acpartner.v2",
            modelHex: "not-a-model",
            power: true,
            mode: "cool",
            temperature: 24,
            fanSpeed: "auto",
            swing: "off",
            led: true
        ))
    }
}
