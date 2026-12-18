//
//  HomeNames.swift
//  macOSBridge
//
//  Finds the devices, rooms and scenes that some words name
//

import Foundation
import NaturalLanguage

/// Words to compare, whatever their endings: "lights" is "light".
struct WordSet {

    private static let small: Set<String> = [
        // "Living room" is "living"
        "room", "rooms", "zimmer", "raum",
        "the", "a", "an", "my", "our", "of", "in", "on", "at", "to", "and", "or", "is", "it", "der", "die", "das", "den", "dem", "des", "im", "am", "und", "oder",
        "el", "la", "los", "las", "de", "del", "en", "y", "o", "le", "les", "du", "d", "l", "s", "et", "ou", "il", "lo", "gli", "i", "di", "della", "e", "os", "as", "do", "da", "dos", "das", "um", "uma", "no", "na",
        "の", "を", "に", "が", "は", "で", "と", "も", "へ", "的", "了", "把", "을", "를", "이", "가", "은", "는", "의", "에"
    ]

    /// What words of one meaning can differ by. Not the t of "closet".
    private static let endings: Set<Substring> = ["", "s", "es", "e", "n", "en", "er", "ern", "em", "r", "a", "o", "as", "os", "i", "x"]

    let words: [String]

    init(_ text: String) {
        words = Self.split(SentenceText(text)).map(\.word)
    }

    /// With where they are.
    static func split(_ text: SentenceText) -> [(word: String, place: SentenceText.Place)] {
        let folded = text.folded
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = folded
        return tokenizer.tokens(for: folded.startIndex..<folded.endIndex)
            .flatMap { folded[$0].split(separator: "'") }
            .filter { !small.contains(String($0)) }
            .map { word in
                let start = folded.distance(from: folded.startIndex, to: word.startIndex)
                return (String(word), start..<(start + word.count))
            }
    }

    static func isSame(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let shorter = min(a.count, b.count)
        // Korean and Japanese endings: "조명을" is "조명"
        if a.isIdeographic, b.isIdeographic { return shorter >= 2 && (a.hasPrefix(b) || b.hasPrefix(a)) }
        // Only the ending may differ: "Hause" is not "Haustür"
        let common = a.commonPrefix(with: b).count
        return common >= max(4, shorter - 1) && endings.contains(a.dropFirst(common)) && endings.contains(b.dropFirst(common))
    }

    func contains(_ word: String) -> Bool {
        words.contains { Self.isSame($0, word) }
    }

    /// A word that starts or ends the same, such as "Gartenlicht" for
    /// "Gartenbeleuchtung".
    func hasSimilar(_ word: String) -> Bool {
        contains(word) || words.contains { Self.isSimilar($0, word) }
    }

    static func isSimilar(_ a: String, _ b: String) -> Bool {
        min(a.count, b.count) >= 4 && (a.commonPrefix(with: b).count >= 5 || a.hasSuffix(b) || b.hasSuffix(a))
    }
}

struct HomeNames {

    typealias Device = HomeAutomationData.Device

    /// - named: every word of the name was said. Several when several were.
    /// - similar: those that everything fits that was said about them, or else
    ///   those that something fits, the most alike first.
    struct Devices {
        var named: [Device] = []
        var similar: [Device] = []
        /// How well each one fits.
        fileprivate var scores: [String: Int] = [:]

        /// Those that fit as well as this one, itself included. Only one when
        /// it was named.
        func equals(of device: Device) -> [Device] {
            guard let score = scores[device.id] else { return [device] }
            return similar.filter { scores[$0.id] == score }
        }
        /// A kind of device was said that this home doesn't have.
        var isMissing = false
        /// The group whose devices are the named ones.
        var group: HomeAutomationData.Group?
    }

    /// A device or a group whose whole name was said.
    private struct Named {
        let devices: [Device]
        let group: HomeAutomationData.Group?
        /// The words that said it.
        let words: Set<String>
        let hasRoom: Bool
        /// Where its own words begin.
        let place: Int
        /// Of a device and a group that fit the same, the one called exactly so.
        let rank: Int
    }

    let data: HomeAutomationData
    /// Every word that a device, a room or a group is called by, and two in a
    /// row as one.
    private let singleWords: Set<String>
    private let ownWords: Set<String>

