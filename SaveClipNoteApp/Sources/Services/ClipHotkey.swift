import AppKit
import Carbon
import Observation

// AI 2026.12.08 - Use Finder-safe date and time text for either filename affix.
enum ClipFilenameAffix: String, CaseIterable {
    case custom, date, dateTime

    func text(custom: String, at date: Date) -> String {
        guard self != .custom else { return custom }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = self == .date ? "yy.MM.dd" : "yy.MM.dd-HH.mm.ss"
        return formatter.string(from: date)
    }
}

// AI 2026.12.07 - Save clipboard content with an editable system-wide shortcut.
@MainActor
@Observable
final class ClipHotkey {
    private struct Shortcut: Codable, Equatable {
        let keyCode: UInt32
        let modifiers: UInt32
        let keyLabel: String

        static let standard = Shortcut(keyCode: UInt32(kVK_ANSI_S),
                                       modifiers: UInt32(controlKey | optionKey | cmdKey), keyLabel: "S")

        static func record(_ event: NSEvent) -> Shortcut? {
            let flags = event.modifierFlags
            let shortcutFlags = flags.intersection([.command, .control, .option, .shift])
            guard (flags.contains(.command) || flags.contains(.control)),
                  shortcutFlags.rawValue.nonzeroBitCount >= 2
            else { return nil }
            guard let label = event.characters(byApplyingModifiers: [])?.uppercased(),
                  label.count == 1, label.unicodeScalars.allSatisfy(CharacterSet.alphanumerics.contains)
            else { return nil }
            var mask: UInt32 = 0
            if flags.contains(.control) { mask |= UInt32(controlKey) }
            if flags.contains(.option) { mask |= UInt32(optionKey) }
            if flags.contains(.shift) { mask |= UInt32(shiftKey) }
            if flags.contains(.command) { mask |= UInt32(cmdKey) }
            return Shortcut(keyCode: UInt32(event.keyCode), modifiers: mask, keyLabel: label)
        }

        var display: String {
            let symbols: [(Int, String)] = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
            return symbols.compactMap { modifiers & UInt32($0.0) == 0 ? nil : $0.1 }.joined() + keyLabel
        }
    }

    private let defaults = UserDefaults.standard
    private let onError: (String) -> Void
    private let onFolderChosen: (URL, Data) -> Void
    private var shortcut = Shortcut.standard
    private var hotkey: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var recorder: Any?
    private var destination: URL?

    private(set) var recording = false
    private(set) var status: String?
    var shortcutLabel: String { shortcut.display }
    var isShortcutReady: Bool { hotkey != nil && destination != nil }
    var folderName: String? { destination?.lastPathComponent }

    var usePrefix = false { didSet { defaults.set(usePrefix, forKey: "UseClipPrefix") } }
    var prefix = "" { didSet { defaults.set(prefix, forKey: "ClipPrefix") } }
    var usePostfix = false { didSet { defaults.set(usePostfix, forKey: "UseClipPostfix") } }
    var postfix = "" { didSet { defaults.set(postfix, forKey: "ClipPostfix") } }

    var prefixAffix = ClipFilenameAffix.custom { didSet { defaults.set(prefixAffix.rawValue, forKey: "ClipPrefixAffix") } }
    var postfixAffix = ClipFilenameAffix.custom { didSet { defaults.set(postfixAffix.rawValue, forKey: "ClipPostfixAffix") } }

    var prefixFavorites: [String] = [] {
        didSet { defaults.set(prefixFavorites, forKey: "ClipPrefixFavorites") }
    }
    var postfixFavorites: [String] = [] {
        didSet { defaults.set(postfixFavorites, forKey: "ClipPostfixFavorites") }
    }

    var hasCustomNaming: Bool { filenameExample(at: .now) != "cliptext" }

    func filenameExample(at date: Date) -> String {
        let affixes = filenameAffixes(at: date)
        return decoratedClipName("cliptext", prefix: affixes.prefix, postfix: affixes.postfix)
    }

    private func filenameAffixes(at date: Date) -> (prefix: String, postfix: String) {
        (usePrefix ? prefixAffix.text(custom: prefix, at: date) : "",
         usePostfix ? postfixAffix.text(custom: postfix, at: date) : "")
    }

