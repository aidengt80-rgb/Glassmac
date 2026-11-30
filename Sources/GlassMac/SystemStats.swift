import AppKit
import IOKit.ps
import Combine

/// Live info shown in the top bar and widgets: time, CPU, battery, current app.
final class SystemStats: ObservableObject {
    static let shared = SystemStats()

    @Published var now = Date()
    @Published var cpu: Double = 0          // 0...1
    @Published var batteryPercent: Int?     // nil on Macs without a battery
    @Published var charging = false
    @Published var frontAppName = "Finder"

    private var timer: Timer?
    private var previousTicks: (busy: UInt32, total: UInt32)?

    init() {
        update()
        updateFrontApp()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.update()
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.updateFrontApp()
        }
    }

    private func update() {
        now = Date()
        if let ticks = SystemStats.readCPUTicks() {
            if let prev = previousTicks {
                let busy = ticks.busy &- prev.busy
                let total = ticks.total &- prev.total
                if total > 0 { cpu = Double(busy) / Double(total) }
            }
            previousTicks = ticks
        }
        if let b = SystemStats.readBattery() {
            batteryPercent = b.percent
            charging = b.charging
        } else {
            batteryPercent = nil
        }
    }

    private func updateFrontApp() {
        frontAppName = NSWorkspace.shared.frontmostApplication?.localizedName ?? "Finder"
    }

    static func readCPUTicks() -> (busy: UInt32, total: UInt32)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let user = info.cpu_ticks.0
        let system = info.cpu_ticks.1
        let idle = info.cpu_ticks.2
        let nice = info.cpu_ticks.3
        let busy = user &+ system &+ nice
        return (busy, busy &+ idle)
    }

    static func readBattery() -> (percent: Int, charging: Bool)? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            guard let unmanaged = IOPSGetPowerSourceDescription(blob, source),
                  let desc = unmanaged.takeUnretainedValue() as? [String: Any] else { continue }
            if let current = desc[kIOPSCurrentCapacityKey] as? Int,
               let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 {
                let charging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
                return (current * 100 / max, charging)
            }
        }
        return nil
    }

    static func batterySymbol(percent: Int, charging: Bool) -> String {
        if charging { return "battery.100.bolt" }
        if percent > 60 { return "battery.100" }
        if percent > 15 { return "battery.25" }
        return "battery.0"
    }

    func timeString(use24Hour: Bool) -> String {
        let f = DateFormatter()
        f.dateFormat = use24Hour ? "HH:mm" : "h:mm a"
        return f.string(from: now)
    }

    func dateString() -> String {
        let f = DateFormatter()
        f.dateFormat = "EEE d MMM"
        return f.string(from: now)
    }
}
