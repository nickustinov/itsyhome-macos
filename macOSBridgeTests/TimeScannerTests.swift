//
//  TimeScannerTests.swift
//  macOSBridgeTests
//
//  Times, days and lengths of time in ten languages
//

import XCTest
@testable import macOSBridge

final class TimeScannerTests: XCTestCase {

    /// A Thursday.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 12))!

    private func scan(_ sentence: String) -> TimeScanner {
        TimeScanner(SentenceText(sentence), now: now)
    }

    private func text(_ moment: HomeAutomation.Moment) -> String {
        switch moment {
        case .clock(let time): return String(format: "%d:%02d", time.hour, time.minute)
        case .sun(let event, let offset): return event.rawValue + (offset == 0 ? "" : String(format: "%+d", offset))
        }
    }

    private func moments(_ sentence: String) -> [String] {
        scan(sentence).moments.map { found in
            switch found.value {
            case .at(let moment): return text(moment)
            case .after(let moment): return "after \(text(moment))"
            case .before(let moment): return "before \(text(moment))"
            case .between(let start, let end): return "\(text(start))..\(text(end))"
            }
        }
    }

    private func assertMoments(_ expected: [(String, [String])], file: StaticString = #filePath, line: UInt = #line) {
        for (sentence, moments) in expected {
            XCTAssertEqual(self.moments(sentence), moments, sentence, file: file, line: line)
        }
    }

    // MARK: - Clock times

    func testClockTimesInEnglish() {
        assertMoments([
            ("at 7", ["7:00"]), ("at 7pm", ["19:00"]), ("at 7:30 p.m.", ["19:30"]), ("at 19:30", ["19:30"]), ("at 12 am", ["0:00"]), ("at 12 pm", ["12:00"]),
            ("half past seven in the evening", ["19:30"]), ("a quarter to eight", ["7:45"]), ("at seven o'clock", ["7:00"]),
            ("every night at 11", ["23:00"]), ("at 10 in the evening", ["22:00"]), ("at 2 at night", ["2:00"]),
            ("at noon", ["12:00"]), ("at midnight", ["0:00"]), ("at 7 and 9:30", ["7:00", "9:30"])
        ])
    }

    func testClockTimesInOtherLanguages() {
        assertMoments([
            ("um halb sieben", ["6:30"]), ("um Viertel nach acht", ["8:15"]), ("um 22 Uhr 30", ["22:30"]), ("abends um zehn", ["22:00"]),
            ("a las siete y media", ["7:30"]), ("a las diez de la noche", ["22:00"]), ("a las 8 menos cuarto", ["7:45"]),
            ("à 7h30", ["7:30"]), ("à sept heures et demie", ["7:30"]), ("à 20 heures", ["20:00"]),
            ("alle sette e mezza", ["7:30"]), ("alle 23", ["23:00"]), ("às 6h30", ["6:30"]), ("às sete e meia", ["7:30"]),
            ("午後10時半に", ["22:30"]), ("7時15分に", ["7:15"]), ("오전 6시 반에", ["6:30"]), ("밤 11시에", ["23:00"]), ("晚上11点", ["23:00"]), ("早上7點半", ["7:30"])
        ])
    }

    /// A number with a unit is not a time.
    func testOtherNumbersAreLeftAlone() {
        assertMoments([
            ("set it to 21 degrees", []), ("at 40%", []), ("at 20 percent", []), ("auf 20 Grad um 8 Uhr", ["8:00"]), ("if it's between 18 and 22 degrees", [])
        ])
    }

    // MARK: - The sun

    func testTheSunAndOffsets() {
        assertMoments([
            ("at sunset", ["sunset"]), ("half an hour before sunset", ["sunset-30"]), ("2 hours after sunrise", ["sunrise+120"]), ("an hour and a half before sunset", ["sunset-90"]),
            ("when the sun goes down", ["sunset"]), ("as soon as it gets dark", ["sunset"]),
            ("eine Stunde nach Sonnenuntergang", ["sunset+60"]), ("media hora después del atardecer", ["sunset+30"]), ("une heure avant le coucher du soleil", ["sunset-60"]),
            ("all’alba", ["sunrise"]), ("ao pôr do sol", ["sunset"]), ("日没の30分前に", ["sunset-30"]), ("日の出の10分後に", ["sunrise+10"]), ("일몰 30분 전에", ["sunset-30"]), ("日落前半小时", ["sunset-30"])
        ])
    }

