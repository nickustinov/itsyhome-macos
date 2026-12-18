//
//  AutomationDescriberTests.swift
//  macOSBridgeTests
//
//  From a sentence to an automation. The model is played here, and may say
//  nonsense; DescribeEvaluationTests asks the real one
//

import XCTest
@testable import macOSBridge

/// Says what it's told to, or nothing.
private struct PlayedModel: DescriberModel {

    var cuts: [String: SentenceCut] = [:]
    /// Of the answers to some words, the first one offered.
    var choices: [String: [String]] = [:]

    func cut(_ sentence: String) async throws -> SentenceCut {
        guard let cut = cuts[sentence] else { throw DescriberRefusal() }
        return cut
    }

    func choose(_ words: String, from options: [String], isAction: Bool) async throws -> String {
        guard let choice = choices[words]?.first(where: options.contains) else { throw DescriberRefusal() }
        return choice
    }
}

final class AutomationDescriberTests: XCTestCase {

    private var savedUnit: String!

    /// The sentences say degrees Celsius, whatever this Mac is set to (CI's is
    /// US English, so Fahrenheit).
    override func setUp() {
        super.setUp()
        savedUnit = PreferencesManager.shared.temperatureUnit
        PreferencesManager.shared.temperatureUnit = "celsius"
    }

    override func tearDown() {
        PreferencesManager.shared.temperatureUnit = savedUnit
        super.tearDown()
    }

    private let home = DescribeHomes.english
    private var words: HomeAutomationWords { HomeAutomationWords(data: home, macName: "Studio") }

    private func parts(_ sentence: String, _ model: PlayedModel = .init(), changing automation: HomeAutomation? = nil, in home: HomeAutomationData? = nil) async throws -> [DescribedPart] {
        let home = home ?? self.home
        let describer = AutomationDescriber(data: home, words: HomeAutomationWords(data: home, macName: "Studio"), model: model)
        return try await describer.describe(sentence, changing: automation)
    }

    private func code(_ sentence: String, _ model: PlayedModel = .init(), in home: HomeAutomationData? = nil) async throws -> [String] {
        DescribedCode.of(try await parts(sentence, model, in: home)).sorted()
    }

    // MARK: - Without an answer

    /// The safety filter refuses some harmless sentences.
    func testReadsOnWhenTheModelRefuses() async throws {
        let code = try await code("When the front door opens after sunset, turn on the hall light for 5 minutes")
        XCTAssertEqual(code, ["A:hall.on=1", "C:sunset..", "O:300", "T:door.s=1"])
    }

    /// Cut by code alone, with no commas to go by.
    func testReadsOnWithoutCommas() async throws {
        let limited = try await code("when the garage opens turn on the arcade if nobody is home", in: DescribeHomes.villa)
        XCTAssertEqual(limited, ["A:arcade.on=1", "C:nobodyHome", "T:garage.cur=0"])
        let home = try await code("when I get home turn on the hall light")
        XCTAssertEqual(home, ["A:hall.on=1", "T:iArrive"])
        let last = try await code("turn on the hall light when the front door opens")
        XCTAssertEqual(last, ["A:hall.on=1", "T:door.s=1"])
        // "open" is what I do here, and not what to do
        let mine = try await code("when I open the front door turn on the hall light")
        XCTAssertEqual(mine, ["A:hall.on=1", "T:door.s=1"])
    }

    // MARK: - The model isn't believed

    /// It repeated the example of its instructions.
    func testWhatIsNotInTheSentenceIsLeftOut() async throws {
        let sentence = "when the front door opens turn on the hall light"
        let model = PlayedModel(cuts: [sentence: .init(circumstances: ["a window closing"], actions: ["turn on the hall light"])])
        let code = try await code(sentence, model)
        XCTAssertEqual(code, ["A:hall.on=1", "T:door.s=1"])
    }

