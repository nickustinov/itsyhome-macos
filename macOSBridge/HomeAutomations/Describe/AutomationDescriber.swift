//
//  AutomationDescriber.swift
//  macOSBridge
//
//  Turns a sentence into the parts of an automation. Code reads the times,
//  numbers, names and opposites; the model sorts what is left and chooses from
//  what the home can do. What nothing in the sentence backs up is a doubt
//

import Foundation

struct AutomationDescriber {

    private let words: HomeAutomationWords
    private let names: HomeNames
    private let model: DescriberModel
    private let circumstances: CircumstanceReader
    private let actions: ActionReader

    init(data: HomeAutomationData, words: HomeAutomationWords, model: DescriberModel) {
        self.words = words
        self.model = model
        names = HomeNames(data: data)
        let chooser = DescriberChooser(model: model)
        circumstances = CircumstanceReader(words: words, names: names, chooser: chooser)
        actions = ActionReader(words: words, names: names, chooser: chooser)
    }

    /// - Parameter automation: the one that the sentence changes, as in "only on
    ///   weekdays" or "make it 30%".
    func describe(_ sentence: String, changing automation: HomeAutomation? = nil, now: Date = Date()) async throws -> [DescribedPart] {
        let text = SentenceText(sentence)
        let scan = TimeScanner(text, names: names.places(in: text), ignored: reasons(in: text), now: now)
        if let automation {
            if let (gone, rest) = exchange(scan.text, in: automation) {
                var left = HomeAutomationDraft(automation, data: names.data, words: words)
                left.apply([.removal(gone)])
                let more = try await describe(rest, changing: left.automation, now: now)
                return [DescribedPart(words: sentence, places: [], section: .actions, content: .removal(gone))] + more
            }
            if let removal = removal(scan, from: automation) { return [removal] }
        }

        var pieces = SentencePieces(scan, names: names)
        if pieces.saysMore {
            var cut = pieces.roughCut
            do { cut = try await model.cut(pieces.rest) } catch is DescriberRefusal {}
            pieces.add(cut)
        }

        var limits: [Circumstance] = []
        for piece in pieces.circumstances {
            limits += try await circumstances.read(piece, isLimit: pieces.isLimit(piece))
        }
        // What "it" is: what was done last, else what the sentence began with,
        // as in "if the door is open, close it"
        var previous = limits.compactMap { limit -> String? in
            if case .device(let characteristic, _)? = limit.trigger { return characteristic } else { return nil }
        }
        if previous.isEmpty { previous = automation?.actions.compactMap(\.characteristic) ?? [] }
        var todo: [DescribedPart] = []
        var used: [String] = [], turnsOffAgain = false
        // Not "when it has been on for ten minutes, turn it off"
        let hasLength = scan.lengths.contains { !$0.value.isAtLeast && !pieces.belongsToCircumstance($0.place) }
        for piece in pieces.actions {
            guard let part = try await actions.read(piece, previous: previous, used: used, hasLength: hasLength) else {
                turnsOffAgain = true
                continue
            }
            if case .actions(let last)? = part.content { previous = last.compactMap(\.characteristic) }
            used += previous
            if part.content == nil || !todo.contains(where: { $0.content == part.content }) { todo.append(part) }
        }
        let others = others(&limits, &todo)
        // "… if it's still open, close it" goes without saying
        let opposites = Set(pieces.actions.flatMap { HomeLexicon.states(in: $0.words) }.map(\.opposite))
        limits.removeAll { limit in
            limit.doubt == .notUnderstood && names.said(in: limit.piece.words).isEmpty && !HomeLexicon.states(in: limit.piece.words).isDisjoint(with: opposites)
        }
        // "the hall light, sorry, I mean the kitchen light": has to be looked at
        if text.matches(TimeLexicon.correctsThings).contains(where: { match in !scan.places.contains { $0.overlaps(match.place) } }) {
            for index in todo.indices where todo[index].content != nil { todo[index].doubt = todo[index].doubt ?? .guess }
        }
        return limitsAndMoments(limits, pieces, hasStart: automation?.triggers.isEmpty == false, isSplit: isUndoing(todo)) + others + rest(todo, pieces, turnsOffAgain: turnsOffAgain)
    }

