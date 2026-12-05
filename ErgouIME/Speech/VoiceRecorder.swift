// ergou-ime — microphone capture for push-to-talk (M2 T2.2).
// SPDX-License-Identifier: GPL-3.0-only
//
// Captured audio → 16 kHz mono Float32, kept in memory only and capped
// (maxSeconds). Nothing is written to disk (Privacy rule 7).
//
// The capture device itself is a CaptureBackend (HALCapture in the app, a
// fake in tests). Every call into it runs on `audio`, never on the caller's
// thread: on 2026-12-05 AVAudioEngine spun forever inside CoreAudio while
// the input method's main thread waited for it, and every app typing
// through 二狗 froze with it. So:
//
//   I1  start() returns within `startTimeout` whatever the backend does.
//   I2  stop() never waits for the backend.
//   I3  while a backend call has been running longer than `startTimeout`,
//       start() fails at once (no pile-up of stuck work).
//   I4  stop() returns exactly the samples delivered by this recording, in
//       order: nothing from an earlier recording, nothing after stop().
//   I5  a backend that opened after start() gave up on it is closed again.
//   I6  at most `capacity` samples are kept.
//
// tests/swift/VoiceRecorderTests.swift checks each one on random runs.

import AVFoundation

/// One microphone being captured.
protocol CaptureBackend: AnyObject {
    /// Opens `device` (nil = system default) and starts delivering buffers,
    /// in order, on any thread. May block. Returns the device's name.
    func open(device: AudioDeviceID?, deliver: @escaping (AVAudioPCMBuffer) -> Void) throws -> String?
    /// Stops delivering and releases the device. May block.
    func close()
}

enum CaptureError: Error {
    /// The audio system did not answer in time; nothing was started.
    case notResponding
    case noDevice
    case status(OSStatus)
}

/// The samples of one recording, shared between the capture thread and the
/// session. Thread-safe; never holds more than `capacity` samples.
final class SampleStore {
    let capacity: Int
    private var samples: [Float] = []
    private let lock = NSLock()

    init(capacity: Int) { self.capacity = max(0, capacity) }

    var count: Int { lock.lock(); defer { lock.unlock() }; return samples.count }

    /// Appends what fits under the cap; the rest is dropped.
    func append(_ new: UnsafeBufferPointer<Float>) {
        lock.lock(); defer { lock.unlock() }
        let room = capacity - samples.count
        guard room > 0 else { return }
        samples.append(contentsOf: new.prefix(room))
    }

    /// The samples from `index` on (for segmenting while recording).
    func copy(from index: Int) -> [Float] {
        lock.lock(); defer { lock.unlock() }
        guard index < samples.count else { return [] }
        return Array(samples[max(0, index)...])
    }

    /// Everything kept so far; the store is empty afterwards.
    func take() -> [Float] {
        lock.lock(); defer { lock.unlock() }
        let out = samples
        samples = []
        return out
    }
}

/// Any PCM format → 16 kHz mono Float32.
final class MonoConverter {
    let target: AVAudioFormat
    private var converter: AVAudioConverter?

    init(sampleRate: Double) {
        target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate,
                               channels: 1, interleaved: false)!
    }

    /// Converted samples of `buffer`; empty if it cannot be converted.
    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard buffer.frameLength > 0, buffer.format.sampleRate > 0 else { return nil }
        if converter == nil || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
        }
        guard let converter else { return nil }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 64)
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, out.frameLength > 0 else { return nil }
        return out
    }
}

final class VoiceRecorder {
    static let sampleRate: Double = 16_000
    /// Long dictation is split into segments (SpeechSegmenter), so the cap is
    /// about memory only: 20 min ≈ 77 MB of Float32 (D: 60 s was too short).
    static let maxSeconds = 20 * 60

    /// Input level 0…1 (RMS on a dB scale), called on the main queue ~30×/s.
    var onLevel: ((Float) -> Void)?

    private let makeBackend: () -> CaptureBackend
    private let startTimeout: TimeInterval
    private let store: SampleStore
    private let audio = DispatchQueue(label: "com.codamon.ergou.voice.audio")

    // Guarded by `lock`.
    private let lock = NSLock()
    private var recording = 0            // id of the current recording; 0 = none
    private var lastID = 0
    private var backend: CaptureBackend?
    private var converter: MonoConverter?
    private var busySince: TimeInterval? // a backend call is running since
    private var lastLevelAt: TimeInterval = 0

    init(startTimeout: TimeInterval = 2, capacity: Int = Int(VoiceRecorder.sampleRate) * VoiceRecorder.maxSeconds,
         backend: @escaping () -> CaptureBackend) {
        self.startTimeout = startTimeout
        self.store = SampleStore(capacity: capacity)
        self.makeBackend = backend
    }

    enum Permission { case granted, denied, undetermined }

