import XCTest
@testable import MijiaLocal

final class CloudMIoTSpecTests: XCTestCase {
    func testParsesMIoTCatalogFixture() throws {
        let catalogData = Data(base64Encoded: miotCatalogFixtureBase64)!
        let entries = try MIoTCatalog.entries(fromCatalogData: catalogData)

        XCTAssertEqual(
            entries["sample.light.v1"],
            ["urn:miot-spec-v2:device:light:0000A001:sample-light:1"]
        )
    }

    func testBundledMIoTCatalogContainsReleasedModels() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let catalogURL = root.appendingPathComponent("Resources/miot-catalog.json.zlib")
        let catalogData = try Data(contentsOf: catalogURL)
        let entries = try MIoTCatalog.entries(fromCatalogData: catalogData)

        XCTAssertGreaterThan(entries.count, 10_000)
        XCTAssertNotNil(entries["mijia.light.group3"])
        XCTAssertNotNil(entries["miaomiaoce.sensor_ht.t1"])
        XCTAssertNotNil(entries["yeelink.light.mbulb3"])

        let groupSpec = try XCTUnwrap(
            try MIoTCatalog.spec(for: "mijia.light.group3", fromCatalogData: catalogData)
        )
        XCTAssertEqual(groupSpec.deviceType, "light")
        XCTAssertTrue(groupSpec.capabilities.contains(.brightness))
        XCTAssertTrue(groupSpec.capabilities.contains(.colorTemperature))

