//
//  SettingsSheet.swift
//  macOSBridge
//
//  Shows a settings pane as a sheet, with its title and buttons inside
//

import AppKit

extension SettingsPane {

    /// The pane's own title; a sheet has no title bar to show one.
    func addSheetTitle(_ title: String) {
        let label = createLabel(title)
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        stackView.addArrangedSubview(label)
    }

    /// Never taller than the screen: a pane with a list that can shrink keeps
    /// its buttons in view.
    func makeSheet(title: String, width: CGFloat, isResizable: Bool = false) -> NSWindow {
        let sheet = NSWindow(
            contentRect: .zero,
            styleMask: isResizable ? [.titled, .resizable] : [.titled],
            backing: .buffered,
            defer: true
        )
        sheet.isReleasedWhenClosed = false
        sheet.title = title

        let content = NSView()
        translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(self)
        let inset = SettingsStyle.paneInset
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: width - 2 * inset),
            topAnchor.constraint(equalTo: content.topAnchor, constant: inset),
            leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: inset),
            trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -inset),
            bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -inset)
        ])
        sheet.contentView = content

        let height = content.fittingSize.height
        let available = (NSScreen.main?.visibleFrame.height ?? height) - 2 * inset
        sheet.setContentSize(NSSize(width: width, height: min(height, available)))
        return sheet
    }

    func closeSheet(_ response: NSApplication.ModalResponse) {
        guard let sheet = window else { return }
        sheet.sheetParent?.endSheet(sheet, returnCode: response)
    }

    /// Puts a button at the left edge of the row that addButtons made.
    func addLeadingButton(_ button: NSButton, to buttons: NSView) {
        button.translatesAutoresizingMaskIntoConstraints = false
        buttons.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: buttons.leadingAnchor),
            button.centerYAnchor.constraint(equalTo: buttons.centerYAnchor)
        ])
    }
}
