//
//  SentenceText.swift
//  macOSBridge
//
//  A sentence to search in, whatever its capitals, accents and widths
//

import Foundation

/// The folded text has as many characters as the original, so that a place in
/// one is the same place in the other.
struct SentenceText {

    typealias Place = Range<Int>

    let original: [Character]
    let folded: String

    init(_ sentence: String) {
        original = Array(sentence.precomposedStringWithCanonicalMapping)
        folded = String(original.map(Self.fold))
    }

    private static func fold(_ character: Character) -> Character {
        if "’‘`´".contains(character) { return "'" }
        // Without accents, kana would become other kana
        let isLatin = character.unicodeScalars.allSatisfy { $0.value < 0x2E80 }
        let options: String.CompareOptions = isLatin ? [.caseInsensitive, .diacriticInsensitive] : [.caseInsensitive, .widthInsensitive]
        let folded = String(character).folding(options: options, locale: nil)
        return folded.count == 1 ? folded.first! : character
    }

    static func fold(_ string: String) -> String {
        String(string.precomposedStringWithCanonicalMapping.map(fold))
    }

    var all: Place { 0..<original.count }

    func text(_ place: Place) -> String { String(original[place]) }

    func foldedText(_ place: Place) -> String {
        String(folded[index(place.lowerBound)..<index(place.upperBound)])
    }

    private func index(_ offset: Int) -> String.Index { folded.index(folded.startIndex, offsetBy: offset) }

    private func place(_ range: Range<String.Index>) -> Place {
        let start = folded.distance(from: folded.startIndex, to: range.lowerBound)
        return start..<(start + folded.distance(from: range.lowerBound, to: range.upperBound))
    }

    // MARK: - Searching

    struct Match {
        let place: Place
        private let groups: [String: String]

        fileprivate init(_ place: Place, _ groups: [String: String]) {
            self.place = place
            self.groups = groups
        }

        /// What a named group matched, nil if it's not part of the match.
        subscript(_ name: String) -> String? { groups[name] }
    }

    func matches(_ pattern: SentencePattern, in place: Place? = nil) -> [Match] {
        let range = place.map { index($0.lowerBound)..<index($0.upperBound) } ?? folded.startIndex..<folded.endIndex
        return pattern.regex.matches(in: folded, options: [.withTransparentBounds], range: NSRange(range, in: folded)).compactMap { result in
            guard let found = Range(result.range, in: folded) else { return nil }
            let groups = pattern.groups.compactMap { name in
                Range(result.range(withName: name), in: folded).map { (name, String(folded[$0])) }
            }
            return Match(self.place(found), Dictionary(uniqueKeysWithValues: groups))
        }
    }

    /// The match that ends right before a place.
    func match(_ pattern: SentencePattern, before place: Int) -> Place? {
        matches(pattern, in: 0..<place).last { $0.place.upperBound == place && !$0.place.isEmpty }?.place
    }

    /// The match that starts right at a place.
    func match(_ pattern: SentencePattern, at place: Int) -> Place? {
        matches(pattern, in: place..<original.count).first { $0.place.lowerBound == place && !$0.place.isEmpty }?.place
    }
}

/// A regular expression for folded text.
struct SentencePattern {

    let regex: NSRegularExpression
    let groups: [String]

    /// Not in the middle of a word or a number. Chinese and Japanese have no
    /// spaces, so there every place is an edge.
    private static let edge = "(?:(?<![a-z0-9])|(?![a-z0-9]))"

    /// - Parameter isWhole: the words may not be a part of longer ones.
    init(_ pattern: String, isWhole: Bool = true) {
        // The one letter that folding can't make the same length
        let pattern = pattern.replacingOccurrences(of: "ss", with: "(?:ss|ß)")
        let full = isWhole ? "\(Self.edge)(?:\(pattern))\(Self.edge)" : pattern
        do {
            regex = try NSRegularExpression(pattern: full)
        } catch {
            preconditionFailure("\(error): \(full)")
        }
        groups = Array(Set(pattern.matches(of: #/\(\?<([a-zA-Z][a-zA-Z0-9]*)>/#).map { String($0.output.1) }))
    }

    func isMissing(in text: String) -> Bool {
        SentenceText(text).matches(self).isEmpty
    }

    /// Right before something, with the space between them.
    init(before words: String) {
        self.init("(?<![a-z0-9])(?:\(words))\\s*$", isWhole: false)
    }

    /// Right after something, with the space between them.
    init(after words: String) {
        self.init("^\\s*(?:\(words))", isWhole: false)
    }
}