    /// "arm it when everyone leaves and disarm it when I come back" is two
    /// automations. What starts the second is taken out, and what it does is
    /// marked.
    private func others(_ circumstances: inout [Circumstance], _ actions: inout [DescribedPart]) -> [DescribedPart] {
        let events = circumstances.filter { $0.isEvent && !$0.isLimit }
        guard let first = events.map(\.piece.start).min(), let second = events.map(\.piece.start).filter({ $0 > first }).min() else { return [] }
        let between = actions.indices.filter { (first..<second).contains(actions[$0].start) }
        // The ones before it are its own where the first has some too
        let isBefore = actions.contains { $0.start < first }
        let own = isBefore ? between : actions.indices.filter { actions[$0].start > second }
        guard !between.isEmpty, !own.isEmpty else { return [] }
        for index in own { (actions[index].content, actions[index].doubt, actions[index].choices) = (nil, .separate, []) }
        let others = circumstances.filter { $0.isEvent && !$0.isLimit && $0.piece.start == second }
        circumstances.removeAll { other in others.contains { $0.piece == other.piece } }
        return others.prefix(1).map { DescribedPart(words: $0.piece.words, places: $0.piece.places, section: .triggers, doubt: .separate) }
    }

    /// "because I'm always cold", unless there is something in it that matters.
    private func reasons(in text: SentenceText) -> [SentenceText.Place] {
        text.matches(HomeLexicon.reason).map(\.place).filter { place in
            let words = text.text(place), said = names.said(in: words)
            return said.kinds.isEmpty && said.names.isEmpty && names.scene(in: words) == nil && HomeLexicon.states(in: words).isEmpty && HomeLexicon.when.isMissing(in: words)
        }
    }

    // MARK: - When and only if

