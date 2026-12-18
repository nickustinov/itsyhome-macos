//
//  TimeScanner.swift
//  macOSBridge
//
//  Finds the times, days and lengths of time in a sentence, and what is left of
//  it without them
//

import Foundation

struct TimeScanner {

    typealias Place = SentenceText.Place
    typealias Moment = HomeAutomation.Moment

    struct Found<Value> {
        let value: Value
        let place: Place
    }

    /// "at 7" starts something; the others can also be a limit.
    enum Edge: Equatable {
        case at(Moment)
        case after(Moment)
        case before(Moment)
        case between(Moment, Moment)
    }

    struct Length: Equatable {
        var seconds: Int
        /// "for more than 10 minutes"
        var isAtLeast = false
        /// "in 10 minutes", "after 10 minutes"
        var isDelay = false
    }

    let text: SentenceText

    private(set) var moments: [Found<Edge>] = []
    /// At night or during the day.
    private(set) var dayParts: [Found<HomeAutomation.Condition>] = []
    /// As in Calendar, 1 is Sunday; empty for every day.
    private(set) var weekdays: Found<[Int]>?
    private(set) var runsOnce = false
    /// More days, with a time of their own.
    private(set) var otherDays: [Place] = []
    private(set) var lengths: [Found<Length>] = []
    /// "every morning" in a sentence that has no time.
    private(set) var vagueTime: Found<TimeLexicon.VagueTime>?
    /// "every two hours"
    private(set) var intervals: [Place] = []
    /// Everything that was understood.
    private(set) var places: [Place] = []

    private let calendar: Calendar
    private let now: Date

    /// - Parameters:
    ///   - names: places of names that sound like a time, as the scene "Lazy
    ///     Sunday".
    ///   - ignored: what says nothing about the automation.
    init(_ text: SentenceText, names: [Place] = [], ignored: [Place] = [], now: Date = Date(), calendar: Calendar = .current) {
        self.text = text
        self.now = now
        self.calendar = calendar
        places = names + ignored
        intervals = text.matches(TimeLexicon.interval).map(\.place).filter(isFree)
        places += intervals
        findMoments()
        findDays()
        findDayParts()
        findVagueTime()
        places.removeAll(where: names.contains)
        places.sort { $0.lowerBound < $1.lowerBound }
    }

    /// Also within what is a day already: "every morning" is every day.
    private mutating func findVagueTime() {
        guard moments.isEmpty, intervals.isEmpty else { return }
        for (time, pattern) in TimeLexicon.vague {
            guard let match = text.matches(pattern).first, text.matches(TimeLexicon.darkness, in: match.place).isEmpty else { continue }
            // What it overlaps goes with it: "tomorrow" of "tomorrow morning"
            dayParts.removeAll { $0.place.overlaps(match.place) }
            vagueTime = Found(value: time, place: match.place)
            places.append(match.place)
            return
        }
    }

    private func isFree(_ place: Place) -> Bool {
        !places.contains { $0.overlaps(place) }
    }

    private func firstFree(_ pattern: SentencePattern) -> [SentenceText.Match] {
        text.matches(pattern).filter { isFree($0.place) }
    }

    // MARK: - Moments

    private mutating func findMoments() {
        let windows = bareWindows()
        var found = clocks().filter { clock in !windows.contains { $0.place.overlaps(clock.place) } }
        // Not the one of "half past midnight"
        let plain = plain(TimeLexicon.noon, .clock(.init(hour: 12, minute: 0))) + plain(TimeLexicon.midnight, .clock(.init(hour: 0, minute: 0)))
        found += plain.filter { moment in !found.contains { $0.place.overlaps(moment.place) } }
        var free = allLengths().filter { length in !found.contains { $0.place.overlaps(length.place) } && isFree(length.place) }
        for (pattern, event) in [(TimeLexicon.sunrise, HomeAutomation.SunEvent.sunrise), (TimeLexicon.sunset, .sunset)] {
            found += text.matches(pattern).map { sun(event, at: $0.place, &free) }
        }
        found = found.filter { isFree($0.place) }.sorted { $0.place.lowerBound < $1.place.lowerBound }
        moments = windows + edges(found)
        places += moments.map(\.place)
        lengths = free.map(withWordsAround)
        places += lengths.map(\.place)
    }

    private func plain(_ pattern: SentencePattern, _ moment: Moment) -> [Found<Moment>] {
        text.matches(pattern).map { Found(value: moment, place: $0.place) }
    }

