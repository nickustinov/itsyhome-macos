//
//  HomeAutomationsSection.swift
//  macOSBridge
//
//  Settings pane for the automations that run on the home hub
//

import AppKit

final class HomeAutomationsSection: SettingsPane, HomeDataPane, NSSearchFieldDelegate {

    private let client: HomeAutomationClient
    private let groups: (MenuData) -> [DeviceGroup]
    private var menuData: MenuData?
    private(set) var data: HomeAutomationData?
    private(set) var list = HomeAutomationList()
    private var words = HomeAutomationWords(data: .init())

    private let availability: DescribeIt.Availability
    private(set) var describeField: DescribeField?
    let examplesStack = NSStackView()
    /// Slides open while the field is typed in, so the examples aren't always in the way.
    private(set) lazy var examplesDrawer = DrawerView(examplesStack, gap: 8)

    let searchField = NSSearchField()
    let filterPopUp = SettingsPopUpButton()
    private(set) var newButton: NSButton!
    private(set) var listCard: SettingsCardView!
    private(set) var hubCard: SettingsCardView!
    private var hubRow: SettingsRow!

    /// Whether the automations can be changed.
    var isActive: Bool {
        ProStatusCache.shared.isPro && data?.canEdit == true
    }

    init(
        client: HomeAutomationClient = .homeKit { SettingsWindowController.shared.homeKitBridge },
        availability: DescribeIt.Availability = DescribeIt.availability,
        groups: @escaping (MenuData) -> [DeviceGroup] = PreferencesManager.shared.groupsIncludingHidden
    ) {
        self.client = client
        self.availability = availability
        self.groups = groups
        super.init(frame: .zero)
        setupContent()
        reload()
        NotificationCenter.default.addObserver(self, selector: #selector(automationsChanged), name: .homeAutomationsDidChange, object: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - Layout

    private func setupContent() {
        addProBannerIfNeeded()

        setupDescription()
        hubRow = noteRow("")
        hubCard = addCard([hubRow])

        searchField.placeholderString = String(localized: "home_automations.search", defaultValue: "Search by name, device or room", bundle: .macOSBridge)
        searchField.delegate = self
        searchField.setContentHuggingPriority(.init(1), for: .horizontal)
        for filter in HomeAutomationList.Filter.allCases {
            filterPopUp.addItem(withTitle: Self.title(of: filter))
        }
        filterPopUp.target = self
        filterPopUp.action = #selector(filterChanged)
        newButton = button(String(localized: "home_automations.editor.new", defaultValue: "New automation", bundle: .macOSBridge), action: #selector(newTapped))
        addFullWidth(NSStackView(views: [searchField, filterPopUp, newButton]))

        listCard = addCard([])
        addFooter(String(localized: "home_automations.run_on_hub", defaultValue: "These run on your home hub, also while this Mac is asleep or off.", bundle: .macOSBridge))
    }

    /// The field to describe one in, or what it would take, and a heading for
    /// the list below. Nothing where this Mac can't do it at all.
    private func setupDescription() {
        let text: String
        switch availability {
        case .unsupported:
            return
        case .turnedOff:
            text = String(localized: "describe.turned_off", defaultValue: "With Apple Intelligence turned on, you can describe an automation in your own words. Turn it on in System Settings → Apple Intelligence & Siri.", bundle: .macOSBridge)
            addCard([noteRow(text)])
        case .preparing:
            text = String(localized: "describe.model_loading", defaultValue: "Soon you can describe an automation in your own words. Apple Intelligence is still being downloaded.", bundle: .macOSBridge)
            addCard([noteRow(text)])
        case .ready:
            let field = DescribeField(
                placeholder: String(localized: "describe.placeholder", defaultValue: "Describe an automation…", bundle: .macOSBridge),
                hint: String(localized: "describe.hint", defaultValue: "Read on this Mac with Apple Intelligence. Nothing leaves it.", bundle: .macOSBridge),
                writer: DescribeIt.speechWriter()
            )
            field.onSubmit = { [weak self] sentence in
                self?.describeField?.setText("")
                self?.openEditor(nil, sentence: sentence)
            }
            field.onFocusChange = { [weak self] in self?.describeFocusChanged($0) }
            describeField = field
            examplesStack.orientation = .vertical
            examplesStack.alignment = .leading
            examplesStack.spacing = 5
            addFullWidth(DescribeCard([field, examplesDrawer], spacing: 0))
        }
        addHeader(String(localized: "home_automations.yours", defaultValue: "Your automations", bundle: .macOSBridge))
    }

    /// Stays open while the focus is on an example: with keyboard navigation
    /// on, Tab or a click moves it there. Where it went is known only after.
    private func describeFocusChanged(_ isFocused: Bool) {
        guard !isFocused else { return examplesDrawer.setOpen(true) }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let focused = window?.firstResponder as? NSView, focused.isDescendant(of: examplesDrawer) { return }
            examplesDrawer.setOpen(false)
        }
    }

    private func showExamples() {
        guard let describeField else { return }
        describeField.isEnabled = isActive
        examplesStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let data, isActive else { return }
        for example in DescribeIt.examples(data, words) {
            examplesStack.addArrangedSubview(ExampleButton(example) { [weak self] in self?.openEditor(nil, sentence: example) })
        }
    }

    private func addFooter(_ text: String) {
        let label = createLabel(text, style: .caption)
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 0
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        stackView.addArrangedSubview(label)
        label.leadingAnchor.constraint(equalTo: stackView.leadingAnchor, constant: SettingsStyle.cardInset).isActive = true
    }

    private static func title(of filter: HomeAutomationList.Filter) -> String {
        switch filter {
        case .all: return String(localized: "home_automations.filter.all", defaultValue: "All", bundle: .macOSBridge)
        case .on: return String(localized: "home_automations.filter.on", defaultValue: "On", bundle: .macOSBridge)
        case .off: return String(localized: "home_automations.filter.off", defaultValue: "Off", bundle: .macOSBridge)
        case .issues: return String(localized: "home_automations.filter.issues", defaultValue: "Won't run", bundle: .macOSBridge)
        case .thisMac: return String(localized: "home_automations.filter.this_mac", defaultValue: "With this Mac", bundle: .macOSBridge)
        }
    }

    // MARK: - Data

    /// Changes made elsewhere may have been missed while another pane showed.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { reload() }
    }

    @objc private func automationsChanged() {
        DispatchQueue.main.async { [weak self] in self?.reload() }
    }

    /// For the groups, which HomeKit's automations don't know.
    func configure(with data: MenuData) {
        menuData = data
        reload()
    }

    func reload() {
        var loaded = client.load()
        if let menuData { loaded?.groups = groups(menuData).map { .init($0, rooms: menuData.rooms) } }
        guard loaded != data || listCard.rows.isEmpty else { return }
        data = loaded
        words = HomeAutomationWords(data: loaded ?? .init())
        var list = HomeAutomationList(data: loaded ?? .init(), words: words)
        list.query = self.list.query
        list.filter = self.list.filter
        self.list = list
        showExamples()
        showHub()
        showList()
    }

    /// Says once what stops them all, instead of on every row.
    private func showHub() {
        let text: String?
        if let data, data.hub == .missing {
            text = String(localized: "home_automations.hub.missing", defaultValue: "Automations need a home hub: an Apple TV or a HomePod that's always on in your home.", bundle: .macOSBridge)
        } else if let data, data.hub == .disconnected {
            text = String(localized: "home_automations.hub.disconnected", defaultValue: "Your home hub isn't connected, so automations won't run until it is.", bundle: .macOSBridge)
        } else if let data, !data.canEdit {
            text = String(localized: "home_automations.read_only", defaultValue: "Only a home administrator can change automations.", bundle: .macOSBridge)
        } else {
            text = nil
        }
        hubRow.titleLabel.stringValue = text ?? ""
        hubCard.isHidden = text == nil
    }

    private func showList() {
        let items = list.shown
        listCard.setRows(items.isEmpty ? [noteRow(emptyText)] : items.map(row))
        listCard.isDimmed = !ProStatusCache.shared.isPro
        newButton.isEnabled = isActive
    }

    private var emptyText: String {
        if data == nil {
            return String(localized: "menu.loading.homekit", defaultValue: "Loading HomeKit...", bundle: .macOSBridge)
        }
        return list.items.isEmpty
            ? String(localized: "home_automations.empty", defaultValue: "No automations yet. The ones you make in Apple Home show here too.", bundle: .macOSBridge)
            : String(localized: "home_automations.nothing_found", defaultValue: "No automations found.", bundle: .macOSBridge)
    }

    // MARK: - Rows

    private func row(_ item: HomeAutomationList.Item) -> SettingsRow {
        let toggle = NSSwitch()
        toggle.controlSize = .mini
        toggle.state = item.automation.isEnabled ? .on : .off
        toggle.isEnabled = isActive
        toggle.target = self
        toggle.action = #selector(enabledChanged(_:))
        toggle.identifier = NSUserInterfaceItemIdentifier(item.automation.id)
        toggle.setAccessibilityLabel(item.automation.name)

        let issue = data?.hub == .missing && item.issue == .noHomeHub ? nil : item.issue
        let row = SettingsRow(
            icon: HomeAutomationIcon(item.automation, usesThisMac: item.usesThisMac),
            title: item.automation.name,
            subtitle: "\(item.when)\n→ \(item.then)",
            footer: issue.map { WarningLabel($0.text) },
            control: toggle
        )
        row.titleLabel.textColor = item.automation.isEnabled ? .labelColor : .secondaryLabelColor
        if isActive {
            row.menu = menu(for: item.automation)
            row.onClick = { [weak self] in self?.openEditor(item.automation) }
            row.setAccessibilityHelp(Self.editTitle)
        }
        return row
    }

    private static let editTitle = String(localized: "home_automations.editor.edit", defaultValue: "Edit automation", bundle: .macOSBridge)

    private func menu(for automation: HomeAutomation) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ClosureMenuItem(title: String(localized: "common.edit", defaultValue: "Edit…", bundle: .macOSBridge)) { [weak self] in
            self?.openEditor(automation)
        })
        let duplicate = ClosureMenuItem(title: String(localized: "home_automations.duplicate", defaultValue: "Duplicate…", bundle: .macOSBridge)) { [weak self] in
            self?.openEditor(automation, isCopy: true)
        }
        // An action that can't be read can't be copied
        duplicate.isEnabled = automation.keptActionCount == 0
        menu.addItem(duplicate)
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: String(localized: "home_automations.test", defaultValue: "Test now", bundle: .macOSBridge)) { [weak self] in
            self?.test(automation)
        })
        menu.addItem(ClosureMenuItem(title: String(localized: "settings.accessories.rename", defaultValue: "Rename...", bundle: .macOSBridge)) { [weak self] in
            self?.rename(automation)
        })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: String(localized: "common.delete", defaultValue: "Delete", bundle: .macOSBridge)) { [weak self] in
            self?.delete(automation)
        })
        return menu
    }

    // MARK: - Editor

    @objc private func newTapped() {
        openEditor(nil)
    }

    /// - Parameter sentence: describes a new one.
    private func openEditor(_ automation: HomeAutomation?, isCopy: Bool = false, sentence: String? = nil) {
        guard let data, let window else { return }
        var session: DescribeSession?
        if case .ready(let model) = availability { session = DescribeSession(model: model) }
        let editor = HomeAutomationEditorPanel(
            draft: HomeAutomationDraft(automation, isCopy: isCopy, data: data, words: words),
            client: client,
            session: session,
            writer: DescribeIt.speechWriter()
        )
        editor.onSave = { [weak self] in self?.finish(nil) }
        window.beginSheet(editor.makeSheet())
        sentence.map(editor.describe)
    }

    // MARK: - Search and filter

    func controlTextDidChange(_ obj: Notification) {
        list.query = searchField.stringValue
        showList()
    }

    @objc private func filterChanged() {
        list.filter = HomeAutomationList.Filter.allCases[filterPopUp.indexOfSelectedItem]
        showList()
    }

    // MARK: - Changes

    private func automation(_ id: String) -> HomeAutomation? {
        data?.automations.first { $0.id == id }
    }

    @objc private func enabledChanged(_ sender: NSSwitch) {
        guard let automation = sender.identifier.flatMap({ automation($0.rawValue) }) else { return }
        var edited = automation
        edited.isEnabled = sender.state == .on
        save(automation, edited)
    }

    private func save(_ original: HomeAutomation, _ edited: HomeAutomation) {
        client.save(HomeAutomationChange(original, edited)) { [weak self] error in
            self?.finish(error)
        }
    }

    /// The list shows what HomeKit has, also when a change didn't go through.
    private func finish(_ error: String?) {
        data = nil
        reload()
        guard let error, let window else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "home_automations.error.title", defaultValue: "That didn't work", bundle: .macOSBridge)
        alert.informativeText = error
        alert.beginSheetModal(for: window)
    }

    private func rename(_ automation: HomeAutomation) {
        guard let window else { return }
        let field = NSTextField(string: automation.name)
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)

        let alert = NSAlert()
        alert.messageText = String(localized: "home_automations.rename_title", defaultValue: "Rename automation", bundle: .macOSBridge)
        alert.addButton(withTitle: String(localized: "common.save", defaultValue: "Save", bundle: .macOSBridge))
        alert.addButton(withTitle: String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard response == .alertFirstButtonReturn, !name.isEmpty, name != automation.name else { return }
            var edited = automation
            edited.name = name
            self?.save(automation, edited)
        }
    }

    private func delete(_ automation: HomeAutomation) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "settings.automations.delete_alert.title", defaultValue: "Delete \"\(automation.name)\"?", bundle: .macOSBridge)
        alert.informativeText = String(localized: "home_automations.delete_message", defaultValue: "It will be deleted from Apple Home for everyone.", bundle: .macOSBridge)
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "common.delete", defaultValue: "Delete", bundle: .macOSBridge)).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge))
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            self?.client.delete(automation) { self?.finish($0) }
        }
    }

    // MARK: - Testing

    private func test(_ automation: HomeAutomation) {
        HomeAutomationTest.run(automation.actions, words: words, client: client, over: window) { [weak self] error in
            if error != nil { self?.finish(error) }
        }
    }
}

