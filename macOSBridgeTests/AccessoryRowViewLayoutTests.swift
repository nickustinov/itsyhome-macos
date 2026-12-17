//
//  AccessoryRowViewLayoutTests.swift
//  macOSBridgeTests
//

import XCTest
@testable import macOSBridge

final class AccessoryRowViewLayoutTests: XCTestCase {

    private func laidOutRow(name: String, count: Int, width: CGFloat) -> AccessoryRowView {
        let config = AccessoryRowConfig(
            name: name,
            count: count,
            showChevron: true,
            showEditButton: true,
            showStarButton: true,
            showEyeButton: true,
            showPinButton: true,
            indentLevel: 1
        )
        let row = AccessoryRowView(config: config)
        row.frame = NSRect(x: 0, y: 0, width: width, height: AccessoryRowLayout.rowHeight)
        row.layout()
        return row
    }

    private func label(_ text: String, in row: AccessoryRowView) -> NSTextField {
        let labels = row.subviews.compactMap { $0 as? NSTextField }.filter { $0.stringValue == text }
        XCTAssertEqual(labels.count, 1, "expected one label reading \(text)")
        return labels[0]
    }

    private func leftmostButtonX(in row: AccessoryRowView) -> CGFloat {
        row.subviews.compactMap { $0 as? NSButton }.filter { $0.frame.minX > 100 }.map(\.frame.minX).min() ?? row.bounds.width
    }

    func testCountSitsRightAfterAShortName() {
        let row = laidOutRow(name: "Blinds", count: 4, width: 700)
        let name = label("Blinds", in: row)
        let count = label("4", in: row)

        let textEnd = name.frame.minX + ceil(name.cell!.cellSize.width)
        XCTAssertEqual(count.frame.minX, textEnd + 2, accuracy: 1)
    }

    /// A label narrower than its cell needs draws "Favourit…".
    func testShortNamesAreNotTruncated() {
        for text in ["Favourites", "Groups", "Living room", "Office"] {
            let name = label(text, in: laidOutRow(name: text, count: 6, width: 700))
            XCTAssertGreaterThanOrEqual(name.frame.width, name.cell!.cellSize.width, text)
        }
    }

    func testCountFollowsEachNameNotAFixedColumn() {
        let short = laidOutRow(name: "Blinds", count: 4, width: 700)
        let longer = laidOutRow(name: "Floor lamps", count: 3, width: 700)
        let textWidthDifference = ceil(label("Floor lamps", in: longer).cell!.cellSize.width)
            - ceil(label("Blinds", in: short).cell!.cellSize.width)

        XCTAssertEqual(label("3", in: longer).frame.minX - label("4", in: short).frame.minX, textWidthDifference, accuracy: 1)
    }

    /// Rows are indented by level, the handles are in one column.
    func testDragHandlesLineUpOnEveryLevel() throws {
        let handles = try [0, 1, 2].map { level in
            let row = AccessoryRowView(config: AccessoryRowConfig(name: "Lamp", showDragHandle: true, indentLevel: level))
            row.frame = NSRect(x: 0, y: 0, width: 500, height: AccessoryRowLayout.rowHeight)
            row.layout()
            return try XCTUnwrap(row.subviews.first { $0 is DragHandleView }).frame
        }

        XCTAssertEqual(handles[1], handles[0])
        XCTAssertEqual(handles[2], handles[0])
        // Clear of the card's edge, and of what follows
        XCTAssertGreaterThanOrEqual(handles[0].minX, 6)
        XCTAssertLessThanOrEqual(handles[0].maxX, SettingsStyle.cardInset - 4)
    }

    func testAddShortcutShowsOnlyUnderThePointer() throws {
        let row = AccessoryRowView(config: AccessoryRowConfig(name: "Lamp", showDragHandle: true, itemId: "lamp"))
        let button = try XCTUnwrap(row.shortcutButton)
        XCTAssertEqual(button.alphaValue, 0)

        row.isHovered = true
        XCTAssertEqual(button.alphaValue, 1)

        row.isHovered = false
        XCTAssertEqual(button.alphaValue, 0)
    }

    func testASetShortcutAlwaysShows() throws {
        let row = AccessoryRowView(config: AccessoryRowConfig(name: "Lamp", showDragHandle: true, itemId: "lamp"))
        let button = try XCTUnwrap(row.shortcutButton)
        button.shortcut = PreferencesManager.ShortcutData(keyCode: 0, modifiers: .command)

        XCTAssertEqual(button.alphaValue, 1)
    }

    func testLongNameTruncatesAndKeepsTheCountBeforeTheButtons() {
        let row = laidOutRow(name: String(repeating: "Very long group name ", count: 10), count: 12, width: 500)
        let count = label("12", in: row)

        XCTAssertLessThanOrEqual(count.frame.maxX, leftmostButtonX(in: row))
    }
}
