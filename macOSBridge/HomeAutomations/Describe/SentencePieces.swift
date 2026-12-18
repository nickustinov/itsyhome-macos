//
//  SentencePieces.swift
//  macOSBridge
//
//  The pieces that the model cut a sentence into, and where they are in it
//

import Foundation
import NaturalLanguage

struct SentencePieces {

    typealias Place = SentenceText.Place

    struct Piece: Equatable {
        /// What the model said, with the words around it in the sentence that
        /// nothing else took.
        let words: String
        let places: [Place]

        func matches(_ pattern: SentencePattern) -> Bool {
            !pattern.isMissing(in: words)
        }

        /// "all lights except the hall light"
        func split(at pattern: SentencePattern) -> (said: String, without: String?) {
            let text = SentenceText(words)
            guard let match = text.matches(pattern).first, match.place.lowerBound > 0 else { return (words, nil) }
            return (text.text(0..<match.place.lowerBound), text.text(match.place.upperBound..<text.all.upperBound))
        }

        var start: Int { places.first?.lowerBound ?? 0 }
        var end: Int { places.last?.upperBound ?? 0 }
    }

    let scan: TimeScanner
    /// The sentence without its times.
    let rest: String

    private(set) var circumstances: [Piece] = []
    private(set) var actions: [Piece] = []
    /// What nothing in the home is called, and may matter: "on school nights".
    private(set) var unknown: [Piece] = []

    /// The words of the rest and where they are.
    private let words: [(word: String, place: Place)]
    private let names: HomeNames

