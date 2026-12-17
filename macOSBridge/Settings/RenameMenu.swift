//
//  RenameMenu.swift
//  macOSBridge
//
//  Context menu items that give a device or camera the user's own name
//

import AppKit

enum RenameMenu {

    /// "Rename...", and "Use original name" once it has been renamed.
    static func items(itemId: String, shownName: String, in window: NSWindow?, onChange: @escaping () -> Void) -> [NSMenuItem] {
        let rename = ClosureMenuItem(
            title: String(localized: "settings.accessories.rename", defaultValue: "Rename...", bundle: .macOSBridge)
        ) {
            askForName(itemId: itemId, shownName: shownName, in: window, onChange: onChange)
        }
        guard PreferencesManager.shared.customName(for: itemId) != nil else { return [rename] }

        let reset = ClosureMenuItem(
            title: String(localized: "settings.accessories.use_original_name", defaultValue: "Use original name", bundle: .macOSBridge)
        ) {
            PreferencesManager.shared.setCustomName(nil, for: itemId)
            onChange()
        }
        return [rename, reset]
    }

    private static func askForName(itemId: String, shownName: String, in window: NSWindow?, onChange: @escaping () -> Void) {
        guard let window else { return }
        let field = NSTextField(string: shownName)
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)

        let alert = NSAlert()
        alert.messageText = String(localized: "settings.accessories.rename_title", defaultValue: "Rename in Itsyhome", bundle: .macOSBridge)
        alert.informativeText = String(localized: "settings.accessories.rename_message", defaultValue: "Only Itsyhome shows this name. Webhooks and links keep using the original one.", bundle: .macOSBridge)
        alert.addButton(withTitle: String(localized: "common.save", defaultValue: "Save", bundle: .macOSBridge))
        alert.addButton(withTitle: String(localized: "common.cancel", defaultValue: "Cancel", bundle: .macOSBridge))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn, field.stringValue != shownName else { return }
            PreferencesManager.shared.setCustomName(field.stringValue, for: itemId)
            onChange()
        }
    }
}

/// A menu item that runs a closure.
final class ClosureMenuItem: NSMenuItem {

    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func run() {
        handler()
    }
}
