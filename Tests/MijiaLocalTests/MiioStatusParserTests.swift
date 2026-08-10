import XCTest
@testable import MijiaLocal

final class MiioStatusParserTests: XCTestCase {
    func testMCN02ArrayStatus() {
        let status = MiioStatusParser.parse(
            "[\"on\", \"cool\", 26, \"small_fan\", \"off\", 84.0]",
            powerKeys: ["power"]
        )

        XCTAssertEqual(status.power, true)
        XCTAssertEqual(status.mode, "cool")
        XCTAssertEqual(status.temperature, 26)
        XCTAssertNil(status.error)
    }

    func testDictionaryStatusRemainsSupported() {
        let status = MiioStatusParser.parse(
            "{\"power\": false, \"temperature\": 23.5, \"mode\": \"auto\"}",
            powerKeys: ["power"]
        )

        XCTAssertEqual(status.power, false)
        XCTAssertEqual(status.mode, "auto")
        XCTAssertEqual(status.temperature, 23.5)
    }

    func testPhilipsStatusIncludesAdjustableFields() {
        let status = MiioStatusParser.parse(
            "{\"power\":\"on\",\"bright\":85,\"cct\":60,\"snm\":2,\"ambstatus\":\"off\",\"ambvalue\":41,\"eyecare\":\"on\",\"flm\":1,\"chl\":0,\"bl\":1,\"ac\":0}",
            powerKeys: ["power"]
        )

        XCTAssertEqual(status.power, true)
        XCTAssertEqual(status.brightness, 85)
        XCTAssertEqual(status.colorTemperature, 60)
        XCTAssertEqual(status.scene, 2)
        XCTAssertEqual(status.ambientLight, false)
        XCTAssertEqual(status.ambientBrightness, 41)
        XCTAssertEqual(status.eyeCare, true)
        XCTAssertEqual(status.motionDetection, true)
        XCTAssertEqual(status.childLock, false)
        XCTAssertEqual(status.smartNightLight, true)
        XCTAssertEqual(status.automaticColorTemperature, false)
    }

    func testMCN02StatusIncludesAdjustableState() {
        let status = MiioStatusParser.parse(
            "[\"on\", \"cool\", 28, \"small_fan\", \"on\", 441.0]",
            powerKeys: ["power"]
        )

        XCTAssertEqual(status.fanSpeed, "small_fan")
        XCTAssertEqual(status.swing, "on")
        XCTAssertEqual(status.loadPower, 441.0)
    }

    func testClassicAirConditionerDictionaryIsDecoded() {
        let status = MiioStatusParser.parse(
            "{\"model_and_state\":[\"010500978022222102\",\"010201190280222221\",\"2\"],\"power_socket\":\"on\"}",
            powerKeys: ["power_socket"]
        )

        XCTAssertEqual(status.power, true)
        XCTAssertEqual(status.mode, "auto")
        XCTAssertEqual(status.temperature, 25)
        XCTAssertEqual(status.fanSpeed, "low")
        XCTAssertEqual(status.swing, "1")
        XCTAssertEqual(status.loadPower, 2)
        XCTAssertEqual(status.model, "010500978022222102")
        XCTAssertEqual(status.airConditionPower, false)
        XCTAssertEqual(status.led, true)
    }
}
