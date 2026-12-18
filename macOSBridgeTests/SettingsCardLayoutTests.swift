//
//  SettingsCardLayoutTests.swift
//  macOSBridgeTests
//
//  Rows and cards follow System Settings: they grow with their text, and a
//  control sits level with the title.
//

import XCTest
@testable import macOSBridge

final class SettingsRowTests: XCTestCase {

    private let width: CGFloat = 508
    private let longText = "Keeps 30 days of temperature, humidity and sensor changes. Hover a sensor in the menu to see its chart. "

    private func switchControl() -> NSSwitch {
        let control = NSSwitch()
        control.controlSize = .mini
        return control
    }

    private func laidOut(_ row: NSView, width: CGFloat = 508) -> NSView {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 600))
        row.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: host.topAnchor),
            row.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            row.widthAnchor.constraint(equalToConstant: width)
        ])
        host.layoutSubtreeIfNeeded()
        return host
    }

    private func centerY(of view: NSView, in host: NSView) -> CGFloat {
        view.convert(view.bounds, to: host).midY
    }

    func testATitleOnlyRowIsAsTallAsInSystemSettings() {
        let row = SettingsRow(title: "Launch at login", control: switchControl())
        let host = laidOut(row)

        XCTAssertEqual(row.frame.height, 36, accuracy: 1)
        withExtendedLifetime(host) {}
    }

    func testARowGrowsWithItsSubtitle() {
        let short = SettingsRow(title: "History", subtitle: "Short.", control: switchControl())
        let long = SettingsRow(title: "History", subtitle: String(repeating: longText, count: 4), control: switchControl())
        let hosts = [laidOut(short), laidOut(long)]

        XCTAssertGreaterThan(long.frame.height, short.frame.height + 40)
        withExtendedLifetime(hosts) {}
    }

    /// Text that only just needs another line must get it.
    func testNoTextIsCutAtAnyWidth() {
        for width in stride(from: CGFloat(300), through: 508, by: 1) {
            let row = SettingsRow(title: longText, subtitle: longText, control: switchControl())
            let host = laidOut(row, width: width)
            for label in [row.titleLabel, row.subtitleLabel!] {
                let needed = label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width, height: 1000)).height
                XCTAssertGreaterThanOrEqual(label.frame.height, needed.rounded(.down), "row \(width) pt wide")
            }
            withExtendedLifetime(host) {}
        }
    }

    func testTheControlIsLevelWithTheTitleNotTheRow() {
        let control = switchControl()
        let row = SettingsRow(title: "History", subtitle: String(repeating: longText, count: 4), control: control)
        let host = laidOut(row)

        XCTAssertEqual(centerY(of: control, in: host), centerY(of: row.titleLabel, in: host), accuracy: 1)
    }

    func testTheControlSitsAtTheRightEdgeWhateverTheSubtitleLength() {
        for subtitle in [nil, "Short.", longText] {
            let control = switchControl()
            let host = laidOut(SettingsRow(title: "History", subtitle: subtitle, control: control))
            let frame = control.convert(control.bounds, to: host)

            XCTAssertEqual(frame.maxX, width - SettingsStyle.cardInset, accuracy: 1)
            XCTAssertEqual(frame.width, control.intrinsicContentSize.width, accuracy: 1)
        }
    }

    func testTheSubtitleStaysClearOfTheControl() {
        let control = switchControl()
        let row = SettingsRow(title: "History", subtitle: longText, control: control)
        let host = laidOut(row)
        let subtitle = row.subtitleLabel!

        XCTAssertLessThanOrEqual(subtitle.convert(subtitle.bounds, to: host).maxX, control.convert(control.bounds, to: host).minX)
    }

    /// Pictures to pick from start level with the title, as Appearance does
    /// in System Settings, and the title stays at the top.
    func testATallControlStartsLevelWithTheTitle() {
        let control = PlatformChoiceView(platform: .homeKit, title: "HomeKit", style: .settings)
        let row = SettingsRow(title: "Smart home platform", control: control, controlOnTop: true)
        let host = laidOut(row)
        func top(_ view: NSView) -> CGFloat { host.bounds.height - view.convert(view.bounds, to: host).maxY }

        XCTAssertEqual(top(row.titleLabel), SettingsStyle.cardPadding, accuracy: 0.5)
        XCTAssertEqual(top(control), SettingsStyle.cardPadding - 2, accuracy: 0.5)
        XCTAssertEqual(row.frame.height, control.frame.height + 2 * 8, accuracy: 0.5)
    }
}

final class PlatformChoiceViewTests: XCTestCase {

    private func choice() -> PlatformChoiceView {
        PlatformChoiceView(platform: .homeAssistant, title: "Home Assistant", subtitle: "Open-source home automation", style: .onboarding)
    }