    init(onError: @escaping (String) -> Void, onFolderChosen: @escaping (URL, Data) -> Void) {
        self.onError = onError
        self.onFolderChosen = onFolderChosen
        if let data = defaults.data(forKey: "ClipHotkey"),
           let saved = try? JSONDecoder().decode(Shortcut.self, from: data) {
            shortcut = saved
        }
        usePrefix = defaults.bool(forKey: "UseClipPrefix")
        prefix = defaults.string(forKey: "ClipPrefix") ?? ""
        usePostfix = defaults.bool(forKey: "UseClipPostfix")
        postfix = defaults.string(forKey: "ClipPostfix") ?? ""
        prefixAffix = defaults.string(forKey: "ClipPrefixAffix").flatMap(ClipFilenameAffix.init(rawValue:)) ?? .custom
        postfixAffix = defaults.string(forKey: "ClipPostfixAffix").flatMap(ClipFilenameAffix.init(rawValue:)) ?? .custom
        prefixFavorites = defaults.stringArray(forKey: "ClipPrefixFavorites") ?? []
        postfixFavorites = defaults.stringArray(forKey: "ClipPostfixFavorites") ?? []
        if let data = defaults.data(forKey: "ClipDestination") {
            do {
                var stale = false
                let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                                  bookmarkDataIsStale: &stale)
                if stale {
                    guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileWriteNoPermission) }
                    defer { url.stopAccessingSecurityScopedResource() }
                    let bookmark = try url.bookmarkData(options: .withSecurityScope)
                    defaults.set(bookmark, forKey: "ClipDestination")
                }
                destination = url
            } catch {
                status = String(localized: "Choose the save folder again.")
            }
        }
        if destination != nil { activateShortcut() }
    }

    func chooseFolder() {
        stopRecording()
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose Where to Save Clips")
        panel.prompt = String(localized: "Use This Folder")
        panel.directoryURL = destination ?? WatchFolder.desktop.location
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setSaveFolder(url)
    }

    // AI 2026.12.08 - Persist a dropped or picked folder before changing the save destination.
    func setSaveFolder(_ url: URL) {
        do {
            let bookmark = try url.bookmarkData(options: .withSecurityScope)
            var stale = false
            let resolved = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                                   bookmarkDataIsStale: &stale)
            guard resolved.startAccessingSecurityScopedResource() else { throw CocoaError(.fileWriteNoPermission) }
            defer { resolved.stopAccessingSecurityScopedResource() }
            guard FileManager.default.isWritableFile(atPath: resolved.path) else {
                throw CocoaError(.fileWriteNoPermission)
            }
            defaults.set(bookmark, forKey: "ClipDestination")
            destination = resolved
            stopRecording()
            onFolderChosen(url, bookmark)
            activateShortcut()
        } catch {
            onError(String(localized: "Couldn’t save folder access. \(error.localizedDescription)"))
        }
    }

    func startRecording() {
        guard !recording else { stopRecording(); return }
        unregister()
        recording = true
        status = String(localized: "Press two modifiers including ⌘ or ⌃, plus a letter or number. Esc cancels.")
        recorder = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == kVK_Escape {
                self.stopRecording()
            } else if let proposed = Shortcut.record(event) {
                self.setShortcut(proposed)
            }
            return nil
        }
    }

    func stopRecording() {
        guard recording else { return }
        endRecording()
        activateShortcut()
    }

    func restoreDefault() { setShortcut(.standard) }

    private func endRecording() {
        if let recorder { NSEvent.removeMonitor(recorder) }
        recorder = nil
        recording = false
    }

    private func setShortcut(_ proposed: Shortcut) {
        endRecording()
        unregister()
        if destination != nil, !register(proposed) {
            activateShortcut()
            status = String(localized: "That shortcut is in use. Try another.")
            return
        }
        shortcut = proposed
        defaults.set(try? JSONEncoder().encode(proposed), forKey: "ClipHotkey")
        status = nil
    }

    private func activateShortcut() {
        guard destination != nil else { status = nil; return }
        if hotkey == nil, !register(shortcut) {
            status = String(localized: "Shortcut unavailable. Change it here or in System Settings.")
        } else {
            status = nil
        }
    }

    private func unregister() {
        if let hotkey { UnregisterEventHotKey(hotkey) }
        hotkey = nil
    }

    private func register(_ value: Shortcut) -> Bool {
        if eventHandler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                        EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size,
                                        nil, &id) == noErr, id.signature == 0x53434E54, id.id == 1
                else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<ClipHotkey>.fromOpaque(context).takeUnretainedValue()
                Task { @MainActor [weak owner] in owner?.saveClipboard() }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
            guard result == noErr else { return false }
        }
        return RegisterEventHotKey(value.keyCode, value.modifiers, EventHotKeyID(signature: 0x53434E54, id: 1),
                                   GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &hotkey) == noErr
    }

    // AI 2026.12.07 - Save text as RTF from either app entry point, and attachments as RTFD.
    func saveDroppedClip(from pasteboard: NSPasteboard) throws {
        _ = try save(Capture(clipboard: pasteboard))
    }

    func saveCurrentClipboard(as format: NoteFormat? = nil) throws -> URL {
        try save(Capture(clipboard: .general), as: format)
    }

    private func saveClipboard() {
        guard destination != nil, !recording else { return }
        do {
            _ = try saveCurrentClipboard()
        } catch {
            feedbackDebugLog("Couldn’t save clip: " + error.localizedDescription)
            status = error.localizedDescription
            NSSound.beep()
        }
    }

    private func save(_ capture: Capture, as requestedFormat: NoteFormat? = nil) throws -> URL {
        guard let destination, destination.startAccessingSecurityScopedResource() else {
            throw CaptureDestinationError.chooseFolder
        }
        defer { destination.stopAccessingSecurityScopedResource() }
        guard let preferred = capture.formats.first else { throw CaptureError.clipboard }
        let format = requestedFormat ?? (preferred == .rtfd ? .rtfd : .rtf)
        let markdown = format == .md && capture.isRich ? capture.text.map(ClipMarkdown.render) : nil
        let affixes = filenameAffixes(at: .now)
        let file = try saveCapture(capture, as: format, in: destination,
                                   prefix: affixes.prefix, postfix: affixes.postfix, markdown: markdown)
        status = nil
        feedbackDebugLog("Saved clip as " + file.pathExtension)
        return file
    }

    private enum CaptureDestinationError: LocalizedError {
        case chooseFolder

        var errorDescription: String? { String(localized: "Choose a save folder in SaveClipNote Settings first.") }
    }

    isolated deinit {
        if let recorder { NSEvent.removeMonitor(recorder) }
        if let hotkey { UnregisterEventHotKey(hotkey) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }
}