    /// "between 9 and 17 o'clock". Without a word for a time it can be about
    /// something measured, as in "between 18 and 22 in the bedroom".
    private func bareWindows() -> [Found<Edge>] {
        let isMeasured = HomeLexicon.kinds.contains { !text.matches($0.pattern).isEmpty } || !HomeLexicon.perCent.isMissing(in: text.foldedText(text.all))
        return text.matches(TimeLexicon.bareWindow).compactMap { match in
            guard let a = match["a"].flatMap(TimeLexicon.value), let b = match["b"].flatMap(TimeLexicon.value), a <= 24, b <= 24 else { return nil }
            let part = text.match(TimeLexicon.dayPart, at: match.place.upperBound)
            guard match["says"] != nil || match["half"] != nil || part != nil || match["between"] != nil && !isMeasured else { return nil }
            let isLate = part.map { part in [TimeLexicon.afternoon, TimeLexicon.evening].contains { !text.matches($0, in: part).isEmpty } } ?? false
            let isAfternoon = (match["half"]?.hasPrefix("p") == true || isLate) && b < 12
            let end = isAfternoon ? b + 12 : b
            let start = isAfternoon && a + 12 < end ? a + 12 : a
            func moment(_ hour: Double) -> Moment { .clock(.init(hour: Int(hour) % 24, minute: 0)) }
            return Found(value: .between(moment(start), moment(end)), place: match.place.lowerBound..<(part?.upperBound ?? match.place.upperBound))
        }
    }

    private func clocks() -> [Found<Moment>] {
        var found: [Found<Moment>] = []
        for pattern in TimeLexicon.clocks {
            for match in text.matches(pattern) where !found.contains(where: { $0.place.overlaps(match.place) }) && isFree(match.place) {
                guard let time = clock(match) else { continue }
                found.append(withDayPart(time, match.place))
            }
        }
        found.sort { $0.place.lowerBound < $1.place.lowerBound }
        return corrected(found)
    }

    private func withDayPart(_ time: HomeAutomation.ClockTime, _ place: Place) -> Found<Moment> {
        Found(value: .clock(time), place: place.lowerBound..<(text.match(TimeLexicon.dayPart, at: place.upperBound)?.upperBound ?? place.upperBound))
    }

    /// "at seven no eight in the morning": the last one is meant.
    private func corrected(_ found: [Found<Moment>]) -> [Found<Moment>] {
        var left = found
        var result: [Found<Moment>] = []
        while !left.isEmpty {
            var moment = left.removeFirst()
            while let words = text.match(TimeLexicon.corrected, at: moment.place.upperBound),
                  let match = text.matches(TimeLexicon.anyHour, in: words.upperBound..<text.all.upperBound).first(where: { $0.place.lowerBound == words.upperBound }),
                  let time = clock(match) {
                let next = withDayPart(time, match.place)
                moment = Found(value: next.value, place: moment.place.lowerBound..<next.place.upperBound)
                left.removeAll { $0.place.overlaps(moment.place) }
            }
            result.append(moment)
        }
        return result
    }

    private func clock(_ match: SentenceText.Match) -> HomeAutomation.ClockTime? {
        let named = match["midnight"] != nil ? 0.0 : match["noon"] != nil ? 12.0 : nil
        guard let number = named ?? match["h"].flatMap(TimeLexicon.value), number == number.rounded(), (0...(match["twelve"] == nil ? 24 : 12)).contains(number) else { return nil }
        var minutes = Int(number) * 60 + Int(match["m"].flatMap(TimeLexicon.value) ?? 0)
        if match["thirty"] != nil { minutes += 30 }
        if match["quarter"] != nil { minutes += 15 }
        if match["threeQuarters"] != nil { minutes += 45 }
        if match["toQuarter"] != nil { minutes -= 15 }
        if match["toThirty"] != nil { minutes -= 30 }
        if let few = match["n"].flatMap(TimeLexicon.value) {
            // "at 8 to 20" is a temperature
            guard few.truncatingRemainder(dividingBy: 5) == 0, few < 60, number <= 12 else { return nil }
            minutes += match["to"] == nil ? Int(few) : -Int(few)
        }
        if named == nil, number <= 12 { minutes = onDayHalf(minutes, hour: Int(number), match) }
        minutes = (minutes + 1440) % 1440
        return .init(hour: minutes / 60, minute: minutes % 60)
    }