    // MARK: - Limits

    func testWindowsAndEdges() {
        assertMoments([
            ("after sunset", ["after sunset"]), ("before 8 am", ["before 8:00"]), ("from 22:00 to 6:00", ["22:00..6:00"]), ("between sunset and 11pm", ["sunset..23:00"]),
            ("between 6 and 11 pm", ["18:00..23:00"]), ("between 9 and 17 o'clock", ["9:00..17:00"]), ("zwischen 22 Uhr und 6 Uhr", ["22:00..6:00"]),
            ("après 22 heures", ["after 22:00"]), ("entre las 8 y las 10", ["8:00..10:00"]), ("22時から6時まで", ["22:00..6:00"]),
            // The Korean store listing says "해가 진 후"
            ("일몰 후에", ["after sunset"]), ("해가 진 후", ["after sunset"]), ("해 지고 나서", ["after sunset"]), ("해가 뜬 후에", ["after sunrise"])
        ])
    }

    func testNightAndDay() {
        let night = HomeAutomation.Condition.time(after: .sun(.sunset, offset: 0), before: .sun(.sunrise, offset: 0))
        for sentence in ["it's dark", "after dark", "wenn es dunkel ist", "está oscuro", "il fait sombre", "è buio", "天黑后", "어두우면"] {
            XCTAssertEqual(scan(sentence).dayParts.map(\.value), [night], sentence)
        }
        XCTAssertEqual(scan("during the day").dayParts.map(\.value), [.time(after: .sun(.sunrise, offset: 0), before: .sun(.sunset, offset: 0))])
    }

    /// It can be when to begin as well as only when.
    func testTimesOfDayWithoutAnHour() {
        let expected: [(TimeLexicon.VagueTime, [String])] = [
            (.morning, ["every morning", "in the morning", "tomorrow morning", "jeden Morgen", "morgens", "cada mañana", "por la mañana", "tous les matins", "ogni mattina", "todas as manhãs", "de manhã", "毎朝", "매일 아침에", "每天早上"]),
            (.afternoon, ["in the afternoon", "am Nachmittag", "por la tarde", "l'après-midi", "nel pomeriggio", "午後に", "下午"]),
            (.evening, ["every evening", "tonight", "jeden Abend", "ce soir", "stasera", "毎晩", "今晚"]),
            (.night, ["at night", "every night", "nachts", "de noche", "la nuit", "di notte", "à noite", "夜だけ", "밤에만"]),
            (.work, ["after work", "nach der Arbeit", "下班后"]), (.bedtime, ["at bedtime", "before bed", "寝る前に"]), (.dinner, ["around dinner time", "zum Abendessen"]), (.noon, ["at lunchtime"])
        ]
        for (time, sentences) in expected {
            for sentence in sentences { XCTAssertEqual(scan(sentence).vagueTime?.value, time, sentence) }
        }
        // With an hour it only says which half of the day
        for sentence in ["every morning at 7", "at 9 in the evening", "every evening at sunset", "run good morning"] {
            XCTAssertNil(scan(sentence).vagueTime, sentence)
        }
    }

    func testHowPeopleSayTimes() {
        assertMoments([
            ("at half six", ["6:30"]), ("at half ten at night", ["22:30"]), ("at ten to seven in the morning", ["6:50"]), ("at 20 to 8 in the evening", ["19:40"]), ("at five past eight", ["8:05"]),
            ("half past midnight", ["0:30"]), ("a mezzanotte e mezza", ["0:30"]), ("at 7 30 pm", ["19:30"]), ("at 10 p m", ["22:00"]), ("at six forty five a m", ["6:45"]), ("by ten thirty", ["before 10:30"]),
            ("0600", ["6:00"]), ("at uh eleven at night", ["23:00"]), ("早上七点一刻", ["7:15"]), ("zehn Minuten vor acht", ["7:50"]), ("from 5pm til 10pm", ["17:00..22:00"]), ("between 2 and 3 in the afternoon", ["14:00..15:00"]),
            // The last one counts
            ("at seven no eight in the morning", ["8:00"]), ("at 8 actually make it 8:30 pm", ["20:30"]),
            // Temperatures
            ("at 8 to 20 degrees", ["8:00"])
        ])
    }

