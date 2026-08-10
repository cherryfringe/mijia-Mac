import Foundation

/// Parses the JSON emitted by python-miio's status commands.
///
/// Most integrations emit a dictionary, while the MCN02 air-conditioner
/// companion exposes its `get_prop` result as an array:
/// [power, mode, target temperature, fan level, swing, load power].
struct MiioStatusParser {
    static func parse(_ text: String, powerKeys: [String]) -> DeviceStatus {
        guard let object = jsonObject(from: text) else {
            return emptyStatus(raw: text)
        }

        if let dictionary = object as? [String: Any] {
            return parseDictionary(dictionary, powerKeys: powerKeys, raw: text)
        }

        if let values = object as? [Any] {
            return parseArray(values, raw: text)
        }

        return emptyStatus(raw: text)
    }

    private static func parseDictionary(
        _ dictionary: [String: Any],
        powerKeys: [String],
        raw: String
    ) -> DeviceStatus {
        func value(for keys: [String]) -> Any? {
            for key in keys where dictionary[key] != nil {
                return dictionary[key]
            }
            return nil
        }

        if let classicAC = classicAirConditionerValues(from: dictionary) {
            return DeviceStatus(
                model: stringValue(value(for: ["model", "model_name"])) ?? classicAC.model,
                power: boolValue(value(for: powerKeys))
                    ?? classicAC.power
                    ?? boolValue(value(for: ["is_on", "power", "on"])),
                mode: classicAC.mode ?? stringValue(value(for: ["mode", "mode_name"])),
                temperature: classicAC.temperature ?? doubleValue(value(for: ["temperature", "temp"])),
                humidity: doubleValue(value(for: ["humidity", "relative_humidity"])),
                filterRemaining: doubleValue(value(for: ["filter_remaining", "filter_life", "filter_life_remaining"]))
                    .map(Int.init),
                updatedAt: Date(),
                error: nil,
                raw: raw.trimmingCharacters(in: .whitespacesAndNewlines),
                fanSpeed: classicAC.fanSpeed,
                swing: classicAC.swing,
                loadPower: classicAC.loadPower,
                scene: nil,
                airConditionPower: classicAC.power,
                led: classicAC.led
            )
        }

        let currentState = stringValue(value(for: ["current_state", "play_state", "state"]))
        let playing: Bool?
        if let currentState {
            playing = ["playing", "play", "playing_playback"].contains(currentState.lowercased())
        } else {
            playing = boolValue(value(for: ["playing", "is_playing"]))
        }

        return DeviceStatus(
            model: stringValue(value(for: ["model", "model_name"])),
            power: boolValue(value(for: powerKeys + ["is_on", "power", "on"])),
            mode: stringValue(value(for: ["mode", "mode_name"])),
            temperature: doubleValue(value(for: ["temperature", "temp", "tar_temp", "target_temperature"])),
            humidity: doubleValue(value(for: ["humidity", "relative_humidity"])),
            filterRemaining: doubleValue(value(for: ["filter_remaining", "filter_life", "filter_life_remaining"]))
                .map(Int.init),
            updatedAt: Date(),
            error: nil,
            raw: raw.trimmingCharacters(in: .whitespacesAndNewlines),
            fanSpeed: stringValue(value(for: ["fan_speed", "fan_level", "fan"])),
            swing: stringValue(value(for: ["swing", "ver_swing", "swing_mode", "vertical_swing"])),
            loadPower: doubleValue(value(for: ["load_power", "power_load", "power_consumption"])),
            brightness: doubleValue(value(for: ["bright", "brightness"])),
            colorTemperature: doubleValue(value(for: ["ct", "cct", "color_temperature"])),
            rgb: stringValue(value(for: ["rgb", "color"])),
            volume: doubleValue(value(for: ["volume", "vol"])),
            playing: playing,
            trackTitle: stringValue(value(for: ["track_title", "title"])),
            scene: intValue(value(for: ["scene", "snm", "scene_num"])),
            ambientLight: boolValue(value(for: ["ambient", "ambstatus", "ambient_light"])),
            ambientBrightness: doubleValue(value(for: ["ambient_brightness", "ambvalue"])),
            eyeCare: boolValue(value(for: ["eyecare", "eye_care"])),
            motionDetection: boolValue(value(for: ["motion_detection", "flm"])),
            childLock: boolValue(value(for: ["child_lock", "chl"])),
            smartNightLight: boolValue(value(for: ["smart_night_light", "bl", "bls"])),
            automaticColorTemperature: boolValue(value(for: ["automatic_color_temperature", "ac"]))
        )
    }