    /// It cut only half of the sentence.
    func testNothingThatWasSaidGetsLost() async throws {
        let rest = "open the kitchen blinds and turn on the counter lamp"
        let action = try await code("every morning at 7 \(rest)", PlayedModel(cuts: [rest: .init(circumstances: [], actions: ["open the kitchen blinds"])]), in: DescribeHomes.villa)
        XCTAssertEqual(action, ["A:counter.on=1", "A:kb1.pos=100", "A:kb2.pos=100", "T:7:00"])
        let limited = "when the garage opens turn on the arcade only if the kitchen door is locked"
        let limit = try await code(limited, PlayedModel(cuts: [limited: .init(circumstances: ["the garage opens"], actions: ["turn on the arcade"])]), in: DescribeHomes.villa)
        XCTAssertEqual(limit, ["A:arcade.on=1", "C:klock.cur=1", "T:garage.cur=0"])
    }

    func testWhatTheModelChoosesIsAsked() async throws {
        let sentence = "turn on the towel heater when I get home"
        let model = PlayedModel(cuts: [sentence: .init(circumstances: ["I get home"], actions: ["turn on the towel heater"])], choices: ["turn on the towel heater": ["Bathroom Heater (Master Bedroom)"]])
        let guess = try await code(sentence, model, in: DescribeHomes.villa)
        XCTAssertEqual(guess, ["A:bheat.on=1?guess", "T:iArrive"])
        // Without it, the ones that are like it
        let parts = try await parts(sentence, in: DescribeHomes.villa)
        XCTAssertEqual(parts.first { $0.section == .actions }?.doubt, .notUnderstood)
    }

    func testUnknownWordsAreReported() async throws {
        let code = try await code("run good morning at 7 on school nights")
        XCTAssertEqual(code, ["?notUnderstood", "A:scene.morning", "T:7:00"])
    }

    /// People say more than they mean.
    func testSmallTalkIsIgnored() async throws {
        for sentence in ["Yeah, only on weekends.", "Okay, only on weekends please", "Um, yes, only on weekends, thank you", "Ja, nur am Wochenende bitte", "Oui, seulement le week-end, merci"] {
            let parts = try await parts(sentence, changing: automation)
            XCTAssertEqual(DescribedCode.of(parts), ["D:17"], sentence)
        }
        let action = try await code("Okay, well, turn on the hall light at 7")
        XCTAssertEqual(action, ["A:hall.on=1", "T:7:00"])
        // The model makes a piece of it
        let sentence = "yeah turn on the hall light"
        let model = PlayedModel(cuts: [sentence: .init(circumstances: [], actions: ["yeah", "turn on the hall light"])])
        let cut = try await code(sentence, model)
        XCTAssertEqual(cut, ["A:hall.on=1"])
    }

    // MARK: - What can't be done

    func testWhatHomeKitDoesNotKnow() async throws {
        let rain = try await code("if it rains, close the living room blinds")
        XCTAssertEqual(rain, ["?weather", "A:lblind.pos=0"])
        let smoke = try await code("when the smoke alarm goes off, turn on the hall light")
        XCTAssertEqual(smoke, ["?missing", "A:hall.on=1"])
    }

    func testHomeKitCannotWait() async throws {
        let open = try await code("when the garage door has been open for 10 minutes, turn on the hall light")
        XCTAssertEqual(open, ["?waiting", "A:hall.on=1", "T:garage.cur=0"])
        // Only what is on can turn off again
        let lock = try await code("when I get home, unlock the front door for 5 minutes")
        XCTAssertEqual(lock, ["?waiting", "A:lock.tgt=0", "T:iArrive"])
    }

    func testALightWithoutColour() async throws {
        let code = try await code("at sunset turn the hall light red")
        XCTAssertEqual(code, ["A:hall.on=1?unsupported", "T:sunset"])
    }

