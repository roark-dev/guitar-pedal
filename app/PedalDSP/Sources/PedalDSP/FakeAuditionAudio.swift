import CAuditionSupport
import Foundation

/// A silent `AuditionAudioBackend` for tests and SwiftUI previews: no hardware, but the
/// renderer can be pumped by hand so counters, meters and the handover guard behave as
/// they do with a real audio thread.
@MainActor
public final class FakeAuditionAudio: AuditionAudioBackend {
    public var outputSampleRate: Double
    public private(set) var isRunning = false
    public var onConfigurationChange: (@MainActor () -> Void)?

    /// What `requestInputPermission` answers.
    public var permissionAnswer = true
    /// Make `start` throw.
    public var failStart: Error?
    public private(set) var startCount = 0
    public private(set) var stopCount = 0
    public private(set) var permissionRequests = 0
    public private(set) var lastWantsInput = false
    public private(set) var renderer: AuditionRenderer?

    public init(sampleRate: Double = 48_000) {
        self.outputSampleRate = sampleRate
    }

    public func requestInputPermission() async -> Bool {
        permissionRequests += 1
        return permissionAnswer
    }

    public func start(renderer: AuditionRenderer, wantsInput: Bool) throws {
        if let failStart { throw failStart }
        self.renderer = renderer
        lastWantsInput = wantsInput
        startCount += 1
        isRunning = true
    }

    public func stop() {
        if isRunning { stopCount += 1 }
        isRunning = false
    }

    /// Pretend the audio thread ran: render `frames` through the C glue, discarding the
    /// output. Returns the peak of what was rendered.
    @discardableResult
    public func pump(frames: Int = 512) -> Float {
        guard isRunning, let r = renderer else { return 0 }
        var out = [Float](repeating: 0, count: frames)
        out.withUnsafeMutableBufferPointer { aud_render(r.state, $0.baseAddress, Int32(frames)) }
        return out.reduce(0) { max($0, abs($1)) }
    }

    /// Feed live input as if from the input device.
    public func pushInput(_ samples: [Float], ratio: Double = 1.0) {
        guard let r = renderer else { return }
        samples.withUnsafeBufferPointer { aud_push_input_interleaved(r.state, $0.baseAddress, 1, Int32(samples.count), ratio) }
    }

    public func simulateConfigurationChange(newSampleRate: Double? = nil) {
        if let newSampleRate { outputSampleRate = newSampleRate }
        isRunning = false
        onConfigurationChange?()
    }
}

/// A clock the tests advance by hand.
public final class FakeClock: AuditionClock, @unchecked Sendable {
    private let lock = NSLock()
    private var time: TimeInterval
    public init(start: TimeInterval = 1000) { time = start }
    public var now: TimeInterval {
        lock.lock(); defer { lock.unlock() }
        return time
    }
    public func advance(by seconds: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        time += seconds
    }
}
