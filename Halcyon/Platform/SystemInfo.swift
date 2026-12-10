import Foundation
import IOKit
import IOKit.ps

/// Real, read-only facts about this Mac. Every value is read from the system; when something
/// cannot be read the property is nil and the UI says "Unavailable" rather than inventing a number.
struct SystemSnapshot: Sendable {
    var modelName: String?
    var modelIdentifier: String?
    var processor: String?
    var architecture: String
    var coreCount: Int
    var memoryBytes: UInt64
    var macOSVersion: String
    var volumeName: String?
    var totalCapacity: Int64?
    /// Free space right now (excludes purgeable space).
    var availableCapacity: Int64?
    /// Space available for "important" use — includes purgeable space macOS can reclaim.
    var availableForImportantUsage: Int64?
    var battery: BatteryInfo?
    var uptime: TimeInterval

    var usedCapacity: Int64? {
        guard let total = totalCapacity, let free = availableForImportantUsage ?? availableCapacity else { return nil }
        return max(total - free, 0)
    }

    /// Estimated purgeable space: the difference between the two availability figures macOS reports.
    var purgeableEstimate: Int64? {
        guard let important = availableForImportantUsage, let plain = availableCapacity, important > plain else { return nil }
        return important - plain
    }
}

struct BatteryInfo: Sendable {
    var percentage: Int?
    var isCharging: Bool
    var powerSource: String
    var condition: String?
}

enum SystemInfoReader {
    static func read() -> SystemSnapshot {
        let info = ProcessInfo.processInfo
        let version = info.operatingSystemVersion
        let versionString = "macOS \(version.majorVersion).\(version.minorVersion)" + (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")
        var snapshot = SystemSnapshot(
            modelName: productName(),
            modelIdentifier: sysctlString("hw.model"),
            processor: sysctlString("machdep.cpu.brand_string"),
            architecture: architecture(),
            coreCount: info.activeProcessorCount,
            memoryBytes: info.physicalMemory,
            macOSVersion: versionString + buildSuffix(info.operatingSystemVersionString),
            battery: battery(),
            uptime: info.systemUptime
        )
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        if let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys) {
            snapshot.volumeName = values.volumeName.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            snapshot.totalCapacity = values.volumeTotalCapacity.map(Int64.init)
            snapshot.availableCapacity = values.volumeAvailableCapacity.map(Int64.init)
            snapshot.availableForImportantUsage = values.volumeAvailableCapacityForImportantUsage
        }
        return snapshot
    }

    /// "Version 14.5 (Build 23F79)" → " (23F79)".
    static func buildSuffix(_ versionString: String) -> String {
        guard let range = versionString.range(of: "Build ") else { return "" }
        let build = versionString[range.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: ") "))
        return build.isEmpty ? "" : " (\(build))"
    }

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let value = String(cString: buffer).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    static func architecture() -> String {
        #if arch(arm64)
        return "Apple silicon (arm64)"
        #else
        var translated: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0, translated == 1 {
            return "Apple silicon (running under Rosetta)"
        }
        return "Intel (x86_64)"
        #endif
    }

    /// Marketing name, e.g. "MacBook Air (M2, 2022)". On Apple silicon it is stored in the device tree.
    /// Returns nil (shown as the model identifier) when it isn't available, e.g. on most Intel Macs.
    static func productName() -> String? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let property = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
              let data = property as? Data else { return nil }
        let name = String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
        return name.isEmpty ? nil : name
    }

    static func battery() -> BatteryInfo? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  (description[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let current = description[kIOPSCurrentCapacityKey] as? Int
            let max = description[kIOPSMaxCapacityKey] as? Int
            let percentage = (current != nil && max != nil && max! > 0) ? Int((Double(current!) / Double(max!) * 100).rounded()) : nil
            return BatteryInfo(percentage: percentage,
                               isCharging: description[kIOPSIsChargingKey] as? Bool ?? false,
                               powerSource: (description[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue ? "Power adapter" : "Battery",
                               condition: description["BatteryHealth"] as? String)
        }
        return nil
    }
}

/// Read-only memory and load figures for the Activity page.
struct ActivitySample: Sendable {
    var totalMemory: UInt64
    var wired: UInt64
    var active: UInt64
    var inactive: UInt64
    var compressed: UInt64
    var free: UInt64
    var loadAverage: (Double, Double, Double)
    var thermalState: ProcessInfo.ThermalState
    var uptime: TimeInterval

    var used: UInt64 { wired + active + compressed }

    static func read() -> ActivitySample? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = UInt64(getpagesize())
        var loads = [Double](repeating: 0, count: 3)
        let loadCount = getloadavg(&loads, 3)
        return ActivitySample(
            totalMemory: ProcessInfo.processInfo.physicalMemory,
            wired: UInt64(stats.wire_count) * page,
            active: UInt64(stats.active_count) * page,
            inactive: UInt64(stats.inactive_count) * page,
            compressed: UInt64(stats.compressor_page_count) * page,
            free: UInt64(stats.free_count) * page,
            loadAverage: loadCount == 3 ? (loads[0], loads[1], loads[2]) : (0, 0, 0),
            thermalState: ProcessInfo.processInfo.thermalState,
            uptime: ProcessInfo.processInfo.systemUptime
        )
    }
}
