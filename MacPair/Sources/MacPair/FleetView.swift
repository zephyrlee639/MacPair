import AppKit
import SwiftUI
import Charts
import PairCore

enum FleetPage: String, CaseIterable {
    case overview = "设备网络", tasks = "协作任务", settings = "偏好设置"
    var icon: String { switch self { case .overview: return "point.3.connected.trianglepath.dotted"; case .tasks: return "square.stack.3d.up"; case .settings: return "slider.horizontal.3" } }
}
struct FleetView: View {
    @EnvironmentObject var store: FleetStore
    @ObservedObject var jobs: JobStore
    @State private var page: FleetPage = .overview
    @State private var deviceQuery = ""
    @State private var editor: Device?
    @State private var detail: Device?
    @State private var deleteCandidate: Device?
    @AppStorage("fleetAppearance") private var appearance = "system"
    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 10) { BrandMark(size: 37); VStack(alignment: .leading, spacing: 1) { Text("MacPair").font(.system(size: 19, weight: .bold)); Text("BETTER TOGETHER").font(.system(size: 7, weight: .semibold)).tracking(1.4).foregroundStyle(.secondary) } }.padding(.top, 18)
                VStack(spacing: 6) {
                    ForEach(FleetPage.allCases, id: \.self) { item in
                        Button { page = item } label: {
                            HStack(spacing: 10) { Image(systemName: item.icon).frame(width: 20); Text(item.rawValue); Spacer() }
                                .font(.system(size: 13, weight: page == item ? .semibold : .regular)).padding(.horizontal, 12).padding(.vertical, 11)
                                .foregroundStyle(page == item ? ocean : .primary)
                                .background(page == item ? ocean.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 10))
                        }.buttonStyle(.plain)
                    }
                }
                ScrollView {
                  VStack(alignment: .leading, spacing: 13) {
                    HStack { Text("我的设备").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary); Spacer(); Text("\(store.config.devices.count + 1)").font(.caption).foregroundStyle(.tertiary) }
                    sideDevice(FleetStore.localID, title: "这台 Mac", icon: "laptopcomputer")
                    ForEach(store.config.devices) { device in
                        Button { detail = device } label: { sideDevice(device.id, title: device.name, icon: "desktopcomputer") }.buttonStyle(.plain)
                    }
                    Button { addDevice() } label: { Label("添加设备", systemImage: "plus").font(.callout).foregroundStyle(ocean) }.buttonStyle(.plain).padding(.top, 4)
                  }
                }.frame(maxHeight: .infinity, alignment: .top)
                Spacer(minLength: 4)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) { Circle().fill(mint).frame(width: 6, height: 6); Text("数据留在你的设备上").font(.system(size: 10)) }
                    Text("MacPair 1.0 Preview").font(.system(size: 10)).foregroundStyle(.tertiary)
                }.foregroundStyle(.secondary).padding(.bottom, 12)
            }.padding(.horizontal, 18).frame(maxHeight: .infinity).background(Color(nsColor: .windowBackgroundColor))
                .navigationSplitViewColumnWidth(min: 195, ideal: 210, max: 245)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if store.demo { Label("演示数据 · 用于预览界面，不连接真实设备", systemImage: "eye").font(.callout).foregroundStyle(.orange) }
                    if !store.message.isEmpty {
                        HStack { Text(store.message).font(.callout).textSelection(.enabled); Spacer(); Button { store.message = "" } label: { Image(systemName: "xmark") }.buttonStyle(.plain) }
                            .padding(14).background(ocean.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                    }
                    switch page {
                    case .overview: overview
                    case .tasks: JobsView(jobs: jobs)
                    case .settings: settings
                    }
                }.padding(30).frame(maxWidth: 1400).frame(maxWidth: .infinity)
            }.background(Color(nsColor: .windowBackgroundColor).opacity(0.5))
        }
        .frame(minWidth: 920, minHeight: 650)
        .tint(ocean)
        .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { store.reconnect() } label: { Image(systemName: "arrow.clockwise") }.help("重新连接所有设备").disabled(store.demo)
                Button { addDevice() } label: { Label("添加设备", systemImage: "plus") }.disabled(store.demo)
            }
        }
        .sheet(isPresented: $store.showWelcome) { WelcomeView().environmentObject(store) }
        .sheet(item: $editor) { device in PairingView(device: device).environmentObject(store) }
        .sheet(item: $detail) { device in DeviceDetail(device: device, edit: { detail = nil; DispatchQueue.main.asyncAfter(deadline: .now()+0.2) { editor = device } }).environmentObject(store) }
        .alert("移除设备？", isPresented: Binding(get: { deleteCandidate != nil }, set: { if !$0 { deleteCandidate = nil } })) {
            Button("取消", role: .cancel) { deleteCandidate = nil }
            Button("移除", role: .destructive) { if let device = deleteCandidate { store.remove(device) }; deleteCandidate = nil }
        } message: { Text("仅移除本机的设备记录。目标 Mac 上的采集器和已授权公钥不会自动删除；撤销步骤见使用指南。") }
    }
    private func addDevice() { editor = Device(name: "", host: "", user: "") }
    private func sideDevice(_ id: UUID, title: String, icon: String) -> some View {
        HStack(spacing: 8) { Image(systemName: icon).foregroundStyle(.secondary).frame(width: 18); Text(title).font(.system(size: 12)).lineLimit(1); Spacer(); Circle().fill(store.isOnline(id) ? mint : Color.secondary.opacity(0.35)).frame(width: 5, height: 5) }
    }
    private var overview: some View {
        VStack(alignment: .leading, spacing: 23) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("你的 Mac，一起工作。").font(.system(size: 29, weight: .bold))
                    Text("连接每一份算力，让设备协作更简单。").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 6) { Circle().fill(store.paused ? Color.orange : mint).frame(width: 6, height: 6); Text(store.paused ? "监控已暂停" : "实时监控").font(.caption) }.foregroundStyle(.secondary).padding(.top, 10)
            }
            HStack(spacing: 16) {
                stat("已连接设备", value: "\(store.onlineCount + (store.isOnline(FleetStore.localID) ? 1 : 0))", suffix: "/ \(store.config.devices.count+1)", icon: "desktopcomputer", color: ocean)
                stat("在线逻辑核心", value: "\(onlineCores)", suffix: "核心", icon: "cpu", color: mint)
                stat("协作任务", value: "\(jobs.activeCount)", suffix: "进行中", icon: "square.stack.3d.up", color: .indigo)
            }
            DisclosureGroup {
                topology.padding(.top, 12)
            } label: {
                Label("连接地图 · 直连与多级中转", systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            }.padding(14).background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 12))
            HStack {
                Text("设备一览").font(.headline)
                Text("\(store.config.devices.count + 1) 台设备").font(.caption).foregroundStyle(.secondary)
                Spacer()
                TextField("搜索设备", text: $deviceQuery).textFieldStyle(.roundedBorder).frame(maxWidth: 180)
                Text("最多 4 路并行采样 · 离线自动重连").font(.caption).foregroundStyle(.tertiary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 310), spacing: 18)], spacing: 18) {
                DeviceCard(id: FleetStore.localID, title: "这台 Mac", subtitle: "控制端", local: true).environmentObject(store)
                ForEach(filteredDevices) { device in
                    DeviceCard(id: device.id, title: device.name, subtitle: routeTitle(device), local: false).environmentObject(store)
                        .onTapGesture { detail = device }
                        .contextMenu {
                            Button("设备详情") { detail = device }
                            Button("配置连接") { editor = device }
                            Button("移除设备", role: .destructive) { deleteCandidate = device }
                        }
                }
            }
            if store.config.devices.isEmpty {
                Surface {
                    HStack(spacing: 20) {
                        Image(systemName: "plus.square.on.square").font(.system(size: 32, weight: .light)).foregroundStyle(ocean)
                        VStack(alignment: .leading, spacing: 6) { Text("下一台 Mac，就是新的可能。").font(.headline); Text("MacBook、Mac mini、iMac 或 Mac Studio，添加设备即可开始配对。支持直连和 SSH 多级中转。").font(.callout).foregroundStyle(.secondary) }
                        Spacer(); Button("添加第一台设备") { addDevice() }.buttonStyle(.borderedProminent)
                    }
                }
            }
        }
    }
    private var filteredDevices: [Device] {
        let query = deviceQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? store.config.devices : store.config.devices.filter { $0.name.localizedCaseInsensitiveContains(query) || $0.host.localizedCaseInsensitiveContains(query) }
    }
    private var onlineCores: Int { ([FleetStore.localID] + store.config.devices.map(\.id)).reduce(0) { $0 + (store.reading($1)?.sample.cores ?? 0) } }
    private func routeTitle(_ device: Device) -> String { device.jumpID.map { "经由 " + store.name($0) } ?? "直接连接" }
    private func stat(_ title: String, value: String, suffix: String, icon: String, color: Color) -> some View {
        Surface {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(title).font(.system(size: 12)).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) { Text(value).font(.system(size: 31, weight: .semibold, design: .rounded)).monospacedDigit(); Text(suffix).font(.caption).foregroundStyle(.secondary) }
                }; Spacer(); Image(systemName: icon).font(.system(size: 17)).foregroundStyle(color).padding(10).background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 11))
            }
        }
    }
    private var topology: some View {
        Surface {
            VStack(alignment: .leading, spacing: 19) {
                HStack { Text("连接地图").font(.headline); Spacer(); Pill(title: "SSH 加密", color: mint) }
                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    HStack(spacing: 0) {
                        networkNode("这台 Mac", symbol: "laptopcomputer", online: store.isOnline(FleetStore.localID))
                        HStack(spacing: 0) { Rectangle().fill(ocean.opacity(0.3)).frame(width: 26, height: 1); Image(systemName: "arrow.right").font(.caption).foregroundStyle(ocean.opacity(0.6)); Rectangle().fill(ocean.opacity(0.3)).frame(width: 26, height: 1) }
                        if store.config.devices.isEmpty { Text("等待添加设备").font(.callout).foregroundStyle(.secondary).padding(22).background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 14)) }
                        else {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(store.config.devices) { device in
                                    HStack(spacing: 7) {
                                        ForEach(store.config.chain(for: device)) { parent in
                                            Text(parent.name).font(.caption).foregroundStyle(.secondary); Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.tertiary)
                                        }
                                        Button { detail = device } label: { networkNode(device.name, symbol: "desktopcomputer", online: store.isOnline(device.id)) }.buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }.frame(maxHeight: 230)
                Text("实线表示已配置的 SSH 路径；在线状态取决于实时采样。中转是网络路径，构建任务仍在指定的目标设备上运行。").font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }
    private func networkNode(_ name: String, symbol: String, online: Bool) -> some View {
        HStack(spacing: 10) { Image(systemName: symbol).font(.system(size: 21, weight: .light)).foregroundStyle(ocean); VStack(alignment: .leading, spacing: 4) { Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1); HStack(spacing: 4) { Circle().fill(online ? mint : .secondary).frame(width: 4, height: 4); Text(online ? "在线" : "待连接").font(.system(size: 9)).foregroundStyle(.secondary) } } }.padding(.horizontal, 17).padding(.vertical, 12).background(ocean.opacity(0.035), in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(ocean.opacity(0.13), lineWidth: 1))
    }
    private var settings: some View {
        VStack(alignment: .leading, spacing: 23) {
            Text("顺手，也安心。").font(.system(size: 29, weight: .bold))
            Text("你的设备，你来掌控。").foregroundStyle(.secondary)
            Surface {
                VStack(alignment: .leading, spacing: 18) {
                    Label("日常使用", systemImage: "slider.horizontal.3").font(.headline)
                    Picker("外观", selection: $appearance) { Text("跟随系统").tag("system"); Text("浅色").tag("light"); Text("深色").tag("dark") }.pickerStyle(.segmented).frame(maxWidth: 420)
                    Toggle("暂停实时监控", isOn: $store.paused)
                    Text("关闭主窗口后仍可从菜单栏查看。退出 App 才会停止监控。远端采集器按需运行，不安装常驻服务。").font(.callout).foregroundStyle(.secondary)
                    Button("重新查看上手指南") { store.showWelcome = true }
                }
            }
            Surface {
                VStack(alignment: .leading, spacing: 16) {
                    Label("配置迁移", systemImage: "square.and.arrow.up.on.square").font(.headline)
                    Text("配置包含设备名称、地址、端口和中转关系。新控制端仍需逐台核对指纹并授权，不会导出任何 SSH 私钥。").font(.callout).foregroundStyle(.secondary)
                    HStack { Button("导出设备配置") { store.exportConfig() }; Button("导入配置") { store.importConfig() }.disabled(store.demo); Button("打开本地数据目录") { NSWorkspace.shared.open(store.root) } }
                }
            }
            Surface {
                VStack(alignment: .leading, spacing: 14) {
                    Label("兼容性与隐私", systemImage: "checkmark.shield").font(.headline)
                    Text("macOS 14 及更新版本 · Apple Silicon / Intel\n无需云端账户，不上传监控数据。不同机型的传感器各有差异，无法读取的指标显示为 —。编译核心数不是性能倍数，也不代表算力被合并。")
                        .font(.callout).foregroundStyle(.secondary)
                    Text("预览版尚未公证。使用源码或检查发布包后运行；正式对外分发前需 Developer ID 签名与 Apple 公证。").font(.caption).foregroundStyle(.secondary)
                    Button("阅读使用指南") { if let url = Bundle.main.url(forResource: "UserGuide", withExtension: "md") { NSWorkspace.shared.open(url) } }
                }
            }
        }
    }
}

