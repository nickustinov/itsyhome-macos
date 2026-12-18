//
//  HomeAutomationEditorPanel.swift
//  macOSBridge
//
//  Sheet for creating and editing an automation: when, only if, then
//

import AppKit

final class HomeAutomationEditorPanel: SettingsPane, NSTextFieldDelegate {

    private static let width: CGFloat = 620
    private static let shortestForm: CGFloat = 240
    private static let stretches = NSLayoutConstraint.Priority(1)

    private(set) var draft: HomeAutomationDraft
    private let client: HomeAutomationClient
    private var words: HomeAutomationWords { draft.words }
    /// The devices' states, kept up to date while the sheet is open.
    private var values: [String: Double]

    /// Nil where automations can't be described in words.
    let session: DescribeSession?
    private(set) var describeField: DescribeField?
    let sentenceView = DescribedSentenceView()
    private var sentenceRow: NSStackView?
    private var describing: Task<Void, Never>?

    let nameField = NSTextField()
    private let form = SettingsPane()
    private let formScroll = NSScrollView()
    private(set) var triggersCard: SettingsCardView!
    private(set) var conditionsCard: SettingsCardView!
    private(set) var actionsCard: SettingsCardView!
    private var whenHeader: EditorHeader!
    private var matchHeader: EditorHeader!
    private var thenHeader: EditorHeader!
    let summaryLabel = NSTextField(wrappingLabelWithString: "")
    let nowLabel = NSTextField(labelWithString: "")
    /// Tells of the scene that saving will make.
    let sceneLabel = NSTextField(wrappingLabelWithString: "")
    private let missingLabel = NSTextField(labelWithString: "")
    private(set) var saveButton: NSButton!
    private var testButton: NSButton!

    /// Labels that follow the devices' states.
    private var liveLabels: [(label: NSTextField, status: () -> Status?)] = []

    private struct Status {
        let text: String
        var color = NSColor.secondaryLabelColor
    }

    /// Called once it's saved.
    var onSave: (() -> Void)?

