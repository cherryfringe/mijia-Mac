import Compression
import Foundation

/// A bundled, read-only copy of the released MIoT-Spec-V2 device catalog.
///
/// The catalog contains model-to-instance mappings and individually zlib
/// compressed instance JSON payloads. Keeping each payload compressed lets the
/// app index all models without retaining the full expanded catalog in memory.
final class MIoTCatalog {
    static let shared = MIoTCatalog()

    private struct Entry {
        let model: String
        let type: String
        let version: Int
        let timestamp: Int
        let compressedSpec: Data
    }

    private let lock = NSLock()
    private var entriesByModel: [String: [Entry]]?

    private init() {}

    /// Returns the highest released MIoT instance version for a model.
    /// Returning nil means the bundled catalog is unavailable or has no entry
    /// for this model; the caller may then use the online metadata fallback.
    func spec(for model: String) throws -> CloudMIoTSpec? {
        let normalized = Self.normalize(model)
        guard !normalized.isEmpty else { return nil }
        let entries = try loadEntries()
        guard let entry = entries[normalized]?.first else { return nil }
        let data = try Self.decompress(entry.compressedSpec)
        return try CloudMIoTSpec.parse(data: data)
    }

    /// Test hook for a small in-memory catalog fixture. Production code uses
    /// the bundled resource through spec(for:).
    static func entries(fromCatalogData data: Data) throws -> [String: [String]] {
        let entries = try parseEntries(fromCatalogData: data)
        return entries.reduce(into: [String: [String]]()) { result, item in
            result[item.key, default: []].append(item.value.type)
        }
    }

    static func spec(
        for model: String,
        fromCatalogData data: Data
    ) throws -> CloudMIoTSpec? {
        let normalized = normalize(model)
        let entries = try parseEntries(fromCatalogData: data)
            .filter { $0.key == normalized }
            .map(\.value)
            .sorted {
                if $0.version != $1.version {
                    return $0.version > $1.version
                }
                if $0.timestamp != $1.timestamp {
                    return $0.timestamp > $1.timestamp
                }
                return $0.type > $1.type
            }
        guard let entry = entries.first else { return nil }
        return try CloudMIoTSpec.parse(data: decompress(entry.compressedSpec))
    }

    private func loadEntries() throws -> [String: [Entry]] {
        lock.lock()
        defer { lock.unlock() }
        if let entriesByModel {
            return entriesByModel
        }

        guard let data = Self.bundledCatalogData() else {
            entriesByModel = [:]
            return [:]
        }

        let entries = try Self.parseEntries(fromCatalogData: data).reduce(
            into: [String: [Entry]]()
        ) { result, item in
            result[item.key, default: []].append(item.value)
        }
        entriesByModel = entries.mapValues { values in
            values.sorted {
                if $0.version != $1.version {
                    return $0.version > $1.version
                }
                if $0.timestamp != $1.timestamp {
                    return $0.timestamp > $1.timestamp
                }
                return $0.type > $1.type
            }
        }
        return entriesByModel ?? [:]
    }

    private static func bundledCatalogData() -> Data? {
        let candidates = [
            Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/miot-catalog.json.zlib"),
            Bundle.main.bundleURL.appendingPathComponent("miot-catalog.json.zlib"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/miot-catalog.json.zlib")
        ]
        return candidates.lazy.compactMap { try? Data(contentsOf: $0) }.first
    }

    private static func parseEntries(
        fromCatalogData data: Data
    ) throws -> [(key: String, value: Entry)] {
        let expanded = try decompress(data)
        guard let root = try JSONSerialization.jsonObject(with: expanded) as? [String: Any],
              let rawInstances = root["instances"] as? [[String: Any]] else {
            throw CloudMIoTCatalogError.invalidCatalog
        }

        return rawInstances.compactMap { raw in
            guard let model = raw["model"] as? String,
                  let type = raw["type"] as? String,
                  let payload = raw["payload"] as? String,
                  let compressedSpec = Data(base64Encoded: payload) else {
                return nil
            }
            let normalized = normalize(model)
            guard !normalized.isEmpty else { return nil }
            let entry = Entry(
                model: model,
                type: type,
                version: (raw["version"] as? NSNumber)?.intValue ?? 0,
                timestamp: (raw["timestamp"] as? NSNumber)?.intValue ?? 0,
                compressedSpec: compressedSpec
            )
            return (normalized, entry)
        }
    }

    private static func normalize(_ model: String) -> String {
        model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func decompress(_ data: Data) throws -> Data {
        guard !data.isEmpty else {
            throw CloudMIoTCatalogError.decompressionFailed
        }

        let source = [UInt8](data)
        var capacity = max(source.count * 4, 64 * 1024)
        for _ in 0..<10 {
            var output = [UInt8](repeating: 0, count: capacity)
            let decodedSize = output.withUnsafeMutableBufferPointer { destination in
                source.withUnsafeBufferPointer { sourceBuffer in
                    guard let sourceBaseAddress = sourceBuffer.baseAddress,
                          let destinationBaseAddress = destination.baseAddress else {
                        return 0
                    }
                    return compression_decode_buffer(
                        destinationBaseAddress,
                        capacity,
                        sourceBaseAddress,
                        source.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            guard decodedSize > 0 else {
                throw CloudMIoTCatalogError.decompressionFailed
            }
            if decodedSize < capacity {
                return Data(output.prefix(decodedSize))
            }
            capacity *= 2
        }

        throw CloudMIoTCatalogError.decompressionFailed
    }
}

enum CloudMIoTCatalogError: LocalizedError, Equatable {
    case invalidCatalog
    case decompressionFailed

    var errorDescription: String? {
        switch self {
        case .invalidCatalog:
            return "内置 MIoT 型号库格式无效。"
        case .decompressionFailed:
            return "内置 MIoT 型号库无法解压。"
        }
    }
}
