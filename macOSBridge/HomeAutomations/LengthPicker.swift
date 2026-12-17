//
//  LengthPicker.swift
//  macOSBridge
//
//  Popover that asks for a length of time a menu doesn't have
//

import AppKit

extension NSPopover {

    /// Shows it at a view until something is picked or clicked elsewhere.
    static func showPicker(from view: NSView, _ makeController: (_ close: @escaping () -> Void) -> NSViewController) {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = makeController { [weak popover] in popover?.close() }
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .maxY)
    }
}

/// "16 hours", or "3 hours before sunset".
final class LengthPickerController: NSViewController, NSTextFieldDelegate {

    enum Unit: Int {
        case minutes = 1, hours = 60, days = 1440

        var title: String {
            switch self {
            case .minutes: return String(localized: "home_automations.unit.minutes", defaultValue: "minutes", bundle: .macOSBridge)
            case .hours: return String(localized: "home_automations.unit.hours", defaultValue: "hours", bundle: .macOSBridge)
            case .days: return String(localized: "home_automations.unit.days", defaultValue: "days", bundle: .macOSBridge)
            }
        }
    }

    private static let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2)).grouping(.never)

    let field = NSTextField()
    let unitPopUp = NSPopUpButton()
    let endingPopUp = NSPopUpButton()
    private(set) var setButton: NSButton!

    private let units: [Unit]
    private let limit: Int
    private let onPick: (_ minutes: Int, _ ending: Int) -> Void

    /// - Parameters:
    ///   - minutes: what to start with.
    ///   - units: from short to long.
    ///   - limit: the longest, in minutes.
    ///   - endings: what can follow the length, such as "before sunset".
    init(minutes: Int, units: [Unit], limit: Int, endings: [String] = [], ending: Int = 0, onPick: @escaping (_ minutes: Int, _ ending: Int) -> Void) {
        self.units = units
        self.limit = limit
        self.onPick = onPick
        super.init(nibName: nil, bundle: nil)

        let unit = units.lastIndex { minutes % $0.rawValue == 0 } ?? 0
        field.stringValue = (Double(minutes) / Double(units[unit].rawValue)).formatted(Self.format)
        unitPopUp.addItems(withTitles: units.map(\.title))
        unitPopUp.selectItem(at: unit)
        endingPopUp.addItems(withTitles: endings)
        endingPopUp.selectItem(at: ending)
        endingPopUp.isHidden = endings.isEmpty
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        field.alignment = .right
        field.bezelStyle = .roundedBezel
        field.delegate = self
        field.setAccessibilityLabel(String(localized: "home_automations.editor.length", defaultValue: "Length", bundle: .macOSBridge))
        field.widthAnchor.constraint(equalToConstant: 52).isActive = true
        unitPopUp.target = self
        unitPopUp.action = #selector(unitChanged)
        setButton = NSButton(title: String(localized: "home_automations.editor.set_length", defaultValue: "Set", bundle: .macOSBridge), target: self, action: #selector(setTapped))
        setButton.keyEquivalent = "\r"

        let limitLabel = NSTextField(labelWithString: String(
            localized: "home_automations.editor.up_to",
            defaultValue: "Up to \(HomeAutomationWords.duration(limit * 60))",
            bundle: .macOSBridge
        ))
        limitLabel.font = .systemFont(ofSize: 11)
        limitLabel.textColor = .secondaryLabelColor

        let row = NSStackView(views: [field, unitPopUp, endingPopUp, setButton])
        let content = NSView()
        for view in [row, limitLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            row.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            limitLabel.topAnchor.constraint(equalTo: row.bottomAnchor, constant: 8),
            limitLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            limitLabel.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12)
        ])
        view = content
        refresh()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(field)
    }

    /// Nil for anything that can't be set.
    private var minutes: Int? {
        guard let number = try? Double(field.stringValue, format: Self.format) else { return nil }
        let minutes = (number * Double(units[unitPopUp.indexOfSelectedItem].rawValue)).rounded()
        return (1...Double(limit)).contains(minutes) ? Int(minutes) : nil
    }

    private func refresh() {
        setButton.isEnabled = minutes != nil
    }

    func controlTextDidChange(_ obj: Notification) { refresh() }

    @objc private func unitChanged() { refresh() }

    @objc private func setTapped() {
        guard let minutes else { return }
        onPick(minutes, max(0, endingPopUp.indexOfSelectedItem))
    }

    /// Return sets the length, also while it's being typed.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
        setTapped()
        return true
    }
}