    /// - Parameter writer: nil where the Mac can't listen.
    init(draft: HomeAutomationDraft, client: HomeAutomationClient, session: DescribeSession? = nil, writer: SpeechWriter? = nil) {
        self.draft = draft
        self.client = client
        self.session = session
        values = Dictionary(
            draft.data.devices.flatMap(\.characteristics).compactMap { characteristic in characteristic.value.map { (characteristic.id, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
        super.init(frame: .zero)
        if session != nil {
            describeField = DescribeField(placeholder: "", hint: Self.describeHint, writer: writer)
            describeField?.onSubmit = { [weak self] in self?.describe($0) }
        }
        setupContent()
        showRows()
        NotificationCenter.default.addObserver(self, selector: #selector(characteristicChanged(_:)), name: .homeCharacteristicDidChange, object: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    private var title: String {
        draft.original == nil
            ? String(localized: "home_automations.editor.new", defaultValue: "New automation", bundle: .macOSBridge)
            : String(localized: "home_automations.editor.edit", defaultValue: "Edit automation", bundle: .macOSBridge)
    }

    func makeSheet() -> NSWindow {
        let sheet = makeSheet(title: title, width: Self.width, isResizable: true)
        sheet.contentMinSize.width = Self.width
        sheet.contentMaxSize.width = Self.width
        sheet.initialFirstResponder = draft.original == nil ? describeField?.field ?? nameField : nameField
        fitSheet()
        return sheet
    }

    /// What the rows need more than they have; negative when there's room left.
    private var missingHeight: CGFloat {
        max(form.frame.height, Self.shortestForm) - formScroll.frame.height
    }

    /// Makes room for all the rows, as far as the screen allows.
    /// - Parameter canShrink: not when the user has made it larger.
    private func fitSheet(canShrink: Bool = false) {
        guard let window, let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let missing = missingHeight
        guard missing > 0 || canShrink && missing < 0 else { return }
        let height = min(content.frame.height + missing, max(Self.tallestContent(of: window), content.frame.height))
        window.setContentSize(NSSize(width: Self.width, height: height))
    }

    /// The most a sheet's content can grow to: from its parent's top (or the
    /// screen's) down to the bottom of the screen.
    static func tallestContent(of window: NSWindow) -> CGFloat {
        let top = window.sheetParent.map(\.frame.maxY) ?? NSScreen.main?.visibleFrame.maxY ?? 0
        return top - (window.screen ?? NSScreen.main)!.visibleFrame.minY - 2 * SettingsStyle.paneInset
    }

    // MARK: - Layout

    private func setupContent() {
        stackView.distribution = .fill
        addSheetTitle(title)
        setupDescription()

        nameField.stringValue = draft.automation.name
        nameField.delegate = self
        addCard([fieldRow(
            String(localized: "settings.automations.form.name_label", defaultValue: "Name", bundle: .macOSBridge),
            field: nameField,
            placeholder: "",
            width: 400
        )])

        whenHeader = EditorHeader(
            String(localized: "home_automations.editor.when", defaultValue: "When", bundle: .macOSBridge),
            detail: secondary(String(localized: "home_automations.editor.when_any", defaultValue: "any of these happens", bundle: .macOSBridge))
        )
        form.addFullWidth(whenHeader)
        triggersCard = form.addCard([])
        matchHeader = EditorHeader(String(localized: "home_automations.editor.only_if", defaultValue: "Only if", bundle: .macOSBridge))
        form.addFullWidth(matchHeader)
        conditionsCard = form.addCard([])
        thenHeader = EditorHeader(String(localized: "home_automations.editor.then", defaultValue: "Then", bundle: .macOSBridge))
        form.addFullWidth(thenHeader)
        actionsCard = form.addCard([])

        let document = EditorDocumentView()
        document.translatesAutoresizingMaskIntoConstraints = false
        form.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(form)
        formScroll.documentView = document
        formScroll.hasVerticalScroller = true
        formScroll.autohidesScrollers = true
        formScroll.drawsBackground = false
        addFullWidth(formScroll)
        let height = formScroll.heightAnchor.constraint(equalTo: form.heightAnchor)
        height.priority = Self.stretches
        NSLayoutConstraint.activate([
            form.topAnchor.constraint(equalTo: document.topAnchor),
            form.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            form.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            form.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            document.widthAnchor.constraint(equalTo: formScroll.contentView.widthAnchor),
            height,
            formScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.shortestForm)
        ])

        setupSummary()
        setupButtons()

        // Nothing but the rows gets the space of a larger sheet
        for view in stackView.arrangedSubviews where view != formScroll {
            let lowest = view.heightAnchor.constraint(equalToConstant: 0)
            lowest.priority = .init(Self.stretches.rawValue + 1)
            lowest.isActive = true
        }
    }

    private func setupSummary() {
        summaryLabel.isSelectable = false
        summaryLabel.font = .systemFont(ofSize: 12, weight: .medium)
        sceneLabel.isSelectable = false
        for label in [nowLabel, sceneLabel] {
            label.font = .systemFont(ofSize: 12)
            label.textColor = .secondaryLabelColor
        }
        let texts = NSStackView(views: [summaryLabel, nowLabel, sceneLabel])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 4

        let box = ProTintBoxView()
        texts.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(texts)
        let inset = SettingsStyle.cardInset
        NSLayoutConstraint.activate([
            texts.topAnchor.constraint(equalTo: box.topAnchor, constant: SettingsStyle.cardPadding),
            texts.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -SettingsStyle.cardPadding),
            texts.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: inset),
            texts.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -inset)
        ])
        for label in [summaryLabel, sceneLabel] { label.preferredMaxLayoutWidth = Self.width - 2 * (SettingsStyle.paneInset + inset) }
        addFullWidth(box)
    }

    private func setupButtons() {
        let cancelButton = button(String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge), action: #selector(cancelTapped))
        cancelButton.keyEquivalent = "\u{1b}"
        saveButton = button(String(localized: "common.save", defaultValue: "Save", bundle: .macOSBridge), action: #selector(saveTapped))
        saveButton.keyEquivalent = "\r"
        let buttons = addButtons([cancelButton, saveButton])

        testButton = button(String(localized: "home_automations.editor.test", defaultValue: "Test actions", bundle: .macOSBridge), action: #selector(tryActions))
        addLeadingButton(testButton, to: buttons)

        missingLabel.font = .systemFont(ofSize: 12)
        missingLabel.textColor = .secondaryLabelColor
        missingLabel.translatesAutoresizingMaskIntoConstraints = false
        buttons.addSubview(missingLabel)
        NSLayoutConstraint.activate([
            missingLabel.centerYAnchor.constraint(equalTo: buttons.centerYAnchor),
            missingLabel.leadingAnchor.constraint(equalTo: testButton.trailingAnchor, constant: 12)
        ])
    }

    private func secondary(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13)
        label.textColor = .secondaryLabelColor
        return label
    }

    // MARK: - Showing the draft

    /// - Parameter keepsRows: for a change made in a control that should stay,
    ///   such as a number being typed.
    private func change(keepsRows: Bool = false, _ edit: (inout HomeAutomationDraft) -> Void) {
        var edited = draft // an edit may look at the draft while it changes it
        edit(&edited)
        draft = edited
        if keepsRows {
            refresh()
        } else {
            showRows()
        }
    }

    private func showRows() {
        let isFitted = missingHeight > -1
        liveLabels = []
        triggersCard.setRows(draft.automation.triggers.indices.map(triggerRow) + doubtRows(.triggers) + [addTriggerRow])
        conditionsCard.setRows(draft.conditions.indices.flatMap(conditionRows) + doubtRows(.conditions) + [addConditionRow])
        actionsCard.setRows(draft.actionRows.map(actionRow)
            + (draft.automation.keptActionCount > 0 ? [EditorRow([secondary(HomeAutomationWords.keptAction)])] : [])
            + doubtRows(.actions) + [addActionRow])
        showDescription()
        matchHeader.detail = draft.conditions.count > 1 ? matchWord : nil
        refresh()
        fitSheet(canShrink: isFitted)
    }

    /// Everything that isn't a row.
    private func refresh() {
        let edited = draft.edited
        nameField.placeholderString = draft.suggestedName
        let when = ([words.triggers(edited)] + words.limits(edited)).filter { !$0.isEmpty }.joined(separator: " · ")
        let then = words.actions(edited)
        summaryLabel.stringValue = when.isEmpty && then.isEmpty
            ? String(localized: "home_automations.editor.nothing_yet", defaultValue: "Add what starts it and what it should do.", bundle: .macOSBridge)
            : "\(when.isEmpty ? "…" : when)\n→ \(then.isEmpty ? "…" : then)"

        let missing = draft.missing, hasDoubts = session?.doubts.isEmpty == false
        saveButton.isEnabled = missing == nil && !hasDoubts
        testButton.isEnabled = !edited.actions.isEmpty
        switch missing {
        case _ where hasDoubts: missingLabel.stringValue = String(localized: "describe.settle", defaultValue: "Answer the orange questions to save", bundle: .macOSBridge)
        case .trigger: missingLabel.stringValue = String(localized: "home_automations.editor.missing_trigger", defaultValue: "Add a trigger to save", bundle: .macOSBridge)
        case .action: missingLabel.stringValue = String(localized: "home_automations.editor.missing_action", defaultValue: "Add an action to save", bundle: .macOSBridge)
        case .device: missingLabel.stringValue = String(localized: "home_automations.editor.missing_device", defaultValue: "Remove the missing device to save", bundle: .macOSBridge)
        case nil: missingLabel.stringValue = ""
        }
        // Apple Home lists it like any other, and it looks like a leftover
        let scene = draft.change.actionsName
        sceneLabel.stringValue = String(localized: "home_automations.editor.makes_scene", defaultValue: "Apple Home will also list a scene called “\(scene)”. It belongs to this automation.", bundle: .macOSBridge)
        sceneLabel.isHidden = !draft.makesScene || missing != nil
        refreshNow()
    }

    private var now: HomeAutomationNow {
        HomeAutomationNow(values: values, sun: NetworkLocationManager.shared.lastCoordinate.flatMap { SunTimes(on: Date(), at: $0) })
    }

    private func refreshNow() {
        for (label, status) in liveLabels {
            let status = status()
            label.stringValue = status?.text ?? ""
            label.textColor = status?.color ?? .secondaryLabelColor
        }
        switch draft.missing == nil ? now.isTrue(draft.edited) : nil {
        case true?: nowLabel.stringValue = String(localized: "home_automations.editor.would_run", defaultValue: "Right now it would run.", bundle: .macOSBridge)
        case false?: nowLabel.stringValue = String(localized: "home_automations.editor.would_not_run", defaultValue: "Right now it wouldn't run.", bundle: .macOSBridge)
        case nil: nowLabel.stringValue = ""
        }
        nowLabel.isHidden = nowLabel.stringValue.isEmpty
    }

    @objc private func characteristicChanged(_ notification: Notification) {
        guard let id = notification.userInfo?["id"] as? String, let value = notification.userInfo?["value"] as? Double else { return }
        DispatchQueue.main.async { [weak self] in
            self?.values[id] = value
            self?.refreshNow()
        }
    }

    // MARK: - Live states

    private func liveLabel(_ status: @escaping () -> Status?) -> NSTextField {
        let label = secondary("")
        label.font = .systemFont(ofSize: 11.5)
        label.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        liveLabels.append((label, status))
        return label
    }

    private func reading(_ characteristic: String) -> String? {
        values[characteristic].map {
            // A state can be a noun, such as "Motion", which German keeps capitalised
            String(localized: "home_automations.editor.now", defaultValue: "Now \(HomeAutomationWords.nameInSentence(words.value($0, of: characteristic)))", bundle: .macOSBridge)
        }
    }

    private func status(_ condition: HomeAutomation.Condition) -> Status? {
        guard let isTrue = now.isTrue(condition) else { return nil }
        let text: String
        if case .device(let characteristic, _, _) = condition, let reading = reading(characteristic) {
            text = reading
        } else {
            text = isTrue
                ? String(localized: "home_automations.editor.true_now", defaultValue: "True now", bundle: .macOSBridge)
                : String(localized: "home_automations.editor.not_now", defaultValue: "Not true now", bundle: .macOSBridge)
        }
        return Status(text: isTrue ? "✓ \(text)" : text, color: isTrue ? .systemGreen : .secondaryLabelColor)
    }

    // MARK: - In words

    private static let describeHint = String(localized: "describe.hint", defaultValue: "Read on this Mac with Apple Intelligence. Nothing leaves it.", bundle: .macOSBridge)

    private func setupDescription() {
        guard let describeField else { return }
        let undo = TextButton(String(localized: "describe.undo", defaultValue: "Undo", bundle: .macOSBridge)) { [weak self] _ in self?.undoDescription() }
        undo.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [sentenceView, undo])
        row.alignment = .top
        row.spacing = 10
        sentenceRow = row

        addFullWidth(DescribeCard([row, describeField]))
    }

    private func showDescription() {
        guard let session, let describeField else { return }
        describeField.placeholder = draft.isEmpty && session.doubts.isEmpty
            ? String(localized: "describe.placeholder", defaultValue: "Describe an automation…", bundle: .macOSBridge)
            : String(localized: "describe.placeholder.change", defaultValue: "Say what to change, like “only on weekdays”", bundle: .macOSBridge)
        sentenceRow?.isHidden = session.sentence.isEmpty
        sentenceView.show(session.sentence, parts: session.parts, doubts: session.doubts)
        // The same colours as in the sentence
        let sections = Set(session.parts.map(\.section))
        for (header, section) in [(whenHeader, DescribedPart.Section.triggers), (matchHeader, .conditions), (thenHeader, .actions)] {
            header?.dotColor = sections.contains(section) ? section.color : nil
        }
    }

    func describe(_ sentence: String) {
        guard let session, let describeField else { return }
        describing?.cancel()
        describeField.setText(sentence)
        describeField.state = .reading
        describing = Task { @MainActor [weak self, draft] in
            do {
                let contents = try await session.say(sentence, about: draft)
                describeField.setText("")
                self?.change { $0.apply(contents) }
            } catch is CancellationError {
                return
            } catch {
                describeField.showError(error.localizedDescription)
            }
            describeField.state = .idle
            self?.window?.makeFirstResponder(describeField.field)
        }
    }

    /// Back to how it was, with the sentence to say differently.
    private func undoDescription() {
        guard let (before, sentence) = session?.undo() else { return }
        draft = before
        showRows()
        describeField?.setText(sentence)
        window?.makeFirstResponder(describeField?.field)
    }

    private func doubtRows(_ section: DescribedPart.Section) -> [NSView] {
        session?.doubts.filter { $0.section == section }.map { doubt in
            DoubtRow(words.text(doubt), answers: answers(doubt))
        } ?? []
    }

    private func answers(_ doubt: DescribedPart) -> [(title: String, handler: () -> Void)] {
        func take(_ contents: [DescribedPart.Content]) -> () -> Void {
            { [weak self] in
                self?.session?.settle(doubt, isLeftOut: contents.isEmpty && !doubt.isNote)
                self?.change { $0.apply(contents) }
            }
        }
        if doubt.isNote {
            return [(String(localized: "common.ok", defaultValue: "OK", bundle: .macOSBridge), take([]))]
        }
        var answers = doubt.choices.map { (title: $0.label, handler: take($0.contents)) }
        if doubt.doubt == .ambiguous, doubt.choices.count > 1 {
            answers.append((String(localized: "describe.answer.all", defaultValue: "All of them", bundle: .macOSBridge), take(doubt.choices.flatMap(\.contents))))
        }
        if let content = doubt.content { answers.append((words.text([content]), take([content]))) }
        switch doubt.doubt {
        case .guess?, .missing?, .notUnderstood?, .timeMissing?: answers.append((String(localized: "describe.answer.choose", defaultValue: "Choose…", bundle: .macOSBridge), { [weak self] in self?.choose(for: doubt) }))
        default: break
        }
        answers.append((String(localized: "describe.answer.leave_out", defaultValue: "Leave out", bundle: .macOSBridge), take([])))
        return answers
    }

    private func choose(for doubt: DescribedPart) {
        let (use, card): (DeviceFeature.Uses, SettingsCardView) = {
            switch doubt.section {
            case .triggers: return (.trigger, triggersCard)
            case .conditions: return (.condition, conditionsCard)
            case .actions: return (.action, actionsCard)
            }
        }()
        let row = card.rows.first { ($0 as? DoubtRow)?.messageLabel.stringValue == words.text(doubt) } ?? card
        pick(use, from: row) { [weak self] choice in
            self?.session?.settle(doubt)
            self?.add(choice, as: use)
        }
    }

    // MARK: - Choosing

    private func pick(_ use: DeviceFeature.Uses, devicesOnly: Bool = false, from view: NSView, onPick: @escaping (HomeAutomationChoices.Choice) -> Void) {
        let choices = HomeAutomationChoices(use, data: draft.data, words: words, values: values, devicesOnly: devicesOnly)
        HomeAutomationPickerController.show(choices, from: view, onPick: onPick)
    }

    private func device(_ id: String) -> HomeAutomationData.Device? {
        draft.data.devices.first { $0.id == id }
    }

    func trigger(for choice: HomeAutomationChoices.Choice) -> HomeAutomation.Trigger? {
        switch choice {
        case .time: return .time(.init(hour: 7, minute: 0))
        case .sun: return .sun(.sunset, offset: 0)
        case .people: return .people(.firstArrives)
        case .device(let id): return device(id).flatMap(words.firstTrigger)
        case .scene, .devices: return nil
        }
    }

    func condition(for choice: HomeAutomationChoices.Choice) -> HomeAutomation.Condition? {
        switch choice {
        case .time: return .time(after: .sun(.sunset, offset: 0), before: .sun(.sunrise, offset: 0))
        case .people: return .people(.someoneHome)
        case .device(let id): return device(id).flatMap(words.firstCondition)
        case .sun, .scene, .devices: return nil
        }
    }

    func add(_ choice: HomeAutomationChoices.Choice, as use: DeviceFeature.Uses) {
        change { draft in
            switch (use, choice) {
            case (.trigger, _): trigger(for: choice).map { draft.addTrigger($0) }
            case (.condition, _): condition(for: choice).map { draft.addCondition($0) }
            case (_, .scene(let id)): draft.addScene(id)
            case (_, .device(let id)): device(id).map { draft.addDevice($0) }
            case (_, .devices(let ids)): ids.compactMap(device).forEach { draft.addDevice($0) }
            default: break
            }
        }
    }

    private func addRow(_ title: String, _ use: DeviceFeature.Uses, accessories: [NSView] = []) -> EditorRow {
        let add = TextButton("+ \(title)") { [weak self] view in
            self?.pick(use, from: view) { self?.add($0, as: use) }
        }
        return EditorRow([add], accessories: accessories)
    }

    private var addTriggerRow: EditorRow {
        addRow(String(localized: "home_automations.editor.add_trigger", defaultValue: "Add trigger", bundle: .macOSBridge), .trigger)
    }

    private var addConditionRow: EditorRow {
        addRow(String(localized: "home_automations.editor.add_condition", defaultValue: "Add condition", bundle: .macOSBridge), .condition, accessories: [
            secondary(String(localized: "home_automations.editor.repeat", defaultValue: "Repeat", bundle: .macOSBridge)), repeatWord
        ])
    }

    private var addActionRow: EditorRow {
        addRow(String(localized: "home_automations.editor.add_action", defaultValue: "Add action", bundle: .macOSBridge), .action, accessories: [
            secondary(Self.turnOffTitle), turnOffWord
        ])
    }

    // MARK: - Menus

    private func item(_ title: String, isSelected: Bool = false, _ handler: @escaping () -> Void) -> ClosureMenuItem {
        let item = ClosureMenuItem(title: title, handler: handler)
        item.tag = isSelected ? 1 : 0
        return item
    }

    private func word(_ items: [NSMenuItem], label: String) -> WordPopUpButton {
        WordPopUpButton(items, selected: items.first { $0.tag == 1 }, label: label)
    }

    private var matchWord: WordPopUpButton {
        word([
            item(String(localized: "home_automations.editor.match_all", defaultValue: "all of these are true", bundle: .macOSBridge), isSelected: draft.match == .all) { [weak self] in
                self?.change { $0.setMatch(.all) }
            },
            item(String(localized: "home_automations.editor.match_any", defaultValue: "any of these is true", bundle: .macOSBridge), isSelected: draft.match == .any) { [weak self] in
                self?.change { $0.setMatch(.any) }
            }
        ], label: String(localized: "home_automations.editor.only_if", defaultValue: "Only if", bundle: .macOSBridge))
    }

    /// Every day, some days, or only once.
    private var repeatWord: WordPopUpButton {
        let automation = draft.automation
        let days = Set(automation.weekdays)
        func set(_ weekdays: [Int], once: Bool = false) -> () -> Void {
            { [weak self] in self?.change { $0.setRepeat(weekdays: weekdays, once: once) } }
        }
        let presets: [(String, [Int])] = [
            (String(localized: "home_automations.every_day", defaultValue: "Every day", bundle: .macOSBridge), []),
            (HomeAutomationWords.text(weekdays: [2, 3, 4, 5, 6]), [2, 3, 4, 5, 6]),
            (HomeAutomationWords.text(weekdays: [1, 7]), [1, 7])
        ]
        var items: [NSMenuItem] = []
        if automation.hasKeptRepeat {
            let kept = item(String(localized: "home_automations.kept.repeat", defaultValue: "As set in another app", bundle: .macOSBridge), isSelected: true) {}
            items += [kept, .separator()]
        }
        items += presets.map { title, weekdays in
            item(title, isSelected: !automation.hasKeptRepeat && !automation.runsOnce && days == Set(weekdays), set(weekdays))
        }
        items.append(item(
            String(localized: "home_automations.once", defaultValue: "Only once", bundle: .macOSBridge),
            isSelected: !automation.hasKeptRepeat && automation.runsOnce,
            set(automation.weekdays, once: true)
        ))
        // A choice of days that has no name shows as the days themselves
        if !items.contains(where: { $0.tag == 1 }) {
            items.insert(item(HomeAutomationWords.text(weekdays: automation.weekdays), isSelected: true) {}, at: 0)
        }
        items.append(.separator())
        let first = Calendar.current.firstWeekday
        for day in (0..<7).map({ (first - 1 + $0) % 7 + 1 }) {
            let isOn = days.isEmpty || days.contains(day)
            let dayItem = item(Calendar.current.standaloneWeekdaySymbols[day - 1]) { [weak self] in
                let all = days.isEmpty ? Set(1...7) : days
                let chosen = isOn ? all.subtracting([day]) : all.union([day])
                if !chosen.isEmpty { self?.change { $0.setRepeat(weekdays: chosen.sorted(), once: automation.runsOnce) } }
            }
            dayItem.state = isOn ? .on : .off
            items.append(dayItem)
        }
        return word(items, label: String(localized: "home_automations.editor.repeat", defaultValue: "Repeat", bundle: .macOSBridge))
    }

    private static let turnOffTitle = String(localized: "home_automations.editor.turn_off", defaultValue: "Turn off again", bundle: .macOSBridge)

    /// In minutes. Apple's Home app stops at 4 hours, HomeKit doesn't.
    private static let turnOffLengths = [1, 2, 5, 10, 15, 20, 30, 45] + [60, 90] + [2, 3, 4, 5, 6, 8, 10, 12, 18, 24].map { $0 * 60 }
    private static let longestTurnOff = 7 * 24 * 60

    private var turnOffWord: WordPopUpButton {
        let current = draft.automation.turnOffAfter
        let lengths = Set(Self.turnOffLengths.map { $0 * 60 } + (current.map { [$0] } ?? [])).sorted()
        let never = item(String(localized: "home_automations.editor.never", defaultValue: "Never", bundle: .macOSBridge), isSelected: current == nil) { [weak self] in
            self?.change { $0.setTurnOffAfter(nil) }
        }
        let word = word([never, .separator()] + lengths.map { length in
            item(
                String(localized: "home_automations.editor.after_length", defaultValue: "After \(HomeAutomationWords.duration(length))", bundle: .macOSBridge),
                isSelected: length == current
            ) { [weak self] in self?.change { $0.setTurnOffAfter(length) } }
        }, label: Self.turnOffTitle)
        word.addOther { [weak self] view in
            NSPopover.showPicker(from: view) { close in
                LengthPickerController(minutes: max(1, (current ?? 3600) / 60), units: [.minutes, .hours, .days], limit: Self.longestTurnOff) { minutes, _ in
                    close()
                    self?.change { $0.setTurnOffAfter(minutes * 60) }
                }
            }
        }
        return word
    }

    /// A device's options, by feature.
    private func optionItems(_ groups: [HomeAutomationWords.OptionGroup], selected: (characteristic: String, kind: DeviceOption.Kind), current: String, onPick: @escaping (DeviceOption) -> Void) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        for group in groups {
            if let name = group.name { items.append(.sectionHeader(title: name)) }
            items += group.options.map { option in
                item(option.title, isSelected: option.characteristic == selected.characteristic && option.kind == selected.kind) { onPick(option) }
            }
        }
        if !items.contains(where: { $0.tag == 1 }) {
            items.insert(item(current, isSelected: true) {}, at: 0) // set in another app
        }
        return items
    }