    func testVoiceOverReadsItAsARadioButton() {
        let view = choice()
        XCTAssertEqual(view.accessibilityRole(), .radioButton)
        XCTAssertEqual(view.accessibilityLabel(), "Home Assistant")
        XCTAssertEqual(view.accessibilityValue() as? Bool, false)

        view.isSelected = true
        XCTAssertEqual(view.accessibilityValue() as? Bool, true)
    }

    func testVoiceOverPicksIt() {
        let view = choice()
        var picked = 0
        view.onSelect = { picked += 1 }

        XCTAssertTrue(view.accessibilityPerformPress())
        XCTAssertEqual(picked, 1)
    }

    func testTheSpaceBarPicksIt() {
        let view = choice()
        var picked = 0
        view.onSelect = { picked += 1 }
        let space = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!

        view.keyDown(with: space)
        XCTAssertEqual(picked, 1)
    }

    /// The ring around the picture fits inside the view, so nothing clips it.
    func testThereIsRoomForTheRing() {
        let view = choice()
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize

        XCTAssertGreaterThanOrEqual(size.width, PlatformChoiceView.Style.onboarding.picture.width + 10)
        XCTAssertGreaterThan(size.height, PlatformChoiceView.Style.onboarding.picture.height + 10)
    }
}

/// Clicking a row's text opens what it's about.
final class SettingsRowClickTests: XCTestCase {

    private var clicks = 0
    private let control = NSSwitch()
    private var window: NSWindow!

    override func setUp() {
        super.setUp()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 508, height: 200), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
    }

    private func makeRow(isClickable: Bool = true) -> SettingsRow {
        let row = SettingsRow(title: "Welcome", subtitle: "Front door opens\n→ Hall light on", control: control)
        if isClickable { row.onClick = { [weak self] in self?.clicks += 1 } }
        let content = window.contentView!
        content.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: content.topAnchor),
            row.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            row.widthAnchor.constraint(equalToConstant: 508)
        ])
        content.layoutSubtreeIfNeeded()
        return row
    }

    private func event(_ type: NSEvent.EventType, at point: NSPoint, modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func middle(of view: NSView) -> NSPoint {
        view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    }

    private func target(at point: NSPoint) -> NSView? {
        window.contentView?.hitTest(point)
    }

    private func click(_ row: SettingsRow, at point: NSPoint, releasingAt end: NSPoint? = nil) {
        row.mouseDown(with: event(.leftMouseDown, at: point))
        if let end { row.mouseDragged(with: event(.leftMouseDragged, at: end)) }
        row.mouseUp(with: event(.leftMouseUp, at: end ?? point))
    }

    func testTheTextBelongsToTheRowAndTheControlToItself() {
        let row = makeRow()
        for label in [row.titleLabel, row.subtitleLabel!] {
            XCTAssertIdentical(target(at: middle(of: label)), row)
        }
        XCTAssertIdentical(target(at: middle(of: control)), control)
    }

    func testClicking() {
        let row = makeRow()
        click(row, at: middle(of: row.titleLabel))
        XCTAssertEqual(clicks, 1)
    }

    /// As with a button: dragging away takes the click back.
    func testLettingGoElsewhereDoesNothing() {
        let row = makeRow()
        click(row, at: middle(of: row.titleLabel), releasingAt: NSPoint(x: 100, y: -40))
        XCTAssertEqual(clicks, 0)
    }

    /// Missing the switch by a little must not open anything.
    func testAroundTheControlNothingHappens() {
        let row = makeRow()
        var point = middle(of: control)
        point.y = row.convert(NSPoint(x: 0, y: 4), to: nil).y
        click(row, at: point)
        XCTAssertEqual(clicks, 0)
    }

    func testControlClickIsForTheMenu() {
        let row = makeRow()
        row.mouseDown(with: event(.leftMouseDown, at: middle(of: row.titleLabel), modifiers: .control))
        row.mouseUp(with: event(.leftMouseUp, at: middle(of: row.titleLabel), modifiers: .control))
        XCTAssertEqual(clicks, 0)
    }

    func testItLightsUpUnderThePointerOnlyWhereItCanBeClicked() {
        let row = makeRow()
        row.mouseEntered(with: event(.mouseMoved, at: middle(of: row.titleLabel)))
        XCTAssertTrue(row.isHovered)
        row.mouseMoved(with: event(.mouseMoved, at: middle(of: control)))
        XCTAssertFalse(row.isHovered)
    }

    private func press(_ key: String, in row: SettingsRow) {
        row.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)!)
    }

    /// As a button, when keyboard navigation is on.
    func testTheSpaceBarClicks() {
        let row = makeRow()
        press("a", in: row)
        XCTAssertEqual(clicks, 0)
        press(" ", in: row)
        XCTAssertEqual(clicks, 1)
    }

    /// The control stays reachable for VoiceOver inside the row.
    func testVoiceOverClicks() {
        let row = makeRow()
        XCTAssertTrue(row.isAccessibilityElement())
        XCTAssertEqual(row.accessibilityRole(), .group)
        XCTAssertEqual(row.accessibilityLabel(), "Welcome")
        XCTAssertTrue(row.accessibilityPerformPress())
        XCTAssertEqual(clicks, 1)
    }

    func testOtherRowsAreJustText() {
        let row = makeRow(isClickable: false)
        row.mouseEntered(with: event(.mouseMoved, at: middle(of: row.titleLabel)))
        XCTAssertFalse(row.isHovered)
        XCTAssertNotIdentical(target(at: middle(of: row.titleLabel)), row)
        XCTAssertFalse(row.acceptsFirstResponder)
        XCTAssertFalse(row.isAccessibilityElement())
        XCTAssertFalse(row.accessibilityPerformPress())
    }
}

