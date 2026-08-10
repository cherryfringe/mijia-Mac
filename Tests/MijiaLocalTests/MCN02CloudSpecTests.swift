import XCTest
@testable import MijiaLocal

final class MCN02CloudSpecTests: XCTestCase {
    func testMCN02PropertyIdentifiersAreSeparatedByService() {
        XCTAssertEqual(MCN02CloudSpec.power.siid, 2)
        XCTAssertEqual(MCN02CloudSpec.power.piid, 1)
        XCTAssertEqual(MCN02CloudSpec.mode.siid, 2)
        XCTAssertEqual(MCN02CloudSpec.mode.piid, 2)
        XCTAssertEqual(MCN02CloudSpec.targetTemperature.siid, 2)
        XCTAssertEqual(MCN02CloudSpec.targetTemperature.piid, 3)
        XCTAssertEqual(MCN02CloudSpec.fanLevel.siid, 3)
        XCTAssertEqual(MCN02CloudSpec.fanLevel.piid, 1)
        XCTAssertEqual(MCN02CloudSpec.verticalSwing.siid, 3)
        XCTAssertEqual(MCN02CloudSpec.verticalSwing.piid, 2)
        XCTAssertEqual(MCN02CloudSpec.electricPower.siid, 5)
        XCTAssertEqual(MCN02CloudSpec.electricPower.piid, 1)
    }

    func testMCN02ValueDomainsAndAliases() {
        XCTAssertEqual(MCN02CloudSpec.modeValues["auto"], 0)
        XCTAssertEqual(MCN02CloudSpec.modeValues["cool"], 1)
        XCTAssertEqual(MCN02CloudSpec.modeValues["dry"], 2)
        XCTAssertEqual(MCN02CloudSpec.modeValues["heat"], 3)
        XCTAssertEqual(MCN02CloudSpec.modeValues["wind"], 4)
        XCTAssertEqual(MCN02CloudSpec.fanValues["auto_fan"], 0)
        XCTAssertEqual(MCN02CloudSpec.fanValues["small_fan"], 1)
        XCTAssertEqual(MCN02CloudSpec.fanValues["medium_fan"], 2)
        XCTAssertEqual(MCN02CloudSpec.fanValues["large_fan"], 3)
        XCTAssertEqual(MCN02CloudSpec.minimumTemperature, 16)
        XCTAssertEqual(MCN02CloudSpec.maximumTemperature, 30)
        XCTAssertEqual(MCN02CloudSpec.normalizeMode("dehumidify"), "dry")
        XCTAssertEqual(MCN02CloudSpec.normalizeMode("fan"), "wind")
        XCTAssertEqual(MCN02CloudSpec.normalizeFan("auto"), "auto_fan")
        XCTAssertEqual(MCN02CloudSpec.normalizeFan("low"), "small_fan")
        XCTAssertEqual(MCN02CloudSpec.normalizeFan("medium"), "medium_fan")
        XCTAssertEqual(MCN02CloudSpec.normalizeFan("high"), "large_fan")
        XCTAssertNil(MCN02CloudSpec.normalizeMode("invalid"))
        XCTAssertNil(MCN02CloudSpec.normalizeFan("turbo"))
    }
}