    private func limitsAndMoments(_ circumstances: [Circumstance], _ pieces: SentencePieces, hasStart: Bool, isSplit: Bool) -> [DescribedPart] {
        let scan = pieces.scan
        // "if I'm not back by 8": at 8 it's known
        let isDeadline = circumstances.contains { $0.piece.matches(HomeLexicon.not) }
        let moments = scan.moments.map { moment -> TimeScanner.Found<TimeScanner.Edge> in
            guard isDeadline, case .before(let time) = moment.value, !scan.text.matches(TimeLexicon.by, in: moment.place).isEmpty else { return moment }
            return .init(value: .at(time), place: moment.place)
        }
        // What starts it: a moment, else what happens, else what is so
        let hasMoment = moments.contains { if case .at = $0.value { return true } else { return false } }
        let isChange = hasStart
        let starts = starts(circumstances, pieces, hasMoment: hasMoment, hasStart: hasMoment || hasStart)
        var hasStart = hasMoment || hasStart || !starts.isEmpty

        var parts: [DescribedPart] = []
        for (index, circumstance) in circumstances.enumerated() {
            let isStart = starts.contains(index)
            let isNegated = !isStart && pieces.isNegated(circumstance.piece)
            func content(_ trigger: HomeAutomation.Trigger?, _ condition: HomeAutomation.Condition?) -> DescribedPart.Content? {
                isStart ? trigger.map { .trigger($0) } : condition.map { .condition(isNegated ? $0.opposite : $0) }
            }
            var part = DescribedPart(words: circumstance.piece.words, places: circumstance.piece.places, section: isStart || !hasStart ? .triggers : .conditions, doubt: circumstance.doubt)
            part.content = content(circumstance.trigger, circumstance.condition)
            part.choices = circumstance.choices.compactMap { choice in
                content(choice.trigger, choice.condition).map { .init(label: choice.label, contents: [$0]) }
            }
            if part.content == nil, part.doubt == nil { part.doubt = .notUnderstood }
            // "only if the door or the window is open"
            if case .condition(let condition)? = part.content, pieces.isAlternative(circumstance.piece), case .condition(let last)? = parts.last?.content {
                let all = HomeAutomationDraft.parts(last) ?? [last]
                parts[parts.count - 1].content = .condition(.any(all + [condition]))
                parts[parts.count - 1].places += part.places
            } else {
                parts.append(part)
            }
        }

        func add(_ place: SentenceText.Place, trigger moment: HomeAutomation.Moment, _ doubt: DescribedPart.Doubt? = nil) {
            parts.append(.init(words: scan.text.text(place), places: [place], section: .triggers, content: .trigger(moment.trigger), doubt: doubt))
            hasStart = true
        }
        func add(_ place: SentenceText.Place, limit condition: HomeAutomation.Condition) {
            parts.append(.init(words: scan.text.text(place), places: [place], section: .conditions, content: .condition(condition)))
        }
        for moment in moments {
            switch moment.value {
            case .at(let time): add(moment.place, trigger: time)
            case .after(let time) where !hasStart: add(moment.place, trigger: time)
            // Ending it at a time takes a second automation
            case .between(let time, _) where !hasStart: add(moment.place, trigger: time, .separate)
            case .after(let time): add(moment.place, limit: .time(after: time, before: nil))
            // "by 10:30" it has to be done, "until 10:30" is when it ends
            case .before(let time) where !hasStart && scan.text.matches(TimeLexicon.until, in: moment.place).isEmpty:
                add(moment.place, trigger: time, scan.text.matches(TimeLexicon.by, in: moment.place).isEmpty ? .guess : nil)
            case .before where !hasStart: parts.append(.init(words: scan.text.text(moment.place), places: [moment.place], section: .actions, doubt: .separate))
            case .before(let time): add(moment.place, limit: .time(after: nil, before: time))
            case .between(let start, let end): add(moment.place, limit: .time(after: start, before: end))
            }
        }
        for dayPart in scan.dayParts {
            if !hasStart, case .time(let after?, _) = dayPart.value {
                add(dayPart.place, trigger: after)
            } else {
                add(dayPart.place, limit: pieces.isNegated(at: dayPart.place) ? dayPart.value.opposite : dayPart.value)
            }
        }
        if let vague = scan.vagueTime {
            var part = DescribedPart(words: scan.text.text(vague.place), places: [vague.place], section: hasStart ? .conditions : .triggers)
            if hasStart, let window = vague.value.window {
                // Only the night has edges of its own
                (part.content, part.doubt) = (.condition(window), vague.value == .night ? nil : .guess)
            } else {
                part.doubt = hasStart ? .notUnderstood : .timeMissing
                if !hasStart { part.choices = vague.value.moments.map { .init(label: words.text($0.trigger), contents: [.trigger($0.trigger)]) } }
            }
            parts.append(part)
        }
        for place in scan.intervals {
            parts.append(.init(words: scan.text.text(place), places: [place], section: .triggers, doubt: .impossible(.interval)))
        }
        // "every day" says something only where it was some days before
        if let days = scan.weekdays, !days.value.isEmpty || scan.runsOnce || isChange {
            parts.append(.init(words: scan.text.text(days.place), places: [days.place], section: .conditions, content: .days(days.value, once: scan.runsOnce)))
        }

        // "on at sunset and off at 11": the second time has nothing to start.
        // "At 8 on weekends and 6:30 during the week" is two as well
        let triggers = parts.indices.filter { if case .trigger? = parts[$0].content { return true } else { return false } }
        if isSplit || !scan.otherDays.isEmpty, triggers.count > 1, let last = triggers.max(by: { parts[$0].start < parts[$1].start }) {
            (parts[last].content, parts[last].doubt) = (nil, .separate)
        }
        if !scan.otherDays.isEmpty {
            parts.append(.init(words: scan.otherDays.map(scan.text.text).joined(separator: ", "), places: scan.otherDays, section: .conditions, doubt: .separate))
        }
        return parts
    }

    /// The circumstances that start the automation.
    private func starts(_ circumstances: [Circumstance], _ pieces: SentencePieces, hasMoment: Bool, hasStart: Bool) -> [Int] {
        let possible = circumstances.indices.filter { circumstances[$0].trigger != nil || !circumstances[$0].choices.isEmpty }
        let event = possible.first { circumstances[$0].isEvent && !circumstances[$0].isLimit }
        // A time starts it, or it has a start already: then only one more event
        // does too, as in "also when the window opens"
        if hasStart, event == nil || hasMoment { return [] }
        guard let first = event ?? possible.first(where: { !circumstances[$0].isLimit }) ?? possible.first else { return [] }
        // "the door or the window opens"
        return [first] + possible.filter {
            $0 > first && (circumstances[$0].piece == circumstances[first].piece || pieces.isAlternative(circumstances[$0].piece))
        }
    }

    // MARK: - Then