final class SettingsCardViewTests: XCTestCase {

    func testAHiddenRowTakesNoSpace() {
        let rows = ["One", "Two", "Three"].map { SettingsRow(title: $0) }
        let card = SettingsCardView(rows: rows)
        card.widthAnchor.constraint(equalToConstant: 508).isActive = true
        let before = card.fittingSize.height

        rows[1].isHidden = true
        XCTAssertEqual(card.fittingSize.height, before - rows[1].fittingSize.height - 1, accuracy: 1)
    }

    func testSetRowsReplacesTheRows() {
        let card = SettingsCardView(rows: [SettingsRow(title: "One"), SettingsRow(title: "Two")])
        let replacement = SettingsRow(title: "Three")
        card.setRows([replacement])

        XCTAssertEqual(card.rows, [replacement])
    }
}

final class SettingsPopUpButtonTests: XCTestCase {

    func testFitsItsWidestTitleNextToTheChevron() {
        let popUp = SettingsPopUpButton()
        popUp.addItems(withTitles: ["On", "A much longer choice"])
        let widest = ("A much longer choice" as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width

        XCTAssertGreaterThan(popUp.intrinsicContentSize.width, widest + 20)
    }

    func testTakesItemsAddedLater() {
        let popUp = SettingsPopUpButton()
        popUp.addItem(withTitle: "On")
        let narrow = popUp.intrinsicContentSize.width
        popUp.addItem(withTitle: "A much longer choice")

        XCTAssertGreaterThan(popUp.intrinsicContentSize.width, narrow)
    }
}

final class CardSegmentTests: XCTestCase {

    private let room = RoomData(uniqueIdentifier: UUID(), name: "Kitchen")
    private let light = ServiceData(
        uniqueIdentifier: UUID(),
        name: "Lamp",
        serviceType: ServiceTypes.lightbulb,
        accessoryName: "Lamp",
        roomIdentifier: nil
    )

    private var header: RoomTableItem { .header(room: room, isHidden: false, isCollapsed: false, serviceCount: 2) }
    private var accessory: RoomTableItem { .accessory(service: light, roomHidden: false, roomId: room.uniqueIdentifier) }

    func testACollapsedSectionIsACardOfItsOwn() {
        let segments = CardSegment.segments(for: [header, .scenesHeader(isHidden: false, isCollapsed: true, sceneCount: 3)])

        XCTAssertEqual(segments, [CardSegment(isFirst: true, isLast: true), CardSegment(isFirst: true, isLast: true)])
    }

    func testAnExpandedSectionIsOneCardWithItsRows() {
        let segments = CardSegment.segments(for: [header, accessory, .separator, accessory, header])

        XCTAssertEqual(segments, [
            CardSegment(isFirst: true, isLast: false),
            CardSegment(isFirst: false, isLast: false),
            CardSegment(isFirst: false, isLast: false),
            CardSegment(isFirst: false, isLast: true),
            CardSegment(isFirst: true, isLast: true)
        ])
    }

    func testADividerBetweenSectionsIsOutsideTheCards() {
        let segments = CardSegment.segments(for: [header, accessory, .sectionDivider(token: "divider:1"), header])

        XCTAssertEqual(segments[1], CardSegment(isFirst: false, isLast: true))
        XCTAssertNil(segments[2])
        XCTAssertEqual(segments[3], CardSegment(isFirst: true, isLast: true))
    }

    func testATopLevelAutoGroupIsACardAndOneInARoomIsARow() {
        let group = DeviceGroup(name: "All lights")
        let segments = CardSegment.segments(for: [
            header,
            .autoGroup(group: group, token: "auto:lights", roomId: room.uniqueIdentifier),
            .autoGroup(group: group, token: "auto:lights", roomId: nil)
        ])

        XCTAssertEqual(segments, [
            CardSegment(isFirst: true, isLast: false),
            CardSegment(isFirst: false, isLast: true),
            CardSegment(isFirst: true, isLast: true)
        ])
    }
}