    /// Minutes before and after, as many as a menu can take.
    private static let sunOffsets = [15, 30, 45, 60, 120, 180, 240, 360]
    private static let longestSunOffset = 12 * 60

    /// The sun's moments, after other items.
    private func sunWord(after items: [NSMenuItem] = [], selected: (event: HomeAutomation.SunEvent, offset: Int)?, onPick: @escaping (HomeAutomation.SunEvent, Int) -> Void) -> WordPopUpButton {
        var items = items
        for event in [HomeAutomation.SunEvent.sunset, .sunrise] {
            var offsets = Set(Self.sunOffsets.map { -$0 } + [0] + Self.sunOffsets)
            if let selected, selected.event == event { offsets.insert(selected.offset) }
            if !items.isEmpty { items.append(.separator()) }
            items += offsets.sorted().map { offset in
                item(HomeAutomationWords.text(event, offset: offset), isSelected: selected.map { $0 == (event, offset) } ?? false) { onPick(event, offset) }
            }
        }
        let word = word(items, label: Self.timeTitle)
        word.addOther { view in
            let endings: [(event: HomeAutomation.SunEvent, sign: Int, title: String)] = [
                (.sunset, -1, String(localized: "home_automations.editor.before_sunset", defaultValue: "before sunset", bundle: .macOSBridge)),
                (.sunset, 1, String(localized: "home_automations.editor.after_sunset", defaultValue: "after sunset", bundle: .macOSBridge)),
                (.sunrise, -1, String(localized: "home_automations.editor.before_sunrise", defaultValue: "before sunrise", bundle: .macOSBridge)),
                (.sunrise, 1, String(localized: "home_automations.editor.after_sunrise", defaultValue: "after sunrise", bundle: .macOSBridge))
            ]
            let offset = selected.map(\.offset) ?? 0
            NSPopover.showPicker(from: view) { close in
                LengthPickerController(
                    minutes: offset == 0 ? 60 : abs(offset),
                    units: [.minutes, .hours],
                    limit: Self.longestSunOffset,
                    endings: endings.map(\.title),
                    ending: endings.firstIndex { $0.event == selected?.event ?? .sunset && $0.sign == (offset > 0 ? 1 : -1) } ?? 0
                ) { minutes, ending in
                    close()
                    onPick(endings[ending].event, endings[ending].sign * minutes)
                }
            }
        }
        return word
    }