    func testHowOften() {
        for sentence in ["every hour", "every 2 hours", "every ten minutes", "twice a day", "every other day", "jede Stunde", "alle zwei Stunden", "cada 3 horas", "toutes les 10 minutes", "ogni ora", "2時間ごとに", "매시간", "每小时"] {
            let found = scan(sentence)
            XCTAssertEqual(found.intervals.count, 1, sentence)
            XCTAssertEqual(found.lengths.count, 0, sentence)
        }
    }

    func testOnceAndOtherDays() {
        let once = scan("at 8 pm on friday just this once")
        XCTAssertEqual(once.weekdays?.value, [6])
        XCTAssertTrue(once.runsOnce)
        // The ones that were said first
        let two = scan("at 8 on weekends and 6:30 during the week")
        XCTAssertEqual(two.weekdays?.value, [1, 7])
        XCTAssertEqual(two.otherDays.count, 1)
    }

    /// A pattern with a mistake would only stop the app once it's needed.
    func testEveryPatternLoads() {
        let patterns = TimeLexicon.clocks + TimeLexicon.vague.map(\.pattern) + TimeLexicon.lengths.map(\.pattern) + HomeLexicon.phrases + HomeLexicon.presses.map(\.pattern) + HomeLexicon.alarmModes.map(\.pattern)
            + HomeLexicon.colors.map(\.pattern) + HomeLexicon.kinds.map(\.pattern) + HomeLexicon.impossible.map(\.pattern) + DeviceKind.all.flatMap { [$0.words, $0.many] }
            + [TimeLexicon.length, TimeLexicon.halfMore, TimeLexicon.and, TimeLexicon.beforeLength, TimeLexicon.afterLength, TimeLexicon.beforeDelay, TimeLexicon.afterDelay, TimeLexicon.atLeast, TimeLexicon.sunrise, TimeLexicon.sunset,
               TimeLexicon.beforeGap, TimeLexicon.afterGap, TimeLexicon.beforeMiddle, TimeLexicon.afterMiddle, TimeLexicon.ofGap, TimeLexicon.earlier, TimeLexicon.later, TimeLexicon.noon, TimeLexicon.midnight, TimeLexicon.corrected, TimeLexicon.anyHour,
               TimeLexicon.correctsThings, TimeLexicon.bareWindow, TimeLexicon.evening, TimeLexicon.afternoon, TimeLexicon.night, TimeLexicon.morning, TimeLexicon.dayPart, TimeLexicon.at, TimeLexicon.atRight,
               TimeLexicon.after, TimeLexicon.afterRight, TimeLexicon.until, TimeLexicon.by, TimeLexicon.before, TimeLexicon.beforeRight, TimeLexicon.from, TimeLexicon.to, TimeLexicon.toRight, TimeLexicon.dark, TimeLexicon.light, TimeLexicon.darkness,
               TimeLexicon.interval, TimeLexicon.weekday, TimeLexicon.once, TimeLexicon.weekdays, TimeLexicon.weekend, TimeLexicon.daily, TimeLexicon.today, TimeLexicon.tomorrow, TimeLexicon.notDays, TimeLexicon.notDaysRight, TimeLexicon.daysBefore,
               TimeLexicon.daysRight, TimeLexicon.dayList, TimeLexicon.dayRange, TimeLexicon.dayRangeRight]
            + [HomeLexicon.unless, HomeLexicon.limit, HomeLexicon.or, HomeLexicon.and, HomeLexicon.but, HomeLexicon.remove, HomeLexicon.insteadOf, HomeLexicon.insteadOfThat, HomeLexicon.condition, HomeLexicon.days, HomeLexicon.again, HomeLexicon.when,
               HomeLexicon.whenEnds, HomeLexicon.verb, HomeLexicon.isSo, HomeLexicon.last, HomeLexicon.first, HomeLexicon.dim, HomeLexicon.warmUp, HomeLexicon.coolDown, HomeLexicon.comma, HomeLexicon.beforeTimes, HomeLexicon.all, HomeLexicon.any,
               HomeLexicon.turn, HomeLexicon.filler, HomeLexicon.more, HomeLexicon.lockUp, HomeLexicon.people, HomeLexicon.home, HomeLexicon.thisMac]
        for pattern in patterns { _ = pattern.isMissing(in: "zzz") }
        // And the ones behind these
        XCTAssertFalse(HomeLexicon.isGeneric("zzz") || HomeLexicon.isKnown("zzz") || PeopleLexicon.isKnown("zzz"))
        XCTAssertEqual(HomeLexicon.states(in: "zzz"), [])
        XCTAssertNil(HomeLexicon.polarity(of: "zzz", among: [.above, .below]))
    }

