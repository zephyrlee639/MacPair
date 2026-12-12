import AppKit
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let store: FleetStore = {
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "--data-dir"), args.indices.contains(index + 1) {
            return FleetStore(root: URL(fileURLWithPath: args[index + 1], isDirectory: true))
        }
        return FleetStore()
    }()
    let jobs = JobStore()
    private var item: NSStatusItem?
    private let popover = NSPopover()
    func applicationDidFinishLaunching(_ notification: Notification) {
        store.start()
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "point.3.connected.trianglepath.dotted", accessibilityDescription: "MacPair")
        status.button?.target = self; status.button?.action = #selector(toggle)
        item = status
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: FleetPopover().environmentObject(store))
    }
    @objc func toggle() {
        guard let button = item?.button else { return }
        if popover.isShown { popover.performClose(nil) } else { popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard jobs.active else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "构建任务仍在运行"
        alert.informativeText = "退出会停止本机监控，但远端构建会继续（最长 30 分钟）。如需停止构建，请返回任务页取消并等待确认。"
        alert.addButton(withTitle: "返回任务")
        alert.addButton(withTitle: "退出，远端继续")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) { store.shutdown() }
}
@main struct MacPairApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        Window("MacPair", id: "fleet") {
            FleetView(jobs: delegate.jobs).environmentObject(delegate.store)
        }.defaultSize(width: 1160, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) { Button("重新连接所有设备") { delegate.store.reconnect() }.keyboardShortcut("r", modifiers: [.command, .shift]) }
        }
    }
}

struct FleetPopover: View {
    @EnvironmentObject var store: FleetStore
    @Environment(\.openWindow) var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Label("MacPair", systemImage: "point.3.connected.trianglepath.dotted").font(.headline); Spacer(); Text("\(store.onlineCount) 台在线").font(.caption).foregroundStyle(.secondary) }
            ScrollView {
                VStack(spacing: 12) {
                    row(FleetStore.localID, name: "这台 Mac")
                    ForEach(store.config.devices) { row($0.id, name: $0.name) }
                }
            }.frame(maxHeight: 320)
            Divider()
            HStack {
                Button("打开设备网络") { openWindow(id: "fleet"); NSApp.activate(ignoringOtherApps: true) }
                Spacer()
                Button { store.reconnect() } label: { Image(systemName: "arrow.clockwise") }.help("重连")
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.help("退出")
            }.buttonStyle(.borderless)
        }.padding(20).frame(width: 340)
    }
    func row(_ id: UUID, name: String) -> some View {
        HStack {
            Circle().fill(store.isOnline(id) ? Color.green : .secondary).frame(width: 7, height: 7)
            Text(name).lineLimit(1); Spacer()
            if let reading = store.reading(id) { Text("CPU \(pct(reading.sample.cpu))").monospacedDigit().foregroundStyle(.secondary) }
            else { Text("离线").foregroundStyle(.secondary) }
        }.font(.callout)
    }
}