    // MARK: - Trigger rows

    private func triggerRow(_ index: Int) -> EditorRow {
        let trigger = draft.automation.triggers[index]
        let set: (HomeAutomation.Trigger) -> Void = { [weak self] trigger in self?.change { $0.setTrigger(trigger, at: index) } }
        var status: NSTextField?
        let sentence: [NSView]
        switch trigger {
        case .time(let time):
            sentence = [SentenceView.text(Self.timeTitle), TimeWord(time, label: Self.timeTitle) { [weak self] time in
                self?.change(keepsRows: true) { $0.setTrigger(.time(time), at: index) }
            }]
        case .sun(let event, let offset):
            sentence = [sunWord(selected: (event, offset)) { set(.sun($0, offset: $1)) }]
        case .people(let movement):
            sentence = [word(HomeAutomation.Movement.allCases.map { option in
                item(HomeAutomationWords.text(option), isSelected: option == movement) { set(.people(option)) }
            }, label: HomeAutomationWords.text(movement))]
        case .device(let characteristic, let change):
            sentence = deviceWords(characteristic, use: .trigger) { [weak self] id in
                if let trigger = self?.trigger(for: .device(id: id)) { set(trigger) }
            } + changeWords(characteristic, change, at: index, set: set)
            status = liveLabel { [weak self] in self?.reading(characteristic).map { Status(text: $0) } }
        case .kept:
            sentence = [secondary(HomeAutomationWords.keptTrigger)]
        }
        return EditorRow(sentence, status: status, removeLabel: words.text(trigger)) { [weak self] in self?.change { $0.removeTrigger(at: index) } }
    }