    // MARK: - Lengths

    func testLengths() {
        let expected: [(String, Int)] = [
            ("for 5 minutes", 300), ("for an hour", 3600), ("for 1 hour 30 minutes", 5400), ("for 1.5 hours", 5400), ("for half an hour", 1800), ("for two days", 172_800),
            ("für zwei Minuten", 120), ("durante 3 minutos", 180), ("pendant une heure", 3600), ("per 5 minuti", 300), ("por 15 minutos", 900), ("5分間", 300), ("10분 동안", 600), ("15分钟", 900)
        ]
        for (sentence, seconds) in expected {
            XCTAssertEqual(scan(sentence).lengths.map(\.value.seconds), [seconds], sentence)
        }
        XCTAssertEqual(scan("for more than 10 minutes").lengths.map(\.value), [.init(seconds: 600, isAtLeast: true)])
    }

    // MARK: - Days

    func testDays() {
        let expected: [(String, [Int])] = [
            ("on sundays", [1]), ("on monday, wednesday and friday", [2, 4, 6]), ("from Monday to Thursday", [2, 3, 4, 5]), ("from friday to sunday", [1, 6, 7]),
            ("every weekday", [2, 3, 4, 5, 6]), ("at weekends", [1, 7]), ("but not at weekends", [2, 3, 4, 5, 6]), ("not on Fridays", [1, 2, 3, 4, 5, 7]), ("every day", []),
            ("Montag bis Freitag", [2, 3, 4, 5, 6]), ("de lunes a viernes", [2, 3, 4, 5, 6]), ("le week-end", [1, 7]), ("nei giorni feriali", [2, 3, 4, 5, 6]), ("nos fins de semana", [1, 7]),
            ("平日に", [2, 3, 4, 5, 6]), ("土日は", [1, 7]), ("평일", [2, 3, 4, 5, 6]), ("周末", [1, 7])
        ]
        for (sentence, days) in expected {
            XCTAssertEqual(scan(sentence).weekdays?.value, days, sentence)
        }
        XCTAssertNil(scan("turn on the hall light").weekdays)
    }

    func testOnce() {
        XCTAssertEqual(scan("tomorrow at 6:30").weekdays?.value, [6])
        XCTAssertTrue(scan("tomorrow at 6:30").runsOnce)
        XCTAssertEqual(scan("tonight at 10").weekdays?.value, [])
        XCTAssertTrue(scan("tonight at 10").runsOnce)
        XCTAssertFalse(scan("on sundays").runsOnce)
    }

    // MARK: - Places

    /// Accents and full-width digits must not shift anything.
    func testPlacesAreInTheOriginal() {
        let text = SentenceText("Café Straße ７時。Café à 7h30")
        XCTAssertEqual(text.original.count, text.folded.count)
        let scan = TimeScanner(text)
        XCTAssertEqual(scan.moments.map { text.text($0.place) }, ["７時", "à 7h30"])
    }
}

/// Not being home is said with "not" in most languages, next to the words for home.
final class PeopleLexiconTests: XCTestCase {

    private func meaning(_ words: String) -> PeopleLexicon.Meaning? {
        PeopleLexicon.meaning(of: words)?.meaning
    }

    func testNotHomeIsAway() {
        XCTAssertEqual(meaning("only if I'm not at home"), .presence(.iAmAway))
        XCTAssertEqual(meaning("nur wenn ich nicht zu Hause bin"), .presence(.iAmAway))
        XCTAssertEqual(meaning("solo si no estoy en casa"), .presence(.iAmAway))
        XCTAssertEqual(meaning("seulement si je ne suis pas à la maison"), .presence(.iAmAway))
        XCTAssertEqual(meaning("só se eu não estiver em casa"), .presence(.iAmAway))
        // Japanese "not at home" holds the words for "at home"
        XCTAssertEqual(meaning("家にいないとき"), .presence(.iAmAway))
        XCTAssertEqual(meaning("在宅していない"), .presence(.iAmAway))
        XCTAssertEqual(meaning("家にいるとき"), .presence(.iAmHome))
        // Italian leaves "I" out, so whose it is stays a question – but never "home"
        XCTAssertNotEqual(meaning("solo se non sono a casa"), .presence(.someoneHome))
        XCTAssertNotEqual(meaning("solo se non sono a casa"), .presence(.iAmHome))
    }