struct DeviceCard: View {
    @EnvironmentObject var store: FleetStore
    let id: UUID
    let title: String
    let subtitle: String
    let local: Bool
    private var reading: Reading? { store.reading(id) }
    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    Image(systemName: local ? "laptopcomputer" : "desktopcomputer").font(.system(size: 26, weight: .light)).foregroundStyle(local ? ocean : mint).frame(width: 44, height: 44).background((local ? ocean : mint).opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 4) { Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1); Text(reading?.sample.chip ?? subtitle).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1) }
                    Spacer(minLength: 2); Circle().fill(reading != nil ? mint : Color.secondary.opacity(0.35)).frame(width: 7, height: 7)
                }
                if let reading {
                    HStack(alignment: .firstTextBaseline, spacing: 5) { Text(pct(reading.sample.cpu)).font(.system(size: 34, weight: .medium, design: .rounded)).monospacedDigit(); Text("CPU").font(.caption).foregroundStyle(.secondary); Spacer(); Text("\(reading.sample.cores) 核心").font(.caption).foregroundStyle(.secondary) }
                    Chart(store.trends[id] ?? []) { point in
                        if let cpu = point.cpu { AreaMark(x: .value("时间", point.date), y: .value("CPU", cpu)).foregroundStyle(LinearGradient(colors: [(local ? ocean : mint).opacity(0.17), .clear], startPoint: .top, endPoint: .bottom)); LineMark(x: .value("时间", point.date), y: .value("CPU", cpu)).foregroundStyle(local ? ocean : mint).lineStyle(StrokeStyle(lineWidth: 1.6)) }
                    }.chartYScale(domain: 0...100).chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 47).accessibilityLabel("最近五分钟 CPU 趋势")
                    VStack(spacing: 11) {
                        meter("内存", label: "\(gb(reading.sample.memoryUsed)) / \(gb(reading.sample.memoryTotal))", ratio: reading.sample.memoryTotal > 0 ? reading.sample.memoryUsed / reading.sample.memoryTotal : 0)
                        HStack { Text("磁盘可用"); Spacer(); Text(gb(reading.sample.diskFree)).monospacedDigit() }.font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Divider()
                    HStack {
                        Label(reading.sample.thermal, systemImage: "thermometer.medium").lineLimit(1)
                        Spacer()
                        if let battery = reading.sample.battery { Label(pct(battery), systemImage: reading.sample.acPower == true ? "battery.100percent.bolt" : "battery.75percent") }
                        else { Text("GPU \(pct(reading.sample.gpu))") }
                    }.font(.system(size: 10)).foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("等待连接").font(.system(size: 27, weight: .light)).foregroundStyle(.secondary)
                        Text(store.statuses[id] ?? (local ? "正在读取本机状态…" : "首次使用请完成配对。"))
                            .font(.callout).foregroundStyle(.secondary).lineLimit(3).frame(minHeight: 48, alignment: .topLeading)
                        Text("过期数据不会作为当前值显示。").font(.caption).foregroundStyle(.tertiary)
                    }.frame(maxWidth: .infinity, minHeight: 200, alignment: .leading)
                }
            }
        }.accessibilityElement(children: .contain).accessibilityLabel(title + (reading == nil ? "离线" : "在线"))
    }
    func meter(_ title: String, label: String, ratio: Double) -> some View {
        VStack(spacing: 6) { HStack { Text(title); Spacer(); Text(label).monospacedDigit() }.font(.system(size: 11)).foregroundStyle(.secondary); GeometryReader { proxy in ZStack(alignment: .leading) { Capsule().fill(Color.primary.opacity(0.04)); Capsule().fill(local ? ocean.opacity(0.6) : mint.opacity(0.6)).frame(width: proxy.size.width * min(1, max(0, ratio))) } }.frame(height: 4) }
    }
}