    init(data: HomeAutomationData) {
        self.data = data
        let names = Set(data.devices.flatMap { [$0.name, $0.room ?? ""] } + data.groups.flatMap { [$0.name, $0.room ?? ""] })
        singleWords = Set(names.flatMap { WordSet($0).words })
        ownWords = Set(names.flatMap(Self.withPairs))
    }

    /// Its words, and two in a row as one: "spot lights" are "spotlights".
    private static func withPairs(_ name: String) -> [String] {
        let words = WordSet(name).words
        return words + zip(words, words.dropFirst()).map { $0 + $1 }
    }

    /// Whether some device, room or group has the word in its name.
    private func isOwn(_ word: String) -> Bool {
        ownWords.contains { WordSet.isSame($0, word) }
    }

    // MARK: - Whole names

    private func isNamed(_ name: String, in folded: String, _ said: WordSet) -> Bool {
        let words = WordSet(name).words
        return !words.isEmpty && (words.allSatisfy(\.isIdeographic) ? folded.contains(SentenceText.fold(name)) : words.allSatisfy(said.contains))
    }

    /// Whether a name that says only what something is will do: "Curtains"
    /// where nothing else is called that.
    private func isOnlyOne(_ device: Device, _ said: WordSet) -> Bool {
        WordSet(device.name).words.allSatisfy(said.words.contains) && data.devices.filter { $0.name == device.name }.count == 1
    }

    private func named(_ name: String, _ devices: [Device], group: HomeAutomationData.Group? = nil, hasRoom: Bool, rank: Int, _ said: WordSet) -> Named {
        let name = WordSet(name)
        return Named(
            devices: devices, group: group,
            words: Set(name.words.map { word in said.words.first { WordSet.isSame($0, word) } ?? word }),
            hasRoom: hasRoom,
            place: said.words.firstIndex { !HomeLexicon.isGeneric($0) && name.contains($0) } ?? said.words.count,
            rank: rank
        )
    }

    /// The groups that were said. One that is just called "Lights" needs its
    /// room, and "all lights" are more than that.
    private func groups(in text: String, among candidates: [Device]) -> [Named] {
        let folded = SentenceText.fold(text), said = WordSet(text)
        return data.groups.compactMap { group in
            let devices = candidates.filter { group.devices.contains($0.id) }
            let hasRoom = isRoom(group.room, in: folded, said)
            let isPlain = WordSet(group.name).words.allSatisfy(HomeLexicon.isGeneric)
            guard !devices.isEmpty, isNamed(group.name, in: folded, said), !isPlain || hasRoom && HomeLexicon.all.isMissing(in: text) else { return nil }
            return named(group.name, devices, group: group, hasRoom: hasRoom, rank: folded.contains(SentenceText.fold(group.name)) ? 2 : 0, said)
        }
    }

    /// "Front door lock" is not also "Front door"; of two "Ceiling light"s the
    /// one whose room was said. In the order they were said.
    private func named(in text: String, among candidates: [Device]) -> [Named] {
        let folded = SentenceText.fold(text), said = WordSet(text)
        let names = self.said(in: text)
        var found = groups(in: text, among: candidates)
        for device in candidates where isNamed(device.name, in: folded, said) {
            let words = WordSet(device.name).words, hasRoom = isRoom(device.room, in: folded, said)
            // "open all blinds" is not a switch that is called "Open"
            if words.allSatisfy(HomeLexicon.isCommand), !names.isEmpty { continue }
            if hasRoom || !words.allSatisfy(HomeLexicon.isGeneric) || isOnlyOne(device, said) && !isElsewhere([device], text) {
                found.append(named(device.name, [device], hasRoom: hasRoom, rank: 1, said))
            }
        }
        var used: Set<String> = []
        var chosen: [Named] = []
        func weight(_ named: Named) -> (Int, Int, Int) { (named.words.count, named.hasRoom ? 1 : 0, named.rank) }
        for candidate in found.sorted(by: { weight($0) > weight($1) }) {
            guard !candidate.words.isSubset(of: used) else { continue }
            chosen += found.filter { $0.words == candidate.words && weight($0) == weight(candidate) }
            used.formUnion(candidate.words)
        }
        return chosen.enumerated().sorted { ($0.element.place, $0.offset) < ($1.element.place, $1.offset) }.map(\.element)
    }

