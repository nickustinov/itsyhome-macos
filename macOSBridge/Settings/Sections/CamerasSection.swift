//
//  CamerasSection.swift
//  macOSBridge
//
//  Cameras settings section with ordering, visibility, and overlay accessories
//

import AppKit

extension NSPasteboard.PasteboardType {
    static let cameraItem = NSPasteboard.PasteboardType("com.itsyhome.cameraItem")
}

class CamerasSection: SettingsPane, HomeDataPane {

    private let cameraSwitch = NSSwitch()
    private let gridColumnsPopup = SettingsPopUpButton()
    private let liveSwitch = NSSwitch()
    private let snapshotIntervalPopup = SettingsPopUpButton()
    private let namePositionPopup = SettingsPopUpButton()
    private let doorbellSwitch = NSSwitch()
    private let doorbellSoundSwitch = NSSwitch()
    private let autoClosePopup = SettingsPopUpButton()

    /// In seconds; nil = never.
    private static let autoCloseDelays: [Int?] = [nil, 30, 60, 120, 300]

    // Camera list
    private var camerasHeader: NSView!
    private let camerasContainer = SimpleHeightContainer()
    let camerasTableView = NSTableView()
    private var noCamerasCard: SettingsCardView!
    private var gridCard: SettingsCardView!
    private var popupCard: SettingsCardView!