    /// A colour the words don't know: the model picks the nearest one, and it's
    /// asked.
    func testAColourTheWordsDoNotKnow() async throws {
        let sentence = "when the front door opens make the office light lavender"
        let action = "make the office light lavender"
        let cut = SentenceCut(circumstances: ["the front door opens"], actions: [action])
        let model = PlayedModel(cuts: [sentence: cut], choices: [action: ["Colour", "Purple, violet"]])
        let purple = try await code(sentence, model)
        XCTAssertEqual(purple, ["A:office.hue=275?guess", "A:office.on=1?guess", "A:office.sat=100?guess", "T:door.s=1"])
        // A light without colours says so
        let hall = "when the front door opens make the hall light lavender"
        let hallAction = "make the hall light lavender"
        let hallCut = SentenceCut(circumstances: ["the front door opens"], actions: [hallAction])
        let plain = try await code(hall, PlayedModel(cuts: [hall: hallCut], choices: [hallAction: ["Colour", "Purple, violet"]]))
        XCTAssertEqual(plain, ["A:hall.on=1?unsupported", "T:door.s=1"])
        // Without the colour, nothing
        let refused = try await code(sentence, PlayedModel(cuts: [sentence: cut], choices: [action: ["Colour"]]))
        XCTAssertFalse(refused.contains { $0.hasPrefix("A:") }, "\(refused)")
    }

    // MARK: - Which one

    func testSeveralWithTheSameNameAreAsked() async throws {
        let parts = try await parts("at 7 turn the light on", in: DescribeHomes.messy)
        let part = try XCTUnwrap(parts.first { $0.doubt == .ambiguous })
        XCTAssertNil(part.content)
        XCTAssertEqual(part.choices.map(\.label), ["Light (Kitchen)", "Light (Bedroom)", "Light (Bathroom)"])
        XCTAssertEqual(part.choices[0].contents, [.actions([.set(characteristic: "l1.on", value: 1)])])
    }

    // MARK: - Kinds of devices

    private func assertVilla(_ expected: [(sentence: String, devices: [String], setting: String)], file: StaticString = #filePath, line: UInt = #line) async throws {
        for (sentence, devices, setting) in expected {
            let code = try await code(sentence, in: DescribeHomes.villa)
            XCTAssertEqual(code, devices.map { "A:\($0).\(setting)" }.sorted(), sentence, file: file, line: line)
        }
    }

    /// The words say what they are, and the devices' types or names agree.
    func testAllOfAKind() async throws {
        try await assertVilla([
            ("turn all heaters on", ["water", "bheat"], "on=1"),
            ("turn off the heaters", ["water", "bheat"], "on=0"),
            ("turn off all fans", ["kfan", "ofan", "indoor"], "on=0"),
            ("turn off all air conditioners", ["kac", "oac", "mac", "gac"], "on=0"),
            ("turn off the dehumidifiers", ["kdry", "gdry"], "on=0"),
            ("turn off all plugs", ["water", "arcade"], "on=0"),
            ("close all blinds", ["kb1", "kb2", "kdb", "lb1", "lb2", "closet", "coverl", "coverr"], "pos=0"),
            ("lock all doors", ["klock", "olock"], "tgt=1")
        ])
    }

    /// Every word about the devices fits each of them: yard lights are no
    /// cameras in the yard.
    func testKindsInRooms() async throws {
        try await assertVilla([
            ("turn off all lights in the kitchen", ["counter", "small", "kouter", "kinner"], "on=0"),
            ("turn off the kitchen lights", ["counter", "small", "kouter", "kinner"], "on=0"),
            ("turn on the yard lights", ["palml", "palmr", "tree1", "tree2", "streetl", "streetr", "garden"], "on=1"),
            ("turn off the ceiling lights in the living room", ["louter", "dining"], "on=0"),
            ("turn off the kitchen and living room lights", ["counter", "small", "kouter", "kinner", "louter", "dining", "side", "arc"], "on=0"),
            ("close all the blinds in the kitchen", ["kb1", "kb2", "kdb"], "pos=0"),
            ("open the terrace covers", ["coverl", "coverr"], "pos=100"),
            ("turn everything off in the gym", ["open", "close", "pump", "hpump", "arcade", "gdry"], "on=0")
        ])
    }

    func testPartsOfNames() async throws {
        try await assertVilla([
            ("turn on both trees", ["tree1", "tree2"], "on=1"),
            ("turn on the palms", ["palml", "palmr"], "on=1"),
            ("turn on the water heater", ["water"], "on=1"),
            ("turn off the pool pump", ["pump"], "on=0"),
            ("turn off the pool heat pump", ["hpump"], "on=0"),
            ("turn off the street lights", ["streetl", "streetr"], "on=0"),
            ("lock the office", ["olock"], "tgt=1"),
            ("open the gate", ["gate"], "tgt=0")
        ])
    }

