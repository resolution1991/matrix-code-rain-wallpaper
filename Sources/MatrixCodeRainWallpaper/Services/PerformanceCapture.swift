import AppKit
import MetalKit
import QuartzCore

/// Only an explicitly started sample attaches GPU/presentation callbacks or polls memory.
@MainActor
final class PerformanceCapture {
    static var active: PerformanceCapture?
    static let duration: TimeInterval = 30

    enum Work: String, CaseIterable {
        case direct = "逐屏直绘"
        case shared = "共享雨景绘制"
        case copy = "共享帧输出"
    }

    private struct GPUStats {
        var submitted = 0
        var completed = 0
        var errors = 0
        var milliseconds: [Double] = []
    }

    private enum PlaybackState: Equatable {
        case playing
        case paused(WallpaperPauseReason)
        case disconnected
    }

    private struct PlaybackChange {
        let time: TimeInterval
        let state: PlaybackState
    }

    private struct DisplayStats {
        var name: String
        var drawableSizes: Set<String> = []
        var playback: [PlaybackChange] = []
        var presentations: [TimeInterval] = []

        mutating func setPlayback(_ state: PlaybackState, at time: TimeInterval) {
            guard playback.last?.state != state else { return }
            playback.append(PlaybackChange(time: time, state: state))
        }

        func report(started: TimeInterval, ended: TimeInterval) -> String {
            let times = presentations.sorted()
            var playingSeconds: TimeInterval = 0
            var pauseSeconds: [WallpaperPauseReason: TimeInterval] = [:]
            var disconnectedSeconds: TimeInterval = 0
            var frameCount = 0
            var frameIntervals: [Double] = []

            for (index, change) in playback.enumerated() {
                let nextChange = index + 1 < playback.count ? playback[index + 1].time : ended
                let start = max(started, change.time)
                let end = min(ended, nextChange)
                guard end > start else { continue }
                switch change.state {
                case .playing:
                    playingSeconds += end - start
                    let frames = times.filter { $0 >= start && $0 < end }
                    frameCount += frames.count
                    frameIntervals += zip(frames, frames.dropFirst()).map { ($1 - $0) * 1000 }
                case .paused(let reason):
                    pauseSeconds[reason, default: 0] += end - start
                case .disconnected:
                    disconnectedSeconds += end - start
                }
            }

            var components = [name]
            if !drawableSizes.isEmpty { components.append(drawableSizes.sorted().joined(separator: ", ")) }
            if playingSeconds > 0 {
                components.append(String(format: "播放 %.1f s", playingSeconds))
                if frameCount > 0 {
                    components.append(String(format: "实际呈现 %d 帧  %.2f FPS", frameCount, Double(frameCount) / playingSeconds))
                    if let p95 = PerformanceCapture.percentile95(frameIntervals) {
                        components.append(String(format: "帧间隔 P95 %.1f ms", p95))
                    }
                } else {
                    components.append("未取得实际呈现时间戳")
                }
            } else {
                components.append("未播放")
            }
            for reason in WallpaperPauseReason.allCases {
                if let seconds = pauseSeconds[reason] {
                    components.append(String(format: "%@ %.1f s", reason.rawValue, seconds))
                }
            }
            if disconnectedSeconds > 0 {
                components.append(String(format: "断开 %.1f s", disconnectedSeconds))
            }
            return components.joined(separator: "  ")
        }
    }

    private var gpu: [Work: GPUStats] = [:]
    private var displays: [WallpaperDisplayID: DisplayStats] = [:]
    private var playback: [WallpaperDisplayID: WallpaperDisplayPlayback]?
    private var sharedSizes = Set<String>()
    private var memory: [UInt64] = []
    private var lifetimePeak: UInt64 = 0
    private(set) var configurationChanged = false
    let configuration: String
    let started: TimeInterval

    init(configuration: String, started: TimeInterval = CACurrentMediaTime()) {
        self.configuration = configuration
        self.started = started
    }

    func sampleMemory(configuration: String) {
        configurationChanged = configurationChanged || configuration != self.configuration
        var info = task_vm_info_data_t()
        let capacity = MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        if status == KERN_SUCCESS {
            memory.append(info.phys_footprint)
            lifetimePeak = max(lifetimePeak, UInt64(max(0, info.ledger_phys_footprint_peak)))
        }
    }