    /// Adds twelve hours where the words around it say so: "10 in the evening",
    /// "every night at 11".
    private func onDayHalf(_ minutes: Int, hour: Int, _ match: SentenceText.Match) -> Int {
        let toAfternoon = hour == 12 ? minutes : minutes + 720
        if let half = match["half"] {
            return half.hasPrefix("p") ? toAfternoon : hour == 12 ? minutes - 720 : minutes
        }
        let near = match["part"].map { SentenceText($0) }
            ?? text.match(TimeLexicon.dayPart, at: match.place.upperBound).map { SentenceText(text.foldedText($0)) }
        for words in [near, text].compactMap({ $0 }) {
            func says(_ pattern: SentencePattern) -> Bool { !words.matches(pattern).isEmpty }
            if says(TimeLexicon.morning) { return hour == 12 && near != nil ? minutes - 720 : minutes }
            if says(TimeLexicon.afternoon) || says(TimeLexicon.evening) {
                // Late evenings go past midnight
                return hour == 12 ? (says(TimeLexicon.afternoon) ? minutes : minutes - 720) : (says(TimeLexicon.evening) && hour < 4 ? minutes : toAfternoon)
            }
            if says(TimeLexicon.night) { return hour == 12 ? minutes - 720 : hour > 5 ? toAfternoon : minutes }
        }
        return minutes
    }

    /// Sunrise or sunset, with the length of time before or after it.
    private func sun(_ event: HomeAutomation.SunEvent, at place: Place, _ free: inout [Found<Length>]) -> Found<Moment> {
        func isGap(_ pattern: SentencePattern, _ gap: Range<Int>) -> Bool {
            text.matches(pattern, in: gap).contains { $0.place == gap }
        }
        for (index, length) in free.enumerated() {
            let minutes = length.value.seconds / 60
            var whole: Place?
            var sign = 1
            if length.place.upperBound < place.lowerBound {
                let gap = length.place.upperBound..<place.lowerBound
                if isGap(TimeLexicon.beforeGap, gap) { (whole, sign) = (length.place.lowerBound..<place.upperBound, -1) }
                if isGap(TimeLexicon.afterGap, gap) { whole = length.place.lowerBound..<place.upperBound }
            } else if length.place.lowerBound > place.upperBound, isGap(TimeLexicon.beforeMiddle, place.upperBound..<length.place.lowerBound) {
                (whole, sign) = (place.lowerBound..<length.place.upperBound, -1)
            } else if length.place.lowerBound > place.upperBound, isGap(TimeLexicon.afterMiddle, place.upperBound..<length.place.lowerBound) {
                whole = place.lowerBound..<length.place.upperBound
            } else if length.place.lowerBound >= place.upperBound, length.place.lowerBound == place.upperBound || isGap(TimeLexicon.ofGap, place.upperBound..<length.place.lowerBound) {
                if let end = text.match(TimeLexicon.earlier, at: length.place.upperBound) { (whole, sign) = (place.lowerBound..<end.upperBound, -1) }
                if let end = text.match(TimeLexicon.later, at: length.place.upperBound) { whole = place.lowerBound..<end.upperBound }
            }
            if let whole {
                free.remove(at: index)
                return Found(value: .sun(event, offset: sign * minutes), place: whole)
            }
        }
        return Found(value: .sun(event, offset: 0), place: place)
    }

    /// Reads "after", "before" and "between … and …" around the moments, and
    /// takes the small words with them.
    private func edges(_ found: [Found<Moment>]) -> [Found<Edge>] {
        var edges: [Found<Edge>] = []
        var index = 0
        while index < found.count {
            let first = found[index]
            let start = first.place.lowerBound, end = first.place.upperBound
            if index + 1 < found.count, let window = window(first, found[index + 1]) {
                edges.append(window)
                index += 2
                continue
            }
            index += 1
            // An offset says "after sunset" already
            if case .sun(_, let offset) = first.value, offset != 0 {
                edges.append(Found(value: .at(first.value), place: withAt(first.place)))
            } else if let words = text.match(TimeLexicon.before, before: start) {
                edges.append(Found(value: .before(first.value), place: words.lowerBound..<end))
            } else if let words = text.match(TimeLexicon.after, before: start) {
                edges.append(Found(value: .after(first.value), place: words.lowerBound..<end))
            } else if let words = text.match(TimeLexicon.beforeRight, at: end) {
                edges.append(Found(value: .before(first.value), place: start..<words.upperBound))
            } else if let words = text.match(TimeLexicon.atRight, at: end) {
                edges.append(Found(value: .at(first.value), place: withAt(start..<words.upperBound)))
            } else if let words = text.match(TimeLexicon.afterRight, at: end) {
                edges.append(Found(value: .after(first.value), place: start..<words.upperBound))
            } else {
                edges.append(Found(value: .at(first.value), place: withAt(first.place)))
            }
        }
        return edges
    }