    private static let timeTitle = String(localized: "home_automations.pick.time", defaultValue: "Time of day", bundle: .macOSBridge)

    /// The device's name, which opens the list to choose another one.
    private func deviceWords(_ characteristic: String, use: DeviceFeature.Uses, onPick: @escaping (String) -> Void) -> [NSView] {
        let name = (words.find(characteristic)?.device).map(words.name) ?? HomeAutomationWords.missingDevice
        return [WordButton(name) { [weak self] view in
            self?.pick(use, devicesOnly: true, from: view) { if case .device(let id) = $0 { onPick(id) } }
        }]
    }

    private func changeWords(_ characteristic: String, _ change: HomeAutomation.Change, at index: Int, set: @escaping (HomeAutomation.Trigger) -> Void) -> [NSView] {
        guard let device = words.find(characteristic)?.device else { return [] }
        // Typing a number keeps the row, so the numbers are read when needed
        let edges: () -> (Double?, Double?) = { [weak self] in
            guard case .device(_, let change)? = self?.draft.automation.triggers[index] else { return (nil, nil) }
            switch change {
            case .within(let min, let max): return (min, max)
            case .becomes(let value): return (value, nil)
            case .any: return (nil, nil)
            }
        }
        let menu = word(optionItems(
            words.triggerOptions(device),
            selected: (characteristic, words.kind(of: change, characteristic: characteristic)),
            current: words.text(change, of: characteristic)
        ) { [words] in set(words.trigger($0, numbers: [edges().0, edges().1].compactMap { $0 })) }, label: words.name(of: device))

        guard case .within(let min, let max) = change else { return [menu] }
        let keep: (Double?, Double?) -> Void = { [weak self] min, max in
            self?.change(keepsRows: true) { $0.setTrigger(.device(characteristic: characteristic, .within(min: min, max: max)), at: index) }
        }
        var parts: [NSView] = [menu]
        if let min { parts.append(number(min, of: characteristic) { keep($0, edges().1) }) }
        if min != nil, max != nil { parts.append(SentenceView.text("–")) }
        if let max { parts.append(number(max, of: characteristic) { keep(edges().0, $0) }) }
        return parts
    }