    /// Nothing is put in the place of what this home doesn't have.
    func testWhatIsNotThereIsAsked() async throws {
        for sentence in ["turn on the radiators", "turn on the sprinkler", "start the robot vacuum", "turn on the humidifier"] {
            let code = try await code(sentence, in: DescribeHomes.villa)
            XCTAssertEqual(code, ["?missing"], sentence)
        }
        // Blinds may be no curtains
        let curtains = try await parts("close the curtains", in: DescribeHomes.villa)
        XCTAssertEqual(curtains.map(\.doubt), [.guess])
        let bedroom = try await parts("cool the bedroom to 20", in: DescribeHomes.villa)
        XCTAssertEqual(bedroom.map(\.doubt), [.ambiguous])
        XCTAssertEqual(bedroom.first?.choices.map(\.label), ["Master Bedroom AC", "Left AC (Guest Bedrooms)"])
    }

    func testExceptionsAndTheRest() async throws {
        try await assertVilla([
            ("turn off all fans except the office indoor fan", ["kfan", "ofan"], "on=0"),
            ("close all the blinds in the kitchen but not the door blind", ["kb1", "kb2"], "pos=0"),
            ("turn off all lights in the yard except the street lights", ["palml", "palmr", "tree1", "tree2", "garden"], "on=0")
        ])
        let rest = try await code("turn on the counter lamp and turn the other kitchen lights off", in: DescribeHomes.villa)
        XCTAssertEqual(rest, ["A:counter.on=1", "A:kinner.on=0", "A:kouter.on=0", "A:small.on=0"])
    }

    func testTemperatures() async throws {
        // It heats, so it's the temperature to heat to
        let set = try await code("set the office ac to 22 degrees", in: DescribeHomes.villa)
        XCTAssertEqual(set, ["A:oac.heat=22"])
        // A temperature alone would start nothing
        let heat = try await code("heat the office to 23", in: DescribeHomes.villa)
        XCTAssertEqual(heat, ["A:oac.heat=23", "A:oac.mode=1", "A:oac.on=1"])
        let fahrenheit = try await code("heat the office to 70", in: DescribeHomes.villa)
        XCTAssertEqual(fahrenheit, ["A:oac.heat=21", "A:oac.mode=1", "A:oac.on=1"])
        let relative = try await parts("make the office ac two degrees warmer", in: DescribeHomes.villa)
        XCTAssertEqual(relative.map(\.doubt), [.relative])
    }

    /// Some lights can't be dimmed: they go on, and that is said.
    func testSomeCanNotDoItAll() async throws {
        let parts = try await parts("set the living room lights to 30%", in: DescribeHomes.villa)
        XCTAssertEqual(parts.map(\.doubt), [.unsupported])
        XCTAssertEqual(parts.first?.content, .actions([
            .set(characteristic: "louter.on", value: 1), .set(characteristic: "dining.on", value: 1),
            .set(characteristic: "side.on", value: 1), .set(characteristic: "side.bri", value: 30), .set(characteristic: "arc.on", value: 1)
        ]))
    }

    // MARK: - Without a time

    /// "Every morning" must not turn into nothing.
    func testEveryMorningIsAsked() async throws {
        let parts = try await parts("Every morning, turn all heaters on", in: DescribeHomes.villa)
        XCTAssertEqual(DescribedCode.of(parts).sorted(), ["?timeMissing", "A:bheat.on=1", "A:water.on=1"])
        let question = try XCTUnwrap(parts.first { $0.doubt == .timeMissing })
        XCTAssertEqual(question.words, "Every morning")
        XCTAssertEqual(question.choices.flatMap(\.contents), [
            .trigger(.sun(.sunrise, offset: 0)), .trigger(.time(.init(hour: 7, minute: 0))), .trigger(.time(.init(hour: 8, minute: 0)))
        ])
        // With a time, or something that starts it, there is nothing to ask
        let clock = try await code("every morning at 7 turn all heaters on", in: DescribeHomes.villa)
        XCTAssertEqual(clock, ["A:bheat.on=1", "A:water.on=1", "T:7:00"])
        let night = try await code("when the kitchen door unlocks at night turn on the counter lamp", in: DescribeHomes.villa)
        XCTAssertEqual(night, ["A:counter.on=1", "C:sunset..sunrise", "T:klock.cur=0"])
    }

