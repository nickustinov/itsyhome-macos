//
//  HomeAutomationPicker.swift
//  macOSBridge
//
//  The list to choose a trigger, condition or action from
//

import AppKit

/// What can be chosen, and finding it.
struct HomeAutomationChoices {

    enum Choice: Equatable {
        case time, sun, people
        case device(id: String)
        /// The devices of a group.
        case devices(ids: [String])
        case scene(id: String)
    }

    struct Item: Equatable {
        let choice: Choice
        let title: String
        /// The device's current state or reading.
        var detail = ""
        /// A group's. Devices are listed by theirs.
        var room = ""
    }

    struct Section: Equatable {
        let title: String
        let items: [Item]
    }

    var query = ""
    private let all: [Section]

    init(_ use: DeviceFeature.Uses, data: HomeAutomationData, words: HomeAutomationWords, values: [String: Double], devicesOnly: Bool = false) {
        var sections: [Section] = []
        if !devicesOnly {
            if use == .action {
                sections.append(Section(
                    title: String(localized: "menu.scenes", defaultValue: "Scenes", bundle: .macOSBridge),
                    items: data.scenes.map { Item(choice: .scene(id: $0.id), title: $0.name) }.sorted { Self.isBefore($0.title, $1.title) }
                ))
                sections.append(Section(
                    title: String(localized: "settings.home.groups", defaultValue: "Groups", bundle: .macOSBridge),
                    items: Self.groups(data, words)
                ))
            } else {
                sections.append(Section(title: Self.timeAndPeople, items: Self.general(use)))
            }
        }

        let devices = data.devices.filter { !words.features(of: $0, for: use).isEmpty }
        let mine = devices.filter { words.macSensor($0) != nil }
        let others = Dictionary(grouping: devices.filter { words.macSensor($0) == nil }) { $0.room ?? "" }
        sections.append(Section(
            title: String(localized: "settings.sensors.this_mac", defaultValue: "This Mac", bundle: .macOSBridge),
            items: Self.items(mine, use, words, values)
        ))
        let rooms = others.keys.filter { !$0.isEmpty }.sorted(by: Self.isBefore) + (others[""] == nil ? [] : [""])
        sections += rooms.map { room in
            Section(
                title: room.isEmpty ? String(localized: "menu.other", defaultValue: "Other", bundle: .macOSBridge) : room,
                items: Self.items(others[room] ?? [], use, words, values)
            )
        }
        all = sections.filter { !$0.items.isEmpty }
    }

    var sections: [Section] {
        let words = query.split(whereSeparator: \.isWhitespace)
        return all.compactMap { section in
            let items = section.items.filter { item in
                words.allSatisfy { word in
                    [item.title, item.room, section.title].contains { $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
                }
            }
            return items.isEmpty ? nil : Section(title: section.title, items: items)
        }
    }

    private static let timeAndPeople = String(localized: "home_automations.pick.time_and_people", defaultValue: "Time and people", bundle: .macOSBridge)

    private static func general(_ use: DeviceFeature.Uses) -> [Item] {
        let time = String(localized: "home_automations.pick.time", defaultValue: "Time of day", bundle: .macOSBridge)
        guard use == .trigger else {
            return [
                Item(choice: .time, title: time),
                Item(choice: .people, title: String(localized: "home_automations.pick.presence", defaultValue: "Someone is home or not", bundle: .macOSBridge))
            ]
        }
        return [
            Item(choice: .time, title: time),
            Item(choice: .sun, title: String(localized: "home_automations.pick.sun", defaultValue: "Sunrise or sunset", bundle: .macOSBridge)),
            Item(choice: .people, title: String(localized: "home_automations.pick.people", defaultValue: "Someone arrives or leaves", bundle: .macOSBridge))
        ]
    }

    /// With those of their devices that can do something.
    private static func groups(_ data: HomeAutomationData, _ words: HomeAutomationWords) -> [Item] {
        data.groups.compactMap { group -> Item? in
            let devices = data.devices.filter { group.devices.contains($0.id) && !words.features(of: $0, for: .action).isEmpty }
            return devices.isEmpty ? nil : Item(choice: .devices(ids: devices.map(\.id)), title: group.name, room: group.room ?? "")
        }.sorted { isBefore($0.title, $1.title) }
    }

    private static func items(_ devices: [HomeAutomationData.Device], _ use: DeviceFeature.Uses, _ words: HomeAutomationWords, _ values: [String: Double]) -> [Item] {
        devices.map { device in
            let first = words.features(of: device, for: use == .action ? .condition : use).first?.characteristic
            let detail = first.flatMap { first in values[first.id].map { words.value($0, of: first.id) } }
            return Item(choice: .device(id: device.id), title: device.name, detail: detail ?? "")
        }.sorted { isBefore($0.title, $1.title) }
    }

    private static func isBefore(_ a: String, _ b: String) -> Bool {
        a.localizedStandardCompare(b) == .orderedAscending
    }
}

// MARK: - Popover

final class HomeAutomationPickerController: NSViewController, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {

