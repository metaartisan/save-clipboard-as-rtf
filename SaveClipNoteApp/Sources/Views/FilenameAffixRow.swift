import AppKit
import SwiftUI

struct FilenameAffixRow: View {
    let title: LocalizedStringResource
    let identifier: String
    @Binding var value: String
    @Binding var enabled: Bool
    @Binding var mode: ClipFilenameAffix
    @Binding var favorites: [String]
    let example: String
    let date: Date
    @State private var confirmingClear = false

    var body: some View {
        HStack {
            Toggle(title, isOn: $enabled)
                .toggleStyle(.checkbox)
                .frame(width: 106, alignment: .leading)
                .accessibilityIdentifier(identifier + "Enabled")
            HStack(spacing: 4) {
                AffixTextField(
                    title: String(localized: title),
                    identifier: identifier + "Value",
                    text: mode.text(custom: value, at: date),
                    placeholder: mode == .custom ? example : nil,
                    editable: enabled && mode == .custom,
                    onEdit: { value = $0 },
                    onDrop: replaceValue
                )
                AffixMenuButton(
                    title: String(localized: title),
                    identifier: identifier + "Menu",
                    populateMenu: populateMenu
                )
                .frame(width: 22, height: 26)
            }
        }
        .alert("Clear Favorites?", isPresented: $confirmingClear) {
            Button("Cancel", role: .cancel) {}
            Button("Clear Favorites", role: .destructive) { favorites.removeAll() }
        } message: {
            Text("This clears the favorites for \(String(localized: title)).")
        }
    }

    private func replaceValue(_ text: String) {
        value = text
        mode = .custom
    }

    private func populateMenu(_ menu: NSMenu, _ target: AffixMenuButton.Coordinator) {
        for (title, choice) in [
            ("Custom" as LocalizedStringResource, ClipFilenameAffix.custom),
            ("Date", .date),
            ("Date & Time", .dateTime),
        ] {
            let item = target.item(String(localized: title)) { mode = choice }
            item.state = mode == choice ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let favoritesTitle = String(localized: "Favorites")
        let submenu = NSMenu(title: favoritesTitle)
        submenu.autoenablesItems = false
        let submenuItem = NSMenuItem(title: favoritesTitle, action: nil, keyEquivalent: "")
        menu.addItem(submenuItem)
        menu.setSubmenu(submenu, for: submenuItem)

        let current = value
        let add = target.item(String(localized: "Add to Favorites")) {
            if !favorites.contains(current) { favorites.append(current) }
        }
        add.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
        add.isEnabled = mode == .custom && !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !favorites.contains(current)
        submenu.addItem(add)

        if !favorites.isEmpty {
            submenu.addItem(.separator())
            for favorite in favorites {
                submenu.addItem(target.item(favorite) { replaceValue(favorite) })

                // Matching key equivalents make this entry replace the preceding one while Option is held.
                let remove = target.item(String(localized: "\(favorite): Delete")) {
                    favorites.removeAll { $0 == favorite }
                }
                remove.keyEquivalentModifierMask = .option
                remove.isAlternate = true
                submenu.addItem(remove)
            }
        }

        submenu.addItem(.separator())
        let clear = target.item(String(localized: "Clear Favorites…")) { confirmingClear = true }
        clear.isEnabled = !favorites.isEmpty
        submenu.addItem(clear)
    }
}

private struct AffixMenuButton: NSViewRepresentable {
    let title: String
    let identifier: String
    let populateMenu: (NSMenu, Coordinator) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(populateMenu: populateMenu) }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(
            image: NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil) ?? NSImage(),
            target: context.coordinator,
            action: #selector(Coordinator.openMenu(_:))
        )
        button.isBordered = false
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.populateMenu = populateMenu
        button.setAccessibilityLabel(title)
        button.setAccessibilityIdentifier(identifier)
    }

    final class Coordinator: NSObject {
        var populateMenu: (NSMenu, Coordinator) -> Void

        init(populateMenu: @escaping (NSMenu, Coordinator) -> Void) {
            self.populateMenu = populateMenu
        }

        @objc func openMenu(_ button: NSButton) {
            let menu = NSMenu()
            menu.autoenablesItems = false
            populateMenu(menu, self)
            let below = button.isFlipped ? button.bounds.maxY : button.bounds.minY
            menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: below), in: button)
        }

        func item(_ title: String, action: @escaping () -> Void) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(performAction(_:)), keyEquivalent: "")
            item.target = self
            item.keyEquivalentModifierMask = []
            item.representedObject = action
            return item
        }

        @objc private func performAction(_ item: NSMenuItem) {
            (item.representedObject as? () -> Void)?()
        }
    }
}

private struct AffixTextField: NSViewRepresentable {
    let title: String
    let identifier: String
    let text: String
    let placeholder: String?
    let editable: Bool
    let onEdit: (String) -> Void
    let onDrop: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onEdit: onEdit) }

    func makeNSView(context: Context) -> DropTextField {
        let field = DropTextField()
        field.cell = DropTextCell(textCell: "")
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.drawsBackground = true
        field.controlSize = .large
        field.font = .systemFont(ofSize: 18)
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.registerForDraggedTypes([.string])
        return field
    }

    func updateNSView(_ field: DropTextField, context: Context) {
        context.coordinator.onEdit = onEdit
        field.onDrop = onDrop
        field.setAccessibilityLabel(title)
        field.setAccessibilityIdentifier(identifier)
        field.placeholderString = placeholder
        field.isEditable = editable
        field.isSelectable = editable
        field.textColor = editable ? .controlTextColor : .disabledControlTextColor
        if let editor = field.currentEditor() {
            if editor.string != text { editor.string = text }
        } else if field.stringValue != text {
            field.stringValue = text
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var onEdit: (String) -> Void

        init(onEdit: @escaping (String) -> Void) { self.onEdit = onEdit }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            onEdit(field.currentEditor()?.string ?? field.stringValue)
        }
    }
}

private final class DropTextField: NSTextField {
    var onDrop: ((String) -> Void)?

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: super.intrinsicContentSize.height)
    }

    private func draggedText(_ sender: NSDraggingInfo) -> String? {
        guard sender.draggingSourceOperationMask.contains(.copy),
              let text = sender.draggingPasteboard.string(forType: .string), !text.isEmpty else {
            return nil
        }
        return text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).joined(separator: " ")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggedText(sender) == nil ? [] : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        draggedText(sender) != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let text = draggedText(sender), let onDrop else { return false }
        if let editor = currentEditor() {
            editor.string = text
            editor.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        } else {
            stringValue = text
        }
        onDrop(text)
        return true
    }
}

// The field editor covers the control while it has focus, so it forwards drops to the same target.
private final class DropTextCell: NSTextFieldCell {
    private let editor = DropFieldEditor()

    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        editor.field = controlView as? DropTextField
        editor.isFieldEditor = true
        editor.registerForDraggedTypes([.string])
        return editor
    }
}

private final class DropFieldEditor: NSTextView {
    weak var field: DropTextField?

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        field?.draggingEntered(sender) ?? []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        field?.draggingUpdated(sender) ?? []
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        field?.prepareForDragOperation(sender) ?? false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        field?.performDragOperation(sender) ?? false
    }
}