// MARK: - Test

/// Runs the actions right away, and asks first before anything that lets
/// people in.
enum HomeAutomationTest {

    static func run(_ actions: [HomeAutomation.Action], words: HomeAutomationWords, client: HomeAutomationClient, over window: NSWindow?, completion: @escaping HomeAutomationClient.Completion) {
        let risky = actions.filter(words.isSensitive)
        guard !risky.isEmpty, let window else {
            return client.run(actions, completion)
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "home_automations.sensitive.title", defaultValue: "Really do this now?", bundle: .macOSBridge)
        alert.informativeText = words.texts(risky).joined(separator: ", ")
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "home_automations.sensitive.confirm", defaultValue: "Do it", bundle: .macOSBridge))
        alert.addButton(withTitle: String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge))
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            client.run(actions, completion)
        }
    }
}

extension HomeAutomationWords {

    /// Unlocking, opening a garage or gate, and switching off an alarm. Also a
    /// scene that does.
    func isSensitive(_ action: HomeAutomation.Action) -> Bool {
        if case .scene(let id) = action { return scene(id)?.actions.contains(where: isSensitive) ?? false }
        guard case .set(let id, let value) = action, let found = find(id) else { return false }
        switch found.characteristic.type {
        case CharacteristicTypes.lockTargetState, CharacteristicTypes.targetDoorState: return value == 0
        case CharacteristicTypes.targetPosition: return found.device.type == ServiceTypes.door && value > 0
        case CharacteristicTypes.securitySystemTargetState: return value == 3
        default: return false
        }
    }
}