    func recordSubmission(_ work: Work) {
        gpu[work, default: GPUStats()].submitted += 1
    }

    func observe(_ command: MTLCommandBuffer, as work: Work, source: MTLTexture? = nil) {
        recordSubmission(work)
        if let source {
            let size = "\(source.width)×\(source.height)"
            sharedSizes.insert(size)
        }
        command.addCompletedHandler { [weak self] buffer in
            let success = buffer.status == .completed
            let start = buffer.gpuStartTime
            let end = buffer.gpuEndTime
            Task { @MainActor in self?.record(work, success: success, start: start, end: end) }
        }
    }

    func record(_ work: Work, success: Bool, start: TimeInterval, end: TimeInterval) {
        gpu[work, default: GPUStats()].completed += 1
        if !success {
            gpu[work, default: GPUStats()].errors += 1
        } else if start > 0, end > start {
            gpu[work, default: GPUStats()].milliseconds.append((end - start) * 1000)
        }
    }

    func updatePlayback(_ playback: [WallpaperDisplayID: WallpaperDisplayPlayback], at time: TimeInterval = CACurrentMediaTime()) {
        guard playback != self.playback else { return }
        if let previous = self.playback {
            configurationChanged = true
            for id in previous.keys where playback[id] == nil {
                displays[id]?.setPlayback(.disconnected, at: time)
            }
        }
        self.playback = playback
        for (id, display) in playback {
            let name = "\(display.name) [\(id.number.map(String.init) ?? "?")]"
            let state = display.pauseReason.map(PlaybackState.paused) ?? .playing
            displays[id, default: DisplayStats(name: name)].name = name
            displays[id]?.setPlayback(state, at: time)
        }
    }

    func observe(_ drawable: CAMetalDrawable, on view: MTKView) {
        guard let window = view.window as? WallpaperWindow else { return }
        let id = window.displayID
        displays[id]?.drawableSizes.insert("\(drawable.texture.width)×\(drawable.texture.height)")
        drawable.addPresentedHandler { [weak self] frame in
            let time = frame.presentedTime
            guard time > 0 else { return }
            Task { @MainActor in self?.recordPresentation(display: id, time: time) }
        }
    }

    func recordPresentation(display: WallpaperDisplayID, time: TimeInterval) {
        displays[display]?.presentations.append(time)
    }

    func report(ended: TimeInterval) -> String {
        let elapsed = max(0.001, ended - started)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        var lines = ["Matrix Code Rain \(version) · \(String(format: "%.1f", elapsed)) s", configuration]
        if configurationChanged { lines.append("采样期间屏幕、暂停状态或视觉设置有变化。") }
        if let first = memory.first, let last = memory.last, let peak = memory.max() {
            func mib(_ bytes: UInt64) -> String { String(format: "%.1f", Double(bytes) / 1_048_576) }
            lines.append("进程 physical footprint（MiB）  起始 \(mib(first))  末尾 \(mib(last))  采样峰值 \(mib(peak))")
            if lifetimePeak > 0 { lines.append("本次启动以来进程峰值  \(mib(lifetimePeak)) MiB") }
        }
        if !sharedSizes.isEmpty { lines.append("共享纹理  " + sharedSizes.sorted().joined(separator: ", ")) }
        let durations = gpu.values.flatMap(\.milliseconds)
        let gpuTime = durations.isEmpty ? "无有效 GPU 时间戳" :
            String(format: "%.2f ms/s", durations.reduce(0, +) / elapsed)
        lines.append("本应用命令缓冲 GPU 耗时累计  \(gpuTime)")
        for kind in Work.allCases {
            let value = gpu[kind] ?? GPUStats()
            var line = "\(kind.rawValue)  提交 \(value.submitted)  完成 \(value.completed)"
            if let p95 = Self.percentile95(value.milliseconds) { line += String(format: "  GPU P95 %.3f ms", p95) }
            if value.errors > 0 { line += "  错误 \(value.errors)" }
            lines.append(line)
        }
        for display in displays.values.sorted(by: { $0.name < $1.name }) {
            lines.append(display.report(started: started, ended: ended))
        }
        if displays.isEmpty { lines.append("采样期间没有检测到壁纸显示器。") }
        return lines.joined(separator: "\n")
    }

    nonisolated private static func percentile95(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.sorted()[Int(ceil(Double(values.count) * 0.95)) - 1]
    }
}
