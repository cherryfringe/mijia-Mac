import XCTest
@testable import MijiaLocal

final class CloudMIoTSpecTests: XCTestCase {
    func testParsesInstanceNamesAndControlCapabilities() throws {
        let spec = try CloudMIoTSpec.parse(data: Data(airConditionerJSON.utf8))

        XCTAssertEqual(spec.model, "lumi-mcn02")
        XCTAssertEqual(spec.deviceType, "air-conditioner")
        XCTAssertEqual(spec.property(for: .power)?.siid, 2)
        XCTAssertEqual(spec.property(for: .targetTemperature)?.piid, 3)
        XCTAssertEqual(spec.property(for: .fanSpeed)?.siid, 3)
        XCTAssertTrue(spec.capabilities.contains(.power))
        XCTAssertTrue(spec.capabilities.contains(.mode))
        XCTAssertTrue(spec.capabilities.contains(.targetTemperature))
        XCTAssertTrue(spec.capabilities.contains(.fanSpeed))
        XCTAssertTrue(spec.capabilities.contains(.swing))
    }

    func testUsesValueListAndRejectsWrongValueType() throws {
        let spec = try CloudMIoTSpec.parse(data: Data(airConditionerJSON.utf8))
        let setting = try spec.value(for: .mode("cool"))

        XCTAssertEqual(setting.property.siid, 2)
        XCTAssertEqual(setting.property.piid, 2)
        XCTAssertEqual(setting.value, .int(1))

        XCTAssertThrowsError(try spec.validate(.string("24"), for: setting.property))
    }

    func testPrefersExactClimatePropertiesOverDecoySensorProperties() throws {
        let spec = try CloudMIoTSpec.parse(data: Data(airConditionerJSON.utf8))

        let temperature = try spec.value(for: .temperature(24))
        XCTAssertEqual(temperature.property.siid, 2)
        XCTAssertEqual(temperature.property.piid, 3)
        XCTAssertEqual(temperature.value, .double(24))

        let fan = try spec.value(for: .fanSpeed("low"))
        XCTAssertEqual(fan.property.siid, 3)
        XCTAssertEqual(fan.property.piid, 1)
        XCTAssertEqual(fan.value, .int(1))

        let swing = try spec.value(for: .swing("on"))
        XCTAssertEqual(swing.property.siid, 3)
        XCTAssertEqual(swing.property.piid, 2)
        XCTAssertEqual(swing.value, .bool(true))

        XCTAssertThrowsError(try spec.value(for: .temperature(31)))

        XCTAssertFalse(spec.readableProperties.contains { $0.siid == 6 && $0.piid == 1 })
        XCTAssertFalse(spec.readableProperties.contains { $0.siid == 6 && $0.piid == 2 })
        XCTAssertThrowsError(try spec.value(for: .mode("unsupported")))
    }

    func testBuildsPartialCloudStatusWithoutMixingPropertyIDs() throws {
        let spec = try CloudMIoTSpec.parse(data: Data(airConditionerJSON.utf8))
        let rows: [[String: Any]] = [
            ["siid": 2, "piid": 1, "code": 0, "value": true],
            ["siid": 2, "piid": 2, "code": 0, "value": 1],
            ["siid": 2, "piid": 3, "code": 0, "value": 24.0],
            ["siid": 3, "piid": 1, "code": 0, "value": 2],
            ["siid": 3, "piid": 2, "code": 0, "value": false],
            ["siid": 5, "piid": 1, "code": 0, "value": 873.4]
        ]

        let status = try CloudMIoTStatusAdapter.makeStatus(
            spec: spec,
            rows: rows,
            model: "lumi.acpartner.mcn02"
        )

        XCTAssertEqual(status.power, true)
        XCTAssertEqual(status.mode, "cool")
        XCTAssertEqual(status.temperature, 24.0)
        XCTAssertEqual(status.fanSpeed, "medium")
        XCTAssertEqual(status.swing, "off")
        XCTAssertEqual(status.loadPower, 873.4)
    }

    private let airConditionerJSON = """
    {
      "type": "urn:miot-spec-v2:device:air-conditioner:0000A004:lumi-mcn02:1",
      "services": [
        {
          "iid": 2,
          "type": "urn:miot-spec-v2:service:air-conditioner:0000780F:lumi-mcn02:1",
          "properties": [
            {"iid": 1, "type": "urn:miot-spec-v2:property:on:00000006:lumi-mcn02:1", "format": "bool", "access": ["read", "write", "notify"]},
            {"iid": 2, "type": "urn:miot-spec-v2:property:mode:00000008:lumi-mcn02:1", "format": "uint8", "access": ["read", "write", "notify"], "value-list": [
              {"value": 0, "description": "Auto"}, {"value": 1, "description": "Cool"}, {"value": 2, "description": "Dry"}, {"value": 3, "description": "Heat"}, {"value": 4, "description": "Fan"}
            ]},
            {"iid": 3, "type": "urn:miot-spec-v2:property:target-temperature:00000021:lumi-mcn02:1", "format": "float", "access": ["read", "write", "notify"], "value-range": [16, 30, 1]}
          ]
        },
        {
          "iid": 3,
          "type": "urn:miot-spec-v2:service:fan-control:00007809:lumi-mcn02:1",
          "properties": [
            {"iid": 1, "type": "urn:miot-spec-v2:property:fan-level:00000016:lumi-mcn02:1", "format": "uint8", "access": ["read", "write", "notify"], "value-list": [
              {"value": 0, "description": "Auto"}, {"value": 1, "description": "Low"}, {"value": 2, "description": "Medium"}, {"value": 3, "description": "High"}
            ]},
            {"iid": 2, "type": "urn:miot-spec-v2:property:vertical-swing:00000018:lumi-mcn02:1", "format": "bool", "access": ["read", "write", "notify"]}
          ]
        },
        {
          "iid": 5,
          "type": "urn:miot-spec-v2:service:power-consumption:0000780E:lumi-mcn02:1",
          "properties": [
            {"iid": 1, "type": "urn:miot-spec-v2:property:electric-power:00000066:lumi-mcn02:1", "format": "float", "access": ["read", "notify"]}
          ]
        },
        {
          "iid": 6,
          "type": "urn:miot-spec-v2:service:environment:0000780B:lumi-mcn02:1",
          "properties": [
            {"iid": 1, "type": "urn:miot-spec-v2:property:temperature:00000020:lumi-mcn02:1", "format": "float", "access": ["read", "notify"]},
            {"iid": 2, "type": "urn:miot-spec-v2:property:speed:00000014:lumi-mcn02:1", "format": "uint8", "access": ["read", "notify"]}
          ]
        }
      ]
    }
    """
}
