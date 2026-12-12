import AppKit
import Foundation
import PairCore

enum BuildKind: String, CaseIterable, Identifiable {
    case swift = "Swift Package", xcode = "Xcode 构建", analyze = "Xcode 静态分析"
    var id: String { rawValue }
}
struct BuildRun: Identifiable {
    let id: UUID
    let device: Device
    var state = "排队中"
    var log = ""
    var started: Date?
    var finished: Date?
    var remoteDirectory: String { "Library/Application Support/MacPair/Jobs/" + id.uuidString }
}

@MainActor final class JobStore: ObservableObject {
    @Published var runs: [BuildRun] = []
    @Published var revision = ""
    @Published var message = ""
    @Published var active = false
    @Published var cancelling = false
    private var task: Task<Void, Never>?
    private var cancelled: Set<UUID> = []
    var activeCount: Int { runs.filter { $0.finished == nil }.count }
    func start(repo: String, kind: BuildKind, project: String, scheme: String, targets: [Device], fleet: FleetStore) {
        guard !active, !targets.isEmpty, !fleet.demo else { return }
        active = true; cancelling = false; cancelled.removeAll(); message = "正在读取固定 Git 提交…"; runs = []
        task = Task {
            defer { active = false; cancelling = false; task = nil }
            let folder = URL(fileURLWithPath: repo)
            let git = await ProcessRunner.run("/usr/bin/git", ["-C", folder.path, "rev-parse", "--show-toplevel"])
            guard git.succeeded, git.output.trimmingCharacters(in: .whitespacesAndNewlines) == folder.standardizedFileURL.path else { message = "请选择 Git 仓库的根目录。"; return }
            let head = await ProcessRunner.run("/usr/bin/git", ["-C", folder.path, "rev-parse", "--verify", "HEAD^{commit}"])
            guard head.succeeded else { message = "仓库需要至少一个已提交的版本。MacPair 不会自动提交文件。"; return }
            revision = head.output.trimmingCharacters(in: .whitespacesAndNewlines)
            let tree = await ProcessRunner.run("/usr/bin/git", ["-C", folder.path, "ls-tree", "-r", revision])
            guard !tree.output.split(separator: "\n").contains(where: { $0.hasPrefix("160000 ") }) else { message = "此版本包含 Git 子模块；请先准备不依赖外部子模块的构建仓库。"; return }
            let status = await ProcessRunner.run("/usr/bin/git", ["-C", folder.path, "status", "--porcelain"])
            message = status.output.isEmpty ? "使用固定提交 \(revision.prefix(12))；每台 Mac 使用独立工作目录。" : "有未提交文件：本次只构建 \(revision.prefix(12))，不会包含本地修改。"
            let source = fleet.root.appendingPathComponent("Runs/\(UUID().uuidString)")
            do { try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
            catch { message = error.localizedDescription; return }
            let archive = source.appendingPathComponent("source.tar")
            defer { try? FileManager.default.removeItem(at: archive) }
            let pack = await ProcessRunner.run("/usr/bin/git", ["-C", folder.path, "archive", "--format=tar", "--output=\(archive.path)", revision], timeout: 120)
            guard pack.succeeded else { message = pack.error; return }
            if cancelling { return }
            runs = targets.map { BuildRun(id: UUID(), device: $0) }
            let pending = runs
            await withTaskGroup(of: Void.self) { group in
                var iterator = pending.makeIterator()
                for _ in 0..<min(2, pending.count) {
                    if let run = iterator.next() { group.addTask { await self.execute(run, archive: archive, source: source, kind: kind, project: project, scheme: scheme, fleet: fleet) } }
                }
                while await group.next() != nil {
                    if let run = iterator.next() { group.addTask { await self.execute(run, archive: archive, source: source, kind: kind, project: project, scheme: scheme, fleet: fleet) } }
                }
            }
        }
    }
    private func update(_ id: UUID, state: String, log: String? = nil, finished: Bool = false) {
        guard let index = runs.firstIndex(where: { $0.id == id }) else { return }
        runs[index].state = state
        if let log { runs[index].log += log }
        if finished { runs[index].finished = Date() }
    }
    private func execute(_ run: BuildRun, archive: URL, source: URL, kind: BuildKind, project: String, scheme: String, fleet: FleetStore) async {
        guard !cancelling, !cancelled.contains(run.id) else { update(run.id, state: "已取消", finished: true); return }
        let id = run.id, device = run.device
        update(id, state: "传输源码")
        if let index = runs.firstIndex(where: { $0.id == id }) { runs[index].started = Date() }
        let directory = "$HOME/" + run.remoteDirectory
        let quotedDirectory = "\"\(directory)\""
        let setup = await ProcessRunner.run("/usr/bin/ssh", fleet.sshArgs(device) + ["umask 077; mkdir -p \(quotedDirectory)/source"], timeout: 25)
        guard setup.succeeded else { update(id, state: "连接失败", log: setup.error, finished: true); return }
        let cp = await ProcessRunner.run("/usr/bin/scp", ["-F", fleet.sshPath, "-o", "BatchMode=yes", archive.path, "\(device.alias):\(run.remoteDirectory)/source.tar"], timeout: 180)
        guard cp.succeeded else { update(id, state: "传输失败", log: cp.error, finished: true); return }
        let jobs = min(device.jobs, fleet.reading(device.id)?.sample.cores ?? device.jobs)
        let build: String
        switch kind {
        case .swift: build = "/usr/bin/xcrun swift build --jobs \(jobs)"
        case .xcode, .analyze:
            guard !project.isEmpty, !scheme.isEmpty, !project.hasPrefix("/"), !project.split(separator: "/").contains(".."), project.hasSuffix(".xcodeproj") || project.hasSuffix(".xcworkspace") else { update(id, state: "配置无效", log: "请填写仓库内的 .xcodeproj / .xcworkspace 相对路径及 Scheme。", finished: true); return }
            let flag = project.hasSuffix(".xcworkspace") ? "-workspace" : "-project"
            build = "/usr/bin/xcrun xcodebuild \(flag) \(shellQuote(project)) -scheme \(shellQuote(scheme)) -configuration Debug -destination 'generic/platform=macOS' -derivedDataPath ../DerivedData -resultBundlePath ../Result.xcresult -jobs \(jobs) CODE_SIGNING_ALLOWED=NO \(kind == .analyze ? "analyze" : "build")"
        }
        let script = """
        #!/bin/bash
        set -euo pipefail
        export PATH=/usr/bin:/bin:/usr/sbin:/sbin
        cd "$(dirname "$0")"
        /usr/bin/tar -xf source.tar -C source
        cd source
        printf '%s\\n' \(shellQuote("MacPair commit: " + revision))
        /usr/bin/nice -n 10 \(build)
        """
        let localScript = source.appendingPathComponent(id.uuidString + ".sh")
        do { try script.write(to: localScript, atomically: true, encoding: .utf8) }
        catch { update(id, state: "失败", log: error.localizedDescription, finished: true); return }
        let upload = await ProcessRunner.run("/usr/bin/scp", ["-F", fleet.sshPath, "-o", "BatchMode=yes", localScript.path, "\(device.alias):\(run.remoteDirectory)/build.sh"], timeout: 20)
        guard upload.succeeded else { update(id, state: "传输失败", log: upload.error, finished: true); return }
        if cancelling || cancelled.contains(id) { update(id, state: "已取消", finished: true); return }
        update(id, state: "构建中")
        let result = await ProcessRunner.run("/usr/bin/ssh", fleet.sshArgs(device) + ["\"$HOME/Library/Application Support/MacPair/Agent/MacPairAgent\" --job \(quotedDirectory)"], timeout: 1830)
        let log = result.output + "\n" + result.error + "\nExit: \(result.status)\n"
        let logURL = source.appendingPathComponent(id.uuidString + ".log")
        try? log.write(to: logURL, atomically: true, encoding: .utf8)
        update(id, state: result.status == 130 ? "已取消" : result.succeeded ? "通过" : "失败", log: log, finished: true)
    }
    func cancelAll(fleet: FleetStore) {
        guard active else { return }
        cancelling = true
        for run in runs where run.finished == nil {
            cancelled.insert(run.id)
            let path = "\"$HOME/\(run.remoteDirectory)/cancel\""
            Task {
                let result = await ProcessRunner.run("/usr/bin/ssh", fleet.sshArgs(run.device) + ["if [ -d \"$HOME/\(run.remoteDirectory)\" ]; then touch \(path); fi"], timeout: 20)
                if !result.succeeded { self.update(run.id, state: "取消待确认", log: "\n取消指令未送达；远端任务最长运行 30 分钟。\n") }
            }
        }
    }
}