    init(_ scan: TimeScanner, names: HomeNames) {
        self.scan = scan
        self.names = names
        let text = scan.text
        var rest = ""
        for (index, character) in text.original.enumerated() {
            if !scan.places.contains(where: { $0.contains(index) }) {
                rest.append(character)
            } else if rest.last?.isWhitespace == false {
                rest.append(" ")
            }
        }
        let marks = CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",.;:、。，"))
        self.rest = rest.replacingOccurrences(of: "\\s+(?=[,.;:、。，\\s])", with: "", options: .regularExpression).trimmingCharacters(in: marks)

        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text.folded
        let folded = text.folded
        // "d'entrée" is two words
        words = tokenizer.tokens(for: folded.startIndex..<folded.endIndex).flatMap { folded[$0].split(separator: "'") }.compactMap { word in
            let start = folded.distance(from: folded.startIndex, to: word.startIndex)
            let place = start..<(start + word.count)
            return scan.places.contains { $0.overlaps(place) } ? nil : (String(word), place)
        }
    }

    /// Whether the rest is more than small words: of "only on weekdays" it's
    /// "only".
    var saysMore: Bool {
        let words = WordSet(rest).words
        return scan.places.isEmpty ? !words.isEmpty : !words.allSatisfy { HomeLexicon.isFiller($0) || isStop($0) }
    }

    // MARK: - Without the model

    /// At commas and small words: "when", "if" and "while" begin what happens
    /// or is so, a comma after it begins what to do, and "and" goes on with
    /// more of the same.
    var roughCut: SentenceCut {
        let text = SentenceText(rest)
        var cuts: [(place: Int, isLimit: Bool?)] = text.matches(HomeLexicon.when).map { ($0.place.lowerBound, true) }
            + text.matches(HomeLexicon.unless).map { ($0.place.lowerBound, true) }
            + text.matches(HomeLexicon.whenEnds).map { ($0.place.upperBound, false) }
            + text.original.indices.filter { ",;:、，：".contains(text.original[$0]) }.map { ($0 + 1, false) }
        // "the hall and the kitchen light" stays together
        cuts += text.matches(HomeLexicon.and).filter { Self.isCommand(text.text($0.place.upperBound..<text.all.upperBound)) }.map { ($0.place.upperBound, nil) }
        // "when the garage opens turn on the light if nobody is home", without a
        // comma. Not "when I open the garage"
        cuts.sort { $0.place < $1.place }
        let next = cuts.first { $0.place > 0 && $0.isLimit != nil }
        if let first = cuts.first, first.isLimit == true, first.place == 0, next?.isLimit != false {
            let verb = text.matches(HomeLexicon.verb, in: 0..<(next?.place ?? text.all.upperBound)).map(\.place.lowerBound).last { $0 > 0 && text.match(HomeLexicon.subject, before: $0) == nil }
            if let verb { cuts.append((verb, false)) }
            cuts.sort { $0.place < $1.place }
        }

        // In Chinese, Japanese and Korean the first half is what happens
        var isLimit = text.matches(HomeLexicon.whenEnds).isEmpty == false
        var result = SentenceCut(circumstances: [], actions: [])
        var start = 0
        func take(_ end: Int) {
            let marks = CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",;:、，："))
            let words = text.text(start..<max(start, end)).trimmingCharacters(in: marks)
            start = max(start, end)
            guard WordSet(words).words.contains(where: { !isStop($0) }) else { return }
            if isLimit { result.circumstances.append(words) } else { result.actions.append(words) }
        }
        for cut in cuts {
            take(cut.place)
            isLimit = cut.isLimit ?? isLimit
        }
        take(text.all.upperBound)
        return result
    }

    // MARK: - Checking what the model says

    /// Puts its pieces in their places, and leaves out what isn't in the
    /// sentence.
    mutating func add(_ cut: SentenceCut) {
        let isSaid = [HomeLexicon.when, HomeLexicon.whenEnds, HomeLexicon.limit, HomeLexicon.unless].contains { !$0.isMissing(in: rest) }
        let cut = sorted(cut, isSaid: isSaid)
        var used: Set<Int> = []
        func find(_ texts: [String]) -> [(text: String, found: Set<Int>)] {
            texts.compactMap { text in
                guard let found = locate(text, used) else { return nil }
                used.formUnion(found)
                return (text, found)
            }
        }
        var todo = find(cut.actions)
        var limits = find(cut.circumstances)
        // It said something that isn't in the sentence, or nothing at all
        if limits.isEmpty, isSaid { limits = find(roughCut.circumstances) }
        if todo.isEmpty, limits.isEmpty { todo = [(rest, Set(words.indices))] }
        // "make it", "yeah": next to something that says it all
        let more = todo.filter { !WordSet($0.text).words.allSatisfy { HomeLexicon.isFiller($0) || isStop($0) } }
        if !scan.places.isEmpty || !limits.isEmpty || !more.isEmpty { todo = more }

        (todo, limits) = (withRooms(todo), withRooms(limits))
        limits = withWholeNames(limits, &used)
        for index in todo.indices where names.scene(in: todo[index].text) == nil { todo[index].found = grown(todo[index].found, &used) }
        for index in limits.indices { limits[index].found = grown(limits[index].found, &used) }
        for run in leftOut(used) {
            used.formUnion(run.found)
            if run.isLimit {
                limits.append((run.text, run.found))
            } else {
                let start = run.found.min() ?? 0
                todo.insert((run.text, run.found), at: todo.firstIndex { ($0.found.min() ?? 0) > start } ?? todo.endIndex)
            }
        }
        actions = todo.map { piece($0.text, $0.found, used) }
        circumstances = limits.map { piece($0.text, $0.found, used) }
        unknown = unknownWords()
    }

    /// What the model forgot, if it's about devices, scenes or people: nothing
    /// that was said may get lost.
    private func leftOut(_ used: Set<Int>) -> [(text: String, found: Set<Int>, isLimit: Bool)] {
        var runs: [[Int]] = []
        for index in words.indices where !used.contains(index) && !isStop(words[index].word) {
            if let last = runs.last?.last, last == index - 1, !hasMark(between: last, index) { runs[runs.count - 1].append(index) } else { runs.append([index]) }
        }
        return runs.compactMap { run in
            let found = Set(run), text = text(found)
            // "as I arrive home"
            let isPeople = PeopleLexicon.meaning(of: text) != nil
            guard isPeople || names.scene(in: text) != nil || !names.said(in: text).isEmpty else { return nil }
            let before = run[0] > 0 && !used.contains(run[0] - 1) ? words[run[0] - 1].word : ""
            return (text, found, isPeople || [HomeLexicon.when, HomeLexicon.limit, HomeLexicon.unless].contains { !$0.isMissing(in: before) })
        }
    }

    /// Repairs what the model mixes up.
    private func sorted(_ cut: SentenceCut, isSaid: Bool) -> SentenceCut {
        var (limits, todo) = (cut.circumstances, cut.actions)
        // "not the office one"
        todo += limits.filter(Self.isException)
        limits.removeAll(where: Self.isException)
        // "long press on the button: fan off", also where it's one piece
        if limits.isEmpty, let index = todo.firstIndex(where: { Self.starts($0, with: HomeLexicon.pressesButton) }) {
            let text = SentenceText(todo[index].trimmingCharacters(in: .whitespaces))
            let end = text.matches(HomeLexicon.pressesButton)[0].place.upperBound
            limits = [text.text(0..<end)]
            todo[index] = text.text(end..<text.all.upperBound)
        }
        limits += todo.filter(Self.isPress)
        todo.removeAll(where: Self.isPress)
        // "motion on the landing while nobody is in" is two
        limits = limits.flatMap { limit -> [String] in
            let text = SentenceText(limit)
            guard let place = text.matches(HomeLexicon.also).first(where: { $0.place.lowerBound > 0 })?.place.lowerBound else { return [limit] }
            return [text.text(0..<place), text.text(place..<text.all.upperBound)]
        }
        if !isSaid, !limits.contains(where: Self.isPress) {
            // A scene's name can sound like something that is so: "good morning"
            let scenes = limits.filter { names.scene(in: $0) != nil }
            limits.removeAll(where: scenes.contains)
            if !scenes.isEmpty, !todo.contains(where: { names.scene(in: $0) != nil }) {
                todo = scenes + todo.filter { WordSet($0).words.count > 1 }
            }
            // "at 30%", "blue"
            todo += limits.filter(isAmount)
            limits.removeAll(where: isAmount)
            // After a time, and without "if" or "when", all there is is
            // something to do
            if !scan.moments.isEmpty, !limits.isEmpty {
                todo += limits.filter(Self.isCommand)
                if todo.count < 2 { todo = [rest] }
                limits = []
            }
        }
        // What is in both is something to do, in the words that say more
        todo = todo.map { action in
            let words = WordSet(action).words
            guard !words.isEmpty, let index = limits.firstIndex(where: { words.allSatisfy(WordSet($0).contains) }) else { return action }
            return limits.remove(at: index)
        }
        // Nor is a part of a piece another one
        todo = todo.enumerated().filter { index, action in
            let words = WordSet(action).words, says = HomeLexicon.states(in: action)
            return !todo.enumerated().contains { other in
                other.offset != index && other.element.count > action.count && words.allSatisfy(WordSet(other.element).contains)
                    && (says.isEmpty || says == HomeLexicon.states(in: other.element))
            }
        }.map(\.element)
        return SentenceCut(circumstances: limits, actions: joined(todo).flatMap(commands))
    }

    /// "turn the TV" and "the lamp off" are one thing to do, and so is
    /// "everything off" with "except the fan".
    private func joined(_ actions: [String]) -> [String] {
        var result: [String] = [], waiting: [String] = []
        for action in actions {
            let isBare = names.scene(in: action) == nil && names.isOnlyDevices(action)
            if Self.isException(action), let last = result.popLast() {
                result.append("\(last) \(action)")
            } else if isBare, let last = result.last, waiting.isEmpty, !Self.starts(action, with: HomeLexicon.turn) {
                result[result.count - 1] = "\(last) and \(action)"
            } else if isBare || Self.isException(action) {
                waiting.append(action)
            } else {
                result.append((waiting.filter { !Self.isException($0) } + [action]).joined(separator: " and ") + waiting.filter(Self.isException).map { " \($0)" }.joined())
                waiting = []
            }
        }
        return result + waiting
    }

    private static func starts(_ text: String, with pattern: SentencePattern) -> Bool {
        SentenceText(text.trimmingCharacters(in: .whitespaces)).matches(pattern).first?.place.lowerBound == 0
    }

    /// A button that is pressed, and nothing to do about it.
    private static func isPress(_ text: String) -> Bool {
        !HomeLexicon.button.isMissing(in: text) && HomeLexicon.presses.contains { !$0.pattern.isMissing(in: text) } && HomeLexicon.states(in: text).isEmpty
    }

    /// "except the fan", and not "except when I'm home"
    private static func isException(_ text: String) -> Bool {
        starts(text, with: HomeLexicon.except) && !starts(text, with: HomeLexicon.unless)
    }

    /// Whether some words are only a number or a colour to set.
    private func isAmount(_ words: String) -> Bool {
        let said = WordSet(words).words
        let isPlain = said.allSatisfy { word in word.contains(where: \.isNumber) || HomeLexicon.isFiller(word) || HomeLexicon.color(in: word) != nil || !HomeLexicon.perCent.isMissing(in: word) }
        return !said.isEmpty && isPlain && HomeLexicon.polarity(of: words, among: [.above, .below]) == nil
    }

    /// Whether some words say what to do, with whatever it is.
    private static func isCommand(_ words: String) -> Bool {
        !HomeLexicon.states(in: words).isEmpty || HomeLexicon.color(in: words) != nil || !HomeLexicon.verb.isMissing(in: words) || words.contains(where: \.isNumber)
    }

    /// "everything off and lock up" is two things to do, and so is "turn the
    /// lights off and set the alarm".
    private func commands(_ action: String) -> [String] {
        let text = SentenceText(action)
        for and in text.matches(HomeLexicon.and).map(\.place) {
            let halves = [text.text(0..<and.lowerBound), text.text(and.upperBound..<text.all.upperBound)].map { $0.trimmingCharacters(in: .whitespaces) }
            let said = halves.map { HomeLexicon.states(in: $0) }
            let areApart = said.allSatisfy { !$0.isEmpty } && said[0].isDisjoint(with: said[1]) && said[0].isDisjoint(with: said[1].map(\.opposite))
            let isNext = Self.starts(halves[1], with: HomeLexicon.verb) && !names.said(in: halves[1]).isEmpty && !names.isOnlyDevices(halves[0])
            if areApart || isNext { return [halves[0]] + commands(halves[1]) }
        }
        return [action]
    }

    // MARK: - Places

    /// The words of the sentence that a piece repeats. Nil if most of it isn't
    /// there, or is a piece already.
    private func locate(_ text: String, _ used: Set<Int>) -> Set<Int>? {
        let wanted = WordSet(text).words
        guard !wanted.isEmpty else { return nil }
        let places = wanted.map { word in
            words.indices.filter { WordSet.isSame(words[$0].word, word) || word.count > 1 && words[$0].word.hasPrefix(word) }
        }
        // It may leave out a word, but not make up a number or what to do
        guard !zip(wanted, places).contains(where: { ($0.contains(where: \.isNumber) || HomeLexicon.isCommand($0)) && $1.isEmpty }) else { return nil }

        // A word can be there twice. Where the piece is in order and closest
        // together is where it was said
        let candidates = words.indices.map { anchor -> [Int] in
            places.reduce(into: [Int]()) { found, places in
                let free = places.filter { !found.contains($0) }
                let near = free.filter { !used.contains($0) }
                let all = near.isEmpty ? free : near, last = found.last ?? anchor - 1
                if let index = all.filter({ $0 > last }).min() ?? all.min(by: { abs($0 - anchor) < abs($1 - anchor) }) { found.append(index) }
            }
        }
        func disorder(_ found: [Int]) -> (Int, Int) {
            (zip(found, found.dropFirst()).filter { $0 > $1 }.count, (found.max() ?? 0) - (found.min() ?? 0))
        }
        guard let found = candidates.min(by: { disorder($0) < disorder($1) }) else { return nil }
        let new = Set(found).subtracting(used)
        return Double(found.count) >= Double(wanted.count) / 2 && !new.isEmpty ? new : nil
    }

    /// "in the office" alone is a part of what was said next to it.
    private func withRooms(_ pieces: [(text: String, found: Set<Int>)]) -> [(text: String, found: Set<Int>)] {
        var result = pieces.filter { !names.isRoom($0.text) }
        guard !result.isEmpty else { return pieces }
        for room in pieces where names.isRoom(room.text) {
            func distance(_ index: Int) -> Int {
                result[index].found.flatMap { word in room.found.map { abs($0 - word) } }.min() ?? .max
            }
            let nearest = result.indices.min { distance($0) < distance($1) }!
            result[nearest] = ("\(result[nearest].text) \(room.text)", result[nearest].found.union(room.found))
        }
        return result
    }

    /// "the door" and "the window" of "the door or the window opens" say
    /// nothing without the rest of their half of the sentence.
    private func withWholeNames(_ limits: [(text: String, found: Set<Int>)], _ used: inout Set<Int>) -> [(text: String, found: Set<Int>)] {
        let bare = limits.filter { names.isName($0.text) }
        guard let first = bare.flatMap(\.found).min() else { return limits }
        let others = limits.filter { !names.isName($0.text) }
        let own = Set(bare.flatMap(\.found))
        var all = own
        for index in first..<words.count {
            if used.contains(index), !own.contains(index) { break }
            if index > first, hasMark(between: index - 1, index) { break }
            all.insert(index)
        }
        used.formUnion(all)
        return [(text: text(all), found: all)] + others
    }

    /// Takes the free words next to a piece, up to a comma or a small word that
    /// starts something else.
    private func grown(_ found: Set<Int>, _ used: inout Set<Int>) -> Set<Int> {
        var found = found
        for step in [1, -1] {
            for index in found.sorted() {
                var last = index, next = index + step
                while words.indices.contains(next), !used.contains(next), !isStop(words[next].word), !hasMark(between: min(last, next), max(last, next)),
                      // Of "still on at 9 switch it off" the "on" is not part of the last
                      step > 0 || !hasTime(between: next, last) {
                    found.insert(next)
                    used.insert(next)
                    (last, next) = (next, next + step)
                }
            }
        }
        return found
    }

    private func isStop(_ word: String) -> Bool {
        [HomeLexicon.when, HomeLexicon.limit, HomeLexicon.unless, HomeLexicon.and, HomeLexicon.or, HomeLexicon.but].contains { !$0.isMissing(in: word) }
    }

    private func hasTime(between a: Int, _ b: Int) -> Bool {
        scan.places.contains { $0.lowerBound >= words[a].place.upperBound && $0.upperBound <= words[b].place.lowerBound }
    }

    /// Times don't count: "mach das Licht um sieben an" is one thing to do.
    private func hasMark(between a: Int, _ b: Int) -> Bool {
        let gap = words[a].place.upperBound..<words[b].place.lowerBound
        return gap.contains { index in
            ",;:.、，。".contains(scan.text.original[index]) && !scan.places.contains { $0.contains(index) }
        }
    }

    /// Japanese and Chinese words have nothing between them.
    private func text(_ found: Set<Int>) -> String {
        var end = 0
        return found.sorted().reduce(into: "") { text, index in
            let place = words[index].place
            text += (text.isEmpty || place.lowerBound == end ? "" : " ") + scan.text.text(place)
            end = place.upperBound
        }
    }

    private func piece(_ said: String, _ found: Set<Int>, _ used: Set<Int>) -> Piece {
        let known = Set(SentenceText.fold(said).split { !$0.isLetter && !$0.isNumber }.map(String.init)), like = WordSet(said)
        let more = found.filter { !known.contains(words[$0].word) && !like.contains(words[$0].word) }
        // One place for words that nothing is between
        let places = found.sorted().reduce(into: [Place]()) { places, index in
            var place = words[index].place
            // "30%" is one
            if place.upperBound < scan.text.original.count, "%％°".contains(scan.text.original[place.upperBound]) { place = place.lowerBound..<(place.upperBound + 1) }
            if let last = places.last, found.contains(index - 1), !scan.places.contains(where: { $0.overlaps(last.upperBound..<place.lowerBound) }) {
                places[places.count - 1] = last.lowerBound..<place.upperBound
            } else {
                places.append(place)
            }
        }
        let marks = CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",.;:!?、。，！？"))
        let words = said.trimmingCharacters(in: marks)
        // In the order of the sentence, where all of it is there: "mach das
        // Licht an"
        let isWhole = WordSet(said).words.allSatisfy(WordSet(text(found)).contains)
        return Piece(words: more.isEmpty ? words : isWhole ? text(found) : "\(words) \(text(more))", places: places)
    }

    /// Nouns, in the languages the system knows the grammar of.
    private func unknownWords() -> [Piece] {
        // "air conditioners" is one thing, and "a quarter" too
        let known = (DeviceKind.all.map(\.words) + HomeLexicon.phrases).flatMap { scan.text.matches($0).map(\.place) } + scan.places
        return HomeNames.nouns(in: scan.text).filter { place in
            let word = scan.text.foldedText(place)
            return word.count > 3 && !known.contains { $0.overlaps(place) } && !names.isKnown(word)
        }.map { Piece(words: scan.text.text($0), places: [$0]) }
    }

    // MARK: - Small words

    /// "only if …", "while …"
    func isLimit(_ piece: Piece) -> Bool {
        isMarked(piece.start, HomeLexicon.limit) || piece.matches(HomeLexicon.limit)
    }

    func isNegated(_ piece: Piece) -> Bool {
        isMarked(piece.start, HomeLexicon.unless) || piece.matches(HomeLexicon.unless)
    }

    func isNegated(at place: Place) -> Bool { isMarked(place.lowerBound, HomeLexicon.unless) }

    /// Whether the words are right before a place, with nothing of another
    /// piece between them.
    private func isMarked(_ place: Int, _ pattern: SentencePattern) -> Bool {
        let before = (circumstances + actions).flatMap(\.places).map(\.upperBound).filter { $0 <= place }.max() ?? 0
        return before < place && !scan.text.matches(pattern, in: before..<place).isEmpty
    }

    /// "… or …": an alternative to the circumstance before it.
    func isAlternative(_ piece: Piece) -> Bool {
        guard !isLimit(piece), let previous = circumstances.filter({ $0.start < piece.start }).max(by: { $0.start < $1.start }) else { return false }
        return !scan.text.matches(HomeLexicon.or, in: previous.start..<piece.start).isEmpty
    }

    // MARK: - Lengths of time

    /// Whether a length of time is how long something has been so, and not how
    /// long until it turns off again: inside a circumstance or right after it,
    /// as in "has been open for 10 minutes".
    func belongsToCircumstance(_ place: Place) -> Bool {
        let isInside = circumstances.contains { $0.start < place.lowerBound && $0.end > place.upperBound }
        func end(_ pieces: [Piece]) -> Int { pieces.flatMap(\.places).map(\.upperBound).filter { $0 <= place.lowerBound }.max() ?? -1 }
        // "when there's motion between 11 and 6 for 2 minutes"
        let isApart = (scan.moments.map(\.place) + scan.dayParts.map(\.place)).contains { $0.lowerBound >= end(circumstances) && $0.upperBound <= place.lowerBound }
        return isInside || end(circumstances) > end(actions) && !isApart
    }
}
