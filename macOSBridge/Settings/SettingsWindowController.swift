//
//  SettingsWindowController.swift
//  macOSBridge
//
//  Settings window: the split view, with the section's title and the back and
//  forward buttons in the toolbar
//

import AppKit

class SettingsWindowController: NSWindowController, NSToolbarDelegate {

    static let shared = SettingsWindowController()

    private static let defaultSize = NSSize(width: SettingsStyle.sidebarWidth + SettingsStyle.contentWidth, height: 640)
    private static let navigationItem = NSToolbarItem.Identifier("SettingsNavigation")

    private let splitViewController = SettingsSplitViewController()
    private var navigationButtons: NSToolbarItemGroup?
    private var promptTracker = SystemPromptTracker(ownBundleId: Bundle.main.bundleIdentifier)

    /// For changing Apple Home's groups.
    weak var homeKitBridge: Mac2iOS?

    private init() {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        window.contentViewController = splitViewController

        let toolbar = NSToolbar(identifier: "SettingsToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbarStyle = .unified
        window.toolbar = toolbar

        // Vertically resizable only (fixed width)
        window.setContentSize(Self.defaultSize)
        window.contentMinSize = NSSize(width: Self.defaultSize.width, height: 350)
        window.contentMaxSize = NSSize(width: Self.defaultSize.width, height: CGFloat.greatestFiniteMagnitude)

        splitViewController.onNavigate = { [weak self] in self?.updateToolbar(for: $0) }
        updateToolbar(for: splitViewController.history)

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(appActivated(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with data: MenuData) {
        splitViewController.configure(with: data)
    }

    /// Home settings follow the home while the window is open.
    func updateAccessories(with data: MenuData) {
        guard window?.isVisible == true else { return }
        splitViewController.updateAccessories(with: data)
    }

    override func showWindow(_ sender: Any?) {
        window?.center()
        bringToFront()
    }

    private func bringToFront() {
        window?.orderFrontRegardless()
        window?.makeKey()
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func appActivated(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if promptTracker.appActivated(app?.bundleIdentifier), window?.isVisible == true {
            bringToFront()
        }
    }

    func open(_ section: SettingsSection) {
        splitViewController.open(section)
    }

    // MARK: - Toolbar

    private func updateToolbar(for history: SettingsNavigationHistory) {
        window?.title = history.current.title
        navigationButtons?.subitems[0].isEnabled = history.canGoBack
        navigationButtons?.subitems[1].isEnabled = history.canGoForward
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.sidebarTrackingSeparator, Self.navigationItem]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard itemIdentifier == Self.navigationItem else { return nil }

        let labels = [
            String(localized: "common.back", defaultValue: "Back", bundle: .macOSBridge),
            String(localized: "common.forward", defaultValue: "Forward", bundle: .macOSBridge)
        ]
        let images = zip(["chevron.left", "chevron.right"], labels).compactMap {
            NSImage(systemSymbolName: $0, accessibilityDescription: $1)
        }
        let group = NSToolbarItemGroup(
            itemIdentifier: itemIdentifier,
            images: images,
            selectionMode: .momentary,
            labels: ["", ""], // never shown, but they'd widen the buttons
            target: self,
            action: #selector(navigate(_:))
        )
        group.isNavigational = true
        // Enabled by updateToolbar, not by AppKit's validation
        group.autovalidates = false
        for (item, label) in zip(group.subitems, labels) {
            item.autovalidates = false
            item.toolTip = label
        }
        navigationButtons = group
        return group
    }

    @objc private func navigate(_ sender: NSToolbarItemGroup) {
        if sender.selectedIndex == 0 {
            splitViewController.goBack()
        } else {
            splitViewController.goForward()
        }
    }
}