    private static func devices(_ named: [Named]) -> [Device] {
        named.flatMap(\.devices).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    // MARK: - What was said about them

    /// The words that say which devices are meant: their kind, and parts of
    /// their names and rooms.
    struct Said {

        struct Kind {
            let kind: DeviceKind
            let word: String
            let isMany: Bool
        }

        var kinds: [Kind] = []
        var names: [String] = []
        /// What nothing here is called, as the towel of "towel heater".
        var unknown: [String] = []
        /// "all", "every", "both"
        var isAll = false
        /// "trees", where each one is a "Tree"
        fileprivate var hasPlural = false

        var isEmpty: Bool { kinds.isEmpty && names.isEmpty && unknown.isEmpty }
        var isMany: Bool { isAll || hasPlural || kinds.contains(where: \.isMany) }
    }

    func said(in words: String) -> Said {
        let text = SentenceText(words)
        var said = Said()
        said.isAll = !text.matches(HomeLexicon.all).isEmpty
        said.hasPlural = !text.matches(HomeLexicon.ones).isEmpty
        var tokens = WordSet.split(text)
        var taken: [SentenceText.Place] = []
        func isFree(_ place: SentenceText.Place) -> Bool { !taken.contains { $0.overlaps(place) } }

        taken += text.matches(HomeLexicon.wholeHome).map(\.place)
        // "heat pump", where it's called "Heatpump"
        for (first, second) in zip(tokens, tokens.dropFirst()) where second.place.lowerBound - first.place.upperBound == 1 && isFree(first.place) {
            let pair = first.word + second.word
            guard singleWords.contains(pair) else { continue }
            said.names.append(pair)
            taken.append(first.place.lowerBound..<second.place.upperBound)
        }
        var kindPlaces: [SentenceText.Place] = []
        for kind in DeviceKind.all {
            for match in text.matches(kind.words) where isFree(match.place) {
                let word = text.foldedText(match.place), rest = match["of"]
                if kind.yieldsToNames || rest != nil, isOwn(word) { continue }
                // Chinese, Japanese and Korean have no plural
                let isMany = word.isIdeographic || SentenceText(word).matches(kind.many).contains { $0.place.count == word.count }
                said.kinds.append(.init(kind: kind, word: word, isMany: isMany))
                if let rest { said.names.append(rest) }
                taken.append(match.place)
                kindPlaces.append(match.place)
            }
        }
        // Chinese, Japanese and Korean words run together
        for word in ownWords.filter(\.isIdeographic).sorted(by: { $0.count > $1.count }) where word.count > 1 {
            for match in text.matches(SentencePattern(NSRegularExpression.escapedPattern(for: word), isWhole: false)) where isFree(match.place) {
                said.names.append(word)
                taken.append(match.place)
            }
        }
        taken += HomeLexicon.phrases.flatMap { text.matches($0) }.map(\.place).filter(isFree)
        tokens.removeAll { !isFree($0.place) || $0.word.isIdeographic }
        // What something may be called: a noun, or what stands right before its
        // kind, as in "reading lamp"
        let nouns = Self.nouns(in: text)
        func isName(_ place: SentenceText.Place) -> Bool { nouns.contains(place) || kindPlaces.contains { $0.lowerBound - place.upperBound == 1 } }
        for (word, place) in tokens where !HomeLexicon.isCommand(word) {
            if isOwn(word) {
                said.names.append(word)
                if !ownWords.contains(word), word.hasSuffix("s") { said.hasPlural = true }
            } else if !HomeLexicon.isKnown(word), !PeopleLexicon.isKnown(word), word.count > 2 {
                if ownWords.contains(where: { WordSet.isSimilar($0, word) }) {
                    said.names.append(word)
                } else if isName(place), let whole = singleWords.first(where: { $0.hasPrefix(word) }) {
                    // "the sub" for the "Subwoofer"
                    said.names.append(whole)
                } else if isName(place) {
                    said.unknown.append(word)
                }
            }
        }
        return said
    }

    /// In the languages that the system knows the grammar of.
    static func nouns(in text: SentenceText) -> [SentenceText.Place] {
        let sentence = String(text.original)
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = sentence
        return tagger.tags(in: sentence.startIndex..<sentence.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]).compactMap { tag, range in
            guard tag == .noun, !String(sentence[range]).isIdeographic else { return nil }
            let start = sentence.distance(from: sentence.startIndex, to: range.lowerBound)
            return start..<(start + sentence.distance(from: range.lowerBound, to: range.upperBound))
        }
    }

