import AppKit
import Foundation
import PairCore

struct Reading {
    let sample: Telemetry
    let date: Date
    var received: Double = 0
    var sent: Double = 0
}
struct TrendPoint: Identifiable {
    let id = UUID()
    let date: Date
    let cpu: Double?
    let memory: Double
}

@MainActor final class FleetStore: ObservableObject {
    static let localID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let root: URL
    @Published var config = FleetConfig()
    @Published var readings: [UUID: Reading] = [:]
    @Published var trends: [UUID: [TrendPoint]] = [:]
    @Published var statuses: [UUID: String] = [:]
    @Published var message = ""
    @Published var pairing = false
    @Published var pairingLog = ""
    @Published var scannedKeys = ""
    @Published var fingerprint = ""
    @Published var now = Date()
    @Published var showWelcome: Bool
    @Published var paused = false
    private var monitor: Task<Void, Never>?
    private var timer: Timer?
    private var nextAttempt: [UUID: Date] = [:]
    private var failures: [UUID: Int] = [:]
    private var epoch = UUID()
    let demo: Bool

    init(root: URL? = nil, demo: Bool = ProcessInfo.processInfo.arguments.contains("--demo")) {
        self.root = root ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/MacPairFleet")
        self.demo = demo
        self.showWelcome = !UserDefaults.standard.bool(forKey: "fleetWelcomeComplete")
        do {
            try FileManager.default.createDirectory(at: self.root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let path = self.root.appendingPathComponent("devices.json")
            if FileManager.default.fileExists(atPath: path.path) {
                let saved = try JSONDecoder().decode(FleetConfig.self, from: Data(contentsOf: path))
                try saved.validate(); config = saved
                try writeSSH()
            }
        } catch { message = "配置读取失败，原文件已保留：\(error.localizedDescription)" }
        if demo { seedDemo(); showWelcome = false }
    }
    var agentURL: URL { Bundle.main.resourceURL!.appendingPathComponent("MacPairAgent") }
    var sshPath: String { root.appendingPathComponent("ssh_config").path }
    var onlineCount: Int { config.devices.filter { isOnline($0.id) }.count }
    func isOnline(_ id: UUID) -> Bool { readings[id].map { now.timeIntervalSince($0.date) < 20 } ?? false }
    func reading(_ id: UUID) -> Reading? { isOnline(id) ? readings[id] : nil }
    func name(_ id: UUID) -> String { id == Self.localID ? "这台 Mac" : config.devices.first { $0.id == id }?.name ?? "已移除的设备" }
    func finishWelcome() { showWelcome = false; if !demo { UserDefaults.standard.set(true, forKey: "fleetWelcomeComplete") } }
    func start() {
        guard monitor == nil, !demo else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.now = Date() } }
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !self.paused { await self.sampleRound() }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }
    func shutdown() { monitor?.cancel(); monitor = nil; timer?.invalidate(); timer = nil }
    func reconnect() { epoch = UUID(); nextAttempt.removeAll(); failures.removeAll(); shutdown(); start() }
    private func writeSSH() throws {
        try config.sshConfig(root: root).write(to: root.appendingPathComponent("ssh_config"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: sshPath)
    }
    private func persist(_ value: FleetConfig) throws {
        guard !demo else { throw PairError.message("演示模式不会保存真实设备") }
        try value.validate()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // Write the derived configuration first. The JSON remains the authoritative source.
        try value.sshConfig(root: root).write(to: root.appendingPathComponent("ssh_config"), atomically: true, encoding: .utf8)
        try encoder.encode(value).write(to: root.appendingPathComponent("devices.json"), options: .atomic)
        for file in ["ssh_config", "devices.json"] { try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: root.appendingPathComponent(file).path) }
        config = value
    }
    func save(_ device: Device) throws {
        var next = config
        if let index = next.devices.firstIndex(where: { $0.id == device.id }) { next.devices[index] = device }
        else { next.devices.append(device) }
        try persist(next); nextAttempt[device.id] = nil; failures[device.id] = nil
    }
    func remove(_ device: Device) {
        guard !config.devices.contains(where: { $0.jumpID == device.id }) else { message = "请先重新连接或移除依赖这台 Mac 的下游设备。"; return }
        do {
            var next = config; next.devices.removeAll { $0.id == device.id }; try persist(next)
            readings[device.id] = nil; trends[device.id] = nil; statuses[device.id] = nil; epoch = UUID()
        } catch { message = error.localizedDescription }
    }
    func sshArgs(_ device: Device, batch: Bool = true) -> [String] { ["-F", sshPath, "-T", "-o", "BatchMode=\(batch ? "yes" : "no")", device.alias] }
    private func sampleRound() async {
        let token = epoch
        let localAgent = agentURL.path
        let local = await ProcessRunner.run(localAgent, [], timeout: 6)
        if !Task.isCancelled, token == epoch { accept(local, id: Self.localID) }
        let configPath = sshPath
        let due = config.devices.filter { $0.enabled && Date() >= nextAttempt[$0.id, default: .distantPast] }
        // A sliding window keeps large fleets bounded without imposing a device-count limit.
        await withTaskGroup(of: (UUID, CommandResult).self) { group in
            var iterator = due.makeIterator()
            func enqueue(_ device: Device) {
                let args = ["-F", configPath, "-T", "-o", "BatchMode=yes", device.alias] + ["exec \"$HOME/Library/Application Support/MacPair/Agent/MacPairAgent\""]
                group.addTask { (device.id, await ProcessRunner.run("/usr/bin/ssh", args, timeout: 16)) }
            }
            for _ in 0..<min(4, due.count) { if let device = iterator.next() { enqueue(device) } }
            while let (id, result) = await group.next() {
                if !Task.isCancelled, token == epoch, config.devices.contains(where: { $0.id == id && $0.enabled }) { accept(result, id: id) }
                if !Task.isCancelled, let device = iterator.next() { enqueue(device) }
            }
        }
    }
    private func accept(_ result: CommandResult, id: UUID) {
        guard result.succeeded, let data = result.output.data(using: .utf8), let sample = try? JSONDecoder().decode(Telemetry.self, from: data), sample.version == 1 else {
            readings[id] = nil
            let count = min(5, failures[id, default: 0] + 1); failures[id] = count
            nextAttempt[id] = Date().addingTimeInterval(min(60, pow(2, Double(count))))
            statuses[id] = Self.friendly(result.error.isEmpty ? result.output : result.error)
            return
        }
        let date = Date(), previous = readings[id]
        var current = Reading(sample: sample, date: date)
        if let previous {
            let elapsed = max(0.1, date.timeIntervalSince(previous.date))
            for interface in sample.interfaces {
                if let old = previous.sample.interfaces.first(where: { $0.name == interface.name }) {
                    current.received += Double(interface.received >= old.received ? interface.received - old.received : 0) / elapsed
                    current.sent += Double(interface.sent >= old.sent ? interface.sent - old.sent : 0) / elapsed
                }
            }
        }
        readings[id] = current; statuses[id] = "已连接"; nextAttempt[id] = nil; failures[id] = nil
        trends[id, default: []].append(.init(date: date, cpu: sample.cpu, memory: sample.memoryTotal > 0 ? sample.memoryUsed / sample.memoryTotal * 100 : 0))
        trends[id]?.removeAll { date.timeIntervalSince($0.date) > 300 }
    }
    static func friendly(_ text: String) -> String {
        if text.contains("Host key verification failed") || text.contains("REMOTE HOST IDENTIFICATION") { return "主机身份未确认或已改变，请重新核对指纹。" }
        if text.contains("Permission denied") { return "登录未授权，请运行一键配置。" }
        if text.contains("No such file") { return "采集组件未安装，请运行一键配置。" }
        if text.contains("administratively prohibited") { return "中转设备禁止 SSH TCP 转发，请检查远程登录策略或改为直连。" }
        if text.contains("refused") { return "远程登录未开启，或端口不正确。" }
        if text.contains("resolve") { return "无法解析地址，请检查主机名或网络。" }
        return String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500)).isEmpty ? "无法获取采样，请检查连接。" : String(text.prefix(500))
    }
    func inspectHost(_ device: Device) async {
        guard !demo else { return }
        scannedKeys = ""; fingerprint = ""; pairing = true; pairingLog = "正在读取主机指纹…"
        defer { pairing = false }
        do { try save(device) } catch { pairingLog = error.localizedDescription; return }
        let scan: CommandResult
        if let parentID = device.jumpID, let parent = config.devices.first(where: { $0.id == parentID }) {
            scan = await ProcessRunner.run("/usr/bin/ssh", sshArgs(parent) + ["/usr/bin/ssh-keyscan -T 5 -p \(device.port) \(shellQuote(device.host))"], timeout: 18)
        } else { scan = await ProcessRunner.run("/usr/bin/ssh-keyscan", ["-T", "5", "-p", String(device.port), device.host], timeout: 15) }
        let lines = scan.output.split(separator: "\n").filter { !$0.hasPrefix("#") }.compactMap { line -> String? in
            let fields = line.split(separator: " ")
            guard fields.count == 3, ["ssh-ed25519", "ecdsa-sha2-nistp256", "ssh-rsa"].contains(String(fields[1])) else { return nil }
            return "\(device.alias) \(fields[1]) \(fields[2])"
        }
        guard !lines.isEmpty else { pairingLog = Self.friendly(scan.error); return }
        let keys = lines.joined(separator: "\n") + "\n"
        let temporary = root.appendingPathComponent("scan-\(device.id.uuidString)")
        do {
            try keys.write(to: temporary, atomically: true, encoding: .utf8); defer { try? FileManager.default.removeItem(at: temporary) }
            let fp = await ProcessRunner.run("/usr/bin/ssh-keygen", ["-lf", temporary.path, "-E", "sha256"])
            guard fp.succeeded else { pairingLog = fp.error; return }
            scannedKeys = keys; fingerprint = fp.output; pairingLog = "在目标 Mac 核对下方指纹后，才能信任并配置。"
        } catch { pairingLog = error.localizedDescription }
    }
    func configure(_ device: Device) async {
        guard !demo, !scannedKeys.isEmpty else { return }
        pairing = true; defer { pairing = false }
        do {
            let key = root.appendingPathComponent("id_ed25519")
            if !FileManager.default.fileExists(atPath: key.path) {
                let result = await ProcessRunner.run("/usr/bin/ssh-keygen", ["-t", "ed25519", "-N", "", "-C", "MacPair dedicated key", "-f", key.path])
                guard result.succeeded else { throw PairError.message(result.error) }
            }
            let publicKey = try String(contentsOf: key.appendingPathExtension("pub"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            let hostsURL = root.appendingPathComponent("known_hosts")
            let old = (try? String(contentsOf: hostsURL, encoding: .utf8)) ?? ""
            let kept = old.split(separator: "\n").filter { !$0.hasPrefix(device.alias + " ") }.joined(separator: "\n")
            try (kept + "\n" + scannedKeys).write(to: hostsURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: hostsURL.path)
            let installKey = "set -eu; umask 077; mkdir -p \"$HOME/.ssh\"; touch \"$HOME/.ssh/authorized_keys\"; chmod 700 \"$HOME/.ssh\"; chmod 600 \"$HOME/.ssh/authorized_keys\"; grep -qxF \(shellQuote(publicKey)) \"$HOME/.ssh/authorized_keys\" || printf '%s\\n' \(shellQuote(publicKey)) >> \"$HOME/.ssh/authorized_keys\""
            let ssh = ["/usr/bin/ssh"] + sshArgs(device, batch: false)
            let batch = ["/usr/bin/ssh"] + sshArgs(device)
            func command(_ args: [String]) -> String { args.map(shellQuote).joined(separator: " ") }
            let stage = "Library/Application Support/MacPair/Agent"
            let script = """
            #!/bin/bash
            set -euo pipefail
            printf '\\nMacPair · 设备配置\\n请在 SSH 提示中输入目标 Mac 的登录密码（不会显示，也不会保存）。\\n'
            \(command(ssh + [installKey]))
            \(command(batch + ["umask 077; mkdir -p \"$HOME/\(stage)\""]))
            \(command(["/usr/bin/scp", "-F", sshPath, "-o", "BatchMode=yes", agentURL.path, "\(device.alias):\(stage)/MacPairAgent.new"]))
            \(command(batch + ["chmod 700 \"$HOME/\(stage)/MacPairAgent.new\"; mv \"$HOME/\(stage)/MacPairAgent.new\" \"$HOME/\(stage)/MacPairAgent\"; \"$HOME/\(stage)/MacPairAgent\""]))
            printf '\\n配置完成。可以关闭此窗口并返回 MacPair。\\n'
            """

            let url = root.appendingPathComponent("pair-\(device.id.uuidString).command")
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            NSWorkspace.shared.open(url)
            pairingLog = "已打开终端。完成登录授权后返回；设备收到真实采样会自动变为在线。"
            nextAttempt[device.id] = nil; failures[device.id] = nil
        } catch { pairingLog = error.localizedDescription }
    }
    func exportConfig() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "MacPair-devices.json"
        panel.message = "包含设备名称、地址和用户名；不包含密码、密钥和信任记录。请仅分享给可信任的人。"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; try encoder.encode(config).write(to: url, options: .atomic) }
        catch { message = error.localizedDescription }
    }
    func importConfig() {
        guard !demo else { return }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.json]; panel.allowsMultipleSelection = false
        panel.message = "合并设备配置；每台新设备仍需核对指纹并完成授权。"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url); guard data.count < 1_000_000 else { throw PairError.message("配置文件过大") }
            let incoming = try JSONDecoder().decode(FleetConfig.self, from: data); try incoming.validate()
            var next = config
            for device in incoming.devices {
                if let existing = next.devices.first(where: { $0.id == device.id }) {
                    guard existing == device else { throw PairError.message("同一设备的配置不同，请先在设备设置中修改或移除。") }
                } else { next.devices.append(device) }
            }
            try persist(next); message = "配置已导入，请逐台完成连接授权。"
        } catch { message = "导入失败：\(error.localizedDescription)" }
    }
    private func seedDemo() {
        let a = Device(name: "Studio", host: "studio.local", user: "demo", jobs: 8)
        let b = Device(name: "Mac mini", host: "mini.local", user: "demo", jumpID: a.id, jobs: 4)
        let c = Device(name: "MacBook Air", host: "air.local", user: "demo", jobs: 2)
        config = FleetConfig(devices: [a, b, c])
        for (i, id) in [Self.localID, a.id, b.id].enumerated() {
            let sample = Telemetry(host: name(id), model: "Mac", chip: ["Apple M3", "Apple M4 Max", "Intel Core i7"][i], architecture: i == 2 ? "x86_64" : "arm64", os: "macOS", cores: [8, 16, 6][i], cpu: [24, 62, 37][i], memoryUsed: [12, 32, 10][i] * 1e9, memoryTotal: [24, 64, 32][i] * 1e9, diskFree: 220e9, diskTotal: 1e12, thermal: "正常", battery: i == 0 ? 86 : nil, acPower: true, gpu: i == 2 ? nil : 12, interfaces: [], uptime: 36000)
            readings[id] = Reading(sample: sample, date: Date(), received: 12e6, sent: 3e6)
            trends[id] = (0..<50).map { j in .init(date: Date().addingTimeInterval(Double(j-50)*5), cpu: min(95, max(5, Double(20+i*15) + sin(Double(j)*0.35)*14)), memory: 50) }
        }
        statuses[c.id] = "设备正在休眠，等待重新连接。"
    }
}
