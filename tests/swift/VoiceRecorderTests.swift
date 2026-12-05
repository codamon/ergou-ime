// ergou-ime — property tests for VoiceRecorder (invariants I1–I6 in
// VoiceRecorder.swift) and the bugs fixed in microphone capture.
// SPDX-License-Identifier: GPL-3.0-only
//
// Random runs use a seeded generator: a failure names its seed and can be
// replayed.

import AVFoundation
import Foundation

/// SplitMix64: small, seeded, the same on every Mac.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Counts devices open at once across all fake backends.
final class OpenCounter {
    private let lock = NSLock()
    private var open = 0
    private(set) var made = 0
    func change(_ d: Int) { lock.lock(); open += d; lock.unlock() }
    func madeOne() { lock.lock(); made += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return open }
}

/// A capture device that opens, fails or hangs as told, and delivers
/// 16 kHz mono buffers when pushed.
final class FakeCapture: CaptureBackend {
    enum Opening { case ok, fail, failChosen, hang(TimeInterval) }
    let opening: Opening
    let closeDelay: TimeInterval
    let counter: OpenCounter
    private var deliver: ((AVAudioPCMBuffer) -> Void)?
    /// Kept after close(): buffers already on their way may still arrive.
    private var late: ((AVAudioPCMBuffer) -> Void)?
    private let lock = NSLock()
    private(set) var openedDevice: AudioDeviceID??

    init(_ opening: Opening, closeDelay: TimeInterval = 0, counter: OpenCounter) {
        self.opening = opening
        self.closeDelay = closeDelay
        self.counter = counter
        counter.madeOne()
    }

    func open(device: AudioDeviceID?, deliver: @escaping (AVAudioPCMBuffer) -> Void) throws -> String? {
        switch opening {
        case .ok: break
        case .fail: throw CaptureError.status(-1)
        case .failChosen: if device != nil { throw CaptureError.status(-2) }
        case .hang(let t): Thread.sleep(forTimeInterval: t)
        }
        lock.lock(); self.deliver = deliver; late = deliver; openedDevice = .some(device); lock.unlock()
        counter.change(+1)
        return device.map { "mic \($0)" } ?? "default"
    }

    func close() {
        Thread.sleep(forTimeInterval: closeDelay)
        lock.lock()
        let wasOpen = deliver != nil
        deliver = nil
        lock.unlock()
        if wasOpen { counter.change(-1) }
    }

    /// Delivers `values` as one buffer, as a device would; after close()
    /// as a buffer that was already on its way.
    func push(_ values: [Float]) {
        lock.lock(); let deliver = self.late; lock.unlock()
        guard let deliver, !values.isEmpty else { return }
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(values.count))!
        buffer.frameLength = AVAudioFrameCount(values.count)
        values.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: values.count) }
        deliver(buffer)
    }
}

private func elapsed(_ body: () -> Void) -> TimeInterval {
    let t0 = ProcessInfo.processInfo.systemUptime
    body()
    return ProcessInfo.processInfo.systemUptime - t0
}

/// Waits until `cond` holds (or `limit` passes); true if it held.
private func eventually(_ limit: TimeInterval = 3, _ cond: () -> Bool) -> Bool {
    let end = ProcessInfo.processInfo.systemUptime + limit
    while ProcessInfo.processInfo.systemUptime < end {
        if cond() { return true }
        Thread.sleep(forTimeInterval: 0.005)
    }
    return cond()
}

