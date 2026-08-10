import AppKit
import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.menuBarTitle)
                .font(.headline)
            Text(model.notice)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Divider()

            Button("刷新云端状态") {
                model.refresh()
            }
            .disabled(model.isBusy)

            Button("打开米家控制面板") {
                (NSApp.delegate as? AppDelegate)?.showMainWindow()
            }

            Divider()

            Button("退出") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(12)
        .frame(width: 270)
    }
}
