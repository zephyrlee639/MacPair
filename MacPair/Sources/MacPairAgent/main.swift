import Foundation
import Darwin
import IOKit
import PairCore

func sysctlString(_ name: String) -> String {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "" }
    var bytes = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return "" }
    return String(cString: bytes)
}
func cpuTicks() -> [UInt32]? {
    var info = host_cpu_load_info(), count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
    }
    guard result == KERN_SUCCESS else { return nil }
    return [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]
}
func usedMemory() -> Double {
    var info = vm_statistics64(), count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
    }
    guard result == KERN_SUCCESS else { return 0 }
    return Double(UInt64(info.active_count) + UInt64(info.wire_count) + UInt64(info.compressor_page_count)) * Double(vm_kernel_page_size)
}
func registry(_ name: String) -> [String: Any] {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(name))
    guard service != 0 else { return [:] }; defer { IOObjectRelease(service) }
    var value: Unmanaged<CFMutableDictionary>?
    guard IORegistryEntryCreateCFProperties(service, &value, kCFAllocatorDefault, 0) == KERN_SUCCESS else { return [:] }
    return value?.takeRetainedValue() as? [String: Any] ?? [:]
}
func counters() -> [NetworkCounter] {
    var address: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&address) == 0, let first = address else { return [] }; defer { freeifaddrs(address) }
    var result: [NetworkCounter] = [], next: UnsafeMutablePointer<ifaddrs>? = first
    while let node = next {
        defer { next = node.pointee.ifa_next }
        guard let addr = node.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), let raw = node.pointee.ifa_data else { continue }
        let name = String(cString: node.pointee.ifa_name)
        guard name != "lo0" else { continue }
        let data = raw.assumingMemoryBound(to: if_data.self).pointee
        result.append(.init(name: name, received: UInt64(data.ifi_ibytes), sent: UInt64(data.ifi_obytes)))
    }
    return result
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--job" {
    exit(runBuildJob(CommandLine.arguments[2]))
}
let before = cpuTicks()
Thread.sleep(forTimeInterval: 0.35)
let after = cpuTicks()
var cpu: Double?
if let before, let after {
    let delta = zip(before, after).map { Double($1 &- $0) }
    let total = delta.reduce(0, +)
    if total > 0 { cpu = (total - delta[2]) / total * 100 }
}
let battery = registry("AppleSmartBattery")
let gpu = registry("AGXAccelerator")["PerformanceStatistics"] as? [String: Any]
let disk = (try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())) ?? [:]
let thermal: String
switch ProcessInfo.processInfo.thermalState { case .nominal: thermal = "正常"; case .fair: thermal = "轻度热压力"; case .serious: thermal = "较高热压力"; case .critical: thermal = "严重热压力"; @unknown default: thermal = "未知" }
// CurrentCapacity may use relative units. Normalize against MaxCapacity where available.
let current = (battery["CurrentCapacity"] as? NSNumber)?.doubleValue
let maximum = (battery["MaxCapacity"] as? NSNumber)?.doubleValue
let batteryPercent = current.flatMap { value in maximum.map { $0 > 0 ? min(100, max(0, value / $0 * 100)) : value } ?? value }
let sample = Telemetry(host: Host.current().localizedName ?? ProcessInfo.processInfo.hostName,
    model: sysctlString("hw.model"), chip: sysctlString("machdep.cpu.brand_string"), architecture: sysctlString("hw.machine"),
    os: ProcessInfo.processInfo.operatingSystemVersionString, cores: ProcessInfo.processInfo.activeProcessorCount,
    cpu: cpu, memoryUsed: usedMemory(), memoryTotal: Double(ProcessInfo.processInfo.physicalMemory),
    diskFree: (disk[.systemFreeSize] as? NSNumber)?.doubleValue ?? 0, diskTotal: (disk[.systemSize] as? NSNumber)?.doubleValue ?? 0,
    thermal: thermal, battery: batteryPercent, acPower: battery["ExternalConnected"] as? Bool,
    gpu: (gpu?["Device Utilization %"] as? NSNumber)?.doubleValue, interfaces: counters(), uptime: ProcessInfo.processInfo.systemUptime)
do { let data = try JSONEncoder().encode(sample); FileHandle.standardOutput.write(data); FileHandle.standardOutput.write(Data([10])) }
catch { fputs("Cannot encode telemetry\n", stderr); exit(1) }
