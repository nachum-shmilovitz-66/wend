// UpdateNoticePanel (macOS): the notice an automatic check puts up for a newer version. It sits
// at the top right of the screen until a button is clicked. It never activates Wend and never
// becomes the key window: it can appear while the user is typing, and must not take a keystroke
// or the selection Wend is about to fix.

import AppKit

final class UpdateNoticePanel {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    private var panel: NSPanel?
    private var onOpen: () -> Void = {}

    func show(title: String, text: String, onOpen: @escaping () -> Void) {
        close()
        self.onOpen = onOpen

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.widthAnchor.constraint(equalToConstant: 40).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 40).isActive = true

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        let textLabel = NSTextField(labelWithString: text)
        textLabel.font = .systemFont(ofSize: 12)
        textLabel.textColor = .secondaryLabelColor

        let open = NSButton(title: "Open Release Page", target: self, action: #selector(openPage))
        let later = NSButton(title: "Later", target: self, action: #selector(dismiss))
        let buttons = NSStackView(views: [open, later])
        buttons.spacing = 8

        let column = NSStackView(views: [titleLabel, textLabel, buttons])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 4
        column.setCustomSpacing(10, after: textLabel)

        // Pinned by hand: a horizontal stack aligned to the top doesn't keep its bottom inset.
        let content = NSView()
        for view in [icon, column] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            icon.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            column.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            column.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
        ])

        let panel = Panel(contentRect: NSRect(origin: .zero, size: content.fittingSize),
                          styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        panel.title = title   // not drawn; VoiceOver reads it
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false   // Wend is almost never the active app
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = content
        panel.setContentSize(content.fittingSize)

        if let area = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: area.maxX - panel.frame.width - 16, y: area.maxY - 16))
        }
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func close() {
        panel?.close()
        panel = nil
    }

    @objc private func openPage() {
        close()
        onOpen()
    }

    @objc private func dismiss() { close() }
}
