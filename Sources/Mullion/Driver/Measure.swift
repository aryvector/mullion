#if DEBUG
    import Darwin
    import Foundation

    /// Readings of this process for the budget tests. Each is one system call; none needs special rights.
    enum Measure {
        /// Processor time the calling thread has used, in nanoseconds.
        static func threadNanoseconds() -> UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }

        /// Processor time of all threads of the process, in nanoseconds.
        static func processNanoseconds() -> UInt64 { clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) }

        /// The bytes the app itself holds from the allocator, all zones together. The pixels the system keeps
        /// for layers are not in it, so it is the reading that shows whether the library's own memory grows.
        static func heapInUse() -> Int {
            var statistics = malloc_statistics_t()
            malloc_zone_statistics(nil, &statistics)
            return statistics.size_in_use
        }

        /// The memory footprint as macOS counts it, in bytes. Zero when the system refuses the reading.
        static func footprint() -> UInt64 {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
                }
            }
            return result == KERN_SUCCESS ? info.phys_footprint : 0
        }

        /// Milliseconds since the system started this process.
        static func sinceStart() -> Double {
            var names = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.size
            guard sysctl(&names, UInt32(names.count), &info, &size, nil, 0) == 0 else { return 0 }
            let start = info.kp_proc.p_starttime
            let started = Double(start.tv_sec) + Double(start.tv_usec) / 1e6
            return (Date().timeIntervalSince1970 - started) * 1000
        }
    }
#endif