    func testNobodyHomeStaysNobodyHome() {
        XCTAssertEqual(meaning("non c'è nessuno in casa"), .presence(.nobodyHome))
        XCTAssertEqual(meaning("no hay nadie en casa"), .presence(.nobodyHome))
        XCTAssertEqual(meaning("someone is home"), .presence(.someoneHome))
        XCTAssertEqual(meaning("quand personne n'est à la maison"), .presence(.nobodyHome))
        XCTAssertEqual(meaning("s'il n'y a personne à la maison"), .presence(.nobodyHome))
    }

    /// "cuando llegue", "quando chegar" are "I" as often as "she": taken for "I", but asked.
    func testAVerbThatCouldBeAnyoneIsAsked() {
        XCTAssertEqual(PeopleLexicon.meaning(of: "quando minha esposa chegar em casa")?.isExact, false)
        XCTAssertEqual(PeopleLexicon.meaning(of: "cuando llegue a casa")?.isExact, false)
        XCTAssertEqual(PeopleLexicon.meaning(of: "quando eu chegar em casa")?.meaning, .movement(.iArrive))
        XCTAssertEqual(PeopleLexicon.meaning(of: "quando eu chegar em casa")?.isExact, true)
        XCTAssertEqual(PeopleLexicon.meaning(of: "cuando llego a casa")?.isExact, true)
    }

    func testEveryoneInPortugueseAndChinese() {
        XCTAssertEqual(meaning("quando todo mundo sair"), .movement(.lastLeaves))
        XCTAssertEqual(meaning("quando a gente sair"), .movement(.lastLeaves))
        XCTAssertEqual(meaning("全家都出门了"), .movement(.lastLeaves))
        XCTAssertEqual(meaning("都不在家"), .presence(.nobodyHome))
        XCTAssertNotEqual(meaning("大家都在家"), .presence(.iAmHome))
    }

    /// Portuguese "a casa" is "the house", not Italian "at home".
    func testTheHouseIsNotAtHome() {
        XCTAssertNotEqual(meaning("quando a casa estiver vazia"), .presence(.someoneHome))
        XCTAssertEqual(meaning("c'è qualcuno in casa"), .presence(.someoneHome))
        XCTAssertNotNil(meaning("quando sono a casa"))
    }

    func testOtherPeopleInChinese() {
        for words in ["家人回家", "我妈回家", "室友回来"] {
            XCTAssertNotEqual(meaning(words), .movement(.iArrive), words)
        }
        XCTAssertEqual(meaning("任何人到家"), .movement(.anyoneArrives))
        XCTAssertEqual(meaning("最先回家的人"), .movement(.firstArrives))
        XCTAssertEqual(meaning("我回家"), .movement(.iArrive))
    }

    func testMoreWaysToLeave() {
        XCTAssertEqual(meaning("quando eu for embora"), .movement(.iLeave))
        XCTAssertEqual(meaning("我出去"), .movement(.iLeave))
        XCTAssertEqual(meaning("cuando todos se hayan ido"), .movement(.lastLeaves))
        XCTAssertEqual(meaning("cuando alguien se fue"), .movement(.anyoneLeaves))
        // The words for people are what the model gets to read
        XCTAssertFalse(HomeLexicon.people.isMissing(in: "embora"))
        XCTAssertFalse(HomeLexicon.people.isMissing(in: "我出去"))
    }

    /// French "personne" is also "a person".
    func testThePersonIsNotNobody() {
        XCTAssertEqual(meaning("quand la première personne arrive à la maison"), .movement(.firstArrives))
        XCTAssertEqual(meaning("quand la dernière personne part"), .movement(.lastLeaves))
    }
}

/// Everyday words the translators found missing from the word lists.
final class EverydayWordsTests: XCTestCase {

