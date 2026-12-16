//
//  SettingsSidebarViewController.swift
//  macOSBridge
//
//  Sidebar of the settings window: the sections in groups
//

import AppKit

final class SettingsSidebarViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {

    private enum Row: Equatable {
        case section(SettingsSection)
        case gap
    }

    private static let rowHeight: CGFloat = 32
    private static let gapHeight: CGFloat = 13

    var onSelect: ((SettingsSection) -> Void)?

    private let tableView = NSTableView()
    private let rows: [Row]

    init() {
        let groups = SettingsSection.groups(for: PlatformManager.shared.selectedPlatform)
        rows = Array(groups.map { $0.map(Row.section) }.joined(separator: [.gap]))
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("SidebarColumn"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.headerView = nil
        tableView.style = .sourceList
        tableView.backgroundColor = .clear
        tableView.allowsEmptySelection = false
        tableView.dataSource = self
        tableView.delegate = self

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: SettingsStyle.sidebarWidth, height: 600))
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.documentView = tableView
        view = scrollView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowKeyChanged(_:)), name: name, object: nil)
        }
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        tableView.sizeLastColumnToFit()
    }

    /// The selection is blue while the window is in front, wherever the
    /// keyboard focus is.
    @objc private func windowKeyChanged(_ notification: Notification) {
        guard let window = view.window, notification.object as? NSWindow === window else { return }
        tableView.enumerateAvailableRowViews { rowView, _ in
            rowView.isEmphasized = window.isKeyWindow
        }
    }

    // MARK: - Selection

    var selectedSection: SettingsSection? {
        guard rows.indices.contains(tableView.selectedRow),
              case .section(let section) = rows[tableView.selectedRow] else { return nil }
        return section
    }

    func select(_ section: SettingsSection) {
        guard let row = rows.firstIndex(of: .section(section)) else { return }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }

    /// Pro badges come and go with the purchase.
    func reload() {
        let section = selectedSection
        tableView.reloadData()
        if let section {
            select(section)
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if let selectedSection {
            onSelect?(selectedSection)
        }
    }

    // MARK: - Rows

    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        rows[row] == .gap ? Self.gapHeight : Self.rowHeight
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        rows[row] != .gap
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        SettingsSidebarRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard case .section(let section) = rows[row] else { return nil }
        return SettingsSidebarCell(section: section)
    }
}

// MARK: - Row view

private final class SettingsSidebarRowView: NSTableRowView {

    override var isEmphasized: Bool {
        get { super.isEmphasized }
        set { super.isEmphasized = window?.isKeyWindow ?? newValue }
    }

    override var isSelected: Bool {
        didSet { updateCell() }
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        updateCell()
    }

    private func updateCell() {
        for case let cell as SettingsSidebarCell in subviews {
            cell.isRowSelected = isSelected
        }
    }
}

// MARK: - Cell

private final class SettingsSidebarCell: NSTableCellView {

    private let label = NSTextField(labelWithString: "")
    private let badge: ProBadge?

    init(section: SettingsSection) {
        badge = section.isProFeature && !ProStatusCache.shared.isPro ? ProBadge() : nil
        super.init(frame: .zero)

        let tile = SettingsIconTile(section: section, size: 20)
        addSubview(tile)

        label.stringValue = section.title
        label.font = .systemFont(ofSize: 13)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        textField = label

        NSLayoutConstraint.activate([
            tile.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            tile.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: tile.trailingAnchor, constant: 7),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])

        if let badge {
            addSubview(badge)
            NSLayoutConstraint.activate([
                badge.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 6),
                badge.centerYAnchor.constraint(equalTo: centerYAnchor),
                badge.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4)
            ])
        } else {
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4).isActive = true
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var isRowSelected = false {
        didSet { label.font = .systemFont(ofSize: 13, weight: isRowSelected ? .bold : .regular) }
    }

    /// Emphasized only on the blue selection; on the grey one of a window in
    /// the background, white text would be unreadable.
    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            let isOnBlue = backgroundStyle == .emphasized
            label.textColor = isOnBlue ? .alternateSelectedControlTextColor : .labelColor
            badge?.isOnSelection = isOnBlue
        }
    }
}