struct DeviceDetail: View {
    @EnvironmentObject var store: FleetStore
    @Environment(\.dismiss) var dismiss
    let device: Device
    let edit: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack { Text(device.name).font(.title.bold()); Spacer(); Button("完成") { dismiss() } }
            DeviceCard(id: device.id, title: device.name, subtitle: device.host, local: false)
            Grid(alignment: .leading, horizontalSpacing: 25, verticalSpacing: 10) {
                GridRow { Text("地址").foregroundStyle(.secondary); Text("\(device.user)@\(device.host):\(device.port)").textSelection(.enabled) }
                GridRow { Text("连接路径").foregroundStyle(.secondary); Text((["这台 Mac"] + store.config.chain(for: device).map(\.name) + [device.name]).joined(separator: " → ")) }
                GridRow { Text("系统").foregroundStyle(.secondary); Text(store.reading(device.id)?.sample.os ?? "—") }
                GridRow { Text("机型 / 架构").foregroundStyle(.secondary); Text(store.reading(device.id).map { $0.sample.model + " · " + $0.sample.architecture } ?? "—") }
                GridRow { Text("接口流量合计").foregroundStyle(.secondary); Text(store.reading(device.id).map { "↑ " + rate($0.sent) + "  ↓ " + rate($0.received) } ?? "—") }
            }.font(.callout)
            Text("接口合计包含其他应用和虚拟接口，不代表这条 SSH 连接的独占速度。").font(.caption).foregroundStyle(.secondary)
            HStack { Button("配置连接", action: edit).buttonStyle(.borderedProminent); Button("重试连接") { store.reconnect() }; Spacer() }
        }.padding(28).frame(width: 540)
    }
}