    private func withAt(_ place: Place) -> Place {
        (text.match(TimeLexicon.at, before: place.lowerBound)?.lowerBound ?? place.lowerBound)..<place.upperBound
    }

    private func window(_ first: Found<Moment>, _ second: Found<Moment>) -> Found<Edge>? {
        let gap = first.place.upperBound..<second.place.lowerBound
        guard !gap.isEmpty, text.matches(TimeLexicon.to, in: gap).contains(where: { $0.place == gap }) else { return nil }
        let from = text.match(TimeLexicon.from, before: first.place.lowerBound)
        let to = text.match(TimeLexicon.toRight, at: second.place.upperBound)
        // "at 7 and 9" is two times, not a window
        let isAnd = ["and", "und", "y", "et", "e", ","].contains(text.foldedText(gap).trimmingCharacters(in: .whitespaces))
        guard !isAnd || from != nil || to != nil else { return nil }

        var start = first.value
        // "between 6 and 11 pm"
        if case .clock(var a) = start, case .clock(let b) = second.value, b.hour >= 12, a.hour < 12, a.hour + 12 < b.hour,
           SentenceText(text.text(first.place)).matches(TimeLexicon.morning).isEmpty, text.foldedText(second.place).contains("p") {
            a.hour += 12
            start = .clock(a)
        }
        return Found(value: .between(start, second.value), place: (from?.lowerBound ?? first.place.lowerBound)..<(to?.upperBound ?? second.place.upperBound))
    }

    // MARK: - Lengths of time

    private func allLengths() -> [Found<Length>] {
        var found: [Found<Length>] = []
        for (seconds, pattern) in TimeLexicon.lengths {
            found += text.matches(pattern).map(\.place)
                .filter { place in !found.contains { $0.place.overlaps(place) } }
                .map { Found(value: Length(seconds: seconds), place: $0) }
        }
        for match in text.matches(TimeLexicon.length) where !found.contains(where: { $0.place.overlaps(match.place) }) {
            guard let unit = TimeLexicon.units.indices.first(where: { match["u\($0)"] != nil }),
                  let number = match["one"] != nil ? 1 : match["n"].flatMap(TimeLexicon.value) else { continue }
            var seconds = number * Double(TimeLexicon.units[unit].seconds)
            var place = match.place
            if let half = text.match(TimeLexicon.halfMore, at: place.upperBound) {
                seconds += Double(TimeLexicon.units[unit].seconds) / 2
                place = place.lowerBound..<half.upperBound
            }
            found.append(Found(value: Length(seconds: Int(seconds.rounded())), place: place))
        }
        found.sort { $0.place.lowerBound < $1.place.lowerBound }
        // "1 hour 30 minutes"
        return found.reduce(into: []) { result, next in
            if let last = result.last, last.value.seconds > next.value.seconds, gapIsSmall(last.place.upperBound..<next.place.lowerBound) {
                result[result.count - 1] = Found(value: Length(seconds: last.value.seconds + next.value.seconds), place: last.place.lowerBound..<next.place.upperBound)
            } else {
                result.append(next)
            }
        }
    }

    private func gapIsSmall(_ gap: Range<Int>) -> Bool {
        let words = text.foldedText(gap)
        return words.allSatisfy(\.isWhitespace) || text.match(TimeLexicon.and, at: gap.lowerBound)?.upperBound == gap.upperBound
    }

    private func withWordsAround(_ length: Found<Length>) -> Found<Length> {
        var value = length.value
        var start = length.place.lowerBound
        if let words = text.match(TimeLexicon.atLeast, before: start) {
            value.isAtLeast = true
            start = words.lowerBound
        }
        var end = length.place.upperBound
        if let words = text.match(TimeLexicon.beforeLength, before: start) {
            start = words.lowerBound
        } else if let words = text.match(TimeLexicon.beforeDelay, before: start) {
            (start, value.isDelay) = (words.lowerBound, true)
        }
        if let words = text.match(TimeLexicon.afterLength, at: end) {
            end = words.upperBound
        } else if let words = text.match(TimeLexicon.afterDelay, at: end) {
            (end, value.isDelay) = (words.upperBound, true)
        }
        return Found(value: value, place: start..<end)
    }

