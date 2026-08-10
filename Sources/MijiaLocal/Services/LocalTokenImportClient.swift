import Foundation
import Darwin

struct LocalTokenCandidate: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let model: String
    let ip: String
    let token: String
    let mac: String

    var displayName: String {
        if !name.isEmpty { return name }
        if !model.isEmpty { return model }
        return "米家设备"
    }
}

enum LocalTokenImportError: LocalizedError {
    case bridgeMissing
    case invalidResponse
    case noUsableTokens
    case parserFailed
    case timedOut

    var errorDescription: String? {
        switch self {
        case .bridgeMissing:
            return "本地 token 导入组件未找到，请重新安装最新版本。"
        case .invalidResponse:
            return "备份解析返回的数据无法识别。"
        case .noUsableTokens:
            return "文件中没有找到同时包含有效 token 和局域网 IP 的米家设备。"
        case .parserFailed:
            return "备份无法解析；如果是加密 Android 备份，请填写备份密码后重试。"
        case .timedOut:
            return "备份解析超时；请确认文件是完整的米家备份，或改用导出的 miio2.db 重试。"
        }
    }
}

struct LocalTokenImportClient: Sendable {
    private struct Response: Decodable {
        struct Device: Decodable {
            let name: String
            let model: String
            let ip: String
            let token: String
            let mac: String
        }

        let ok: Bool
        let devices: [Device]?
    }

    func read(from fileURL: URL, password: String = "") throws -> [LocalTokenCandidate] {
        guard let bridge = bridgeURL() else {
            throw LocalTokenImportError.bridgeMissing
        }

        let input: [String: String] = [
            "path": fileURL.path,
            "password": password
        ]
        let inputData = try JSONSerialization.data(withJSONObject: input)
        let process = Process()
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        process.executableURL = bridge
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            throw LocalTokenImportError.bridgeMissing
        }

        inputPipe.fileHandleForWriting.write(inputData)
        inputPipe.fileHandleForWriting.closeFile()

        let exited = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
            process.waitUntilExit()
            exited.signal()
        }
        guard exited.wait(timeout: .now() + 90) == .success else {
            process.terminate()
            if exited.wait(timeout: .now() + 1) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
            }
            throw LocalTokenImportError.timedOut
        }

        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        guard process.terminationStatus == 0,
              let response = try? JSONDecoder().decode(Response.self, from: outputData),
              response.ok else {
            throw LocalTokenImportError.parserFailed
        }

        let candidates = (response.devices ?? []).filter { device in
            !device.ip.isEmpty && device.ip != "0.0.0.0" && MiioToken.isUsable(device.token)
        }.map { device in
            LocalTokenCandidate(
                name: device.name,
                model: device.model,
                ip: device.ip,
                token: device.token,
                mac: device.mac
            )
        }
        guard !candidates.isEmpty else {
            throw LocalTokenImportError.noUsableTokens
        }
        return candidates
    }

    private func bridgeURL() -> URL? {
        let candidates = [
            Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/miio-runtime/mihome-token-run"),
            URL(fileURLWithPath: "/Applications/MijiaLocal.app/Contents/Resources/miio-runtime/mihome-token-run")
        ]
        return candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) })
    }
}