    func testWhatCanNotRepeatOrWait() async throws {
        let hourly = try await code("every two hours turn on the pool pump", in: DescribeHomes.villa)
        XCTAssertEqual(hourly, ["?interval", "A:pump.on=1"])
        let later = try await code("turn on the arcade in 20 minutes", in: DescribeHomes.villa)
        XCTAssertEqual(later, ["?waiting", "A:arcade.on=1"])
        let again = try await code("turn on the arcade at 7 and turn it off after 20 minutes", in: DescribeHomes.villa)
        XCTAssertEqual(again, ["A:arcade.on=1", "O:1200", "T:7:00"])
        let two = try await code("open the garage at 8 on weekends and at 6:30 during the week", in: DescribeHomes.villa)
        XCTAssertEqual(two, ["?separate", "A:garage.tgt=0", "D:17", "T:8:00"])
    }

    func testTwoAutomationsInASentence() async throws {
        let cut = SentenceCut(circumstances: ["I get home", "I leave"], actions: ["open the garage", "lock the office"])
        for sentence in ["open the garage when I get home and lock the office when I leave", "when I get home open the garage and when I leave lock the office"] {
            let code = try await code(sentence, PlayedModel(cuts: [sentence: cut]), in: DescribeHomes.villa)
            XCTAssertEqual(code, ["?separate", "A:garage.tgt=0", "T:iArrive"], sentence)
        }
        // Nobody being home is how it is, and not what happens
        let sentence = "when the garage opens turn on the arcade if nobody is home"
        let limited = SentenceCut(circumstances: ["the garage opens", "nobody is home"], actions: ["turn on the arcade"])
        let one = try await code(sentence, PlayedModel(cuts: [sentence: limited]), in: DescribeHomes.villa)
        XCTAssertEqual(one, ["A:arcade.on=1", "C:nobodyHome", "T:garage.cur=0"])
    }

    func testAButtonFirst() async throws {
        let code = try await code("long press on the bedroom button: telly off", in: DescribeHomes.house)
        XCTAssertEqual(code, ["A:tv.on=0", "T:btn.s=2"])
        // Whatever the model makes of it
        let sentence = "Long press on my bedroom button: telly off"
        for cut in [SentenceCut(circumstances: [], actions: ["Long press on my bedroom button", "telly off"]), .init(circumstances: [], actions: [sentence]), .init(circumstances: ["Long press on my bedroom button"], actions: ["telly off"])] {
            let code = try await self.code(sentence, PlayedModel(cuts: [sentence: cut]), in: DescribeHomes.house)
            XCTAssertEqual(code, ["A:tv.on=0", "T:btn.s=2"], "\(cut)")
        }
    }

    /// "if I'm not back by 8" can't be known before eight.
    func testADeadline() async throws {
        let code = try await code("if I'm not back by 8 in the evening, turn on the sofa lamp", in: DescribeHomes.house)
        XCTAssertEqual(code, ["A:sofa.on=1", "C:iAmAway", "T:20:00"])
    }

    /// Names that sound like a time.
    func testASceneCalledLikeADay() async throws {
        let code = try await code("lazy sunday every saturday at 10", in: DescribeHomes.house)
        XCTAssertEqual(code, ["A:scene.sunday", "D:7", "T:10:00"])
    }

    // MARK: - Sensors

