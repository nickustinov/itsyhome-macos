//
//  AccessoryRowView.swift
//  macOSBridge
//
//  Unified row view for accessory lists, section headers, and rooms
//

import AppKit

// MARK: - Layout constants

struct AccessoryRowLayout {
    static let rowHeight: CGFloat = 36
    static let buttonSize: CGFloat = 20
    static let buttonSpacing: CGFloat = 10
    static let iconSize: CGFloat = 16
    static let chevronSize: CGFloat = 14
    static let spacing: CGFloat = 6
    static let labelHeight: CGFloat = 17
    static let indentWidth: CGFloat = 20
    static let shortcutSize = NSSize(width: 100, height: 20)

    /// Load image from macOSBridge bundle
    static func image(named name: String) -> NSImage? {
        let bundle = Bundle(for: AccessoryRowView.self)
        return bundle.image(forResource: name)
    }
}

// MARK: - Drag handle view

class DragHandleView: NSView {

    static let size = NSSize(width: 6, height: 10)

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let dotSize: CGFloat = 2
        let step: CGFloat = 4
        let startX = (bounds.width - Self.size.width) / 2
        let startY = (bounds.height - Self.size.height) / 2

        NSColor.tertiaryLabelColor.setFill()

        for col in 0..<2 {
            for row in 0..<3 {
                let dotRect = NSRect(x: startX + CGFloat(col) * step, y: startY + CGFloat(row) * step, width: dotSize, height: dotSize)
                NSBezierPath(ovalIn: dotRect).fill()
            }
        }
    }
}

// MARK: - Row configuration

struct AccessoryRowConfig {
    let name: String
    let icon: NSImage?
    let count: Int?  // Shows count after name (for groups/rooms)

    // Left side options
    let showDragHandle: Bool
    let showChevron: Bool
    let isCollapsed: Bool

    // State
    let isFavourite: Bool
    let isItemHidden: Bool
    let isSectionHidden: Bool
    let isPinned: Bool

    // Right side buttons
    let showEditButton: Bool
    let showStarButton: Bool
    let showEyeButton: Bool
    let showPinButton: Bool

    // Other
    let itemId: String?  // For shortcut binding
    let serviceType: String?
    let indentLevel: Int  // 0 = no indent, 1 = nested under section
    let isSectionHeader: Bool  // Uses semibold font
    let isIconEditable: Bool  // Shows clickable icon for custom icon picker

    init(
        name: String,
        icon: NSImage? = nil,
        count: Int? = nil,
        showDragHandle: Bool = false,
        showChevron: Bool = false,
        isCollapsed: Bool = false,
        isFavourite: Bool = false,
        isItemHidden: Bool = false,
        isSectionHidden: Bool = false,
        isPinned: Bool = false,
        showEditButton: Bool = false,
        showStarButton: Bool = false,
        showEyeButton: Bool = false,
        showPinButton: Bool = false,
        itemId: String? = nil,
        serviceType: String? = nil,
        indentLevel: Int = 0,
        isSectionHeader: Bool = false,
        isIconEditable: Bool = false
    ) {
        self.name = name
        self.icon = icon
        self.count = count
        self.showDragHandle = showDragHandle
        self.showChevron = showChevron
        self.isCollapsed = isCollapsed
        self.isFavourite = isFavourite
        self.isItemHidden = isItemHidden
        self.isSectionHidden = isSectionHidden
        self.isPinned = isPinned
        self.showEditButton = showEditButton
        self.showStarButton = showStarButton
        self.showEyeButton = showEyeButton
        self.showPinButton = showPinButton
        self.itemId = itemId
        self.serviceType = serviceType
        self.indentLevel = indentLevel
        self.isSectionHeader = isSectionHeader
        self.isIconEditable = isIconEditable
    }
}

// MARK: - Accessory row view

/// Content of a row in the Home list; the card behind it is drawn by
/// CardTableRowView. The drag handle and "Add shortcut" show under the pointer.
class AccessoryRowView: HoverRowView {

