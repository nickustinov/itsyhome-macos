//
//  SoundConverterTests.swift
//  macOSBridgeTests
//
//  What a microphone records, in the format that speech recognition wants
//

import AVFoundation
import XCTest
@testable import macOSBridge

final class SoundConverterTests: XCTestCase {

    private let speech = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!

    /// A tone, as a microphone delivers it.
    private func tone(_ format: AVAudioFormat, frames: Int, from start: Int = 0) throws -> CMSampleBuffer {
        let sound = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        sound.frameLength = sound.frameCapacity
        for frame in 0..<frames {
            sound.floatChannelData![0][frame] = Float(0.5 * sin(2 * .pi * 440 * Double(start + frame) / format.sampleRate))
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(format.sampleRate)), presentationTimeStamp: CMTime(value: CMTimeValue(start), timescale: CMTimeScale(format.sampleRate)), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: format.formatDescription, sampleCount: frames, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample), noErr)
        let result = try XCTUnwrap(sample)
        XCTAssertEqual(CMSampleBufferSetDataBufferFromAudioBufferList(result, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: sound.audioBufferList), noErr)
        CMSampleBufferSetDataReady(result)
        return result
    }

    private func loudest(_ sound: AVAudioPCMBuffer) -> Int {
        (0..<Int(sound.frameLength)).map { abs(Int(sound.int16ChannelData![0][$0])) }.max() ?? 0
    }

    func testEveryPieceComesThrough() throws {
        let microphone = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let converter = SoundConverter(format: speech)
        var frames = 0
        for piece in 0..<20 {
            let sound = try XCTUnwrap(converter.convert(try tone(microphone, frames: 512, from: piece * 512)))
            XCTAssertEqual(sound.format, speech)
            XCTAssertGreaterThan(loudest(sound), 10_000)
            frames += Int(sound.frameLength)
        }
        XCTAssertEqual(Double(frames), 20 * 512 / 3, accuracy: 60)
    }

    /// Another microphone, in the middle of it.
    func testTheFormatCanChange() throws {
        let converter = SoundConverter(format: speech)
        for rate in [44_100.0, 48_000, 16_000] {
            let microphone = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
            let sound = try XCTUnwrap(converter.convert(try tone(microphone, frames: 1024)))
            XCTAssertGreaterThan(loudest(sound), 10_000, "\(rate)")
        }
    }
}