    private static func parseArray(_ values: [Any], raw: String) -> DeviceStatus {
        // MCN02's python-miio integration returns:
        // [power, mode, target_temperature, fan_level, swing_mode, load_power]
        DeviceStatus(
            model: nil,
            power: boolValue(value(at: 0, in: values)),
            mode: stringValue(value(at: 1, in: values)),
            temperature: doubleValue(value(at: 2, in: values)),
            humidity: nil,
            filterRemaining: nil,
            updatedAt: Date(),
            error: nil,
            raw: raw.trimmingCharacters(in: .whitespacesAndNewlines),
            fanSpeed: stringValue(value(at: 3, in: values)),
            swing: stringValue(value(at: 4, in: values)),
            loadPower: doubleValue(value(at: 5, in: values)),
            scene: nil
        )
    }

    private struct ClassicAirConditionerValues {
        let model: String?
        let power: Bool?
        let mode: String?
        let temperature: Double?
        let fanSpeed: String?
        let swing: String?
        let loadPower: Double?
        let led: Bool?
    }

    private static func classicAirConditionerValues(
        from dictionary: [String: Any]
    ) -> ClassicAirConditionerValues? {
        guard let rawState = dictionary["model_and_state"] as? [Any],
              rawState.count >= 2,
              let state = stringValue(rawState[1]),
              state.count >= 8 else {
            return nil
        }

        let characters = Array(state)
        let power = characters.indices.contains(2)
            ? characters[2] == "1"
            : nil
        let mode: String?
        if characters.indices.contains(3), let value = Int(String(characters[3])) {
            mode = ["heat", "cool", "auto", "dry", "wind"].indices.contains(value)
                ? ["heat", "cool", "auto", "dry", "wind"][value]
                : String(characters[3])
        } else {
            mode = nil
        }
        let fanSpeed: String?
        if characters.indices.contains(4), let value = Int(String(characters[4])) {
            fanSpeed = ["low", "medium", "high", "auto"].indices.contains(value)
                ? ["low", "medium", "high", "auto"][value]
                : String(characters[4])
        } else {
            fanSpeed = nil
        }
        let swing = characters.indices.contains(5) ? String(characters[5]) : nil
        let led: Bool?
        if characters.indices.contains(8) {
            switch characters[8] {
            case "0": led = true
            case "A", "a": led = false
            default: led = nil
            }
        } else {
            led = nil
        }
        let temperature = state.count >= 8
            ? Double(Int(String(state.dropFirst(6).prefix(2)), radix: 16) ?? 0)
            : nil
        let loadPower = rawState.count > 2 ? doubleValue(rawState[2]) : nil

        return ClassicAirConditionerValues(
            model: stringValue(rawState[0]),
            power: power,
            mode: mode,
            temperature: temperature,
            fanSpeed: fanSpeed,
            swing: swing,
            loadPower: loadPower,
            led: led
        )
    }

    private static func value(at index: Int, in values: [Any]) -> Any? {
        guard values.indices.contains(index) else { return nil }
        return values[index]
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let value = value as? String { return value }
        if let value = value as? NSNumber { return value.stringValue }
        return nil
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let value = value as? NSNumber { return value.doubleValue }
        if let value = value as? String { return Double(value) }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let value = value as? NSNumber { return value.intValue }
        if let value = value as? String { return Int(value) }
        return nil
    }

    private static func boolValue(_ value: Any?) -> Bool? {
        if let value = value as? Bool { return value }
        if let value = value as? NSNumber { return value.boolValue }
        if let value = value as? String {
            switch value.lowercased() {
            case "on", "true", "1", "active": return true
            case "off", "false", "0", "inactive": return false
            default: return nil
            }
        }
        return nil
    }

    private static func emptyStatus(raw: String) -> DeviceStatus {
        DeviceStatus(
            model: nil,
            power: nil,
            mode: nil,
            temperature: nil,
            humidity: nil,
            filterRemaining: nil,
            updatedAt: Date(),
            error: nil,
            raw: raw.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private static func jsonObject(from text: String) -> Any? {
        var candidates = [text]
        if let start = text.firstIndex(where: { $0 == "{" || $0 == "[" }),
           let end = text.lastIndex(where: { $0 == "}" || $0 == "]" }),
           start <= end {
            candidates.append(String(text[start...end]))
        }

        for candidate in candidates {
            guard let data = candidate.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) else {
                continue
            }
            return object
        }
        return nil
    }
}