    private func number(_ value: Double, of characteristic: String, onChange: @escaping (Double) -> Void) -> NumberWord {
        let found = words.find(characteristic)?.characteristic
        var unit = DeviceFeature.Unit.plain
        if case .number(let known)? = words.feature(characteristic)?.kind { unit = known }
        let range = found.flatMap { found in found.min.flatMap { min in found.max.flatMap { $0 > min ? min...$0 : nil } } }
        return NumberWord(value, unit: unit, range: range, label: words.name(characteristic), onChange: onChange)
    }

    // MARK: - Condition rows

    /// A group takes a row for each of its parts: "Hall light is on", "or …".
    private func conditionRows(_ row: Int) -> [EditorRow] {
        guard let parts = HomeAutomationDraft.parts(draft.conditions[row]) else {
            return [conditionRow(draft.conditions[row], at: .init(row: row), prefix: nil, isLast: true)]
        }
        return parts.enumerated().map { index, part in
            conditionRow(part, at: .init(row: row, part: index), prefix: index == 0 ? nil : joiningWord, isLast: index == parts.count - 1)
        }
    }

    /// What joins the parts of a group: the opposite of what joins the rows.
    private var joiningWord: String {
        (draft.match == .all ? HomeAutomationWords.or : HomeAutomationWords.and).trimmingCharacters(in: .whitespaces)
    }

    private func conditionRow(_ condition: HomeAutomation.Condition, at place: HomeAutomationDraft.Place, prefix: String?, isLast: Bool) -> EditorRow {
        let set: (HomeAutomation.Condition) -> Void = { [weak self] condition in self?.change { $0.setCondition(condition, at: place) } }
        let keep: (HomeAutomation.Condition) -> Void = { [weak self] condition in self?.change(keepsRows: true) { $0.setCondition(condition, at: place) } }
        let sentence: [NSView]
        switch condition {
        case .time(let after, let before):
            sentence = timeWords(after: after, before: before, set: set, keep: keep) { [weak self] in
                guard case .time(let after, let before)? = self?.draft.condition(at: place) else { return (nil, nil) }
                return (after, before)
            }
        case .people(let presence):
            sentence = [word(HomeAutomation.Presence.allCases.map { option in
                item(HomeAutomationWords.text(option), isSelected: option == presence) { set(.people(option)) }
            }, label: HomeAutomationWords.text(presence))]
        case .device(let characteristic, let comparison, let value):
            var parts = deviceWords(characteristic, use: .condition) { [weak self] id in
                if let condition = self?.condition(for: .device(id: id)) { set(condition) }
            }
            if let device = words.find(characteristic)?.device {
                let kind = words.kind(of: comparison, value, characteristic: characteristic)
                parts.append(word(optionItems(
                    words.conditionOptions(device),
                    selected: (characteristic, kind),
                    current: words.text(comparison, value, of: characteristic)
                ) { [weak self, words] option in
                    guard case .device(_, _, let number)? = self?.draft.condition(at: place) else { return }
                    set(words.condition(option, number: number))
                }, label: words.name(of: device)))
                if case .compare = kind {
                    parts.append(number(value, of: characteristic) { keep(.device(characteristic: characteristic, comparison, $0)) })
                }
            }
            sentence = parts
        case .all, .any, .kept: // deeper groups come from other apps
            sentence = [secondary({ if case .kept = condition { HomeAutomationWords.keptCondition } else { words.text(condition) } }())]
        }

        let isLive: Bool = { if case .kept = condition { false } else { true } }()
        let alternative = isLast && isLive ? TextButton("\(joiningWord)…") { [weak self] view in
            self?.pick(.condition, from: view) { choice in
                guard let added = self?.condition(for: choice) else { return }
                self?.change { $0.addAlternative(added, to: place.row) }
            }
        } : nil
        return EditorRow(
            (prefix.map { [secondary($0)] } ?? []) + sentence,
            status: liveLabel { [weak self] in
                guard let self, self.draft.conditions.indices.contains(place.row) else { return nil }
                return self.status(self.draft.condition(at: place))
            },
            accessories: [alternative].compactMap { $0 },
            removeLabel: words.text(condition)
        ) { [weak self] in self?.change { $0.removeCondition(at: place) } }
    }

