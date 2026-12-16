//
//  GroupEditorPanelTests.swift
//  macOSBridgeTests
//
//  The sheet that creates and edits device groups
//

import XCTest
@testable import macOSBridge

final class GroupEditorPanelTests: XCTestCase {

    private let officeId = UUID()
    private let lamp = UUID()
    private let blind = UUID()

    private var data: MenuData {
        func accessory(_ id: UUID, _ name: String, type: String) -> AccessoryData {
            TestDataFactory.makeAccessory(name: name, roomId: officeId, services: [
                TestDataFactory.makeService(id: id, name: name, accessoryName: name, roomId: officeId, serviceType: type)
            ])
        }
        return TestDataFactory.makeMenuData(
            rooms: [RoomData(uniqueIdentifier: officeId, name: "Office")],
            accessories: [
                accessory(lamp, "Lamp", type: ServiceTypes.lightbulb),
                accessory(blind, "Blind", type: ServiceTypes.windowCovering)
            ]
        )
    }

    private func type(_ text: String, into field: NSTextField) {
        field.stringValue = text
        field.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))
    }

    func testSavingNeedsANameAndADevice() {
        let editor = GroupEditorPanel(group: nil, menuData: data)
        XCTAssertFalse(editor.saveButton.isEnabled)

        type("Work", into: editor.nameField)
        XCTAssertFalse(editor.saveButton.isEnabled)

        editor.deviceList.toggle(lamp.uuidString)
        XCTAssertTrue(editor.saveButton.isEnabled)

        type("  ", into: editor.nameField)
        XCTAssertFalse(editor.saveButton.isEnabled)
    }

    func testSavingGivesTheGroup() throws {
        let editor = GroupEditorPanel(group: nil, menuData: data)
        var saved: DeviceGroup?
        editor.onSave = { saved = $0 }
        type(" Work ", into: editor.nameField)
        editor.deviceList.toggle(lamp.uuidString)
        editor.saveButton.performClick(nil)

        let group = try XCTUnwrap(saved)
        XCTAssertEqual(group.name, "Work")
        XCTAssertEqual(group.deviceIds, [lamp.uuidString])
        XCTAssertNil(group.roomId)
        XCTAssertFalse(group.isHomeKit)
    }

    func testEditingKeepsTheGroupsIdRoomAndOptions() throws {
        let existing = DeviceGroup(name: "Work", deviceIds: [lamp.uuidString], roomId: officeId.uuidString, showGroupSwitch: false, showAsSubmenu: true)
        let editor = GroupEditorPanel(group: existing, menuData: data)
        var saved: DeviceGroup?
        editor.onSave = { saved = $0 }
        editor.deviceList.toggle(blind.uuidString)
        editor.saveButton.performClick(nil)

        let group = try XCTUnwrap(saved)
        XCTAssertEqual(group.id, existing.id)
        XCTAssertEqual(group.roomId, officeId.uuidString)
        XCTAssertFalse(group.showGroupSwitch)
        XCTAssertTrue(group.showAsSubmenu)
        XCTAssertEqual(group.deviceIds, [lamp.uuidString, blind.uuidString])
    }

    func testSearchingShortensTheList() {
        let list = GroupEditorPanel(group: nil, menuData: data).deviceList
        XCTAssertEqual(list.tableView.numberOfRows, 3) // the room and its devices

        type("bli", into: list.searchField)
        XCTAssertEqual(list.tableView.numberOfRows, 2)

        type("nothing like this", into: list.searchField)
        XCTAssertEqual(list.tableView.numberOfRows, 0)
    }

    /// Return is the Create button's key; typing a search must not press it.
    func testReturnInTheSearchFieldStaysThere() {
        let list = GroupEditorPanel(group: nil, menuData: data).deviceList

        XCTAssertTrue(list.control(list.searchField, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertFalse(list.control(list.searchField, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:))))
    }
}
