import AppKit
import SwiftUI
import PairCore

struct JobsView: View {
    @EnvironmentObject var store: FleetStore
    @ObservedObject var jobs: JobStore
    @State private var repo = ""
    @State private var kind: BuildKind = .swift
    @State private var project = ""
    @State private var scheme = ""
    @State private var selected: Set<UUID> = []
    @State private var log: BuildRun?
    var body: some View {
        VStack(alignment: .leading, spacing: 23) {
            Text("把任务，交给合适的 Mac。").font(.system(size: 29, weight: .bold))
            Text("同一份已提交源码，在多台设备上独立构建。最多两台同时执行，其余自动排队。").font(.callout).foregroundStyle(.secondary)
            Surface {
                VStack(alignment: .leading, spacing: 17) {
                    Text("新建构建任务").font(.headline)
                    HStack { TextField("选择本地 Git 仓库根目录", text: $repo).textFieldStyle(.roundedBorder); Button("选择…") { let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; if p.runModal() == .OK { repo = p.url?.path ?? "" } } }
                    Picker("任务类型", selection: $kind) { ForEach(BuildKind.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                    if kind != .swift {
                        HStack { TextField("项目相对路径，例如 App.xcodeproj", text: $project); TextField("共享 Scheme", text: $scheme) }.textFieldStyle(.roundedBorder)
                    }
                    Text("选择执行设备").font(.callout.weight(.medium))
                    if store.config.devices.isEmpty { Text("先添加并配对一台 Mac，即可开始分担构建任务。").font(.callout).foregroundStyle(.secondary) }
                    ForEach(store.config.devices) { device in
                        Toggle(isOn: Binding(get: { selected.contains(device.id) }, set: { if $0 { selected.insert(device.id) } else { selected.remove(device.id) } })) {
                            HStack { Text(device.name); Text(store.isOnline(device.id) ? "在线 · 最多 \(device.jobs) 编译并发" : "离线").font(.caption).foregroundStyle(.secondary) }
                        }.disabled(!store.isOnline(device.id) || !device.enabled)
                    }
                    Text("使用固定 Git commit，不包含未提交文件、Git LFS 实体和子模块。每个设备独立构建，不把多台 Mac 的 CPU 合并成一个编译器。Xcode 任务仅构建 macOS 目标，不启动模拟器。").font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button(jobs.active ? "任务进行中…" : "开始构建") { jobs.start(repo: repo, kind: kind, project: project, scheme: scheme, targets: store.config.devices.filter { selected.contains($0.id) && store.isOnline($0.id) }, fleet: store) }.buttonStyle(.borderedProminent).disabled(jobs.active || repo.isEmpty || selected.filter { store.isOnline($0) }.isEmpty || store.demo || (kind != .swift && (project.isEmpty || scheme.isEmpty)))
                        if jobs.active { Button(jobs.cancelling ? "正在取消…" : "取消所有任务", role: .destructive) { jobs.cancelAll(fleet: store) }.disabled(jobs.cancelling) }
                        Spacer()
                    }
                }
            }
            if !jobs.message.isEmpty { Text(jobs.message).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
            ForEach(jobs.runs) { run in
                Surface {
                    HStack(spacing: 14) {
                        Image(systemName: run.state == "通过" ? "checkmark.circle.fill" : run.state == "失败" ? "xmark.circle.fill" : "hammer.circle").font(.system(size: 28)).foregroundStyle(run.state == "通过" ? mint : ocean)
                        VStack(alignment: .leading, spacing: 5) { Text(run.device.name).font(.headline); Text("\(run.state) · \(jobs.revision.prefix(12))").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        if run.finished == nil { ProgressView().controlSize(.small) }
                        Button("查看日志") { log = run }.disabled(run.log.isEmpty)
                    }
                }
            }
            Surface {
                VStack(alignment: .leading, spacing: 10) {
                    Label("构建边界", systemImage: "info.circle").font(.headline)
                    Text("远端需有对应 Xcode / Command Line Tools。构建以普通用户和较低 CPU 优先级运行，单任务最长 30 分钟。最低预留 8 GB 磁盘；资源不足时任务会失败并保留日志。远端结果保存在 ~/Library/Application Support/MacPair/Jobs/，只自动取回文本日志。")
                        .font(.callout).foregroundStyle(.secondary)
                    Text("执行源码意味着运行你选择的仓库中的构建脚本。请只构建你信任的项目。取消若遇断网无法立即送达，远端仍受 30 分钟时限约束。").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .sheet(item: $log) { run in
            VStack(alignment: .leading, spacing: 16) {
                HStack { Text("\(run.device.name) · \(run.state)").font(.headline); Spacer(); Button("完成") { log = nil } }
                ScrollView { Text(run.log).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            }.padding(24).frame(width: 780, height: 560)
        }
    }
}
