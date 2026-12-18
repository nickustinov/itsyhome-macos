//
//  Microphone.swift
//  macOSBridge
//
//  The sound of the Mac's default microphone
//

import AVFoundation

/// Not an AVAudioEngine: that one joins the microphone with the output device,
/// and at first listens to the inputs of an audio interface instead.
final class Microphone: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {

    private let session = AVCaptureSession()
    /// Starting takes a moment, and stopping has to wait for it.
    private let queue = DispatchQueue(label: "com.itsyhome.microphone")
    private let converter: SoundConverter
    private let onSound: @Sendable (AVAudioPCMBuffer) -> Void

    /// - Parameter onSound: called on a queue of its own.
    init(format: AVAudioFormat, onSound: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        converter = SoundConverter(format: format)
        self.onSound = onSound
        super.init()
        guard let device = AVCaptureDevice.default(for: .audio) else { throw DictationError.noMicrophone }
        let input = try AVCaptureDeviceInput(device: device), output = AVCaptureAudioDataOutput()
        guard session.canAddInput(input), session.canAddOutput(output) else { throw DictationError.noMicrophone }
        session.addInput(input)
        session.addOutput(output)
        output.setSampleBufferDelegate(self, queue: queue)
    }

    func start() async {
        await withCheckedContinuation { done in
            queue.async {
                self.session.startRunning()
                done.resume()
            }
        }
    }

    func stop() async {
        await withCheckedContinuation { done in
            queue.async {
                self.session.stopRunning()
                done.resume()
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if let sound = converter.convert(sampleBuffer) { onSound(sound) }
    }
}

/// Turns a microphone's sound into another format, piece by piece.
final class SoundConverter {

    private let format: AVAudioFormat
    private var converter: AVAudioConverter?

    init(format: AVAudioFormat) {
        self.format = format
    }

    func convert(_ sampleBuffer: CMSampleBuffer) -> AVAudioPCMBuffer? {
        let count = sampleBuffer.numSamples
        guard count > 0, let description = sampleBuffer.formatDescription,
              let sound = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(cmAudioFormatDescription: description), frameCapacity: AVAudioFrameCount(count)) else { return nil }
        sound.frameLength = sound.frameCapacity
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sampleBuffer, at: 0, frameCount: Int32(count), into: sound.mutableAudioBufferList) == noErr else { return nil }

        if converter?.inputFormat != sound.format { converter = AVAudioConverter(from: sound.format, to: format) }
        let capacity = (Double(count) * format.sampleRate / sound.format.sampleRate).rounded(.up)
        guard let converter, let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(capacity)) else { return nil }
        var isUsed = false
        let status = converter.convert(to: converted, error: nil) { _, status in
            status.pointee = isUsed ? .noDataNow : .haveData
            defer { isUsed = true }
            return isUsed ? nil : sound
        }
        return status == .error || converted.frameLength == 0 ? nil : converted
    }
}
