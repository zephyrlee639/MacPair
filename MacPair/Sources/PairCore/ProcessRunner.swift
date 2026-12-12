import Foundation
import Darwin

public struct CommandResult: Sendable {
    public let status: Int32
    public let output: String
    public let error: String
    public var succeeded: Bool { status == 0 }
}

private final class ProcessBox: @unchecked Sendable {
    let lock = NSLock()
    var process: Process?
    var cancelled = false
    func cancel() {
        lock.lock(); cancelled = true; let p = process; lock.unlock()
        if let p, p.isRunning { p.terminate() }
    }
}

public enum ProcessRunner {
    /// Files prevent pipe-buffer deadlocks. Output is bounded; timeout also kills unresponsive children.
    public static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 20, directory: URL? = nil) async -> CommandResult {
        let box = ProcessBox()
        return await withTaskCancellationHandler(operation: {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    do {
                        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                        defer { try? FileManager.default.removeItem(at: folder) }
                        let out = folder.appendingPathComponent("out"), err = folder.appendingPathComponent("err")
                        FileManager.default.createFile(atPath: out.path, contents: nil, attributes: [.posixPermissions: 0o600])
                        FileManager.default.createFile(atPath: err.path, contents: nil, attributes: [.posixPermissions: 0o600])
                        let stdout = try FileHandle(forWritingTo: out), stderr = try FileHandle(forWritingTo: err)
                        defer { try? stdout.close(); try? stderr.close() }
                        let process = Process()
                        process.executableURL = URL(fileURLWithPath: path); process.arguments = arguments
                        process.currentDirectoryURL = directory; process.standardOutput = stdout; process.standardError = stderr
                        process.standardInput = FileHandle.nullDevice
                        box.lock.lock()
                        if box.cancelled { box.lock.unlock(); continuation.resume(returning: .init(status: 130, output: "", error: "已取消")); return }
                        do { try process.run() } catch { box.lock.unlock(); throw error }
                        box.process = process; box.lock.unlock()
                        let deadline = Date().addingTimeInterval(timeout)
                        var expired = false
                        while process.isRunning {
                            box.lock.lock(); let cancelled = box.cancelled; box.lock.unlock()
                            if cancelled || Date() >= deadline {
                                expired = !cancelled
                                process.terminate()
                                Thread.sleep(forTimeInterval: 0.2)
                                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                                break
                            }
                            // A malfunctioning command cannot fill the disk indefinitely.
                            let size = ((try? out.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) + ((try? err.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                            if size > 8_000_000 { process.terminate(); Thread.sleep(forTimeInterval: 0.2); if process.isRunning { kill(process.processIdentifier, SIGKILL) }; break }
                            Thread.sleep(forTimeInterval: 0.05)
                        }
                        process.waitUntilExit()
                        func read(_ url: URL) -> String { String(decoding: ((try? Data(contentsOf: url)) ?? Data()).prefix(2_000_000), as: UTF8.self) }
                        box.lock.lock(); let cancelled = box.cancelled; box.lock.unlock()
                        continuation.resume(returning: .init(status: cancelled ? 130 : expired ? 124 : process.terminationStatus, output: read(out), error: expired ? "连接或命令超时。" + read(err) : read(err)))
                    } catch {
                        continuation.resume(returning: .init(status: 127, output: "", error: error.localizedDescription))
                    }
                }
            }
        }, onCancel: { box.cancel() })
    }
}