    // MARK: - Days

    private mutating func findDays() {
        if let match = firstFree(TimeLexicon.tomorrow).first {
            let tomorrow = calendar.component(.weekday, from: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
            setDays([tomorrow], at: match.place, once: true)
        } else if let match = firstFree(TimeLexicon.today).first {
            setDays([], at: match.place, once: true)
        } else {
            let said = [
                firstFree(TimeLexicon.weekdays).first.map { Found(value: [2, 3, 4, 5, 6], place: $0.place) },
                firstFree(TimeLexicon.weekend).first.map { Found(value: [1, 7], place: $0.place) },
                namedDays()
            ]
            if let first = said.compactMap({ $0 }).min(by: { $0.place.lowerBound < $1.place.lowerBound }) { setDays(first.value, at: first.place) }
        }
        if let match = firstFree(TimeLexicon.daily).first {
            if weekdays == nil { setDays([], at: match.place) } else { places.append(match.place) }
        }
        if let match = firstFree(TimeLexicon.once).first {
            if weekdays == nil { setDays([], at: match.place) } else { places.append(match.place) }
            runsOnce = true
        }
        // "at 8 on weekends and 6:30 during the week"
        otherDays = [TimeLexicon.weekdays, TimeLexicon.weekend, TimeLexicon.weekday].flatMap(firstFree).map(\.place).sorted { $0.lowerBound < $1.lowerBound }
        places += otherDays
    }

    private mutating func setDays(_ days: [Int], at place: Place, once: Bool = false) {
        var days = days
        var start = text.match(TimeLexicon.daysBefore, before: place.lowerBound)?.lowerBound ?? place.lowerBound
        var end = text.match(TimeLexicon.daysRight, at: place.upperBound)?.upperBound ?? place.upperBound
        let not = text.match(TimeLexicon.notDays, before: place.lowerBound), notRight = text.match(TimeLexicon.notDaysRight, at: place.upperBound)
        if not != nil || notRight != nil, !days.isEmpty {
            days = (1...7).filter { !days.contains($0) }
            start = min(start, not?.lowerBound ?? start)
            end = max(end, notRight?.upperBound ?? end)
        }
        weekdays = Found(value: days.count == 7 ? [] : days, place: start..<end)
        runsOnce = once
        places.append(start..<end)
    }

    /// "Monday, Wednesday and Friday", "Monday to Thursday"
    private func namedDays() -> Found<[Int]>? {
        let names = firstFree(TimeLexicon.weekday).compactMap { match in
            (1...7).first { match["d\($0)"] != nil }.map { Found(value: $0, place: match.place) }
        }
        guard let first = names.first else { return nil }
        var days = [first.value]
        var place = first.place
        for next in names.dropFirst() {
            let gap = place.upperBound..<next.place.lowerBound
            if text.matches(TimeLexicon.dayRange, in: gap).contains(where: { $0.place == gap }) {
                var day = days.last ?? next.value
                while day != next.value {
                    day = day % 7 + 1
                    days.append(day)
                }
            } else if gap.isEmpty || text.matches(TimeLexicon.dayList, in: gap).contains(where: { $0.place == gap }) {
                days.append(next.value)
            } else {
                break
            }
            let end = text.match(TimeLexicon.dayRangeRight, at: next.place.upperBound)?.upperBound ?? next.place.upperBound
            place = place.lowerBound..<end
        }
        return Found(value: Array(Set(days)).sorted(), place: place)
    }

    // MARK: - Night and day

    private mutating func findDayParts() {
        let sunrise = Moment.sun(.sunrise, offset: 0), sunset = Moment.sun(.sunset, offset: 0)
        for (pattern, condition) in [
            (TimeLexicon.dark, HomeAutomation.Condition.time(after: sunset, before: sunrise)),
            (TimeLexicon.light, .time(after: sunrise, before: sunset))
        ] {
            guard let place = firstFree(pattern).first?.place else { continue }
            dayParts.append(Found(value: condition, place: place))
            places.append(place)
        }
    }
}