    /// - Parameter current: both edges as they are by then, since typing a time
    ///   keeps the row.
    private func timeWords(
        after: HomeAutomation.Moment?,
        before: HomeAutomation.Moment?,
        set: @escaping (HomeAutomation.Condition) -> Void,
        keep: @escaping (HomeAutomation.Condition) -> Void,
        current: @escaping () -> (after: HomeAutomation.Moment?, before: HomeAutomation.Moment?)
    ) -> [NSView] {
        let sunset = HomeAutomation.Moment.sun(.sunset, offset: 0), sunrise = HomeAutomation.Moment.sun(.sunrise, offset: 0)
        let evening = HomeAutomation.Moment.clock(.init(hour: 18, minute: 0)), morning = HomeAutomation.Moment.clock(.init(hour: 9, minute: 0))
        let isNight = after == sunset && before == sunrise, isDay = after == sunrise && before == sunset
        let kind = word([
            item(String(localized: "home_automations.time.night", defaultValue: "At night", bundle: .macOSBridge), isSelected: isNight) { set(.time(after: sunset, before: sunrise)) },
            item(String(localized: "home_automations.time.day", defaultValue: "During the day", bundle: .macOSBridge), isSelected: isDay) { set(.time(after: sunrise, before: sunset)) },
            item(String(localized: "home_automations.time.between", defaultValue: "Between", bundle: .macOSBridge), isSelected: !isNight && !isDay && after != nil && before != nil) {
                set(.time(after: isNight || isDay ? morning : current().after ?? morning, before: isNight || isDay ? evening : current().before ?? evening))
            },
            item(String(localized: "home_automations.time.after", defaultValue: "After", bundle: .macOSBridge), isSelected: before == nil) { set(.time(after: current().after ?? evening, before: nil)) },
            item(String(localized: "home_automations.time.before", defaultValue: "Before", bundle: .macOSBridge), isSelected: after == nil) { set(.time(after: nil, before: current().before ?? morning)) }
        ], label: Self.timeTitle)
        guard !isNight && !isDay else { return [kind] }

        var parts: [NSView] = [kind]
        if let after {
            parts += momentWords(after, set: { set(.time(after: $0, before: current().before)) }, keep: { keep(.time(after: $0, before: current().before)) })
        }
        if after != nil, before != nil { parts.append(SentenceView.text("–")) }
        if let before {
            parts += momentWords(before, set: { set(.time(after: current().after, before: $0)) }, keep: { keep(.time(after: current().after, before: $0)) })
        }
        return parts
    }

    /// A clock time, or a moment of the sun.
    private func momentWords(_ moment: HomeAutomation.Moment, set: @escaping (HomeAutomation.Moment) -> Void, keep: @escaping (HomeAutomation.Moment) -> Void) -> [NSView] {
        var sun: (event: HomeAutomation.SunEvent, offset: Int)?
        if case .sun(let event, let offset) = moment { sun = (event, offset) }
        let clock = item(
            String(localized: "home_automations.time.clock", defaultValue: "Time", bundle: .macOSBridge),
            isSelected: sun == nil
        ) { set(.clock(.init(hour: 12, minute: 0))) }
        let kind = sunWord(after: [clock], selected: sun) { set(.sun($0, offset: $1)) }
        guard case .clock(let time) = moment else { return [kind] }
        return [kind, TimeWord(time, label: Self.timeTitle) { keep(.clock($0)) }]
    }

    // MARK: - Action rows

    private func actionRow(_ row: HomeAutomationDraft.ActionRow) -> EditorRow {
        let remove = { [weak self] () -> Void in self?.change { $0.remove(row) } }
        switch row {
        case .scene(let id):
            let scenes = draft.data.scenes.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            var items: [NSMenuItem] = scenes.map { scene in
                item(scene.name, isSelected: scene.id == id) { [weak self] in self?.change { $0.replaceScene(id, with: scene.id) } }
            }
            if !items.contains(where: { $0.tag == 1 }) { items.insert(item(HomeAutomationWords.missingScene, isSelected: true) {}, at: 0) }
            let label = String(localized: "home_automations.editor.scene", defaultValue: "Scene", bundle: .macOSBridge)
            return EditorRow([SentenceView.text(label), word(items, label: label)], removeLabel: label, onRemove: remove)
        case .device(let id, let settings):
            guard let device = device(id) else {
                return EditorRow([secondary(HomeAutomationWords.missingDevice)], removeLabel: HomeAutomationWords.missingDevice, onRemove: remove)
            }
            let name = WordButton(words.name(of: device)) { [weak self] view in
                self?.pick(.action, devicesOnly: true, from: view) { choice in
                    guard case .device(let newId) = choice, newId != id, let new = self?.device(newId) else { return }
                    self?.change { draft in
                        draft.remove(row)
                        draft.addDevice(new)
                    }
                }
            }
            let isSensitive = settings.contains { words.isSensitive(.set(characteristic: $0.characteristic, value: $0.value)) }
            return EditorRow(
                [name] + settings.flatMap { settingWords($0, among: settings) },
                status: isSensitive ? liveLabel {
                    Status(text: String(localized: "home_automations.editor.sensitive", defaultValue: "Happens without asking you", bundle: .macOSBridge), color: .systemOrange)
                } : nil,
                accessories: [settingsMenu(device, settings)].compactMap { $0 },
                removeLabel: words.name(of: device),
                onRemove: remove
            )
        }
    }

    private func settingWords(_ setting: HomeAutomationDraft.Setting, among settings: [HomeAutomationDraft.Setting]) -> [NSView] {
        guard let found = words.find(setting.characteristic), let feature = words.feature(setting.characteristic) else { return [] }
        let name = feature.name.map { [SentenceView.text(HomeAutomationWords.nameInSentence($0))] } ?? []
        let id = setting.characteristic
        switch feature.kind {
        case .states(let states):
            return name + [word(states.map { state in
                item(state.word, isSelected: state.value == setting.value) { [weak self] in self?.change { $0.set(id, to: state.value) } }
            }, label: words.name(id))]
        case .number(let unit):
            let field = number(setting.value, of: id) { [weak self] value in self?.change(keepsRows: true) { $0.set(id, to: value) } }
            guard unit == .percent else { return name + [field] }
            return name + [PercentSlider(setting.value, label: words.name(id), field: field) { [weak self] value in
                self?.change(keepsRows: true) { $0.set(id, to: value) }
            }, field]
        case .color:
            guard found.characteristic.type == CharacteristicTypes.hue,
                  let saturation = found.device.characteristics.first(where: { $0.type == CharacteristicTypes.saturation })?.id else { return [] }
            return name + [ColorWord(hue: setting.value, saturation: settings.first { $0.characteristic == saturation }?.value ?? 100, label: words.name(id)) { [weak self] hue, newSaturation in
                self?.change(keepsRows: true) { draft in
                    draft.set(id, to: hue)
                    draft.set(saturation, to: newSaturation)
                }
            }]
        }
    }