    /// - Parameter turnsOffAgain: "… and turn it off after 10 minutes", where
    ///   that would otherwise be when to begin.
    private func rest(_ actions: [DescribedPart], _ pieces: SentencePieces, turnsOffAgain: Bool) -> [DescribedPart] {
        let scan = pieces.scan
        var values: [String: Double] = [:]
        var parts = actions.map { part -> DescribedPart in
            guard case .actions(let actions)? = part.content else { return part }
            for case .set(let characteristic, let value) in actions {
                if let other = values[characteristic], other != value {
                    return DescribedPart(words: part.words, places: part.places, section: .actions, doubt: .separate)
                }
                values[characteristic] = value
            }
            return part
        }
        for length in scan.lengths {
            let isWaiting = length.value.isAtLeast || pieces.belongsToCircumstance(length.place)
                || !actions.isEmpty && (!actions.contains(where: turnsOn) || length.value.isDelay && !turnsOffAgain)
            parts.append(.init(
                words: scan.text.text(length.place), places: [length.place], section: .actions,
                content: isWaiting ? nil : .turnOffAfter(length.value.seconds), doubt: isWaiting ? .waiting : nil
            ))
        }
        // Unless it's in a part that has a doubt already
        let doubted = actions.filter { $0.doubt != nil }.flatMap(\.places) + pieces.circumstances.flatMap(\.places)
        for piece in pieces.unknown where !piece.places.contains(where: { place in doubted.contains { $0.overlaps(place) } }) {
            parts.append(.init(words: piece.words, places: piece.places, section: .actions, doubt: .notUnderstood))
        }
        return parts
    }

    /// Whether one action undoes another: that is two automations.
    private func isUndoing(_ actions: [DescribedPart]) -> Bool {
        var values: [String: Double] = [:]
        for case .actions(let actions)? in actions.map(\.content) {
            for case .set(let characteristic, let value) in actions {
                if let other = values[characteristic], other != value { return true }
                values[characteristic] = value
            }
        }
        return false
    }

    /// HomeKit turns off again only what has been turned on: no locks, blinds
    /// or temperatures. What a scene does isn't known.
    private func turnsOn(_ part: DescribedPart) -> Bool {
        (part.choices.flatMap(\.contents) + [part.content].compactMap { $0 }).contains { content in
            guard case .actions(let actions) = content else { return false }
            return actions.contains { action in
                guard case .set(let characteristic, let value) = action else { return true }
                let type = words.find(characteristic)?.characteristic.type
                return value > 0 && (type == CharacteristicTypes.powerState || type == CharacteristicTypes.active)
            }
        }
    }

    // MARK: - Taking something out

    private func usedDevices(_ automation: HomeAutomation) -> [HomeAutomationData.Device] {
        let used = automation.usedCharacteristics
        return names.data.devices.filter { device in device.characteristics.contains { used.contains($0.id) } }
    }

