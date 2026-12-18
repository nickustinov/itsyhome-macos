//
//  Dictation.swift
//  macOSBridge
//
//  Writes down what is said into the Mac's microphone. Everything stays on the
//  Mac
//

import AVFoundation
import Speech

enum DictationError: Error {
    case noMicrophoneAccess
    case unsupportedLanguage
    case noMicrophone
}

/// Something that listens and writes.
protocol SpeechWriter: AnyObject {
    /// - Parameters:
    ///   - onListening: called once it listens. A language can need a download
    ///     first.
    ///   - onText: everything that was said so far, better each time.
    func start(onListening: @escaping @MainActor () -> Void, onText: @escaping @MainActor (String) -> Void) async throws
    func stop() async
}

@available(macOS 26.0, *)
@MainActor
final class Dictation: SpeechWriter {

    /// A new one each time: the Mac's microphone can be another one by then.
    private var microphone: Microphone?
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<Void, Never>?

    nonisolated init() {}

    func start(onListening: @escaping @MainActor () -> Void, onText: @escaping @MainActor (String) -> Void) async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw DictationError.noMicrophoneAccess }
        let language = Locale(identifier: Locale.preferredLanguages.first ?? Locale.current.identifier)
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: language) else { throw DictationError.unsupportedLanguage }

        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        if let download = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await download.downloadAndInstall()
        }
        try Task.checkCancellation()

        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw DictationError.unsupportedLanguage }
        let (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let microphone = try Microphone(format: format) { input.yield(AnalyzerInput(buffer: $0)) }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.input = input
        self.analyzer = analyzer
        results = Task {
            var finished = ""
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    if result.isFinal { finished += text }
                    let all = (result.isFinal ? finished : finished + text).trimmingCharacters(in: .whitespacesAndNewlines)
                    onText(all)
                }
            } catch {
                // It ends when it's stopped
            }
        }
        do {
            try await analyzer.start(inputSequence: stream)
            try Task.checkCancellation()
            // From here on, stopping it waits for the start
            self.microphone = microphone
            await microphone.start()
            try Task.checkCancellation()
        } catch {
            await stop()
            throw error
        }
        onListening()
    }

    /// Waits for the last words to be written.
    func stop() async {
        let (microphone, input, analyzer, results) = (microphone, input, analyzer, results)
        (self.microphone, self.input, self.analyzer, self.results) = (nil, nil, nil, nil)
        await microphone?.stop()
        input?.finish()
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        await results?.value
    }
}