    /// Whether some words say which devices, but not what to do with them.
    func isOnlyDevices(_ text: String) -> Bool {
        let said = said(in: text)
        let commands = WordSet(text).words.filter(HomeLexicon.isCommand)
        // "alarm on away" says what to do with it
        let isAlarm = said.kinds.contains { $0.kind.name == .alarm }
        return !(said.kinds.isEmpty && said.names.isEmpty) && said.unknown.isEmpty && HomeLexicon.states(in: text).isEmpty && !isAlarm
            && commands.allSatisfy { HomeLexicon.isFiller($0) || !HomeLexicon.turn.isMissing(in: $0) }
    }

    private func has(_ device: Device, _ word: String) -> Bool {
        // Also what its groups are called: "all the lights downstairs"
        let groups = data.groups.filter { $0.devices.contains(device.id) }
        let own = Self.withPairs(device.name) + WordSet(device.room ?? "").words + groups.flatMap { WordSet($0.name).words }
        return isOwn(word) ? own.contains { WordSet.isSame($0, word) } : own.contains { WordSet.isSimilar($0, word) }
    }

    /// Those that everything fits that was said. "The kitchen lights" are in the
    /// kitchen, whatever else is called after it.
    func fitting(_ said: Said, _ text: String, among candidates: [Device]) -> [Device] {
        let base = candidates.filter { device in said.names.allSatisfy { has(device, $0) } }
        func isCalled(_ device: Device, _ kind: Said.Kind) -> Bool { WordSet(device.name).contains(kind.word) }
        var found = base.filter { device in
            said.kinds.isEmpty || said.kinds.contains { $0.kind.fits(device) } && said.kinds.allSatisfy { $0.kind.fits(device) || isCalled(device, $0) }
        }
        for kind in said.kinds where kind.kind.prefersNames {
            let named = found.filter(kind.kind.isNamed)
            if !named.isEmpty { found = named }
        }
        // Where there is a thermostat, that is the heating
        if said.kinds.contains(where: { $0.kind.name == .heating }) {
            let thermostats = found.filter { $0.type == ServiceTypes.thermostat }
            if !thermostats.isEmpty { found = thermostats }
        }
        if found.isEmpty { found = base.filter { device in said.kinds.allSatisfy { isCalled(device, $0) } } }
        let folded = SentenceText.fold(text), words = WordSet(text)
        let inRoom = found.filter { isRoom($0.room, in: folded, words) }
        return inRoom.isEmpty ? found : inRoom
    }

    // MARK: - Which ones are meant

    enum Found {
        /// Not sure when something that was said doesn't fit.
        case devices([Device], isSure: Bool)
        /// They fit equally well, so the user has to say.
        case oneOf([Device])
        /// This home has no such kind of device.
        case missing
        /// Something was said about them that nothing fits, but maybe these.
        case unclear([Device])
        /// The words name no device.
        case nothing
    }

    /// - Parameter isAble: whether a device can do what was said. "Lock the
    ///   office" is not about its lamps.
    func find(_ text: String, among candidates: [Device], isAble: (Device) -> Bool) -> Found {
        let whole = findOne(text, said(in: text), among: candidates, isAble)
        switch whole {
        case .devices(_, isSure: true), .oneOf, .nothing: return whole
        case .devices, .missing, .unclear: break
        }
        // "the kitchen and living room lights", "the hall light and all blinds"
        let parts = split(text)
        guard parts.count > 1 else { return whole }
        let found = parts.map { findOne($0.text, $0.said, among: candidates, isAble) }
        var devices: [Device] = []
        for case .devices(let some, isSure: true) in found { devices += some.filter { !devices.contains($0) } }
        let areSure = found.allSatisfy { if case .devices(_, isSure: true) = $0 { return true } else { return false } }
        return areSure ? .devices(devices, isSure: true) : whole
    }

