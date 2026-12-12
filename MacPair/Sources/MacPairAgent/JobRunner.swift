import Foundation
import Darwin

/// A user-scoped build worker. A separate process group lets cancellation reach
/// the compiler and its children without affecting any other user's tasks.
func runBuildJob(_ directory: String) -> Int32 {
    let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/MacPair/Jobs").standardizedFileURL
    let job = URL(fileURLWithPath: directory).standardizedFileURL
    guard job.deletingLastPathComponent() == root, UUID(uuidString: job.lastPathComponent) != nil else {
        fputs("Invalid job directory\n", stderr); return 64
    }
    let script = job.appendingPathComponent("build.sh")
    guard FileManager.default.fileExists(atPath: script.path) else { fputs("Build script is missing\n", stderr); return 66 }
    let disk = try? FileManager.default.attributesOfFileSystem(forPath: job.path)
    guard ((disk?[.systemFreeSize] as? NSNumber)?.doubleValue ?? 0) > 8e9 else { fputs("At least 8 GB of free disk space is required\n", stderr); return 75 }
    let lock = job.appendingPathComponent("running")
    guard mkdir(lock.path, 0o700) == 0 else { fputs("This job is already running\n", stderr); return 75 }
    defer { try? FileManager.default.removeItem(at: lock) }
    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP))
    posix_spawnattr_setpgroup(&attr, 0)
    defer { posix_spawnattr_destroy(&attr) }
    let strings = ["/bin/bash", script.path].map { strdup($0) }
    defer { strings.forEach { free($0) } }
    var args = strings + [nil], pid: pid_t = 0
    let result = posix_spawn(&pid, "/bin/bash", nil, &attr, &args, environ)
    guard result == 0 else { fputs("Unable to start worker\n", stderr); return 71 }
    let deadline = Date().addingTimeInterval(1800)
    var status: Int32 = 0
    while waitpid(pid, &status, WNOHANG) == 0 {
        if FileManager.default.fileExists(atPath: job.appendingPathComponent("cancel").path) || Date() >= deadline {
            kill(-pid, SIGTERM)
            var reaped = false
            for _ in 0..<20 {
                if !reaped, waitpid(pid, &status, WNOHANG) == pid { reaped = true }
                Thread.sleep(forTimeInterval: 0.1)
            }
            // The shell may exit before a child that ignores SIGTERM. Kill the
            // entire group even when its leader has already been reaped.
            kill(-pid, SIGKILL)
            if !reaped { waitpid(pid, &status, 0) }
            return 130
        }
        Thread.sleep(forTimeInterval: 0.2)
    }
    if status & 0x7f == 0 { return (status >> 8) & 0xff }
    return 128 + (status & 0x7f)
}