    static var permission: Permission {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .granted
        case .notDetermined: return .undetermined
        default: return .denied
        }
    }

    static func requestPermission(_ done: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { done(ok) } }
    }

    var isRecording: Bool { lock.lock(); defer { lock.unlock() }; return recording != 0 }

    /// Samples recorded so far.
    var count: Int { store.count }

    /// A copy of the samples from `index` on.
    func copy(from index: Int) -> [Float] { store.copy(from: index) }

    /// Starts recording from the device `choose` returns (nil = the system
    /// default; it runs on the audio queue, as it asks Core Audio). If that
    /// device will not open, records from the default. Returns the name of
    /// the device recording. Throws CaptureError.notResponding when the
    /// audio system does not answer within `startTimeout`.
    @discardableResult
    func start(choose: @escaping () -> AudioDeviceID? = { nil }) throws -> String? {
        lock.lock()
        if recording != 0 { lock.unlock(); return nil }
        if let since = busySince, now() - since > startTimeout {
            lock.unlock()
            throw CaptureError.notResponding                       // I3
        }
        lastID += 1
        let id = lastID
        _ = store.take()
        // Recording from here on, so the first buffers are kept; undone below
        // if the device does not open.
        recording = id
        converter = MonoConverter(sampleRate: Self.sampleRate)
        backend = nil
        lock.unlock()
        func undo() {
            lock.lock()
            if recording == id { recording = 0; converter = nil }
            lock.unlock()
            _ = store.take()
        }

        let attempt = Attempt()
        let backend = makeBackend()
        audio.async { [self] in
            busy(true)
            defer { busy(false) }
            let result: Result<String?, Error>
            let deliver: (AVAudioPCMBuffer) -> Void = { [weak self] buffer in self?.deliver(buffer, recording: id) }
            let device = choose()
            do {
                result = .success(try backend.open(device: device, deliver: deliver))
            } catch where device != nil {
                // The chosen mic would not open: record from the system
                // default rather than not at all.
                Log.speech.error("Chosen microphone failed; using the system default")
                result = Result { try backend.open(device: nil, deliver: deliver) }
            } catch {
                result = .failure(error)
            }
            if !attempt.finish(result), case .success = result {
                backend.close()                                     // I5
            }
        }
        guard let result = attempt.wait(startTimeout) else {        // I1
            undo()
            Log.speech.error("audio system did not answer in \(self.startTimeout, privacy: .public) s")
            throw CaptureError.notResponding
        }
        let name: String?
        do { name = try result.get() } catch { undo(); throw error }
        lock.lock()
        let current = recording == id
        if current { self.backend = backend }
        lock.unlock()
        if !current { audio.async { backend.close() } }             // stopped meanwhile (I5)
        return name
    }

    /// Stops and returns everything recorded since start().
    func stop() -> [Float] {
        lock.lock()
        guard recording != 0 else { lock.unlock(); return [] }
        recording = 0                                               // I4: later buffers are dropped
        let backend = self.backend
        self.backend = nil
        converter = nil
        lock.unlock()
        if let backend {
            audio.async { [self] in                                 // I2
                busy(true)
                backend.close()
                busy(false)
            }
        }
        return store.take()
    }

    // MARK: -

    private func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func busy(_ on: Bool) {
        lock.lock(); busySince = on ? now() : nil; lock.unlock()
    }

    private func deliver(_ buffer: AVAudioPCMBuffer, recording id: Int) {
        // The lock is held while appending so that stop() cannot take the
        // store between the check and the append (I4).
        lock.lock(); defer { lock.unlock() }
        guard id == recording, let converter, let out = converter.convert(buffer),
              let channel = out.floatChannelData else { return }
        let frame = UnsafeBufferPointer(start: channel[0], count: Int(out.frameLength))
        store.append(frame)
        reportLevel(frame)
    }

    private func reportLevel(_ frame: UnsafeBufferPointer<Float>) {
        let t = now()
        guard t - lastLevelAt >= 1.0 / 30, let onLevel else { return }
        lastLevelAt = t
        var sum: Float = 0
        for x in frame { sum += x * x }
        let level = Self.level(rms: (sum / Float(max(frame.count, 1))).squareRoot())
        DispatchQueue.main.async { onLevel(level) }
    }

    /// Speech on the built-in mic sits around -45…-25 dBFS; the old
    /// -50…0 dB mapping kept the bars nearly flat (D's photo, 2026-11-09).
    /// -58 dB → 0, -18 dB → 1, with a curve that lifts normal speech.
    static func level(rms: Float) -> Float {
        guard rms.isFinite else { return 0 }
        let db = 20 * log10(max(rms, 1e-6))
        return pow(min(max((db + 58) / 40, 0), 1), 0.7)
    }
}

/// The hand-over between start() and the audio queue: whichever comes
/// second learns whether the other one is still interested.
private final class Attempt {
    private let lock = NSLock()
    private let done = DispatchSemaphore(value: 0)
    private var result: Result<String?, Error>?
    private var abandoned = false

    /// Audio queue: hands the result over. False when start() gave up.
    func finish(_ r: Result<String?, Error>) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if abandoned { return false }
        result = r
        done.signal()
        return true
    }

    /// start(): the result, or nil after `timeout` (and then never).
    func wait(_ timeout: TimeInterval) -> Result<String?, Error>? {
        _ = done.wait(timeout: .now() + timeout)
        lock.lock(); defer { lock.unlock() }
        if result == nil { abandoned = true }
        return result
    }
}