    /// At every "and" and comma. What one part leaves out, another one says.
    private func split(_ text: String) -> [(text: String, said: Said)] {
        let sentence = SentenceText(text)
        var starts = sentence.matches(HomeLexicon.and).map(\.place) + sentence.matches(HomeLexicon.comma).map(\.place)
        starts.sort { $0.lowerBound < $1.lowerBound }
        var parts: [(text: String, said: Said)] = []
        var start = 0
        for place in starts + [sentence.all.upperBound..<sentence.all.upperBound] where place.lowerBound >= start {
            let part = sentence.text(start..<place.lowerBound)
            let said = said(in: part)
            if !said.isEmpty { parts.append((part, said)) }
            start = place.upperBound
        }
        // "the kitchen" and "the living room lights"
        for index in parts.indices.reversed() where parts[index].said.kinds.isEmpty && isRoomOnly(parts[index].said) {
            guard let other = parts[index...].first(where: { !$0.said.kinds.isEmpty }) ?? parts.last(where: { !$0.said.kinds.isEmpty }) else { continue }
            parts[index].said.kinds = other.said.kinds
        }
        // "all lights" and "fans in the office"
        if let last = parts.last, !last.said.names.isEmpty, isRoomOnly(last.said), parts.dropLast().allSatisfy({ $0.said.names.isEmpty }) {
            for index in parts.indices.dropLast() {
                parts[index].said.names = last.said.names
                parts[index].text += " " + last.said.names.joined(separator: " ")
            }
        }
        return parts
    }

    /// Whether the names that were said are rooms and nothing else.
    func isRoomOnly(_ said: Said) -> Bool {
        let rooms = Set(data.devices.compactMap(\.room)).map(WordSet.init)
        return !said.names.isEmpty && said.names.allSatisfy { word in rooms.contains { $0.contains(word) } }
    }

    private func findOne(_ text: String, _ said: Said, among candidates: [Device], _ isAble: (Device) -> Bool) -> Found {
        // "all kitchen lamps" are more than one that is called "Kitchen lamp"
        let named = said.isAll && !said.kinds.isEmpty ? [] : self.named(in: text, among: candidates.filter(isAble))
        let devices = Self.devices(named)
        func fits(_ device: Device, _ kind: Said.Kind) -> Bool { kind.kind.fits(device) || WordSet(device.name).contains(kind.word) }
        let isGroup = named.contains { $0.group != nil }
        let groupWords = WordSet(named.compactMap(\.group).map { "\($0.name) \($0.room ?? "")" }.joined(separator: " "))
        let isCovered = said.names.allSatisfy { word in groupWords.contains(word) || devices.contains { has($0, word) } }
            && said.kinds.allSatisfy { kind in isGroup || devices.contains { fits($0, kind) } }
        if !devices.isEmpty, isCovered {
            let areSame = !isGroup && devices.count > 1 && Set(devices.map(\.name)).count == 1
            return areSame && !said.isMany ? .oneOf(devices) : .devices(devices, isSure: true)
        }

        guard !said.isEmpty else { return .nothing }
        let found = fitting(said, text, among: candidates).filter(isAble)
        if said.kinds.isEmpty, said.names.isEmpty { return .unclear([]) }
        guard !found.isEmpty else {
            if !devices.isEmpty { return .devices(devices, isSure: false) }
            let isMissing = said.kinds.contains { kind in !data.devices.contains { fits($0, kind) } }
            return isMissing ? .missing : .unclear(alike(said, among: candidates.filter(isAble)))
        }
        // Blinds may not be what was meant by "the curtains"
        let isNamed = said.kinds.allSatisfy { kind in !kind.kind.needsName || found.contains { kind.kind.isNamed($0) } }
        guard said.unknown.isEmpty, isNamed else {
            return found.count == 1 || said.isMany ? .devices(found, isSure: false) : .unclear(found)
        }
        // "all pumps" may be the "Heatpump" too
        if said.isAll, said.kinds.isEmpty {
            let more = candidates.filter { device in
                isAble(device) && !found.contains(device) && said.names.allSatisfy { word in WordSet(device.name).words.contains { WordSet.isSimilar($0, word) || WordSet.isSimilar("\($0)s", word) } }
            }
            if !more.isEmpty { return .devices(found + more, isSure: false) }
        }
        // A room alone is all there is of it
        let isRoom = said.kinds.isEmpty && isRoomOnly(said) && Set(found.map(\.room)).count == 1
        if said.isMany || isRoom || found.count == 1 { return .devices(found, isSure: true) }
        // "the light" where one of them is called just that
        let exact = found.filter { WordSet($0.name).words.allSatisfy(WordSet(text).contains) }
        return exact.count == 1 ? .devices(exact, isSure: true) : .oneOf(exact.isEmpty ? found : exact)
    }