    func testLeaksAndBells() async throws {
        let leak = try await code("when a leak is detected turn off the water heater", in: DescribeHomes.villa)
        XCTAssertEqual(leak, ["A:water.on=0", "T:leak1.s=1", "T:leak2.s=1"])
        let bell = try await code("when the doorbell rings turn on the counter lamp", in: DescribeHomes.villa)
        XCTAssertEqual(bell, ["A:counter.on=1", "T:bell.s=0"])
        let warm = try await code("when the kitchen gets warmer than 26 turn on the kitchen ac", in: DescribeHomes.villa)
        XCTAssertEqual(warm, ["A:kac.on=1", "T:ktemp.s>26"])
        for (words, press) in [("press", 0), ("double click", 1), ("hold", 2)] {
            let code = try await code("when I \(words) the bedroom button turn on the kettle", in: DescribeHomes.house)
            XCTAssertEqual(code, ["A:kettle.on=1", "T:btn.s=\(press)"], words)
        }
    }

    // MARK: - Groups and rooms

    func testAGroupIsItsDevices() async throws {
        let home = DescribeHomes.grouped
        let floor = try await code("when i turn off spotlights in the office, turn on office floor lamps", in: home)
        XCTAssertEqual(floor, ["A:left.on=1", "A:right.on=1", "T:spots.on=0"])
        let spots = try await code("turn off the kitchen spots at 23:00", in: home)
        XCTAssertEqual(spots, ["A:s1.on=0", "A:s2.on=0", "A:s3.on=0", "T:23:00"])
        let starts = try await code("when the office floor lamps turn off, turn on the hall light", in: home)
        XCTAssertEqual(starts, ["A:hall.on=1", "T:left.on=0", "T:right.on=0"])
    }

    /// Never one of another room without asking.
    func testARoomThatWasSaidCounts() async throws {
        let home = DescribeHomes.grouped
        let action = try await code("at sunset turn on the hall floor lamps", in: home)
        XCTAssertEqual(action, ["A:bfloor.on=1?guess", "A:lfloor.on=1?guess", "T:sunset"])
        let trigger = try await code("when the kitchen desk lamp turns on, turn on the hall light", in: home)
        XCTAssertEqual(trigger, ["A:hall.on=1", "T:desk.on=1?guess"])
        let right = try await code("at 7 turn on the floor lamp in the bedroom", in: home)
        XCTAssertEqual(right, ["A:bfloor.on=1", "T:7:00"])
    }

    /// The scene is called Office, and so is a room.
    func testASceneCalledLikeARoom() async throws {
        let lamp = try await code("at sunset turn on the desk lamp in the office", in: DescribeHomes.grouped)
        XCTAssertEqual(lamp, ["A:desk.on=1", "T:sunset"])
        // The model cuts the room off
        let model = PlayedModel(cuts: ["turn on the desk lamp in the office": .init(circumstances: [], actions: ["turn on the desk lamp", "in the office"])])
        let cutOff = try await code("at sunset turn on the desk lamp in the office", model, in: DescribeHomes.grouped)
        XCTAssertEqual(cutOff, ["A:desk.on=1", "T:sunset"])
        let scene = try await code("run office at 8", in: DescribeHomes.grouped)
        XCTAssertEqual(scene, ["A:scene.office", "T:8:00"])
    }

    /// A lock and a sensor are both called Front Door.
    func testOnlyOneOfThemCanDoIt() async throws {
        let opens = try await code("when the front door opens, turn on the led strip", in: DescribeHomes.messy)
        XCTAssertEqual(opens, ["A:strip.on=1", "T:fd.s=1"])
        let unlocks = try await code("when the front door unlocks, turn on the led strip", in: DescribeHomes.messy)
        XCTAssertEqual(unlocks, ["A:strip.on=1", "T:fdl.cur=0"])
    }

    // MARK: - Places

    func testEachPartKnowsItsWords() async throws {
        let sentence = "When the front door opens after sunset, turn on the hall light for 5 minutes"
        let parts = try await parts(sentence)
        let text = SentenceText(sentence)
        XCTAssertEqual(parts.map { $0.places.map(text.text).joined(separator: "…") }, ["When the front door opens","after sunset", "turn on the hall light", "for 5 minutes"])
        XCTAssertEqual(parts.map(\.section), [.triggers, .conditions, .actions, .actions])
    }

    // MARK: - Changing an automation

    private var automation: HomeAutomation {
        TestHome.automation(
            triggers: [.device(characteristic: "door.s", .becomes(1))],
            condition: .time(after: .sun(.sunset, offset: 0), before: nil),
            actions: [.set(characteristic: "hall.on", value: 1), .set(characteristic: "kitchen.on", value: 1)]
        )
    }