    private enum Row {
        case title(String)
        case item(HomeAutomationChoices.Item)
    }

    private var choices: HomeAutomationChoices
    private let onPick: (HomeAutomationChoices.Choice) -> Void
    private var rows: [Row] = []

    let searchField = NSSearchField()
    let tableView = NSTableView()

    init(choices: HomeAutomationChoices, onPick: @escaping (HomeAutomationChoices.Choice) -> Void) {
        self.choices = choices
        self.onPick = onPick
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static func show(_ choices: HomeAutomationChoices, from view: NSView, onPick: @escaping (HomeAutomationChoices.Choice) -> Void) {
        NSPopover.showPicker(from: view) { close in
            HomeAutomationPickerController(choices: choices) { choice in
                close()
                onPick(choice)
            }
        }
    }

    override func loadView() {
        searchField.placeholderString = String(localized: "group.search_placeholder", defaultValue: "Search by name or room", bundle: .macOSBridge)
        searchField.delegate = self

        tableView.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("choice")))
        tableView.headerView = nil
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.intercellSpacing = .zero
        tableView.refusesFirstResponder = true // the search field keeps the keyboard
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(rowClicked)

        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false

        let content = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 380))
        for view in [searchField, scrollView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalToConstant: 320),
            content.heightAnchor.constraint(equalToConstant: 380),
            searchField.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            searchField.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            searchField.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            scrollView.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        ])
        view = content
        reload()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(searchField)
    }

    private func reload() {
        rows = choices.sections.flatMap { [Row.title($0.title)] + $0.items.map(Row.item) }
        tableView.reloadData()
        // Return takes the first result of a search
        if !choices.query.isEmpty { select(after: -1, by: 1) }
    }

    // MARK: - Picking

    private func select(after row: Int, by step: Int) {
        var next = row + step
        while rows.indices.contains(next) {
            if case .item = rows[next] {
                tableView.selectRowIndexes([next], byExtendingSelection: false)
                tableView.scrollRowToVisible(next)
                return
            }
            next += step
        }
    }

    private func pick(_ row: Int) {
        guard rows.indices.contains(row), case .item(let item) = rows[row] else { return }
        onPick(item.choice)
    }

    @objc private func rowClicked() {
        pick(tableView.clickedRow)
    }

    func controlTextDidChange(_ obj: Notification) {
        choices.query = searchField.stringValue
        reload()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)): select(after: tableView.selectedRow, by: 1)
        case #selector(NSResponder.moveUp(_:)): select(after: tableView.selectedRow, by: -1)
        case #selector(NSResponder.insertNewline(_:)): pick(tableView.selectedRow)
        default: return false
        }
        return true
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { 26 }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .item = rows[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        let title = NSTextField(labelWithString: "")
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let detail = NSTextField(labelWithString: "")
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .secondaryLabelColor
        switch rows[row] {
        case .title(let text):
            title.stringValue = text
            title.font = .systemFont(ofSize: 11, weight: .semibold)
            title.textColor = .secondaryLabelColor
        case .item(let item):
            title.stringValue = item.title
            title.font = .systemFont(ofSize: 13)
            detail.stringValue = item.room.isEmpty ? item.detail : item.room
            cell.textField = title // turns white when selected
        }
        for view in [title, detail] {
            view.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(view)
            view.centerYAnchor.constraint(equalTo: cell.centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 14),
            detail.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 8),
            detail.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -14)
        ])
        return cell
    }
}