    private var homeData: MenuData?
    /// With the user's own names.
    private var menuData: MenuData? {
        homeData?.renaming(PreferencesManager.shared.customNames)
    }
    private(set) var cameras: [CameraData] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupContent()
        loadPreferences()
        updateEnabledControls()
        reloadCameras()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with data: MenuData) {
        homeData = data
        reloadCameras()
    }

    // MARK: - Content

    private func setupContent() {
        addProBannerIfNeeded()

        addCard([
            mainSwitchRow(
                for: .cameras,
                title: String(localized: "settings.cameras.show_in_menu_bar", defaultValue: "Show cameras in menu bar", bundle: .macOSBridge),
                subtitle: String(localized: "settings.cameras.show_in_menu_bar_description", defaultValue: "Display a camera icon in the menu bar to quickly view live camera feeds.", bundle: .macOSBridge),
                control: cameraSwitch,
                action: #selector(cameraSwitchChanged)
            )
        ])
        addCameraList()
        addGridCard()
        addPopupCard()
    }

    /// Columns, live video, snapshot interval, names
    private func addGridCard() {
        gridColumnsPopup.addItems(withTitles: [
            String(localized: "settings.cameras.grid_columns_1", defaultValue: "1 column", bundle: .macOSBridge),
            String(localized: "settings.cameras.grid_columns_2", defaultValue: "2 columns", bundle: .macOSBridge),
            String(localized: "settings.cameras.grid_columns_3", defaultValue: "3 columns", bundle: .macOSBridge)
        ])
        // One title per CameraSnapshotInterval.options value, in its order
        snapshotIntervalPopup.addItems(withTitles: [
            String(localized: "settings.cameras.snapshot_interval_5s", defaultValue: "5 seconds", bundle: .macOSBridge),
            String(localized: "settings.cameras.snapshot_interval_10s", defaultValue: "10 seconds", bundle: .macOSBridge),
            String(localized: "settings.cameras.delay_30s", defaultValue: "30 seconds", bundle: .macOSBridge),
            String(localized: "settings.cameras.delay_1m", defaultValue: "1 minute", bundle: .macOSBridge)
        ])
        namePositionPopup.addItems(withTitles: CameraNamePosition.allCases.map(Self.title(for:)))

        var rows = [
            popUpRow(
                String(localized: "settings.cameras.grid_columns", defaultValue: "Grid columns", bundle: .macOSBridge),
                subtitle: String(localized: "settings.cameras.grid_columns_description", defaultValue: "How many cameras sit side by side in the panel. A camera's arrows button makes it full width.", bundle: .macOSBridge),
                control: gridColumnsPopup,
                action: #selector(gridColumnsChanged)
            )
        ]
        // Live tiles are HomeKit-only – Home Assistant streams are negotiated
        // per view (WebRTC/HLS) and stay snapshot-based in the grid, so the
        // switch would be meaningless there.
        if PlatformManager.shared.selectedPlatform == .homeKit {
            rows.append(switchRow(
                String(localized: "settings.cameras.grid_live", defaultValue: "Live video in grid", bundle: .macOSBridge),
                subtitle: String(localized: "settings.cameras.grid_live_description", defaultValue: "Stream every HomeKit camera live in the grid. When off, tiles show periodic snapshots.", bundle: .macOSBridge),
                control: liveSwitch,
                action: #selector(liveSwitchChanged)
            ))
        }
        rows.append(popUpRow(
            String(localized: "settings.cameras.snapshot_interval", defaultValue: "Snapshot interval", bundle: .macOSBridge),
            subtitle: String(localized: "settings.cameras.snapshot_interval_description", defaultValue: "How often cameras that aren't live refresh while the panel is open.", bundle: .macOSBridge),
            control: snapshotIntervalPopup,
            action: #selector(snapshotIntervalChanged)
        ))
        rows.append(popUpRow(
            String(localized: "settings.cameras.name_position", defaultValue: "Camera names", bundle: .macOSBridge),
            subtitle: String(localized: "settings.cameras.name_position_description", defaultValue: "Where each camera's name shows on its tile. Move or hide it if it covers the camera's own timestamp.", bundle: .macOSBridge),
            control: namePositionPopup,
            action: #selector(namePositionChanged)
        ))
        gridCard = addCard(rows)
    }

    /// Cameras that open by themselves: on a ring, or on motion
    private func addPopupCard() {
        // One title per autoCloseDelays value, in its order
        autoClosePopup.addItems(withTitles: [
            String(localized: "settings.cameras.auto_close_never", defaultValue: "Never", bundle: .macOSBridge),
            String(localized: "settings.cameras.delay_30s", defaultValue: "30 seconds", bundle: .macOSBridge),
            String(localized: "settings.cameras.delay_1m", defaultValue: "1 minute", bundle: .macOSBridge),
            String(localized: "settings.cameras.delay_2m", defaultValue: "2 minutes", bundle: .macOSBridge),
            String(localized: "settings.cameras.delay_5m", defaultValue: "5 minutes", bundle: .macOSBridge)
        ])
        popupCard = addCard([
            switchRow(
                String(localized: "settings.cameras.doorbell_on_ring", defaultValue: "Show doorbell camera on ring", bundle: .macOSBridge),
                subtitle: String(localized: "settings.cameras.doorbell_on_ring_description", defaultValue: "Automatically display the camera feed when a doorbell rings.", bundle: .macOSBridge),
                control: doorbellSwitch,
                action: #selector(doorbellSwitchChanged)
            ),
            switchRow(
                String(localized: "settings.cameras.doorbell_sound", defaultValue: "Play doorbell sound", bundle: .macOSBridge),
                subtitle: String(localized: "settings.cameras.doorbell_sound_description", defaultValue: "Play a chime sound when a doorbell rings.", bundle: .macOSBridge),
                control: doorbellSoundSwitch,
                action: #selector(doorbellSoundSwitchChanged)
            ),
            popUpRow(
                String(localized: "settings.cameras.auto_close_camera_popup", defaultValue: "Auto-close camera popup", bundle: .macOSBridge),
                subtitle: String(localized: "settings.cameras.auto_close_camera_popup_description", defaultValue: "Automatically close the camera popup after it opens.", bundle: .macOSBridge),
                control: autoClosePopup,
                action: #selector(autoCloseChanged)
            )
        ])
    }

    private func addCameraList() {
        camerasHeader = addHeader(String(localized: "settings.cameras.your_cameras", defaultValue: "Your cameras", bundle: .macOSBridge))

        camerasTableView.delegate = self
        camerasTableView.dataSource = self
        camerasTableView.headerView = nil
        camerasTableView.intercellSpacing = .zero
        camerasTableView.backgroundColor = .clear
        camerasTableView.selectionHighlightStyle = .none
        camerasTableView.style = .plain
        camerasTableView.gridStyleMask = []
        camerasTableView.registerForDraggedTypes([.cameraItem])
        camerasTableView.draggingDestinationFeedbackStyle = .gap
        camerasTableView.allowsMultipleSelection = false
        camerasTableView.usesAutomaticRowHeights = false
        camerasTableView.focusRingType = .none

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = .autoresizingMask
        camerasTableView.addTableColumn(column)
        camerasTableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle

        let contextMenu = NSMenu()
        contextMenu.delegate = self
        camerasTableView.menu = contextMenu

        camerasTableView.translatesAutoresizingMaskIntoConstraints = false
        camerasContainer.addSubview(camerasTableView)
        NSLayoutConstraint.activate([
            camerasTableView.topAnchor.constraint(equalTo: camerasContainer.topAnchor),
            camerasTableView.leadingAnchor.constraint(equalTo: camerasContainer.leadingAnchor),
            camerasTableView.trailingAnchor.constraint(equalTo: camerasContainer.trailingAnchor),
            camerasTableView.bottomAnchor.constraint(equalTo: camerasContainer.bottomAnchor)
        ])
        addFullWidth(camerasContainer)

        noCamerasCard = addCard([
            noteRow(String(localized: "settings.cameras.no_cameras", defaultValue: "No cameras found in this home.", bundle: .macOSBridge))
        ])
    }

    // MARK: - State

    private func loadPreferences() {
        let preferences = PreferencesManager.shared
        cameraSwitch.state = preferences.camerasEnabled ? .on : .off
        gridColumnsPopup.selectItem(at: preferences.cameraGridColumns - 1)
        liveSwitch.state = preferences.cameraGridLive ? .on : .off
        if let index = CameraSnapshotInterval.options.firstIndex(of: preferences.cameraSnapshotInterval) {
            snapshotIntervalPopup.selectItem(at: index)
        }
        if let index = CameraNamePosition.allCases.firstIndex(of: preferences.cameraNamePosition) {
            namePositionPopup.selectItem(at: index)
        }
        doorbellSwitch.state = preferences.doorbellNotifications ? .on : .off
        doorbellSoundSwitch.state = preferences.doorbellSound ? .on : .off
        if let index = Self.autoCloseDelays.firstIndex(of: preferences.cameraAutoCloseDelay) {
            autoClosePopup.selectItem(at: index)
        }
    }

    /// Whether what's below the switch can be used.
    var isActive: Bool {
        ProStatusCache.shared.isPro && PreferencesManager.shared.camerasEnabled
    }

    private func updateEnabledControls() {
        let preferences = PreferencesManager.shared

        cameraSwitch.isEnabled = ProStatusCache.shared.isPro
        for control in [gridColumnsPopup, liveSwitch, snapshotIntervalPopup, namePositionPopup, doorbellSwitch, doorbellSoundSwitch] as [NSControl] {
            control.isEnabled = isActive
        }
        // Only a popup that opens by itself can close by itself
        autoClosePopup.isEnabled = isActive && (preferences.doorbellNotifications || preferences.hasAnyMotionOpenEnabled)
        for card in [noCamerasCard, gridCard, popupCard] {
            card?.isDimmed = !isActive
        }
    }

    private func loadCameras() {
        guard let data = menuData else {
            cameras = []
            return
        }
        let order = PreferencesManager.shared.cameraOrder
        var ordered: [CameraData] = []
        var remaining = data.cameras

        // Apply saved order
        for id in order {
            if let index = remaining.firstIndex(where: { $0.uniqueIdentifier == id }) {
                ordered.append(remaining.remove(at: index))
            }
        }
        // Append any new cameras not in saved order
        ordered.append(contentsOf: remaining)

        cameras = ordered

        // Sync order to prefs if there are new cameras
        if order.count != cameras.count {
            PreferencesManager.shared.cameraOrder = cameras.map { $0.uniqueIdentifier }
        }
    }

    func reloadCameras() {
        loadCameras()
        camerasHeader.isHidden = homeData == nil
        camerasContainer.isHidden = cameras.isEmpty
        noCamerasCard.isHidden = homeData == nil || !cameras.isEmpty
        camerasContainer.setHeight(cameras.indices.map(cameraRowHeight(at:)).reduce(0, +))
        camerasTableView.reloadData()
    }

    // MARK: - Row view

    private static let chipHeight: CGFloat = 20
    private static let chipSpacing: CGFloat = 4
    /// Chips start under the name and may take the card's width.
    private static let chipsWidth = SettingsStyle.contentWidth - 2 * (SettingsStyle.paneInset + SettingsStyle.cardInset)

    func cameraRowHeight(at row: Int) -> CGFloat {
        let lines = CGFloat(chipLines(for: cameras[row].uniqueIdentifier))
        guard lines > 0 else { return CameraRowView.titleHeight }
        return CameraRowView.titleHeight + lines * Self.chipHeight + (lines - 1) * Self.chipSpacing + SettingsStyle.cardPadding
    }

    func createCameraRowView(camera: CameraData, row: Int) -> NSView {
        let cameraId = camera.uniqueIdentifier
        let preferences = PreferencesManager.shared
        let isHidden = preferences.isHidden(cameraId: cameraId)

        let addButton = button(String(localized: "settings.cameras.add_accessory", defaultValue: "Add accessory", bundle: .macOSBridge), action: #selector(addOverlayTapped(_:)))

        var controls = [addButton]
        // Motion toggle (only for cameras with built-in motion sensors)
        if camera.hasMotionSensor {
            let motionButton = toggleButton("person-simple-walk", isOn: preferences.isMotionOpenEnabled(for: cameraId), action: #selector(motionToggleTapped(_:)))
            motionButton.toolTip = String(localized: "settings.cameras.motion_open_tooltip", defaultValue: "Open camera on motion", bundle: .macOSBridge)
            controls.append(motionButton)
        }
        // Full-width tile toggle (grid span)
        let widthButton = toggleButton("arrows-out-line-horizontal", isOn: preferences.isFullWidth(cameraId: cameraId), action: #selector(fullWidthToggleTapped(_:)))
        widthButton.toolTip = String(localized: "settings.cameras.full_width_tooltip", defaultValue: "Show as full-width tile in the camera grid", bundle: .macOSBridge)
        controls.append(widthButton)
        controls.append(toggleButton("eye", isOn: !isHidden, action: #selector(eyeTapped(_:))))

        for control in controls {
            control.tag = row
            control.isEnabled = isActive
        }

        let chips = preferences.overlayAccessories(for: cameraId)
            .compactMap(findService(id:))
            .map { createAccessoryChip(service: $0, cameraId: cameraId) }
        return CameraRowView(name: camera.name, isDimmed: isHidden || !isActive, isDraggable: isActive, controls: controls, chips: chips)
    }

    /// Filled and darker when on.
    private func toggleButton(_ icon: String, isOn: Bool, action: Selector) -> NSButton {
        let button = NSButton(title: "", target: self, action: action)
        button.bezelStyle = .inline
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyUpOrDown
        button.image = PhosphorIcon.icon(icon, filled: isOn)
        button.contentTintColor = isOn ? .secondaryLabelColor : .tertiaryLabelColor
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 20).isActive = true
        button.heightAnchor.constraint(equalToConstant: 20).isActive = true
        return button
    }

    // MARK: - Accessory chips

    private func createAccessoryChip(service: ServiceData, cameraId: String) -> NSView {
        let chip = ChipView()

        let icon = NSImageView()
        icon.image = iconForServiceType(service.serviceType)
        icon.contentTintColor = .secondaryLabelColor
        icon.translatesAutoresizingMaskIntoConstraints = false
        chip.addSubview(icon)

        let label = NSTextField(labelWithString: service.name)
        label.font = .systemFont(ofSize: 10)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        chip.addSubview(label)

        let removeButton = NSButton(image: PhosphorIcon.fill("x-circle") ?? NSImage(), target: self, action: #selector(removeOverlayTapped(_:)))
        removeButton.bezelStyle = .inline
        removeButton.isBordered = false
        removeButton.contentTintColor = .tertiaryLabelColor
        removeButton.translatesAutoresizingMaskIntoConstraints = false
        // Encode camera+service in identifier
        removeButton.identifier = NSUserInterfaceItemIdentifier("\(cameraId)|\(service.uniqueIdentifier)")
        removeButton.isEnabled = isActive
        chip.addSubview(removeButton)
        chip.alphaValue = isActive ? 1 : 0.5

        NSLayoutConstraint.activate([
            chip.heightAnchor.constraint(equalToConstant: Self.chipHeight),

            icon.leadingAnchor.constraint(equalTo: chip.leadingAnchor, constant: 5),
            icon.centerYAnchor.constraint(equalTo: chip.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 12),
            icon.heightAnchor.constraint(equalToConstant: 12),

            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 3),
            label.centerYAnchor.constraint(equalTo: chip.centerYAnchor),
            label.widthAnchor.constraint(lessThanOrEqualToConstant: 60),

            removeButton.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 2),
            removeButton.trailingAnchor.constraint(equalTo: chip.trailingAnchor, constant: -3),
            removeButton.centerYAnchor.constraint(equalTo: chip.centerYAnchor),
            removeButton.widthAnchor.constraint(equalToConstant: 14),
            removeButton.heightAnchor.constraint(equalToConstant: 14)
        ])

        return chip
    }

    private func chipLines(for cameraId: String) -> Int {
        let chipWidths: [CGFloat] = PreferencesManager.shared.overlayAccessories(for: cameraId).compactMap { id in
            guard let service = findService(id: id) else { return nil }
            let textWidth = min((service.name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 10)]).width, 60)
            // icon(5+12+3) + text + gap(2) + remove(14+3)
            return 5 + 12 + 3 + textWidth + 2 + 14 + 3
        }
        if chipWidths.isEmpty { return 0 }

        var x: CGFloat = 0
        var lines = 1
        for width in chipWidths {
            if x > 0 && x + width > Self.chipsWidth {
                lines += 1
                x = width + Self.chipSpacing
            } else {
                x += width + Self.chipSpacing
            }
        }
        return lines
    }

    // MARK: - Actions

    @objc private func cameraSwitchChanged(_ sender: NSSwitch) {
        PreferencesManager.shared.camerasEnabled = sender.state == .on
        updateEnabledControls()
        camerasTableView.reloadData()
    }

    @objc private func gridColumnsChanged(_ sender: NSPopUpButton) {
        PreferencesManager.shared.cameraGridColumns = sender.indexOfSelectedItem + 1
    }

    @objc private func liveSwitchChanged(_ sender: NSSwitch) {
        PreferencesManager.shared.cameraGridLive = sender.state == .on
    }

    @objc private func snapshotIntervalChanged(_ sender: NSPopUpButton) {
        PreferencesManager.shared.cameraSnapshotInterval = CameraSnapshotInterval.options[sender.indexOfSelectedItem]
    }

    @objc private func namePositionChanged(_ sender: NSPopUpButton) {
        PreferencesManager.shared.cameraNamePosition = CameraNamePosition.allCases[sender.indexOfSelectedItem]
    }

    private static func title(for position: CameraNamePosition) -> String {
        switch position {
        case .topLeft:
            return String(localized: "settings.cameras.name_position_top_left", defaultValue: "Top left", bundle: .macOSBridge)
        case .topRight:
            return String(localized: "settings.cameras.name_position_top_right", defaultValue: "Top right", bundle: .macOSBridge)
        case .bottomLeft:
            return String(localized: "settings.cameras.name_position_bottom_left", defaultValue: "Bottom left", bundle: .macOSBridge)
        case .bottomRight:
            return String(localized: "settings.cameras.name_position_bottom_right", defaultValue: "Bottom right", bundle: .macOSBridge)
        case .hidden:
            return String(localized: "settings.cameras.name_position_hidden", defaultValue: "Hidden", bundle: .macOSBridge)
        }
    }

    @objc private func fullWidthToggleTapped(_ sender: NSButton) {
        guard sender.tag < cameras.count else { return }
        PreferencesManager.shared.toggleFullWidth(cameraId: cameras[sender.tag].uniqueIdentifier)
        reloadCameras()
    }

    @objc private func doorbellSwitchChanged(_ sender: NSSwitch) {
        PreferencesManager.shared.doorbellNotifications = sender.state == .on
        updateEnabledControls()
    }

    @objc private func doorbellSoundSwitchChanged(_ sender: NSSwitch) {
        PreferencesManager.shared.doorbellSound = sender.state == .on
    }

    @objc private func autoCloseChanged(_ sender: NSPopUpButton) {
        PreferencesManager.shared.cameraAutoCloseDelay = Self.autoCloseDelays[sender.indexOfSelectedItem]
    }

    @objc private func eyeTapped(_ sender: NSButton) {
        guard sender.tag < cameras.count else { return }
        PreferencesManager.shared.toggleHidden(cameraId: cameras[sender.tag].uniqueIdentifier)
        reloadCameras()
    }

    @objc private func motionToggleTapped(_ sender: NSButton) {
        guard sender.tag < cameras.count else { return }
        PreferencesManager.shared.toggleMotionOpen(for: cameras[sender.tag].uniqueIdentifier)
        reloadCameras()
        updateEnabledControls()
    }

    @objc private func addOverlayTapped(_ sender: NSButton) {
        guard sender.tag < cameras.count else { return }
        showAccessoryPicker(for: cameras[sender.tag], relativeTo: sender)
    }

    @objc private func removeOverlayTapped(_ sender: NSButton) {
        guard let ids = sender.identifier?.rawValue.split(separator: "|"), ids.count == 2 else { return }
        let cameraId = String(ids[0])
        let serviceId = String(ids[1])
        PreferencesManager.shared.removeOverlayAccessory(serviceId: serviceId, from: cameraId)
        reloadCameras()
    }

    // MARK: - Accessory picker

    private func showAccessoryPicker(for camera: CameraData, relativeTo button: NSView) {
        guard let data = menuData else { return }

        let existingIds = Set(PreferencesManager.shared.overlayAccessories(for: camera.uniqueIdentifier))
        let toggleableTypes: Set<String> = [
            ServiceTypes.lightbulb,
            ServiceTypes.switch,
            ServiceTypes.outlet,
            ServiceTypes.garageDoorOpener,
            ServiceTypes.lock
        ]

        // Collect eligible services grouped by room
        var servicesByRoom: [String: [(service: ServiceData, roomName: String)]] = [:]
        let roomNames = data.roomLookup()

        for accessory in data.accessories {
            for service in accessory.services {
                if toggleableTypes.contains(service.serviceType) && !existingIds.contains(service.uniqueIdentifier) {
                    let roomName = accessory.roomIdentifier.flatMap { roomNames[$0] } ?? "Other"
                    servicesByRoom[roomName, default: []].append((service: service, roomName: roomName))
                }
            }
        }

        guard !servicesByRoom.isEmpty else {
            let alert = NSAlert()
            alert.messageText = String(localized: "alert.no_accessories.title", defaultValue: "No accessories available", bundle: .macOSBridge)
            alert.informativeText = String(localized: "alert.no_accessories.message", defaultValue: "All compatible accessories (lights, switches, outlets, garage openers, locks) are already assigned to this camera.", bundle: .macOSBridge)
            alert.alertStyle = .informational
            alert.addButton(withTitle: String(localized: "common.ok", defaultValue: "OK", bundle: .macOSBridge))
            alert.runModal()
            return
        }

        // Build menu grouped by room, sorted alphabetically
        let menu = NSMenu()
        let sortedRooms = servicesByRoom.keys.sorted()

        for (index, roomName) in sortedRooms.enumerated() {
            if index > 0 {
                menu.addItem(.separator())
            }
            let header = NSMenuItem(title: roomName, action: nil, keyEquivalent: "")
            header.isEnabled = false
            header.attributedTitle = NSAttributedString(string: roomName, attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: NSColor.secondaryLabelColor
            ])
            menu.addItem(header)

            let sortedServices = servicesByRoom[roomName]!.sorted { $0.service.name < $1.service.name }
            for entry in sortedServices {
                let item = NSMenuItem(title: entry.service.name, action: #selector(accessoryPickerItemSelected(_:)), keyEquivalent: "")
                item.target = self
                item.image = iconForServiceType(entry.service.serviceType)
                item.image?.size = NSSize(width: 14, height: 14)
                item.representedObject = (camera.uniqueIdentifier, entry.service.uniqueIdentifier)
                menu.addItem(item)
            }
        }

        let location = NSPoint(x: button.bounds.midX, y: button.bounds.maxY)
        menu.popUp(positioning: nil, at: location, in: button)
    }

    @objc private func accessoryPickerItemSelected(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? (String, String) else { return }
        let (cameraId, serviceId) = pair
        PreferencesManager.shared.addOverlayAccessory(serviceId: serviceId, to: cameraId)
        reloadCameras()
    }

    // MARK: - Helpers

    private func findService(id: String) -> ServiceData? {
        guard let data = menuData else { return nil }
        for accessory in data.accessories {
            for service in accessory.services where service.uniqueIdentifier == id {
                return service
            }
        }
        return nil
    }

    private func iconForServiceType(_ type: String) -> NSImage? {
        IconMapping.iconForServiceType(type, filled: true)
    }
}

