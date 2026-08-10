import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var mainWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let hostingController = NSHostingController(
            rootView: ContentView()
                .environmentObject(AppModel.shared)
        )
        let window = NSWindow(contentViewController: hostingController)
        window.title = "米家本地控制"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = false
        window.toolbarStyle = .unifiedCompact
        window.appearance = NSAppearance(named: .aqua)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 1_120, height: 720)
        window.setContentSize(NSSize(width: 1_360, height: 860))
        mainWindow = window
        showMainWindow()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        showMainWindow()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.scheme == "mijialocal" && $0.host == "togglePower" }) else {
            return
        }
        showMainWindow()
        DispatchQueue.main.async {
            AppModel.shared.togglePower()
        }
    }

    func showMainWindow() {
        guard let window = mainWindow else { return }
        let targetScreen = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main
        if let targetScreen {
            let visibleFrame = targetScreen.visibleFrame
            if !visibleFrame.intersects(window.frame) || window.screen !== targetScreen {
                let size = window.frame.size
                let origin = NSPoint(
                    x: visibleFrame.midX - size.width / 2,
                    y: visibleFrame.midY - size.height / 2
                )
                window.setFrameOrigin(origin)
            }
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main
struct MijiaLocalApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environmentObject(AppModel.shared)
        } label: {
            Label(AppModel.shared.menuBarTitle, systemImage: "powerplug.fill")
        }
    }
}
