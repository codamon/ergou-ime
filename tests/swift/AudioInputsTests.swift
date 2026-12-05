// ergou-ime — property tests for which microphone voice input uses
// (AudioInputs.choose), over random device sets.
// SPDX-License-Identifier: GPL-3.0-only

import CoreAudio
import Foundation

private let transports: [UInt32] = [
    kAudioDeviceTransportTypeBuiltIn, kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeBluetooth,
    kAudioDeviceTransportTypeBluetoothLE, kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate,
]

private struct Case {
    var inputs: [AudioInput]
    var defaultID: AudioDeviceID?
    var lidClosed: Bool
    var chosenUID: String
    var prefer: Bool

    var result: AudioInput? {
        AudioInputs.choose(from: inputs, defaultID: defaultID, lidClosed: lidClosed,
                           chosenUID: chosenUID, preferBuiltInOverBluetooth: prefer)
    }
    var current: AudioInput? { defaultID.flatMap { id in inputs.first { $0.id == id } } }
    var chosen: AudioInput? { chosenUID.isEmpty ? nil : inputs.first { $0.uid == chosenUID } }

    static func random(_ rng: inout SeededRandom) -> Case {
        let n = Int.random(in: 0...6, using: &rng)
        let inputs = (0..<n).map { i in
            AudioInput(id: AudioDeviceID(100 + i), uid: "uid-\(i)", name: "mic \(i)",
                       transport: transports.randomElement(using: &rng)!)
        }
        let defaultID: AudioDeviceID? = [nil, 999, inputs.randomElement(using: &rng)?.id].randomElement(using: &rng)!
        let chosenUID = ["", "gone", inputs.randomElement(using: &rng)?.uid ?? ""].randomElement(using: &rng)!
        return Case(inputs: inputs, defaultID: defaultID, lidClosed: .random(using: &rng),
                    chosenUID: chosenUID, prefer: .random(using: &rng))
    }
}

private func forAll(_ property: String, _ body: (Case) -> Bool) {
    var rng = SeededRandom(seed: 424242)
    for i in 0..<5000 {
        let c = Case.random(&rng)
        if !body(c) {
            failures.append("\(currentTest): \(property) fails on case \(i): \(c)")
            return
        }
    }
}

let audioInputsTests: [Test] = [
    ("mic A1: the result is one of the devices, or nil (= system default)", {
        forAll("A1") { c in c.result.map { r in c.inputs.contains(r) } ?? true }
    }),
    ("mic A2: a chosen microphone that is connected is always used", {
        forAll("A2") { c in c.chosen.map { c.result == $0 } ?? true }
    }),
    ("mic A3 (bug 2026-11-09): lid closed, default built-in → another mic if there is one, USB first", {
        forAll("A3") { c in
            guard c.chosen == nil, c.lidClosed, c.current?.isBuiltIn == true else { return true }
            let others = c.inputs.filter { !$0.isBuiltIn }
            if others.isEmpty { return c.result == nil }
            guard let r = c.result, !r.isBuiltIn else { return false }
            return others.contains { $0.transport == kAudioDeviceTransportTypeUSB }
                ? r.transport == kAudioDeviceTransportTypeUSB : true
        }
    }),
    ("mic A4 (bug 2026-11-09): Bluetooth default, lid open, preferred → the built-in mic", {
        forAll("A4") { c in
            guard c.chosen == nil, !c.lidClosed, c.prefer, c.current?.isBluetooth == true,
                  let builtIn = c.inputs.first(where: \.isBuiltIn) else { return true }
            return c.result == builtIn
        }
    }),
    ("mic A5: otherwise the system default is left alone (nil)", {
        forAll("A5") { c in
            guard c.chosen == nil else { return true }
            let lidRule = c.lidClosed && c.current?.isBuiltIn == true
            let btRule = !c.lidClosed && c.prefer && c.current?.isBluetooth == true && c.inputs.contains(where: \.isBuiltIn)
            return lidRule || btRule || c.result == nil
        }
    }),
    ("mic counterexample C1: chosen built-in mic with the lid closed is still used (records silence)", {
        // "Never record from a closed lid" does NOT hold: the user's explicit
        // choice wins. Kept on purpose; stop() then says 麦克风没有声音（…）.
        let builtIn = AudioInput(id: 1, uid: "b", name: "MacBook", transport: kAudioDeviceTransportTypeBuiltIn)
        let usb = AudioInput(id: 2, uid: "u", name: "USB", transport: kAudioDeviceTransportTypeUSB)
        let c = Case(inputs: [builtIn, usb], defaultID: 1, lidClosed: true, chosenUID: "b", prefer: true)
        expect(c.result, builtIn, "choice wins over the closed lid")
    }),
    ("mic counterexample C2: lid closed and only the built-in mic → nil, records silence", {
        let builtIn = AudioInput(id: 1, uid: "b", name: "MacBook", transport: kAudioDeviceTransportTypeBuiltIn)
        let c = Case(inputs: [builtIn], defaultID: 1, lidClosed: true, chosenUID: "", prefer: false)
        expect(c.result, nil, "nothing better to pick")
    }),
]
