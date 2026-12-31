import Foundation

/// Counts frames as they really came on screen, by part of the opening. Metal reports them on threads of its own.
nonisolated final class Meter: @unchecked Sendable {
    private struct Part {
        var name: String
        var gaps: [Double] = [], cpu: [Double] = [], gpu: [Double] = []
    }
    private let lock = NSLock()
    private var parts: [Part] = [], isRunning = false, run = ""
    private var last: Double = 0, recent: [Double] = [], told: Double = 0

    func start(_ run: String) {
        lock.withLock { self.run = run; parts = []; isRunning = true; last = 0 }
    }

    private func index(_ name: String) -> Int {
        if let i = parts.firstIndex(where: { $0.name == name }) { return i }
        parts.append(Part(name: name))
        return parts.count - 1
    }

    func presented(at time: Double, part: String, cpu: Double) {
        // 0 is a frame that never came on screen.
        guard time > 0 else { return }
        lock.withLock {
            if last > 0 {
                let gap = time - last
                recent.append(gap)
                if recent.count > 120 { recent.removeFirst() }
                if isRunning {
                    let i = index(part)
                    parts[i].gaps.append(gap)
                    parts[i].cpu.append(cpu)
                }
            }
            last = time
        }
    }

    func drew(part: String, gpu: Double) {
        lock.withLock { if isRunning { parts[index(part)].gpu.append(gpu) } }
    }

    /// The rate of the last two seconds or so, twice a second.
    func now() -> String? {
        lock.withLock {
            guard !recent.isEmpty, last - told > 0.5 else { return nil }
            told = last
            return String(format: "%.0f fps, longest %.1f ms", Double(recent.count) / recent.reduce(0, +), recent.max()! * 1000)
        }
    }

    /// Writes measurements.json to the app's documents, and prints it.
    func finish(sharpness: Int, maximum: Int) {
        let parts = lock.withLock { isRunning = false; return self.parts }
        /// The value that this share of them stays below, in milliseconds.
        func sorted(_ x: [Double], _ share: Double) -> Double { x.isEmpty ? 0 : (x.sorted()[min(x.count - 1, Int(Double(x.count) * share))] * 100_000).rounded() / 100 }
        let run = lock.withLock { self.run }
        let expected = 1 / Double(maximum)
        let report: [String: Any] = [
            "run": run, "pixelsPerPoint": sharpness, "displayMaximum": maximum, "thermalState": ProcessInfo.processInfo.thermalState.rawValue, "lowPower": ProcessInfo.processInfo.isLowPowerModeEnabled,
            "parts": parts.filter { !$0.gaps.isEmpty }.map { p -> [String: Any] in [
                "part": p.name, "frames": p.gaps.count, "seconds": (p.gaps.reduce(0, +) * 100).rounded() / 100,
                "fps": (Double(p.gaps.count) / p.gaps.reduce(0, +) * 10).rounded() / 10,
                "lateFrames": p.gaps.filter { $0 > expected * 1.5 }.count,
                "gapMs99": sorted(p.gaps, 0.99), "gapMsMax": sorted(p.gaps, 1),
                "cpuMs50": sorted(p.cpu, 0.5), "cpuMs99": sorted(p.cpu, 0.99), "gpuMs50": sorted(p.gpu, 0.5), "gpuMs99": sorted(p.gpu, 0.99),
            ] },
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: URL.documentsDirectory.appending(path: "measurements.json"))
        print(String(decoding: data, as: UTF8.self))
        print("measured")
        fflush(stdout)
    }
}