    /// "the office light instead of the hall light": what goes, and the
    /// sentence without it.
    private func exchange(_ text: SentenceText, in automation: HomeAutomation) -> (gone: DescribedPart.Removal, rest: String)? {
        let isAfter = !text.matches(HomeLexicon.insteadOf).isEmpty
        guard let phrase = text.matches(isAfter ? HomeLexicon.insteadOf : HomeLexicon.insteadOfThat).first?.place else { return nil }
        let half = isAfter ? phrase.upperBound..<text.all.upperBound : 0..<phrase.lowerBound
        let found = names.devices(in: text.text(half), among: usedDevices(automation))
        guard let device = found.named.first ?? found.similar.first else { return nil }
        let devices = found.group == nil ? [device] : found.named
        // Its name goes too: the words next to the phrase, up to the first one
        // after it that isn't part of the name
        let name = WordSet(found.group?.name ?? device.name)
        let next = text.matches(Self.word, in: half).map(\.place)
        var places: [SentenceText.Place] = []
        for place in isAfter ? next : next.reversed() {
            let isName = name.contains(text.foldedText(place))
            if !isName, !places.isEmpty { break }
            if isName { places.append(place) }
        }
        let gone = isAfter
            ? phrase.lowerBound..<(places.map(\.upperBound).max() ?? phrase.upperBound)
            : (places.map(\.lowerBound).min() ?? phrase.lowerBound)..<phrase.upperBound
        let rest = text.text(0..<gone.lowerBound) + text.text(gone.upperBound..<text.all.upperBound)
        return (.init(characteristics: devices.flatMap(\.characteristics).map(\.id)), rest.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static let word = SentencePattern("\\w+", isWhole: false)

    /// "without the kitchen light", "remove the condition"
    private func removal(_ scan: TimeScanner, from automation: HomeAutomation) -> DescribedPart? {
        let sentence = scan.text.text(scan.text.all)
        guard !HomeLexicon.remove.isMissing(in: sentence) else { return nil }
        var removal = DescribedPart.Removal()
        let found = names.devices(in: sentence, among: usedDevices(automation))
        let devices = found.named.isEmpty ? found.similar.first.map(found.equals) ?? [] : found.named
        removal.characteristics = devices.flatMap(\.characteristics).map(\.id)
        if let scene = names.scene(in: sentence), automation.actions.contains(.scene(scene.id)) { removal.scenes = [scene.id] }
        removal.conditions = !HomeLexicon.condition.isMissing(in: sentence)
        removal.times = !scan.moments.isEmpty || !scan.dayParts.isEmpty
        removal.days = scan.weekdays != nil || !HomeLexicon.days.isMissing(in: sentence)
        removal.turnOffAfter = !scan.lengths.isEmpty || !HomeLexicon.again.isMissing(in: sentence)
        removal.people = !HomeLexicon.home.isMissing(in: sentence)
        guard !removal.isEmpty else { return nil }
        return DescribedPart(words: sentence, places: [scan.text.all], section: .actions, content: .removal(removal))
    }
}

extension HomeAutomation {
    /// Every characteristic it watches, requires or sets.
    fileprivate var usedCharacteristics: Set<String> {
        func used(_ condition: Condition?) -> [String] {
            switch condition {
            case .all(let parts)?, .any(let parts)?: return parts.flatMap(used)
            case .device(let characteristic, _, _)?: return [characteristic]
            default: return []
            }
        }
        let triggers = triggers.compactMap { trigger -> String? in
            if case .device(let characteristic, _) = trigger { return characteristic } else { return nil }
        }
        return Set(triggers + used(condition) + actions.compactMap(\.characteristic))
    }
}

// MARK: - Times that aren't said

extension TimeLexicon.VagueTime {

    /// When it may begin, to choose from.
    fileprivate var moments: [HomeAutomation.Moment] {
        func at(_ hours: Int...) -> [HomeAutomation.Moment] { hours.map { .clock(.init(hour: $0, minute: 0)) } }
        switch self {
        case .morning: return [.sun(.sunrise, offset: 0)] + at(7, 8)
        case .noon: return at(12, 13)
        case .afternoon: return at(14, 16)
        case .work: return at(17, 18)
        case .dinner: return at(18, 19)
        case .evening: return [.sun(.sunset, offset: 0)] + at(19, 21)
        case .bedtime: return at(22, 23)
        case .night: return [.sun(.sunset, offset: 0)] + at(22, 23)
        }
    }

    /// From when to when it is, for what only happens then.
    fileprivate var window: HomeAutomation.Condition? {
        func between(_ start: Int, _ end: Int) -> HomeAutomation.Condition {
            .time(after: .clock(.init(hour: start, minute: 0)), before: .clock(.init(hour: end, minute: 0)))
        }
        switch self {
        case .morning: return between(6, 12)
        case .afternoon: return between(12, 18)
        case .evening: return between(18, 23)
        case .night: return .time(after: .sun(.sunset, offset: 0), before: .sun(.sunrise, offset: 0))
        case .noon, .work, .dinner, .bedtime: return nil
        }
    }
}

// MARK: - Asking the model

/// Something the model can choose.
protocol DescriberOption {
    var label: String { get }
}

extension CircumstanceOption: DescriberOption {}
extension TargetOption: DescriberOption {}
extension CommandOption: DescriberOption {}
extension NamedColor: DescriberOption {}

struct DescriberChooser {

    /// More devices than this make too long a list for the model.
    static let mostDevices = 40

    let model: DescriberModel

    /// Nil if the model won't say.
    func choose<Option: DescriberOption>(_ text: String, _ options: [Option]) async throws -> Option? {
        guard options.count > 1 else { return options.first }
        do {
            let label = try await model.choose(text, from: options.map(\.label), isAction: Option.self != CircumstanceOption.self)
            return options.first { $0.label == label }
        } catch is DescriberRefusal {
            return nil
        }
    }
}
