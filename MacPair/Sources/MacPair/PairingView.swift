import SwiftUI
import PairCore

struct PairingView: View {
    @EnvironmentObject var store: FleetStore
    @Environment(\.dismiss) var dismiss
    @StateObject private var discovery = Discovery()
    @State var device: Device
    @State private var confirmed = false
    @State private var showAdvanced = false
    @State private var error = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                BrandMark(size: 42)
                VStack(alignment: .leading, spacing: 3) { Text("连接一台 Mac").font(.title2.bold()); Text("找到设备、核对身份，剩下的交给 MacPair。").foregroundStyle(.secondary) }
                Spacer(); Button("完成") { dismiss() }.keyboardShortcut(.cancelAction).disabled(store.pairing)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Surface {
                        VStack(alignment: .leading, spacing: 14) {
                            Label("1  选择设备", systemImage: "desktopcomputer").font(.headline)
                            Text("在目标 Mac 打开：系统设置 → 通用 → 共享 → 远程登录，并允许你的账户访问。").font(.callout).foregroundStyle(.secondary)
                            if !discovery.found.isEmpty {
                                ScrollView(.horizontal) {
                                    HStack {
                                        ForEach(discovery.found) { found in
                                            Button { device.name = found.name; device.host = found.host; device.port = found.port; resetScan() } label: { Label(found.name, systemImage: "wifi") }
                                        }
                                    }
                                }
                            } else { Text("正在查找附近开启远程登录的 Mac… 也可以直接填写地址。").font(.caption).foregroundStyle(.secondary) }
                            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                                GridRow { Text("设备名称"); TextField("例如：工作室 Mac mini", text: $device.name) }
                                GridRow { Text("地址"); TextField("studio.local 或 IP 地址", text: $device.host).onChange(of: device.host) { _, _ in resetScan() } }
                                GridRow { Text("账户"); TextField("目标 Mac 的账户短名称", text: $device.user).onChange(of: device.user) { _, _ in resetScan() } }
                            }.textFieldStyle(.roundedBorder)
                            DisclosureGroup("连接方式与编译资源", isExpanded: $showAdvanced) {
                                VStack(alignment: .leading, spacing: 12) {
                                    Picker("经由设备", selection: $device.jumpID) {
                                        Text("直接连接").tag(UUID?.none)
                                        ForEach(store.config.devices.filter { $0.id != device.id }) { Text($0.name).tag(Optional($0.id)) }
                                    }.onChange(of: device.jumpID) { _, _ in resetScan() }
                                    Text("中转设备需要先配对成功。所有中转都从当前 Mac 发起，不向中转设备复制私钥。").font(.caption).foregroundStyle(.secondary)
                                    Stepper("SSH 端口：\(device.port)", value: $device.port, in: 1...65535).onChange(of: device.port) { _, _ in resetScan() }
                                    Stepper("每个构建任务最多 \(device.jobs) 个编译并发", value: $device.jobs, in: 1...64)
                                    Toggle("启用设备", isOn: $device.enabled)
                                }.padding(.top, 10)
                            }.font(.callout)
                        }
                    }
                    Surface {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Label("2  核对身份", systemImage: "checkmark.shield").font(.headline)
                                Spacer()
                                Button(store.pairing ? "检查中…" : "检查连接") { Task { await store.inspectHost(device) } }
                                    .disabled(store.pairing || device.validationError != nil || store.demo)
                            }
                            Text("在目标 Mac 的终端运行下面的只读命令，确认 SHA256 指纹与这里一致。").font(.callout).foregroundStyle(.secondary)
                            Text("for f in /etc/ssh/ssh_host_*_key.pub; do ssh-keygen -lf \"$f\" -E sha256; done")
                                .font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                            if !store.fingerprint.isEmpty {
                                Text(store.fingerprint).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                                Toggle("我已在目标 Mac 核对主机指纹", isOn: $confirmed)
                            }
                        }
                    }
                    Surface {
                        VStack(alignment: .leading, spacing: 13) {
                            Label("3  一键配置", systemImage: "sparkles").font(.headline)
                            Text("自动配置专用 SSH 公钥并安装原生采集器。首次授权在系统终端完成，MacPair 不读取或保存登录密码；无需安装 Python，无需管理员权限。").font(.callout).foregroundStyle(.secondary)
                            HStack {
                                Button("信任并一键配置") { Task { await store.configure(device) } }.buttonStyle(.borderedProminent)
                                    .disabled(!confirmed || store.scannedKeys.isEmpty || store.pairing || store.demo)
                                if store.isOnline(device.id) { Label("已收到实时数据", systemImage: "checkmark.circle.fill").foregroundStyle(mint) }
                            }
                            if !store.pairingLog.isEmpty { Text(store.pairingLog).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
                        }
                    }
                    if let validation = device.validationError { Text(validation).font(.caption).foregroundStyle(.orange) }
                    if !error.isEmpty { Text(error).foregroundStyle(.red) }
                }
            }
            HStack {
                Text("仅保存配置也可稍后完成配对。").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("保存配置") { do { try store.save(device); dismiss() } catch { self.error = error.localizedDescription } }
                    .disabled(device.validationError != nil || store.demo)
            }
        }.padding(26).frame(width: 660, height: 780)
            .onAppear { resetScan(); discovery.start() }.onDisappear { discovery.stop() }
            .interactiveDismissDisabled(store.pairing)
    }
    private func resetScan() { confirmed = false; store.scannedKeys = ""; store.fingerprint = ""; store.pairingLog = "" }
}

struct WelcomeView: View {
    @EnvironmentObject var store: FleetStore
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            BrandMark(size: 96)
            VStack(alignment: .leading, spacing: 10) {
                Text("让每一台 Mac，\n都成为你的好搭档。").font(.system(size: 34, weight: .bold, design: .rounded))
                Text("从两台到整个工作室。一个清晰的设备网络，\n一起监控、连接和分担构建任务。").font(.title3).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 18) {
                feature("1", "添加你的 Mac", "自动发现附近设备，也支持主机名和 IP。")
                feature("2", "完成一次安全配对", "核对身份、登录授权，自动安装采集器。")
                feature("3", "开始协作", "实时查看资源，将独立构建任务分发给多台 Mac。")
            }
            HStack { Pill(title: "Apple Silicon + Intel"); Pill(title: "macOS 14+", color: mint); Pill(title: "无云端账户", color: .secondary) }
            Button("开始使用") { store.finishWelcome() }.buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
        }.padding(44).frame(width: 590)
    }
    func feature(_ n: String, _ title: String, _ text: String) -> some View {
        HStack(spacing: 15) {
            Text(n).font(.headline).foregroundStyle(ocean).frame(width: 34, height: 34).background(ocean.opacity(0.08), in: Circle())
            VStack(alignment: .leading, spacing: 3) { Text(title).font(.headline); Text(text).font(.callout).foregroundStyle(.secondary) }
        }
    }
}
