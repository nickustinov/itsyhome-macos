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

            XCTAssertEqual(frame.maxX, width - SettingsStyle.cardPadding, accuracy: 1)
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