    func testColoursPeopleSay() {
        let colours: [(String, NamedColor)] = [
            ("pon la tira en cian", .turquoise), ("metti la striscia ciano", .turquoise), ("imposta la lampada azzurra", .blue),
            ("imposta la lampada lilla", .purple), ("pon la lámpara fucsia", .pink),
            ("deixe a luminária lilás", .purple), ("cor púrpura", .purple),
            ("luz quente", .warmWhite), ("luz fria", .coldWhite), ("luz cálida", .warmWhite), ("lumière chaude", .warmWhite),
            ("lumière froide", .coldWhite), ("luce calda", .warmWhite), ("luce fredda", .coldWhite), ("cold light", .coldWhite),
            // 青色 is blue in Japanese and cyan in Chinese; Japanese is written with kana
            ("ライトを青色にして", .blue), ("把灯调成青色", .turquoise), ("暖かい白にして", .warmWhite),
            ("ブルーにして", .blue), ("シアンにして", .turquoise), ("レッドにして", .red),
            ("조명 빨갛게 해 줘", .red), ("파랗게 해 줘", .blue), ("노랗게", .yellow), ("하얗게", .coldWhite),
            ("핑크로 바꿔 줘", .pink), ("오렌지", .orange), ("하늘색", .turquoise), ("민트", .turquoise), ("퍼플", .purple), ("연두색", .green),
            ("레드", .red), ("블루", .blue), ("그린", .green), ("옐로", .yellow), ("주광색", .coldWhite),
            // Chinese pink and turquoise have red, green and blue in them
            ("粉紅色", .pink), ("把灯调成粉红色", .pink), ("桃紅", .pink), ("紅色", .red),
            ("藍綠色", .turquoise), ("蓝绿色", .turquoise), ("青綠色", .turquoise), ("湖水綠", .turquoise), ("土耳其藍", .turquoise),
            ("青緑にして", .turquoise), ("綠色", .green), ("绿色", .green), ("藍色", .blue),
            ("绿松石色", .turquoise), ("橘色", .orange), ("橘黄色", .orange),
            ("黃光", .warmWhite), ("暖黄光", .warmWhite), ("暖光", .warmWhite), ("燈泡色", .warmWhite), ("白光", .coldWhite), ("冷光", .coldWhite)
        ]
        for (words, colour) in colours {
            XCTAssertEqual(HomeLexicon.color(in: words), colour, words)
        }
        XCTAssertNil(HomeLexicon.color(in: "白天关灯"))
    }

    func testChineseSettingWords() {
        for word in ["調成", "调成", "變成", "变成", "設成", "设成", "换成", "換成"] {
            XCTAssertTrue(HomeLexicon.isFiller(word), word)
        }
    }

    /// French commands also come as infinitives and with "vous"; Portuguese
    /// ones as "mude" as well as "muda".
    func testPoliteCommands() {
        XCTAssertTrue(HomeLexicon.states(in: "éteignez la lampe").contains(.off))
        XCTAssertTrue(HomeLexicon.states(in: "le micro est actif").contains(.on))
        XCTAssertTrue(HomeLexicon.states(in: "le micro est désactivé").contains(.off))
        for verb in ["allumer", "allumez", "éteindre", "éteignez", "mettre", "mettez", "mude", "muda"] {
            XCTAssertFalse(HomeLexicon.verb.isMissing(in: verb), verb)
        }
        XCTAssertTrue(HomeLexicon.isFiller("mude"))
    }

    func testLampsAndDoors() {
        XCTAssertFalse(DeviceKind.of(.light).words.isMissing(in: "a luminária"))
        for words in ["현관문이 열리면", "문이 열리면", "문 열리면", "도어가 열리면"] {
            XCTAssertFalse(DeviceKind.of(.door).words.isMissing(in: words), words)
        }
        // A window, an order, a question, a text and a door lock are not doors
        for words in ["창문이 열리면", "피자 주문해 줘", "질문이 있어", "문자 보내", "도어락"] {
            XCTAssertTrue(DeviceKind.of(.door).words.isMissing(in: words), words)
        }
    }

    func testKoreanWhenAndBut() {
        for words in ["문이 열릴 때", "집에 있을 때", "켜질때", "닫힐 때마다"] {
            XCTAssertFalse(HomeLexicon.whenEnds.isMissing(in: words), words)
        }
        XCTAssertTrue(HomeLexicon.whenEnds.isMissing(in: "비 때문에"))
        XCTAssertFalse(HomeLexicon.but.isMissing(in: "단, 누군가 집에 있을 때만"))
        XCTAssertFalse(HomeLexicon.but.isMissing(in: "다만 집에 있을 때만"))
    }
}
