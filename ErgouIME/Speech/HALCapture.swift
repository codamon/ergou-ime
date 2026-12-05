// ergou-ime — microphone capture with the HAL output unit (AUHAL).
// SPDX-License-Identifier: GPL-3.0-only
//
// The unit is bound to its device before it is initialised, so only that
// device is opened. AVAudioEngine first opened the system default (often
// AirPods, switching them to the call profile) and followed it on its own
// threads; switching it to another microphone raced that tracking and on
// 2026-12-05 left AVFAudio spinning forever (VoiceRecorder.swift).
//
// The input bus delivers the device's own sample rate (AUHAL does not
// resample input); VoiceRecorder converts. When the device changes its
// format (a Bluetooth headset changing profile) the unit is set up again.

import AudioToolbox
import AVFoundation
import CoreAudio

final class HALCapture: CaptureBackend {
    private var unit: AudioUnit?
    private var format: AVAudioFormat?
    private var scratch: AVAudioPCMBuffer?
    private var deliver: ((AVAudioPCMBuffer) -> Void)?
    /// Buffers leave the real-time thread through this queue, in order.
    private let output = DispatchQueue(label: "com.codamon.ergou.voice.capture")
    /// Setting up and tearing down the unit.
    private let control = DispatchQueue(label: "com.codamon.ergou.voice.capture.control")

    func open(device: AudioDeviceID?, deliver: @escaping (AVAudioPCMBuffer) -> Void) throws -> String? {
        try control.sync {
            guard let id = device ?? AudioInputs.defaultInputID else { throw CaptureError.noDevice }
            self.deliver = deliver
            do {
                try setUp(device: id)
            } catch {
                tearDown()
                throw error
            }
            return AudioInputs.name(of: id)
        }
    }

    func close() {
        control.sync { tearDown() }
    }

    // MARK: - On `control`

    private func setUp(device: AudioDeviceID) throws {
        var description = AudioComponentDescription(componentType: kAudioUnitType_Output,
                                                    componentSubType: kAudioUnitSubType_HALOutput,
                                                    componentManufacturer: kAudioUnitManufacturer_Apple,
                                                    componentFlags: 0, componentFlagsMask: 0)
        guard let component = AudioComponentFindNext(nil, &description) else { throw CaptureError.noDevice }
        var instance: AudioUnit?
        try check(AudioComponentInstanceNew(component, &instance))
        guard let unit = instance else { throw CaptureError.noDevice }
        self.unit = unit

        var on: UInt32 = 1, off: UInt32 = 0
        try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1,
                                       &on, UInt32(MemoryLayout<UInt32>.size)))
        try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0,
                                       &off, UInt32(MemoryLayout<UInt32>.size)))
        var id = device
        try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                       &id, UInt32(MemoryLayout<AudioDeviceID>.size)))
        var callback = AURenderCallbackStruct(inputProc: halInputProc,
                                              inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0,
                                       &callback, UInt32(MemoryLayout<AURenderCallbackStruct>.size)))
        try matchDeviceFormat(unit)
        try check(AudioUnitInitialize(unit))
        try check(AudioUnitAddPropertyListener(unit, kAudioUnitProperty_StreamFormat, halFormatChanged,
                                               Unmanaged.passUnretained(self).toOpaque()))
        try check(AudioOutputUnitStart(unit))
    }

    /// Client side of the input bus = the device's rate and channels, Float32.
    private func matchDeviceFormat(_ unit: AudioUnit) throws {
        var hardware = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try check(AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 1,
                                       &hardware, &size))
        guard hardware.mSampleRate > 0, hardware.mChannelsPerFrame > 0,
              let client = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: hardware.mSampleRate,
                                         channels: hardware.mChannelsPerFrame, interleaved: false) else {
            throw CaptureError.noDevice
        }
        if let format, format == client { return }
        var asbd = client.streamDescription.pointee
        try check(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1,
                                       &asbd, size))
        var frames: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        if AudioUnitGetProperty(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0,
                                &frames, &size) != noErr || frames == 0 {
            frames = 4096
        }
        format = client
        scratch = AVAudioPCMBuffer(pcmFormat: client, frameCapacity: frames)
    }

    private func tearDown() {
        if let unit {
            AudioOutputUnitStop(unit)          // returns once the I/O thread has stopped calling us
            AudioUnitRemovePropertyListenerWithUserData(unit, kAudioUnitProperty_StreamFormat, halFormatChanged,
                                                        Unmanaged.passUnretained(self).toOpaque())
            AudioUnitUninitialize(unit)
            AudioComponentInstanceDispose(unit)
        }
        unit = nil
        format = nil
        scratch = nil
        deliver = nil
    }

    fileprivate func formatChanged() {
        control.async { [self] in
            guard let unit else { return }
            AudioOutputUnitStop(unit)
            AudioUnitUninitialize(unit)
            do {
                try matchDeviceFormat(unit)
                try check(AudioUnitInitialize(unit))
                try check(AudioOutputUnitStart(unit))
                Log.speech.notice("microphone format changed; capture set up again")
            } catch {
                Log.speech.error("microphone format changed and capture could not resume")
            }
        }
    }

    // MARK: - Real-time thread

    fileprivate func render(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
                            _ time: UnsafePointer<AudioTimeStamp>, _ bus: UInt32, _ frames: UInt32) -> OSStatus {
        guard let unit, let scratch, let format, let deliver, frames <= scratch.frameCapacity else { return noErr }
        scratch.frameLength = frames
        let list = UnsafeMutableAudioBufferListPointer(scratch.mutableAudioBufferList)
        for i in 0..<list.count { list[i].mDataByteSize = frames * UInt32(MemoryLayout<Float>.size) }
        let status = AudioUnitRender(unit, flags, time, bus, frames, scratch.mutableAudioBufferList)
        guard status == noErr, let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let from = scratch.floatChannelData, let to = copy.floatChannelData else { return status }
        copy.frameLength = frames
        for channel in 0..<Int(format.channelCount) {
            to[channel].update(from: from[channel], count: Int(frames))
        }
        output.async { deliver(copy) }
        return noErr
    }

    private func check(_ status: OSStatus) throws {
        if status != noErr { throw CaptureError.status(status) }
    }
}

private func halInputProc(_ refCon: UnsafeMutableRawPointer,
                          _ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
                          _ time: UnsafePointer<AudioTimeStamp>, _ bus: UInt32, _ frames: UInt32,
                          _ data: UnsafeMutablePointer<AudioBufferList>?) -> OSStatus {
    Unmanaged<HALCapture>.fromOpaque(refCon).takeUnretainedValue().render(flags, time, bus, frames)
}

private func halFormatChanged(_ refCon: UnsafeMutableRawPointer, _ unit: AudioUnit,
                              _ property: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement) {
    // Only the device side of the input bus matters.
    guard scope == kAudioUnitScope_Input, element == 1 else { return }
    Unmanaged<HALCapture>.fromOpaque(refCon).takeUnretainedValue().formatChanged()
}
