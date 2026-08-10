import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selectedID: String?
    @State private var showCloudLogin = false
    @State private var showDeviceSettings = false
    @State private var showSidebar = true
    @State private var showInspector = true

    var body: some View {
        DashboardShell(
            selectedID: $selectedID,
            showSidebar: $showSidebar,
            showInspector: $showInspector,
            openCloudLogin: { showCloudLogin = true },
            openDeviceSettings: { showDeviceSettings = true }
        )
        .frame(minWidth: 1_120, minHeight: 720)
        .background(DashboardTheme.canvas)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("米家本地控制")
                    .font(.headline)
            }
            ToolbarItem {
                Button {
                    model.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("刷新当前设备")
                .disabled(model.isBusy || model.selectedDevice == nil)
            }
            ToolbarItem {
                Button {
                    showInspector.toggle()
                } label: {
                    Image(systemName: "sidebar.right")
                }
                .help(showInspector ? "隐藏状态检查器" : "显示状态检查器")
            }
        }
        .onAppear {
            selectedID = model.selectedDeviceID ?? model.visibleDevices.first?.id
            model.selectedDeviceID = selectedID
        }
        .onChange(of: selectedID) { _, newValue in
            model.selectedDeviceID = newValue
            if newValue != nil {
                model.refresh()
            }
        }
        .onChange(of: model.selectedDeviceID) { _, newValue in
            if selectedID != newValue {
                selectedID = newValue
            }
        }
        .onChange(of: model.devices) { _, _ in
            reconcileSelection()
        }
        .sheet(isPresented: $showCloudLogin) {
            CloudLoginView()
                .environmentObject(model)
        }
        .sheet(isPresented: $showDeviceSettings) {
            DeviceConfigurationSheet()
                .environmentObject(model)
        }
    }

    private func reconcileSelection() {
        let availableIDs = model.visibleDevices.map(\.id)
        guard let firstID = availableIDs.first else {
            if selectedID != nil || model.selectedDeviceID != nil {
                selectedID = nil
                model.selectedDeviceID = nil
            }
            return
        }

        if let selectedID, availableIDs.contains(selectedID) {
            return
        }

        let replacement = model.selectedDeviceID.flatMap { id in
            availableIDs.contains(id) ? id : nil
        } ?? firstID
        if selectedID != replacement {
            selectedID = replacement
        } else if model.selectedDeviceID != replacement {
            model.selectedDeviceID = replacement
        }
    }
}