    private func changed(_ sentences: [String], _ model: PlayedModel = .init(), from automation: HomeAutomation? = nil) async throws -> HomeAutomation {
        var draft = HomeAutomationDraft(automation ?? self.automation, data: home, words: words)
        for sentence in sentences {
            let parts = try await parts(sentence, model, changing: draft.edited)
            XCTAssertEqual(parts.filter { $0.doubt != nil }, [], sentence)
            draft.apply(parts.compactMap(\.content))
        }
        return draft.edited
    }

    func testDaysTimesAndLengths() async throws {
        let edited = try await changed(["only on weekdays", "make it 10 minutes", "only between 6 and 11 pm"])
        XCTAssertEqual(edited.weekdays, [2, 3, 4, 5, 6])
        XCTAssertEqual(edited.turnOffAfter, 600)
        XCTAssertEqual(edited.condition, .time(after: .clock(.init(hour: 18, minute: 0)), before: .clock(.init(hour: 23, minute: 0))))
        XCTAssertEqual(edited.triggers, automation.triggers)

        let back = try await changed(["every day"], from: edited)
        XCTAssertEqual(back.weekdays, [])
    }

    func testMoreTriggersAndConditions() async throws {
        let edited = try await changed(["also when the kitchen window opens", "but only if nobody is home"])
        XCTAssertEqual(edited.triggers, automation.triggers + [.device(characteristic: "kwin.s", .becomes(1))])
        XCTAssertEqual(edited.condition, .all([.time(after: .sun(.sunset, offset: 0), before: nil), .people(.nobodyHome)]))
    }

    /// "It" is what the automation does.
    func testAmountsGoToItsDevices() async throws {
        var one = automation
        one.actions = [.set(characteristic: "office.on", value: 1)]
        let edited = try await changed(["at 30%", "make it blue"], from: one)
        XCTAssertEqual(edited.actions, [
            .set(characteristic: "office.on", value: 1), .set(characteristic: "office.bri", value: 30),
            .set(characteristic: "office.hue", value: 240), .set(characteristic: "office.sat", value: 100)
        ])
    }

    func testTakingOut() async throws {
        let edited = try await changed(["without the kitchen light", "remove the conditions"])
        XCTAssertEqual(edited.actions, [.set(characteristic: "hall.on", value: 1)])
        XCTAssertNil(edited.condition)
        XCTAssertEqual(edited.triggers, automation.triggers)
    }

    func testExchanging() async throws {
        let edited = try await changed(["use the office light instead of the hall light"])
        XCTAssertEqual(edited.actions, [.set(characteristic: "kitchen.on", value: 1), .set(characteristic: "office.on", value: 1)])
    }

    /// A new condition must be true as well, also where any one was enough.
    func testAConditionNextToAlternatives() async throws {
        var either = automation
        either.condition = .any([.people(.nobodyHome), .device(characteristic: "kwin.s", .equal, 1)])
        let edited = try await changed(["only after sunset"], from: either)
        XCTAssertEqual(edited.condition, .all([.any([.people(.nobodyHome), .device(characteristic: "kwin.s", .equal, 1)]), .time(after: .sun(.sunset, offset: 0), before: nil)]))
    }
}

/// Asks Apple's model all the sentences, which takes some minutes and a Mac
/// with Apple Intelligence. To run it:
/// TEST_RUNNER_DESCRIBE_EVALUATION=1 xcodebuild test … -only-testing:macOSBridgeTests/DescribeEvaluationTests
final class DescribeEvaluationTests: XCTestCase {