// MARK: - Row parts

/// What starts the automation, as an icon in a tinted circle.
private final class HomeAutomationIcon: NSView {

    private let color: NSColor

    init(_ automation: HomeAutomation, usesThisMac: Bool) {
        let icon: String
        switch automation.triggers.first {
        case .time: (icon, color) = ("clock", .systemOrange)
        case .sun: (icon, color) = ("sun-horizon", .systemOrange)
        case .people: (icon, color) = ("users", .systemGreen)
        case .device where usesThisMac: (icon, color) = ("laptop", .systemPurple)
        case .device: (icon, color) = ("lightning", .systemBlue)
        case .kept, nil: (icon, color) = ("lightning", .systemGray)
        }
        super.init(frame: .zero)

        let imageView = NSImageView()
        imageView.image = PhosphorIcon.fill(icon)
        imageView.contentTintColor = color
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 28),
            heightAnchor.constraint(equalToConstant: 28),
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 16),
            imageView.heightAnchor.constraint(equalToConstant: 16)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        color.withAlphaComponent(0.15).setFill()
        NSBezierPath(ovalIn: bounds).fill()
    }
}

/// Dark orange text on a light orange background.
final class WarningLabel: NSView {

    init(_ text: String) {
        super.init(frame: .zero)
        let label = NSTextField(wrappingLabelWithString: text)
        label.isSelectable = false
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? .systemOrange
                : NSColor(srgbRed: 0.54, green: 0.29, blue: 0, alpha: 1)
        }
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemOrange.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
    }
}
