//
//  SettingsContentViewController.swift
//  macOSBridge
//
//  Shows the selected settings pane, and keeps the ones already opened
//

import AppKit
import Combine

final class SettingsContentViewController: NSViewController {

    private(set) var section: SettingsSection?

    private let scrollView = NSScrollView()
    private var panes: [SettingsSection: NSView] = [:]
    private var menuData: MenuData?

    override func loadView() {
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.frame = NSRect(x: 0, y: 0, width: SettingsStyle.contentWidth, height: 600)
        view = scrollView
    }

    // MARK: - Data

    func configure(with data: MenuData) {
        menuData = data
        for pane in panes.values {
            (pane as? HomeDataPane)?.configure(with: data)
        }
    }

    /// The other panes wait for the next open, so nothing being typed is lost.
    func updateAccessories(with data: MenuData) {
        menuData = data
        (panes[.accessories] as? HomeDataPane)?.configure(with: data)
    }

    // MARK: - Showing panes

    func show(_ section: SettingsSection) {
        self.section = section
        let pane = pane(for: section)

        let document = PaneDocumentView()
        document.translatesAutoresizingMaskIntoConstraints = false
        pane.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(pane)

        let inset = SettingsStyle.paneInset
        NSLayoutConstraint.activate([
            pane.topAnchor.constraint(equalTo: document.topAnchor, constant: SettingsStyle.paneTopInset),
            pane.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: inset),
            pane.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -inset),
            pane.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -inset)
        ])

        scrollView.documentView = document
        document.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor).isActive = true
        document.scroll(NSPoint(x: 0, y: -scrollView.contentInsets.top))
    }

    /// Rebuilds what the Pro purchase unlocks, with the open pane in place.
    func reloadProPanes() {
        for section in panes.keys where section.isProFeature {
            panes[section] = nil
        }
        if let section, section.isProFeature {
            show(section)
        }
    }

    private func pane(for section: SettingsSection) -> NSView {
        if let pane = panes[section] { return pane }
        let pane = makePane(for: section)
        if let menuData {
            (pane as? HomeDataPane)?.configure(with: menuData)
        }
        panes[section] = pane
        return pane
    }

    private func makePane(for section: SettingsSection) -> NSView {
        switch section {
        case .general: return GeneralSection()
        case .homeAssistant: return HomeAssistantSection()
        case .accessories: return AccessoriesSettingsView()
        case .cameras: return CamerasSection()
        case .networks: return NetworksSection()
        case .menu: return MenuSection()
        case .deeplinks: return DeeplinksSection()
        case .webhooks: return WebhooksSection()
        case .homeAutomations: return HomeAutomationsSection()
        case .sensors: return SensorsSection()
        case .itsyhomeIOS: return ItsyhomeIOSSection()
        case .itsytv: return ItsytvSection()
        case .about: return AboutSection()
        }
    }
}

/// Lays a pane out from the top.
private final class PaneDocumentView: NSView {
    override var isFlipped: Bool { true }
}
