#if DEBUG
import Foundation
import MidgarCore

/// `PX_MEMORY_WATCH=<seconds>` logs the app's memory footprint, the figure iOS judges it by, at that interval, so
/// a device run can say what each screen costs: `Memory 142 MB (peak 188)`.
enum MemoryWatch {
    private static var timer: Timer?
    private static var peak: UInt64 = 0

    static func startIfRequested(environment: [String: String] = ProcessInfo.processInfo.environment) {
        guard timer == nil, let interval = environment["PX_MEMORY_WATCH"].flatMap(TimeInterval.init), interval > 0 else { return }
        let watch = Timer(timeInterval: interval, repeats: true) { _ in
            MainActor.assumeIsolated { report() }
        }
        RunLoop.main.add(watch, forMode: .common)
        timer = watch
    }

    private static func report() {
        guard let bytes = footprint() else { return }
        peak = max(peak, bytes)
        MidgarLog.notice("Memory \(bytes / 1_048_576) MB (peak \(peak / 1_048_576))", category: .ui)
    }

    /// The physical footprint of the process, or nil when the kernel does not answer.
    private static func footprint() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : nil
    }
}
#endif