        let sensorSpec = try XCTUnwrap(
            try MIoTCatalog.spec(for: "miaomiaoce.sensor_ht.t1", fromCatalogData: catalogData)
        )
        XCTAssertEqual(sensorSpec.deviceType, "temperature-humidity-sensor")
        XCTAssertNotNil(sensorSpec.property(named: ["relative-humidity"]))
    }

    func testKnownModelsResolvePublishedInstanceURNs() {
        XCTAssertEqual(
            CloudMIoTSpecClient.knownInstanceURNs(for: "mijia.light.group3"),
            ["urn:miot-spec-v2:device:light:0000A001:mijia-group3:2:0000C802"]
        )
        XCTAssertEqual(
            CloudMIoTSpecClient.knownInstanceURNs(for: "miaomiaoce.sensor_ht.t1"),
            ["urn:miot-spec-v2:device:temperature-humidity-sensor:0000A00A:miaomiaoce-t1:1"]
        )
        XCTAssertEqual(
            CloudMIoTSpecClient.knownInstanceURNs(for: " YEELINK.LIGHT.MBULB3 "),
            ["urn:miot-spec-v2:device:light:0000A001:yeelink-mbulb3:1:0000C802"]
        )
    }

    func testParsesTemperatureHumiditySensorStatusAndReadableProperties() throws {
        let spec = try CloudMIoTSpec.parse(data: Data(temperatureHumiditySensorJSON.utf8))
        let rows: [[String: Any]] = [
            ["siid": 2, "piid": 1, "code": 0, "value": 23.4],
            ["siid": 2, "piid": 2, "code": 0, "value": 61.2],
            ["siid": 3, "piid": 1, "code": 0, "value": 88]
        ]

        let status = try CloudMIoTStatusAdapter.makeStatus(
            spec: spec,
            rows: rows,
            model: "miaomiaoce.sensor_ht.t1"
        )

        XCTAssertEqual(spec.model, "miaomiaoce-t1")
        XCTAssertEqual(spec.deviceType, "temperature-humidity-sensor")
        XCTAssertTrue(spec.readableProperties.contains { $0.siid == 2 && $0.piid == 1 })
        XCTAssertTrue(spec.readableProperties.contains { $0.siid == 2 && $0.piid == 2 })
        XCTAssertTrue(spec.readableProperties.contains { $0.siid == 3 && $0.piid == 1 })
        XCTAssertEqual(status.temperature, 23.4)
        XCTAssertEqual(status.humidity, 61.2)
        XCTAssertEqual(status.batteryLevel, 88)
    }

    func testParsesPublishedLightRevisionURNsAndCapabilities() throws {
        let groupSpec = try CloudMIoTSpec.parse(data: Data(mijiaGroupLightJSON.utf8))
        let bulbSpec = try CloudMIoTSpec.parse(data: Data(yeelightMeshBulbJSON.utf8))

        for spec in [groupSpec, bulbSpec] {
            XCTAssertEqual(spec.deviceType, "light")
            XCTAssertTrue(spec.capabilities.contains(.power))
            XCTAssertTrue(spec.capabilities.contains(.brightness))
            XCTAssertTrue(spec.capabilities.contains(.colorTemperature))
            XCTAssertEqual(spec.property(for: .power)?.siid, 2)
            XCTAssertEqual(spec.property(for: .brightness)?.piid, 2)
            XCTAssertEqual(spec.property(for: .colorTemperature)?.piid, 3)
        }
    }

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

    private let miotCatalogFixtureBase64 = """
    TU1Nb8IgGP4vnK0DjW7h1nQz0VqTFdPFLDsgEPtGKG1hrGj87+v0suf2fF+RE7UyvFK9A9sgSiYIGud5I5RD9POKjJVKI4ocN61WUw2n2k8DQRPkY6tG47tvqAHrE9cqkYQZlSqAUPSepHhEijGhj37yUP/q4d+lB6PGU9PeWcujtlyO2x05dB0b1tVxw3KY5+6l312yp3LLFuu9PPjieZMzNt/u35YkOl1cIgzFKc3Kn+L1fRlg2MWsWZUScqjPdsHEhy3ZajacdYWPGU7R7ev2Cw==
    """

    private let temperatureHumiditySensorJSON = """
    {
      "type": "urn:miot-spec-v2:device:temperature-humidity-sensor:0000A00A:miaomiaoce-t1:1",
      "services": [
        {
          "iid": 2,
          "type": "urn:miot-spec-v2:service:temperature-humidity-sensor:0000780C:miaomiaoce-t1:1",
          "properties": [
            {"iid": 1, "type": "urn:miot-spec-v2:property:temperature:00000020:miaomiaoce-t1:1", "format": "float", "access": ["read", "notify"], "value-range": [-30, 100, 0.1]},
            {"iid": 2, "type": "urn:miot-spec-v2:property:relative-humidity:0000002E:miaomiaoce-t1:1", "format": "float", "access": ["read", "notify"], "value-range": [0, 100, 0.1]}
          ]
        },
        {
          "iid": 3,
          "type": "urn:miot-spec-v2:service:battery:00007801:miaomiaoce-t1:1",
          "properties": [
            {"iid": 1, "type": "urn:miot-spec-v2:property:battery-level:00000013:miaomiaoce-t1:1", "format": "uint8", "access": ["read", "notify"], "value-range": [0, 100, 1]}
          ]
        }
      ]
    }
    """

    private let mijiaGroupLightJSON = """
    {
      "type": "urn:miot-spec-v2:device:light:0000A001:mijia-group3:2:0000C802",
      "services": [
        {
          "iid": 2,
          "type": "urn:miot-spec-v2:service:light:00007802:mijia-group3:2",
          "properties": [
            {"iid": 1, "type": "urn:miot-spec-v2:property:on:00000006:mijia-group3:2", "format": "bool", "access": ["read", "write", "notify"]},
            {"iid": 2, "type": "urn:miot-spec-v2:property:brightness:0000000F:mijia-group3:2", "format": "uint8", "access": ["read", "write", "notify"], "value-range": [1, 100, 1]},
            {"iid": 3, "type": "urn:miot-spec-v2:property:color-temperature:0000000E:mijia-group3:2", "format": "uint16", "access": ["read", "write", "notify"], "value-range": [2700, 6500, 1]}
          ]
        }
      ]
    }
    """

    private let yeelightMeshBulbJSON = """
    {
      "type": "urn:miot-spec-v2:device:light:0000A001:yeelink-mbulb3:1:0000C802",
      "services": [
        {
          "iid": 2,
          "type": "urn:miot-spec-v2:service:light:00007802:yeelink-mbulb3:1",
          "properties": [
            {"iid": 1, "type": "urn:miot-spec-v2:property:on:00000006:yeelink-mbulb3:1", "format": "bool", "access": ["read", "write", "notify"]},
            {"iid": 2, "type": "urn:miot-spec-v2:property:brightness:0000000F:yeelink-mbulb3:1", "format": "uint16", "access": ["read", "write", "notify"], "value-range": [1, 65535, 1]},
            {"iid": 3, "type": "urn:miot-spec-v2:property:color-temperature:0000000E:yeelink-mbulb3:1", "format": "uint16", "access": ["read", "write", "notify"], "value-range": [2700, 6500, 1]}
          ]
        }
      ]
    }
    """
}
