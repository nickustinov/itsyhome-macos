//
//  PlatformPickerWindowController.swift
//  macOSBridge
//
//  First-launch platform picker window
//

import AppKit

protocol PlatformPickerDelegate: AnyObject {
    func platformPickerDidSelectHomeKit()
    func platformPickerDidSelectHomeAssistant()
}

class PlatformPickerWindowController: NSWindowController {

    weak var delegate: PlatformPickerDelegate?

    private let pickerView: PlatformPickerView

    init() {
        pickerView = PlatformPickerView()
        let size = NSSize(width: 500, height: pickerView.fittingSize.height)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.level = .normal

        super.init(window: window)

        window.contentView = pickerView
        window.setContentSize(size)

        pickerView.onSelect = { [weak self] platform in
            self?.window?.close()
            switch platform {
            case .homeKit: self?.delegate?.platformPickerDidSelectHomeKit()
            case .homeAssistant: self?.delegate?.platformPickerDidSelectHomeAssistant()
            case .none: break
            }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func showWindow(_ sender: Any?) {
        guard let window = window else { return }

        window.center()
        window.orderFrontRegardless()
        window.makeKey()
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - Platform picker view

/// The app's icon and a welcome over the two platforms, shown as pictures
/// the way Settings → General shows them.
class PlatformPickerView: NSView {

    var onSelect: ((SelectedPlatform) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.masksToBounds = true
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let bgColor = isDark ? NSColor(white: 0.15, alpha: 1.0) : NSColor(white: 0.98, alpha: 1.0)
        bgColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 16, yRadius: 16).fill()
    }

    private func setupViews() {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 64),
            icon.heightAnchor.constraint(equalToConstant: 64)
        ])

        let title = NSTextField(labelWithString: String(localized: "onboarding.welcome", defaultValue: "Welcome to Itsyhome", bundle: .macOSBridge))
        title.font = .systemFont(ofSize: 22, weight: .bold)

        let subtitle = NSTextField(labelWithString: String(localized: "onboarding.choose_platform", defaultValue: "Choose your smart home platform", bundle: .macOSBridge))
        subtitle.font = .systemFont(ofSize: 13)
        subtitle.textColor = .secondaryLabelColor

        let choices = NSStackView(views: [
            choice(.homeKit,
                   title: String(localized: "settings.general.homekit", defaultValue: "HomeKit", bundle: .macOSBridge),
                   subtitle: String(localized: "onboarding.homekit_subtitle", defaultValue: "Apple's built-in smart home framework", bundle: .macOSBridge)),
            choice(.homeAssistant,
                   title: String(localized: "settings.general.home_assistant", defaultValue: "Home Assistant", bundle: .macOSBridge),
                   subtitle: String(localized: "onboarding.home_assistant_subtitle", defaultValue: "Open-source home automation", bundle: .macOSBridge))
        ])
        choices.alignment = .top
        choices.spacing = 24

        let footer = NSTextField(labelWithString: String(localized: "onboarding.change_later", defaultValue: "You can change this later in Settings", bundle: .macOSBridge))
        footer.font = .systemFont(ofSize: 11)
        footer.textColor = .tertiaryLabelColor

        let stack = NSStackView(views: [icon, title, subtitle, choices, footer])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 0
        stack.setCustomSpacing(14, after: icon)
        stack.setCustomSpacing(4, after: title)
        stack.setCustomSpacing(24, after: subtitle)
        stack.setCustomSpacing(18, after: choices)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 32),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -24)
        ])
    }

    private func choice(_ platform: SelectedPlatform, title: String, subtitle: String) -> PlatformChoiceView {
        let view = PlatformChoiceView(platform: platform, title: title, subtitle: subtitle, style: .onboarding)
        view.onSelect = { [weak self] in self?.onSelect?(platform) }
        return view
    }
}