    /// Those that something fits, the most alike first.
    private func alike(_ said: Said, among candidates: [Device]) -> [Device] {
        func score(_ device: Device) -> Int {
            said.names.filter { has(device, $0) }.count + said.kinds.filter { $0.kind.fits(device) }.count
        }
        let scores = candidates.map { ($0, score($0)) }.filter { $0.1 > 0 }
        return scores.sorted { $0.1 > $1.1 }.map(\.0)
    }

    // MARK: - What can start something

    /// Whether a room was said that none of them is in, nor called after: "the
    /// office lamps", and they are in the bedroom.
    func isElsewhere(_ devices: [Device], _ text: String) -> Bool {
        let folded = SentenceText.fold(text), said = WordSet(text)
        let rooms = Set(data.devices.compactMap(\.room)).filter { isRoom($0, in: folded, said) }
        guard !rooms.isEmpty, !devices.contains(where: { $0.room.map(rooms.contains) ?? false }) else { return false }
        let names = devices.map(\.name) + groups(in: text, among: devices).compactMap(\.group).flatMap { [$0.name, $0.room ?? ""] }
        return !names.contains { name in rooms.contains { isRoom($0, in: SentenceText.fold(name), WordSet(name)) } }
    }

    func devices(in text: String, among candidates: [Device]) -> Devices {
        let folded = SentenceText.fold(text), words = WordSet(text)
        // The most exact kind: a smoke alarm is not an alarm
        let kind = HomeLexicon.kinds.first { !$0.pattern.isMissing(in: text) }?.types ?? []
        func isOfKind(_ device: Device) -> Bool { device.characteristics.contains { kind.contains($0.type) } }

        var result = Devices()
        let named = named(in: text, among: candidates)
        result.named = Self.devices(named)
        result.group = named.lazy.compactMap(\.group).first
        var similar: [(device: Device, hasRoom: Bool, score: Int)] = candidates.filter { !result.named.contains($0) }.compactMap { device in
            let hits = WordSet(device.name).words.filter { word in
                !HomeLexicon.isCommand(word) && (words.hasSimilar(word) || folded.contains(word) && word.isIdeographic)
            }
            let hasRoom = isRoom(device.room, in: folded, words)
            let score = hits.count * 2 + (hasRoom ? 1 : 0) + (isOfKind(device) ? 3 : 0)
            return score > 0 ? (device, hasRoom, score) : nil
        }
        // "the motion sensor on the stairs" is not the one in the bathroom
        let exact = similar.filter { $0.hasRoom && $0.score > 1 }
        if !exact.isEmpty { similar = exact }
        // A sensor measures better than an air conditioner
        let sensors = similar.filter { isOfKind($0.device) && ServiceTypes.readOnlySensors.contains($0.device.type) }
        if !sensors.isEmpty { similar.removeAll { isOfKind($0.device) && !ServiceTypes.readOnlySensors.contains($0.device.type) } }

        result.scores = Dictionary(similar.map { ($0.device.id, $0.score) }, uniquingKeysWith: { first, _ in first })
        result.similar = similar.sorted { $0.score > $1.score }.map(\.device)
        // Smoke and water have words of their own; "cold" may mean anything
        let isOwnKind = [CharacteristicTypes.smokeDetected, CharacteristicTypes.leakDetected, CharacteristicTypes.carbonDioxideLevel].contains { kind.contains($0) }
        result.isMissing = isOwnKind && !result.named.contains(where: isOfKind) && !similar.contains { isOfKind($0.device) }
        return result
    }

    /// What to do, and not what is only in a name. Words that aren't apart can
    /// be anything in Chinese, Japanese and Korean.
    func states(in words: String) -> Set<HomeLexicon.Polarity> {
        let text = SentenceText(words)
        let names = Set(data.devices.map { SentenceText.fold($0.name) }).filter { $0.isIdeographic && text.folded.contains($0) }
        return HomeLexicon.states(in: words, names: names.flatMap { name in
            text.matches(SentencePattern(NSRegularExpression.escapedPattern(for: name), isWhole: false)).map(\.place)
        })
    }

    // MARK: - Rooms

