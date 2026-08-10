import AppKit
import Foundation
import SwiftUI
import WidgetKit
import AppIntents

private let widgetStateFilename = "widget-state.json"
private let widgetURL = URL(string: "mijialocal://togglePower")!

struct ToggleMijiaPowerIntent: AppIntent {
    static var title: LocalizedStringResource = "切换空调插座"
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        _ = NSWorkspace.shared.open(widgetURL)
        WidgetCenter.shared.reloadTimelines(ofKind: "MijiaLocalWidget")
        return .result()
    }
}

private struct MijiaLocalEntry: TimelineEntry {
    let date: Date
    let deviceName: String
    let subtitle: String
    let power: String
    let actionTitle: String
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> MijiaLocalEntry {
        MijiaLocalEntry(
            date: Date(),
            deviceName: "米家空调插座",
            subtitle: "等待本地桥接",
            power: "—",
            actionTitle: "打开本地面板"
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (MijiaLocalEntry) -> Void) {
        completion(readEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MijiaLocalEntry>) -> Void) {
        let entry = readEntry()
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func readEntry() -> MijiaLocalEntry {
        let state: [String: String]? = {
            guard let url = widgetStateURL() else {
                return nil
            }
            guard let data = try? Data(contentsOf: url),
                  let object = try? JSONSerialization.jsonObject(with: data),
                  let dictionary = object as? [String: String] else {
                return nil
            }
            return dictionary
        }()
        return MijiaLocalEntry(
            date: Date(),
            deviceName: state?["deviceName"] ?? "米家空调插座",
            subtitle: state?["subtitle"] ?? "请打开本地面板配置",
            power: state?["power"] ?? "—",
            actionTitle: state?["actionTitle"] ?? (state?["power"] == "开启" ? "关闭空调" : "打开空调")
        )
    }

    private func widgetStateURL() -> URL? {
        let groupIdentifier = Bundle.main.object(forInfoDictionaryKey: "MijiaAppGroupIdentifier") as? String
        if let groupIdentifier,
           !groupIdentifier.isEmpty,
           let container = FileManager.default.containerURL(
               forSecurityApplicationGroupIdentifier: groupIdentifier
           ) {
            return container.appendingPathComponent(widgetStateFilename, isDirectory: false)
        }

        guard let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            return nil
        }
        return applicationSupport
            .appendingPathComponent("MijiaLocal", isDirectory: true)
            .appendingPathComponent(widgetStateFilename, isDirectory: false)
    }
}

private struct MijiaLocalWidget: Widget {
    let kind = "MijiaLocalWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "powerplug.fill")
                        .foregroundStyle(.tint)
                    Spacer()
                    Text(entry.power)
                        .font(.caption.weight(.semibold))
                }
                Text(entry.deviceName)
                    .font(.headline)
                    .lineLimit(2)
                Text(entry.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 0)
                Button(intent: ToggleMijiaPowerIntent()) {
                    Label(entry.actionTitle, systemImage: "power")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Text("本地局域网")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .containerBackground(for: .widget) {
                Color.clear
            }
        }
        .configurationDisplayName("米家空调插座")
        .description("显示并切换米家空调插座的本地状态，不依赖手机小组件。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct MijiaLocalWidgetBundle: WidgetBundle {
    var body: some Widget {
        MijiaLocalWidget()
    }
}
