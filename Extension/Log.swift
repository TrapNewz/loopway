import Foundation
import LoopwayCore
import Synchronization
import os

/// The live log. Lines come from several threads, also from Go's.
final class Log: Sendable {
    private let book = Mutex(LogBook())
    private let system = Logger(subsystem: "loopway", category: "tunnel")

    func add(_ text: String, isError: Bool = false) {
        let clean = LogBook.clean(text)
        book.withLock { $0.add(clean, isError: isError) }
        // Already without keys, but still not public in the log of the phone.
        system.log(level: isError ? .error : .debug, "\(clean, privacy: .private)")
    }

    func after(_ id: Int) -> [LogLine] { book.withLock { $0.after(id) } }

    func clear() { book.withLock { $0.clear() } }
}

/// Memory as iOS counts it for the limit of about 50 MB.
enum Memory {
    static var used: Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}