// MARK: - Row views

/// A camera: name and controls, with its overlay accessories under them.
private final class CameraRowView: HoverRowView {

    static let titleHeight: CGFloat = 40

    private let dragHandle = DragHandleView()
    private let isDraggable: Bool

    init(name: String, isDimmed: Bool, isDraggable: Bool, controls: [NSView], chips: [NSView]) {
        self.isDraggable = isDraggable
        super.init(frame: .zero)

        dragHandle.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dragHandle)

        let nameLabel = NSTextField(labelWithString: name)
        nameLabel.font = .systemFont(ofSize: 13)
        nameLabel.alphaValue = isDimmed ? 0.5 : 1.0
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(nameLabel)

        let controlStack = SettingsRow.controls(controls)
        controlStack.spacing = AccessoryRowLayout.buttonSpacing
        controlStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(controlStack)

        let padding = SettingsStyle.cardInset
        NSLayoutConstraint.activate([
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
            nameLabel.centerYAnchor.constraint(equalTo: topAnchor, constant: Self.titleHeight / 2),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: controlStack.leadingAnchor, constant: -padding),

            controlStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
            controlStack.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),

            dragHandle.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsStyle.dragHandleInset),
            dragHandle.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
            dragHandle.widthAnchor.constraint(equalToConstant: DragHandleView.size.width),
            dragHandle.heightAnchor.constraint(equalToConstant: DragHandleView.size.height)
        ])

        if !chips.isEmpty {
            let chipsFlow = FlowLayoutView()
            chipsFlow.translatesAutoresizingMaskIntoConstraints = false
            chips.forEach(chipsFlow.addArrangedSubview)
            addSubview(chipsFlow)
            NSLayoutConstraint.activate([
                chipsFlow.topAnchor.constraint(equalTo: topAnchor, constant: Self.titleHeight),
                chipsFlow.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
                chipsFlow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding)
            ])
        }

        hoverChanged()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hoverChanged() {
        dragHandle.isHidden = !isHovered || !isDraggable
    }
}

/// Rounded background of an overlay accessory.
private final class ChipView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.tertiarySystemFill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
    }
}