let voiceRecorderTests: [Test] = [
    ("recorder I1+I3 (bug 2026-12-05 hang): start returns in time whatever the device does", {
        // The 0.8.2 hang: Core Audio never answered and the input method's
        // main thread waited forever. Random mixes of hanging, failing and
        // working devices; start() must always come back within the timeout.
        var rng = SeededRandom(seed: 20261205)
        let counter = OpenCounter()
        let timeout = 0.15
        var next: FakeCapture.Opening = .ok
        let recorder = VoiceRecorder(startTimeout: timeout) { FakeCapture(next, counter: counter) }
        var worst: TimeInterval = 0
        for step in 0..<24 {
            switch Int.random(in: 0..<4, using: &rng) {
            case 0: next = .hang(Double.random(in: 0.2...0.5, using: &rng))
            case 1: next = .fail
            default: next = .ok
            }
            let t = elapsed { _ = try? recorder.start() }
            worst = max(worst, t)
            check(t < timeout + 0.1, "step \(step): start took \(t) s")
            _ = recorder.stop()
        }
        check(worst < timeout + 0.1, "worst start \(worst) s")
    }),
    ("recorder I3: after a hang, start fails at once, and works again once the device answers", {
        let counter = OpenCounter()
        var next: FakeCapture.Opening = .hang(0.6)
        let recorder = VoiceRecorder(startTimeout: 0.1) { FakeCapture(next, counter: counter) }
        var first: Error?
        do { try recorder.start() } catch { first = error }
        check(first.map { if case CaptureError.notResponding = $0 { return true }; return false } ?? false,
              "the hanging start reports notResponding")
        next = .ok
        Thread.sleep(forTimeInterval: 0.15)                 // the hang is now older than the timeout
        let t = elapsed {
            do { try recorder.start(); failures.append("\(currentTest): started while the device hangs") } catch {}
        }
        check(t < 0.05, "fails at once while stuck (took \(t) s)")
        check(eventually { (try? recorder.start()) != nil }, "recovers after the device answers")
        _ = recorder.stop()
        check(eventually { counter.value == 0 }, "I5: the late-opening device was closed again (\(counter.value) open)")
    }),
    ("recorder I2: stop never waits for the device to close", {
        let counter = OpenCounter()
        let recorder = VoiceRecorder(startTimeout: 0.5) { FakeCapture(.ok, closeDelay: 0.4, counter: counter) }
        for _ in 0..<3 {
            _ = try? recorder.start()
            let t = elapsed { _ = recorder.stop() }
            check(t < 0.05, "stop took \(t) s")
        }
        check(eventually { counter.value == 0 }, "all closed in the end")
    }),
    ("recorder I4+I6: stop returns exactly this recording's samples, in order, capped", {
        // Random runs of start / push / stop / failing starts, against a
        // model of what each stop must return.
        for seed in 1...40 as ClosedRange<UInt64> {
            var rng = SeededRandom(seed: seed)
            let counter = OpenCounter()
            let capacity = Int.random(in: 1...3000, using: &rng)
            var fakes: [FakeCapture] = []
            var next: FakeCapture.Opening = .ok
            let recorder = VoiceRecorder(startTimeout: 1, capacity: capacity) {
                let f = FakeCapture(next, counter: counter); fakes.append(f); return f
            }
            var model: [Float]? = nil                     // nil = not recording
            var tag: Float = 0
            for _ in 0..<60 {
                switch Int.random(in: 0..<10, using: &rng) {
                case 0, 1:
                    next = Bool.random(using: &rng) ? .ok : .fail
                    let ok = (try? recorder.start()) != nil
                    if model == nil {
                        if case .ok = next { check(ok, "seed \(seed): start works"); model = [] }
                        else { check(!ok, "seed \(seed): a failing device does not start") }
                    }
                case 2:
                    let got = recorder.stop()
                    expect(got, model.map { Array($0.prefix(capacity)) } ?? [], "seed \(seed): stop")
                    model = nil
                default:
                    tag += 1
                    let values = (0..<Int.random(in: 1...400, using: &rng)).map { Float($0 % 7) * 0.01 + tag * 0.0001 }
                    // Every device ever made is pushed: old ones must not reach a new recording.
                    for f in fakes { f.push(values) }
                    if model != nil { model! += values }
                    check(recorder.count <= capacity, "seed \(seed): I6 count \(recorder.count) > \(capacity)")
                }
                expect(recorder.isRecording, model != nil, "seed \(seed): isRecording")
            }
            _ = recorder.stop()
            check(eventually { counter.value == 0 }, "seed \(seed): I5 every device closed")
        }
    }),
    ("recorder I4+I7 under load: buffers racing stop() never leak (not recording ⇒ nothing kept)", {
        // A device thread keeps delivering while start/stop alternate. Each
        // buffer carries the number of the recording it was captured for.
        let counter = OpenCounter()
        var current: FakeCapture?
        let lock = NSLock()
        let recorder = VoiceRecorder(startTimeout: 1) {
            let f = FakeCapture(.ok, counter: counter)
            lock.lock(); current = f; lock.unlock()
            return f
        }
        var round: Float = 0
        let roundLock = lock                                // one lock: device and round read together
        var running = true
        let pusher = Thread {
            while true {
                lock.lock(); let f = current, r = round, go = running; lock.unlock()
                if !go { break }
                f?.push(Array(repeating: r, count: 32))
            }
        }
        pusher.start()
        var leaks = 0, mixed = 0
        for i in 1...1500 {
            roundLock.lock(); round = Float(i); roundLock.unlock()
            _ = try? recorder.start()
            Thread.sleep(forTimeInterval: 0.0005)
            let got = recorder.stop()
            if got.contains(where: { $0 != Float(i) }) { mixed += 1 }
            roundLock.lock(); round = -1; roundLock.unlock()     // late buffers from here on are stale
            if recorder.count != 0 { leaks += 1 }
        }
        roundLock.lock(); running = false; roundLock.unlock()
        expect(mixed, 0, "recordings with someone else's samples")
        expect(leaks, 0, "times samples were kept while not recording")
        check(eventually { counter.value == 0 }, "every device closed")
    }),
    ("recorder: a fresh device for every recording (bug 2026-11-10 -10868 after switching mics)", {
        let counter = OpenCounter()
        let recorder = VoiceRecorder(startTimeout: 1) { FakeCapture(.ok, counter: counter) }
        for _ in 0..<5 { _ = try? recorder.start(); _ = recorder.stop() }
        expect(counter.made, 5, "one backend per start, never reused")
    }),
    ("recorder: chosen mic fails → system default (2026-11-10), decided off the caller's thread", {
        let counter = OpenCounter()
        var made: [FakeCapture] = []
        let recorder = VoiceRecorder(startTimeout: 1) { let f = FakeCapture(.failChosen, counter: counter); made.append(f); return f }
        var chooserOnMain = true
        let name = try? recorder.start { chooserOnMain = Thread.isMainThread; return 42 }
        expect(name, "default", "recording from the default")
        check(!chooserOnMain, "the microphone is chosen on the audio queue, not the caller's thread")
        var openedDefault = false
        if case .some(.none) = made.first?.openedDevice { openedDefault = true }
        check(openedDefault, "opened the default")
        _ = recorder.stop()
    }),
    ("recorder: 20 minutes kept (bug: 60 s was too short)", {
        expect(VoiceRecorder.maxSeconds, 20 * 60, "cap")
    }),
    ("store: copy(from:) is the suffix, take() empties, for any index", {
        var rng = SeededRandom(seed: 7)
        for _ in 0..<200 {
            let cap = Int.random(in: 0...50, using: &rng)
            let store = SampleStore(capacity: cap)
            var all: [Float] = []
            for _ in 0..<Int.random(in: 0...6, using: &rng) {
                let chunk = (0..<Int.random(in: 0...20, using: &rng)).map { _ in Float.random(in: -1...1, using: &rng) }
                chunk.withUnsafeBufferPointer { store.append($0) }
                all += chunk
            }
            let kept = Array(all.prefix(cap))
            expect(store.count, kept.count, "count")
            let i = Int.random(in: -5...60, using: &rng)
            expect(store.copy(from: i), i < kept.count ? Array(kept[max(0, i)...]) : [], "copy(from: \(i))")
            expect(store.take(), kept, "take")
            expect(store.count, 0, "empty after take")
        }
    }),
    ("level: 0…1, never falls as the signal grows, -58 dB → 0, -18 dB → 1 (bug 2026-11-09 flat bars)", {
        var rng = SeededRandom(seed: 9)
        var rms = (0..<500).map { _ in Float.random(in: 0...1.5, using: &rng) }
        rms += [0, 1e-9, .infinity, .nan, -1]
        for r in rms {
            let l = VoiceRecorder.level(rms: r)
            check(l >= 0 && l <= 1, "level(\(r)) = \(l) in 0…1")
        }
        let sorted = rms.filter { $0.isFinite && $0 >= 0 }.sorted()
        for (a, b) in zip(sorted, sorted.dropFirst()) {
            check(VoiceRecorder.level(rms: a) <= VoiceRecorder.level(rms: b), "monotone at \(a) → \(b)")
        }
        let db: (Float) -> Float = { powf(10, $0 / 20) }
        check(VoiceRecorder.level(rms: db(-58)) < 0.001, "-58 dB is silent")
        check(VoiceRecorder.level(rms: db(-18)) > 0.999, "-18 dB is full")
        check(VoiceRecorder.level(rms: db(-35)) > 0.5, "normal speech (-35 dB) shows more than half")
    }),
    ("converter: any rate and channel count → 16 kHz mono of the right length", {
        var rng = SeededRandom(seed: 11)
        for rate in [8_000.0, 16_000, 22_050, 24_000, 44_100, 48_000, 96_000] {
            for channels in [1, 2] as [AVAudioChannelCount] {
                let converter = MonoConverter(sampleRate: 16_000)
                let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: channels, interleaved: false)!
                var inFrames = 0, outFrames = 0
                for _ in 0..<20 {
                    let n = Int.random(in: 256...4096, using: &rng)
                    let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
                    b.frameLength = AVAudioFrameCount(n)
                    for c in 0..<Int(channels) { for i in 0..<n { b.floatChannelData![c][i] = sinf(Float(i) * 0.05) * 0.5 } }
                    inFrames += n
                    if let out = converter.convert(b) {
                        check(out.format.sampleRate == 16_000 && out.format.channelCount == 1, "16 kHz mono")
                        outFrames += Int(out.frameLength)
                    }
                }
                let want = Double(inFrames) * 16_000 / rate
                check(abs(Double(outFrames) - want) <= want * 0.02 + 64,
                      "\(rate) Hz × \(channels): \(outFrames) frames, want ≈ \(Int(want))")
            }
        }
    }),
]
