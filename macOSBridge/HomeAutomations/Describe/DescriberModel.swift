//
//  DescriberModel.swift
//  macOSBridge
//
//  What a language model is asked while reading a sentence
//

import Foundation

/// The words of a sentence without its times: what happens or must be so, and
/// what to do about it.
struct SentenceCut: Equatable {
    var circumstances: [String]
    var actions: [String]
}

/// The model gave no answer. Apple's safety filter refuses some harmless
/// sentences, and the reading goes on without it.
struct DescriberRefusal: Error {}

/// The model only sorts words and chooses from lists. Everything it says is
/// checked against the sentence. Throws `DescriberRefusal` for what it won't
/// answer.
protocol DescriberModel {
    func cut(_ sentence: String) async throws -> SentenceCut
    /// The option that says the same as some words.
    func choose(_ words: String, from options: [String], isAction: Bool) async throws -> String
}

#if canImport(FoundationModels)
import FoundationModels

/// Apple's on-device model.
@available(macOS 26.0, *)
struct AppleDescriberModel: DescriberModel {

    @Generable
    struct Cut {
        @Guide(description: "Words for each thing that happens or is so, such as a door opening or somebody being home; empty if there is none", .maximumCount(6))
        var circumstances: [String]
        @Guide(description: "Words for each thing to do, one per device or scene", .maximumCount(8))
        var actions: [String]
    }

    /// Always the same answer to the same words. Without a limit it can go on
    /// for minutes about very short ones.
    private static let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 300)

    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    static func supports(_ locale: Locale) -> Bool { SystemLanguageModel.default.supportsLocale(locale) }

    func cut(_ sentence: String) async throws -> SentenceCut {
        let session = LanguageModelSession {
            "The user tells in any language what a smart home should do, and when. Sort the words into circumstances and actions, copied exactly, leaving nothing out. They can come in any order."
        }
        let cut = try await Self.answer { try await session.respond(to: sentence, generating: Cut.self, options: Self.options).content }
        return SentenceCut(circumstances: cut.circumstances, actions: cut.actions)
    }

    private static func answer<Content>(_ ask: () async throws -> Content) async throws -> Content {
        do {
            return try await ask()
        } catch {
            try Task.checkCancellation()
            throw DescriberRefusal()
        }
    }

    func choose(_ words: String, from options: [String], isAction: Bool) async throws -> String {
        let option = DynamicGenerationSchema(name: "Option", anyOf: options)
        let choice = DynamicGenerationSchema(name: "Choice", properties: [.init(name: "sameMeaning", schema: option)])
        let schema = try GenerationSchema(root: choice, dependencies: [])
        let session = LanguageModelSession {
            isAction
                ? "The user describes what to do in their smart home."
                : "The user describes what happens or is so in their home."
            "The words can be in any language. Choose the option that says the same."
        }
        let content = try await Self.answer { try await session.respond(to: "Words: \(words)", schema: schema, options: Self.options).content }
        return try content.value(String.self, forProperty: "sameMeaning")
    }
}
#endif