    private var dragHandle: DragHandleView?
    private var chevronButton: NSButton?
    private var typeIcon: NSImageView?
    private var iconButton: NSButton?
    private let nameLabel: NSTextField
    private var countLabel: NSTextField?

    // Right-side controls
    private var editButton: NSButton?
    private var starButton: NSButton?
    private var eyeButton: NSButton?
    private var pinButton: NSButton?
    private(set) var shortcutButton: ShortcutButton?

    private var isFavourite: Bool
    private var isItemHidden: Bool
    private var isPinned: Bool
    private var isCollapsed: Bool
    private let indentLevel: Int

    var onEditTapped: (() -> Void)?
    var onStarToggled: (() -> Void)?
    var onEyeToggled: (() -> Void)?
    var onPinToggled: (() -> Void)?
    var onChevronToggled: (() -> Void)?
    var onIconTapped: (() -> Void)?

    /// Returns the icon view for positioning popovers
    var iconView: NSView? {
        iconButton ?? typeIcon
    }

    init(config: AccessoryRowConfig) {
        self.isFavourite = config.isFavourite
        self.isItemHidden = config.isItemHidden
        self.isPinned = config.isPinned
        self.isCollapsed = config.isCollapsed
        self.indentLevel = config.indentLevel
        self.nameLabel = NSTextField(labelWithString: config.name)

        super.init(frame: NSRect(x: 0, y: 0, width: 360, height: AccessoryRowLayout.rowHeight))

        setupViews(config: config)
        updateState(config: config)
        hoverChanged()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews(config: AccessoryRowConfig) {
        if config.showDragHandle {
            let handle = DragHandleView()
            dragHandle = handle
            addSubview(handle)
        }

        // Chevron (for collapsible sections)
        if config.showChevron {
            chevronButton = addIconButton(action: #selector(chevronTapped))
        }

        // Type icon (button if editable, image view otherwise)
        if let icon = config.icon {
            if config.isIconEditable {
                iconButton = addIconButton(action: #selector(iconTapped))
                iconButton?.image = icon
            } else {
                let iv = NSImageView()
                iv.imageScaling = .scaleProportionallyUpOrDown
                iv.image = icon
                iv.contentTintColor = .secondaryLabelColor
                typeIcon = iv
                addSubview(iv)
            }
        }

        // Name label
        nameLabel.font = .systemFont(ofSize: 13, weight: config.isSectionHeader ? .semibold : .regular)
        nameLabel.lineBreakMode = .byTruncatingTail
        addSubview(nameLabel)

        // Count label (for groups/rooms)
        if let count = config.count {
            let label = NSTextField(labelWithString: "\(count)")
            label.font = .systemFont(ofSize: 11)
            label.textColor = .secondaryLabelColor
            countLabel = label
            addSubview(label)
        }

        // Right side controls
        if config.showEditButton {
            editButton = addIconButton(action: #selector(editTapped))
            editButton?.image = AccessoryRowLayout.image(named: "pencil")
        }
        if config.showStarButton {
            starButton = addIconButton(action: #selector(starTapped))
        }
        if config.showEyeButton {
            eyeButton = addIconButton(action: #selector(eyeTapped))
        }
        if config.showPinButton {
            pinButton = addIconButton(action: #selector(pinTapped))
        }

        // Shortcut button (only for draggable rows with itemId)
        if config.showDragHandle, let itemId = config.itemId {
            let btn = ShortcutButton(frame: .zero)
            btn.shortcut = PreferencesManager.shared.shortcut(for: itemId)
            btn.onShortcutRecorded = { shortcut in
                PreferencesManager.shared.setShortcut(shortcut, for: itemId)
            }
            shortcutButton = btn
            addSubview(btn)
        }
    }

    private func addIconButton(action: Selector) -> NSButton {
        let button = NSButton()
        button.bezelStyle = .inline
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyUpOrDown
        button.contentTintColor = .secondaryLabelColor
        button.target = self
        button.action = action
        addSubview(button)
        return button
    }

    private func updateState(config: AccessoryRowConfig) {
        updateButtonImages()

        // Dim when hidden
        let alpha = isItemHidden || config.isSectionHidden ? 0.5 : 1.0
        for view in [nameLabel, typeIcon, iconButton, countLabel] as [NSView?] {
            view?.alphaValue = alpha
        }
    }

    /// Filled = on, except the eye, which is filled while the item shows.
    private func updateButtonImages() {
        chevronButton?.image = isCollapsed ? PhosphorIcon.chevronRight : PhosphorIcon.chevronDown
        starButton?.image = AccessoryRowLayout.image(named: isFavourite ? "star-fill" : "star")
        eyeButton?.image = AccessoryRowLayout.image(named: isItemHidden ? "eye" : "eye-fill")
        pinButton?.image = AccessoryRowLayout.image(named: isPinned ? "push-pin-fill" : "push-pin")
    }

    // MARK: - Actions

    @objc private func chevronTapped() {
        isCollapsed.toggle()
        updateButtonImages()
        onChevronToggled?()
    }

    @objc private func editTapped() {
        onEditTapped?()
    }

    @objc private func starTapped() {
        isFavourite.toggle()
        updateButtonImages()
        onStarToggled?()
    }

    @objc private func eyeTapped() {
        isItemHidden.toggle()
        updateButtonImages()
        onEyeToggled?()
    }

    @objc private func pinTapped() {
        isPinned.toggle()
        updateButtonImages()
        onPinToggled?()
    }

    @objc private func iconTapped() {
        onIconTapped?()
    }

    override func hoverChanged() {
        dragHandle?.isHidden = !isHovered
        shortcutButton?.showsWhenEmpty = isHovered
    }

    // MARK: - Layout

    override func layout() {
        super.layout()

        let L = AccessoryRowLayout.self
        // The first row of a card is taller by the gap above it; content stays
        // in the row's lower part.
        let centerY = L.rowHeight / 2

        func place(_ view: NSView, x: CGFloat, size: NSSize) {
            view.frame = NSRect(x: x, y: centerY - size.height / 2, width: size.width, height: size.height)
        }
        func square(_ side: CGFloat) -> NSSize { NSSize(width: side, height: side) }

        // Handles in one column at the card's edge, whatever the row's level
        if let dragHandle {
            place(dragHandle, x: SettingsStyle.dragHandleInset, size: DragHandleView.size)
        }

        // Left: the chevron's column stays empty without one, so names line up
        var x = SettingsStyle.cardInset + CGFloat(indentLevel) * L.indentWidth
        if let chevronButton {
            place(chevronButton, x: x, size: square(L.chevronSize))
        }
        x += L.chevronSize + L.spacing
        if let iconView {
            place(iconView, x: x, size: square(L.iconSize))
            x += L.iconSize + L.spacing
        }

        // Right, from the edge
        var rightEdge = bounds.width - SettingsStyle.cardInset
        for button in [pinButton, eyeButton, starButton, editButton].compactMap({ $0 }) {
            rightEdge -= L.buttonSize
            place(button, x: rightEdge, size: square(L.buttonSize))
            rightEdge -= L.buttonSpacing
        }
        if let shortcutButton {
            rightEdge -= L.shortcutSize.width
            place(shortcutButton, x: rightEdge, size: L.shortcutSize)
            rightEdge -= L.spacing
        }

        // The name is as wide as its text, so the count follows it
        let nameWidth = ceil(nameLabel.cell?.cellSize.width ?? 0)
        var available = rightEdge - x
        if let countLabel {
            countLabel.sizeToFit()
            available -= countLabel.frame.width + 2
        }
        let shownWidth = max(0, min(nameWidth, available))
        place(nameLabel, x: x, size: NSSize(width: shownWidth, height: L.labelHeight))
        if let countLabel {
            place(countLabel, x: x + shownWidth + 2, size: countLabel.frame.size)
        }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: AccessoryRowLayout.rowHeight)
    }
}