    func testTheSentences() async throws {
        guard ProcessInfo.processInfo.environment["DESCRIBE_EVALUATION"] != nil else { throw XCTSkip("Only on request") }
        guard #available(macOS 26.0, *), AppleDescriberModel.isAvailable else { throw XCTSkip("Needs Apple Intelligence") }

        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 12))!
        var right = 0, count = 0
        for (home, sentences) in DescribeSentences.all {
            let describer = AutomationDescriber(data: home, words: HomeAutomationWords(data: home, macName: "Studio"), model: AppleDescriberModel())
            for (sentence, expected) in sentences {
                let parts = try await describer.describe(sentence, now: now)
                let code = DescribedCode.of(parts)
                var extra = code
                let missing = expected.split(separator: " ").map(String.init).filter { part in
                    guard let index = extra.firstIndex(where: { $0 == part || part == "?" && $0.contains("?") }) else { return true }
                    extra.remove(at: index)
                    return false
                }
                if expected.contains("?") { extra.removeAll { $0.contains("?") } }
                count += 1
                if missing.isEmpty, extra.isEmpty {
                    right += 1
                } else {
                    print("\(sentence)\n  missing \(missing), extra \(extra), doubts \(parts.filter { $0.doubt != nil }.map(\.words))")
                    XCTAssertTrue(code.contains { $0.contains("?") }, "Wrong without a doubt: \(sentence)")
                }
            }
        }
        print("\(right) of \(count)")
        XCTAssertGreaterThanOrEqual(Double(right) / Double(count), 0.95)
    }

    /// Sentences that somebody else wrote.
    func testTheHouse() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let file = environment["DESCRIBE_HOUSE"] else { throw XCTSkip("Only on request") }
        guard #available(macOS 26.0, *), AppleDescriberModel.isAvailable else { throw XCTSkip("Needs Apple Intelligence") }

        let house = DescribeHouse(try String(contentsOfFile: file, encoding: .utf8))
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 12))!
        let describer = AutomationDescriber(data: DescribeHomes.house, words: HomeAutomationWords(data: DescribeHomes.house, macName: "Studio"), model: AppleDescriberModel())
        var right = 0, silent = 0, overAsked = 0
        for (sentence, expected) in house.sentences {
            let parts = try await describer.describe(sentence, now: now)
            let result = DescribeHouse.compare(parts, with: expected)
            if result.isOverAsked {
                overAsked += 1
                print("needless \(sentence)\n    \(parts.compactMap { part in part.doubt.map { "\($0): \(part.words)" } })")
            }
            if result.isRight { right += 1; continue }
            if result.isSilent { silent += 1 }
            print("\(result.isSilent ? "SILENT" : "asks") \(sentence)\n    want \(expected.joined(separator: " || "))\n    wrong \(result.wrong.sorted()) missing \(result.missing.sorted()) said \(DescribeHouse.codes(parts).said.sorted()) doubts \(parts.compactMap { part in part.doubt.map { "\($0) \(part.section): \(part.words) \(part.content == nil ? "" : "→ " + DescribedCode.of([part]).joined(separator: " "))" } })")
        }
        print("\(right) right, \(overAsked) of them with a needless question, \(silent) silently wrong, of \(house.sentences.count)")
    }

    /// Prints what becomes of the sentences in a file, one per line, in a real
    /// home: its HomeAutomationData as JSON. To read through, not to pass:
    /// TEST_RUNNER_DESCRIBE_HOME=home.json TEST_RUNNER_DESCRIBE_SENTENCES=sentences.txt xcodebuild test …
    func testAnotherHome() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let home = environment["DESCRIBE_HOME"], let file = environment["DESCRIBE_SENTENCES"] else { throw XCTSkip("Only on request") }
        guard #available(macOS 26.0, *), AppleDescriberModel.isAvailable else { throw XCTSkip("Needs Apple Intelligence") }

        let data = try JSONDecoder().decode(HomeAutomationData.self, from: Data(contentsOf: URL(fileURLWithPath: home)))
        let words = HomeAutomationWords(data: data, macName: "Studio")
        let describer = AutomationDescriber(data: data, words: words, model: AppleDescriberModel())
        for sentence in try String(contentsOfFile: file, encoding: .utf8).split(separator: "\n") {
            print("# \(sentence)")
            for part in try await describer.describe(String(sentence)) {
                let content = part.content.map { words.text([$0]) } ?? part.choices.map(\.label).joined(separator: " / ")
                print("  \(part.doubt.map { "?\($0) " } ?? "")\(part.section): \(content)")
            }
        }
    }
}