    /// What else can be set on the device, with check marks.
    private func settingsMenu(_ device: HomeAutomationData.Device, _ settings: [HomeAutomationDraft.Setting]) -> NSView? {
        let features = words.features(of: device, for: .action).filter { $0.characteristic.type != CharacteristicTypes.saturation }
        guard features.count > 1 else { return nil }
        let set = Set(settings.map(\.characteristic))
        let saturation = device.characteristics.first { $0.type == CharacteristicTypes.saturation }?.id
        let items = features.map { characteristic, feature -> NSMenuItem in
            let isSet = set.contains(characteristic.id)
            let partner = characteristic.type == CharacteristicTypes.hue ? saturation : nil
            let menuItem = item(feature.name ?? String(localized: "home_automations.feature.power", defaultValue: "On or off", bundle: .macOSBridge)) { [weak self] in
                self?.change { draft in
                    if isSet {
                        draft.unset([characteristic.id] + [partner].compactMap { $0 })
                    } else {
                        draft.set(characteristic.id, to: HomeAutomationDraft.firstValue(characteristic, feature))
                        partner.map { draft.set($0, to: 100) }
                    }
                }
            }
            menuItem.state = isSet ? .on : .off
            menuItem.isEnabled = !isSet || set.subtracting([saturation].compactMap { $0 }).count > 1
            return menuItem
        }
        return MoreButton(items, label: String(localized: "home_automations.editor.more_settings", defaultValue: "What to set", bundle: .macOSBridge))
    }

    // MARK: - Name

    func controlTextDidChange(_ obj: Notification) {
        change(keepsRows: true) { $0.setName(nameField.stringValue) }
    }

    // MARK: - Buttons

    /// A number that is still being typed counts.
    private func finishTyping() {
        window?.makeFirstResponder(nil)
    }

    @objc private func cancelTapped() {
        closeSheet(.cancel)
    }

    @objc private func tryActions() {
        finishTyping()
        HomeAutomationTest.run(draft.edited.actions, words: words, client: client, over: window) { [weak self] in self?.showError($0) }
    }

    @objc func saveTapped() {
        finishTyping()
        guard draft.missing == nil else { return }
        guard draft.hasChanges else { return closeSheet(.OK) }
        saveButton.isEnabled = false
        client.save(draft.change) { [weak self] error in
            guard let self else { return }
            self.saveButton.isEnabled = true
            guard error == nil else { return self.showError(error) }
            self.onSave?()
            self.closeSheet(.OK)
        }
    }

    private func showError(_ error: String?) {
        guard let error, let window else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "home_automations.error.title", defaultValue: "That didn't work", bundle: .macOSBridge)
        alert.informativeText = error
        alert.beginSheetModal(for: window)
    }
}

// MARK: - Views

private final class EditorDocumentView: NSView {
    override var isFlipped: Bool { true }
}

private final class DotView: NSView {

    var color: NSColor? {
        didSet { needsDisplay = true }
    }

    override var intrinsicContentSize: NSSize { NSSize(width: 9, height: 9) }

    override func draw(_ dirtyRect: NSRect) {
        color?.setFill()
        NSBezierPath(ovalIn: bounds).fill()
    }
}

/// Section title with something after it: "When any of these happens".
private final class EditorHeader: NSView {

    private let row: NSStackView
    private let dot = DotView()

    /// The colour that the words of this section have in the sentence.
    var dotColor: NSColor? {
        didSet {
            dot.color = dotColor
            dot.isHidden = dotColor == nil
        }
    }

    var detail: NSView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let detail { row.addArrangedSubview(detail) }
        }
    }

    init(_ title: String, detail: NSView? = nil) {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13, weight: .bold)
        row = NSStackView(views: [dot, label])
        super.init(frame: .zero)
        dot.isHidden = true
        row.spacing = 5
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsStyle.cardInset),
            row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -SettingsStyle.cardInset),
            row.heightAnchor.constraint(equalToConstant: 20)
        ])
        defer { self.detail = detail }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// A sentence, how it stands right now, and a button to remove it.
final class EditorRow: NSView {

    private(set) var removeButton: NSButton?
    private var onRemove: (() -> Void)?

    init(_ sentence: [NSView], status: NSTextField? = nil, accessories: [NSView] = [], removeLabel: String = "", onRemove: (() -> Void)? = nil) {
        self.onRemove = onRemove
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        var trailing: [NSView] = (status.map { [$0] } ?? []) + accessories
        if onRemove != nil {
            let button = NSButton(title: "", target: self, action: #selector(removeTapped))
            button.image = PhosphorIcon.regular("x-circle")
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyUpOrDown
            button.isBordered = false
            button.contentTintColor = .secondaryLabelColor
            button.toolTip = String(localized: "common.delete", defaultValue: "Delete", bundle: .macOSBridge)
            button.setAccessibilityLabel(String(localized: "home_automations.editor.remove", defaultValue: "Remove \(removeLabel)", bundle: .macOSBridge))
            button.widthAnchor.constraint(equalToConstant: 18).isActive = true
            button.heightAnchor.constraint(equalToConstant: 18).isActive = true
            removeButton = button
            trailing.append(button)
        }

        let sentenceView = SentenceView(sentence)
        let controls = SettingsRow.controls(trailing)
        for view in [sentenceView, controls] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let inset = SettingsStyle.cardInset
        NSLayoutConstraint.activate([
            sentenceView.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            sentenceView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            sentenceView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            controls.leadingAnchor.constraint(equalTo: sentenceView.trailingAnchor, constant: 10),
            controls.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            controls.centerYAnchor.constraint(equalTo: sentenceView.topAnchor, constant: 11)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func removeTapped() {
        onRemove?()
    }
}

/// Moves together with the number next to it.
private final class PercentSlider: NSSlider {

    private weak var number: NumberWord?
    private let onChange: (Double) -> Void

    init(_ value: Double, label: String, field: NumberWord, onChange: @escaping (Double) -> Void) {
        number = field
        self.onChange = onChange
        super.init(frame: .zero)
        minValue = 0
        maxValue = 100
        doubleValue = value
        controlSize = .small
        setAccessibilityLabel(label)
        widthAnchor.constraint(equalToConstant: 100).isActive = true
        target = self
        action = #selector(moved)
        field.onShow = { [weak self] in self?.doubleValue = $0 }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func moved() {
        let value = doubleValue.rounded()
        number?.show(value)
        onChange(value)
    }
}

/// A small button with a menu of check marks.
private final class MoreButton: NSPopUpButton {

    init(_ items: [NSMenuItem], label: String) {
        super.init(frame: .zero, pullsDown: true)
        isBordered = false
        let menu = NSMenu()
        menu.autoenablesItems = false
        let face = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        let icon = PhosphorIcon.regular("sliders-horizontal")?.copy() as? NSImage // the original is shared
        icon?.size = NSSize(width: 16, height: 16)
        face.image = icon
        menu.addItem(face)
        items.forEach(menu.addItem)
        self.menu = menu
        (cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        imagePosition = .imageOnly
        toolTip = label
        setAccessibilityLabel(label)
        widthAnchor.constraint(equalToConstant: 22).isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