    private func isRoom(_ room: String?, in folded: String, _ said: WordSet) -> Bool {
        let words = WordSet(room ?? "").words
        return !words.isEmpty && words.allSatisfy { said.contains($0) || folded.contains($0) && $0.isIdeographic }
    }

    /// Whether the words are the name of a room and nothing else.
    func isRoom(_ text: String) -> Bool {
        let said = WordSet(text)
        return data.devices.contains { isRoom($0.room, in: SentenceText.fold(text), said) && said.words.allSatisfy(WordSet($0.room ?? "").contains) }
    }

    /// Where whole names are that could be taken for a time: "Lazy Sunday",
    /// "Bedtime", "Evening". Not "at bedtime", which is one.
    func places(in text: SentenceText) -> [SentenceText.Place] {
        Set(data.scenes.map(\.name) + data.devices.map(\.name) + data.groups.map(\.name)).flatMap { name -> [SentenceText.Place] in
            let pattern = SentencePattern(NSRegularExpression.escapedPattern(for: SentenceText.fold(name)))
            return text.matches(pattern).map(\.place).filter { text.match(HomeLexicon.beforeTimes, before: $0.lowerBound) == nil }
        }
    }

    /// Scenes that share a word with what was said: "film" for "Film night".
    func scenes(like text: String) -> [HomeAutomationData.Scene] {
        let said = WordSet(text)
        return data.scenes.filter { WordSet($0.name).words.contains(where: said.hasSimilar) }
    }

    /// Whether a word is the name of something here, or one that says what
    /// happens, what to do or nothing at all.
    func isKnown(_ word: String) -> Bool {
        data.devices.contains { WordSet($0.name).hasSimilar(word) || WordSet($0.room ?? "").hasSimilar(word) }
            || data.groups.contains { WordSet($0.name).hasSimilar(word) }
            || data.scenes.contains { WordSet($0.name).contains(word) }
            || HomeLexicon.isKnown(word) || PeopleLexicon.isKnown(word)
    }

    /// Whether the words are the name of a device or a group and nothing else.
    func isName(_ text: String) -> Bool {
        let said = WordSet(text).words
        return !said.isEmpty && (data.devices.map(\.name) + data.groups.map(\.name)).contains { said.allSatisfy(WordSet($0).contains) }
    }

    /// "Front door lock" contains "Front door".
    func name(of device: Device, contains others: [Device]) -> Bool {
        let name = WordSet(device.name)
        return others.contains { WordSet($0.name).words.allSatisfy(name.contains) }
    }

    func scene(in text: String) -> HomeAutomationData.Scene? {
        let folded = SentenceText.fold(text)
        let said = WordSet(text)
        // "the desk lamp in the office" is not the scene "Office"
        let others = (data.devices.map { ($0.name, $0.room) } + data.groups.map { ($0.name, $0.room) })
            .filter { isNamed($0.0, in: folded, said) }
            .map { WordSet("\($0.0) \($0.1 ?? "")") }
        return data.scenes
            .filter { scene in
                let name = WordSet(scene.name).words
                return !name.isEmpty && (folded.contains(SentenceText.fold(scene.name)) || name.count > 1 && name.allSatisfy(said.contains))
                    && !others.contains { $0.words.count > name.count && name.allSatisfy($0.contains) }
            }
            .max { $0.name.count < $1.name.count }
    }

    /// In Chinese, Japanese and Korean digits only: their words for numbers are
    /// parts of other words too.
    private static let number = SentencePattern(TimeLexicon.latinNumber)

    /// The numbers that were said, without the digits in a device's name.
    static func numbers(in text: String, of device: Device?) -> [Double] {
        let name = Set(WordSet(device?.name ?? "").words)
        let text = SentenceText(text)
        return text.matches(number).map { text.foldedText($0.place) }.filter { !name.contains($0) }.compactMap(TimeLexicon.value)
    }

    /// With its room, unless the name has it.
    func fullLabel(_ device: Device) -> String {
        guard let room = device.room, !device.name.localizedCaseInsensitiveContains(room) else { return device.name }
        return "\(device.name) (\(room))"
    }
}

extension String {
    /// Chinese, Japanese or Korean, where words run together.
    fileprivate var isIdeographic: Bool { unicodeScalars.contains { $0.value >= 0x2E80 } }
}
