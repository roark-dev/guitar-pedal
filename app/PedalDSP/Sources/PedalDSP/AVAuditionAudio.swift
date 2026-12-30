#if canImport(AVFoundation)
import AVFoundation
import CAuditionSupport
import Foundation

/// `AuditionAudioBackend` on AVAudioEngine.
///
/// Output: an `AVAudioSourceNode` (mono, at the output hardware rate) whose render block
/// is one C call, `aud_render`. Input (optional): the engine's input node feeds an
/// `AVAudioSinkNode` whose block is one C call, `aud_push_input_*`; the two meet in the
/// C ring buffer. No Swift object is touched on the render threads.
///
/// Permissions: `NSMicrophoneUsageDescription` in both Info.plists and, on macOS, the
/// `com.apple.security.device.audio-input` sandbox entitlement (both in project.yml).
///
/// Nothing audio-related is created at launch: the `AVAudioEngine` exists from the first
/// `start()` (or sample-rate query) on, and the input node is never touched — not even
/// its format — unless Live input was chosen and permission granted. That keeps the
/// console free of CoreAudio converter warnings when the app merely opens.
@MainActor
public final class AVAuditionAudio: AuditionAudioBackend {

    private var engine: AVAudioEngine?
    private var source: AVAudioSourceNode?
    private var sink: AVAudioSinkNode?
    private var observer: NSObjectProtocol?
    public var onConfigurationChange: (@MainActor () -> Void)?

    public init() {}

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// The engine, created on first use.
    private func audioEngine() -> AVAudioEngine {
        if let engine { return engine }
        let e = AVAudioEngine()
        engine = e
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: e, queue: .main
        ) { [weak self] _ in
            // The engine stops itself on a configuration change; let the state machine
            // rebuild at the new sample rate.
            MainActor.assumeIsolated {
                self?.onConfigurationChange?()
            }
        }
        return e
    }

    public var outputSampleRate: Double {
        let rate = audioEngine().outputNode.outputFormat(forBus: 0).sampleRate
        return rate > 0 ? rate : 48_000
    }

    public var isRunning: Bool { engine?.isRunning ?? false }

    public func requestInputPermission() async -> Bool {
        #if os(iOS)
        return await AVAudioApplication.requestRecordPermission()
        #else
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
        #endif
    }

    public func start(renderer: AuditionRenderer, wantsInput: Bool) throws {
        stop()
        let engine = audioEngine()
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        if wantsInput {
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.defaultToSpeaker, .allowBluetoothA2DP, .allowAirPlay])
        } else {
            try session.setCategory(.playback, mode: .default)
        }
        try? session.setPreferredIOBufferDuration(0.005)
        try session.setActive(true)
        #endif

        let rate = renderer.sampleRate > 0 ? renderer.sampleRate : outputSampleRate
        guard let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else {
            throw AVAuditionError.format
        }
        let state = renderer
        let src = AVAudioSourceNode(format: mono) { _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard let first = buffers.first, let data = first.mData else { return noErr }
            // Mono format → exactly one buffer.
            aud_render(state.state, data.assumingMemoryBound(to: Float.self), Int32(frameCount))
            return noErr
        }
        engine.attach(src)
        engine.connect(src, to: engine.mainMixerNode, format: mono)
        source = src

        if wantsInput {
            // Only here is the input node ever instantiated/probed (Live input chosen and
            // permission granted by AuditionEngine before this call).
            let input = engine.inputNode
            let inFormat = input.outputFormat(forBus: 0)
            guard inFormat.channelCount > 0, inFormat.sampleRate > 0 else {
                throw AVAuditionError.noInput
            }
            let ratio = inFormat.sampleRate / rate
            let channels = Int32(inFormat.channelCount)
            let interleaved = inFormat.isInterleaved
            let snk = AVAudioSinkNode { _, frameCount, audioBufferList -> OSStatus in
                let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: audioBufferList))
                let count = buffers.count
                guard count > 0 else { return noErr }
                if interleaved || count == 1 {
                    guard let data = buffers[0].mData else { return noErr }
                    let nch = interleaved ? channels : 1
                    aud_push_input_interleaved(state.state, data.assumingMemoryBound(to: Float.self), nch, Int32(frameCount), ratio)
                } else {
                    // Planar: hand the channel pointers over without heap allocation.
                    withUnsafeTemporaryAllocation(of: UnsafePointer<Float>?.self, capacity: count) { ptrs in
                        for i in 0..<count {
                            ptrs[i] = buffers[i].mData.map { UnsafePointer($0.assumingMemoryBound(to: Float.self)) }
                        }
                        aud_push_input_planar(state.state, ptrs.baseAddress, Int32(count), Int32(frameCount), ratio)
                    }
                }
                return noErr
            }
            engine.attach(snk)
            engine.connect(input, to: snk, format: inFormat)
            sink = snk
        }

        engine.mainMixerNode.outputVolume = 1
        engine.prepare()
        try engine.start()
    }

    public func stop() {
        guard let engine else { return }
        if engine.isRunning { engine.stop() }
        if let source {
            engine.disconnectNodeOutput(source)
            engine.detach(source)
        }
        if let sink {
            engine.disconnectNodeInput(sink)
            engine.detach(sink)
        }
        source = nil
        sink = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}

public enum AVAuditionError: Error, LocalizedError {
    case format, noInput
    public var errorDescription: String? {
        switch self {
        case .format: return "The audio output format could not be created."
        case .noInput: return "No audio input device is available."
        }
    }
}
#endif
