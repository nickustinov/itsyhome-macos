//
//  SettingsSplitViewController.swift
//  macOSBridge
//
//  Sidebar and pane of the settings window, and the way between sections
//

import AppKit
import Combine

final class SettingsSplitViewController: NSSplitViewController {

    /// Called after every move to another section.
    var onNavigate: ((SettingsNavigationHistory) -> Void)?

    private(set) var history = SettingsNavigationHistory(current: .general)

    private let sidebar = SettingsSidebarViewController()
    private let content = SettingsContentViewController()
    private var cancellables = Set<AnyCancellable>()

    var shownSection: SettingsSection? { content.section }
    var selectedSidebarSection: SettingsSection? { sidebar.selectedSection }

    override func viewDidLoad() {
        super.viewDidLoad()

        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.canCollapse = false
        sidebarItem.minimumThickness = SettingsStyle.sidebarWidth
        sidebarItem.maximumThickness = SettingsStyle.sidebarWidth
        addSplitViewItem(sidebarItem)

        let contentItem = NSSplitViewItem(viewController: content)
        // Fixed, so a pane with wide content can't stretch the window
        contentItem.minimumThickness = SettingsStyle.contentWidth
        contentItem.maximumThickness = SettingsStyle.contentWidth
        contentItem.titlebarSeparatorStyle = .none
        addSplitViewItem(contentItem)

        sidebar.onSelect = { [weak self] in self?.open($0) }
        showCurrentSection()

        // Panes of Pro features look different once Pro is bought
        ProManager.shared.$isPro
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.sidebar.reload()
                self?.content.reloadProPanes()
            }
            .store(in: &cancellables)
    }

    /// The sidebar has a fixed width, so its edge can't be dragged.
    override func splitView(_ splitView: NSSplitView, effectiveRect proposedEffectiveRect: NSRect, forDrawnRect drawnRect: NSRect, ofDividerAt dividerIndex: Int) -> NSRect {
        .zero
    }

    // MARK: - Data

    func configure(with data: MenuData) {
        content.configure(with: data)
    }

    func updateAccessories(with data: MenuData) {
        content.updateAccessories(with: data)
    }

    // MARK: - Navigation

    func open(_ section: SettingsSection) {
        navigate { $0.visit(section) }
    }

    func goBack() {
        navigate { $0.goBack() }
    }

    func goForward() {
        navigate { $0.goForward() }
    }

    private func navigate(_ step: (inout SettingsNavigationHistory) -> Void) {
        let previous = history.current
        step(&history)
        guard history.current != previous else { return }
        showCurrentSection()
        onNavigate?(history)
    }

    private func showCurrentSection() {
        content.show(history.current)
        sidebar.select(history.current)
    }
}
