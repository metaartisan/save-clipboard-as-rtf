import AppKit
import SwiftUI
import UserNotifications

// AI 2026.12.07 - Offer the same clipboard formats in both app menus.
private enum ClipSaveMenuItem: String, CaseIterable {
    case automatic
    case markdown
    case plainText

    // AI 2026.12.07 - Keep the menu command identifier independent of its localized title.
    var title: String {
        switch self {
        case .automatic: "SaveClipNote"
        case .markdown: String(localized: "SaveClipNote as Markdown")
        case .plainText: String(localized: "SaveClipNote as Text")
        }
    }

    var format: NoteFormat? {
        switch self {
        case .automatic: nil
        case .markdown: .md
        case .plainText: .txt
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    #if DEBUG
    private var previewSaveFolderSetup = NSEvent.modifierFlags.contains(.option)
    #endif

    private(set) lazy var preferences = ClipFeedback()
    private(set) lazy var capture = ClipHotkey(
        onError: { [weak self] in self?.preferences.message = $0 },
        onFolderChosen: { [weak self] in self?.preferences.useSaveFolderAccess($0, bookmark: $1) }
    )

    func takeSaveFolderSetupPreview() -> Bool {
        #if DEBUG
        defer { previewSaveFolderSetup = false }
        return previewSaveFolderSetup
        #else
        return false
        #endif
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        // AI 2026.12.07 - Receive dragged selections through the app’s macOS Service.
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        #if DEBUG
        // AI 2026.12.07 - Refresh the Dock tile when the debugger launch shows a cached icon.
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = icon
            feedbackDebugLog("Set Debug Dock icon from " + url.lastPathComponent)
        }
        #endif
        feedbackDebugLog("Launched from " + Bundle.main.bundlePath)
    }

    @objc func saveDroppedClip(_ pasteboard: NSPasteboard, userData: String?,
                               error errorPointer: AutoreleasingUnsafeMutablePointer<NSString?>?) {
        do {
            try capture.saveDroppedClip(from: pasteboard)
        } catch {
            errorPointer?.pointee = error.localizedDescription as NSString
        }
    }

    // AI 2026.12.07 - Let the Dock menu save the clipboard while Settings is closed.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        for command in ClipSaveMenuItem.allCases {
            let item = menu.addItem(withTitle: command.title, action: #selector(selectDockSaveFormat(_:)),
                                    keyEquivalent: "")
            item.target = self
            item.representedObject = command.rawValue
        }
        return menu
    }

    @objc private func selectDockSaveFormat(_ item: NSMenuItem) {
        guard let title = item.representedObject as? String,
              let command = ClipSaveMenuItem(rawValue: title) else { return }
        saveClipFromMenu(as: command.format)
    }

    func saveClipFromMenu(as format: NoteFormat?) {
        do {
            _ = try capture.saveCurrentClipboard(as: format)
        } catch {
            let alert = NSAlert()
            alert.messageText = String(localized: "Couldn’t save clipboard")
            alert.informativeText = error.localizedDescription
            if capture.folderName == nil {
                alert.addButton(withTitle: String(localized: "Choose Folder…"))
                alert.addButton(withTitle: String(localized: "Cancel"))
                if alert.runModal() == .alertFirstButtonReturn { capture.chooseFolder() }
            } else {
                alert.addButton(withTitle: String(localized: "OK"))
                alert.runModal()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        feedbackDebugLog("Foreground notification received. Requesting a banner")
        return [.banner, .sound]
    }
}

@main
struct SaveClipNoteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage("ShowInMenuBar") private var showInMenuBar = false

    static let website = URL(string: "https://saveclipnote.netlify.app/")!
    private static let privacyPage = URL(string: "#privacy", relativeTo: website)!.absoluteURL
    private static let supportPage = URL(string: "#support", relativeTo: website)!.absoluteURL

    var body: some Scene {
        Window("SaveClipNote Settings", id: "settings") {
            let settings = SettingsView(feedback: appDelegate.preferences, capture: appDelegate.capture,
                                        takeSaveFolderSetupPreview: appDelegate.takeSaveFolderSetupPreview)
            if #available(macOS 15.0, *) {
                settings
                    .windowDismissBehavior(.disabled)
                    .windowResizeBehavior(.disabled)
                    .windowFullScreenBehavior(.disabled)
            } else {
                settings
                    .background(SettingsWindowControls())
            }
        }
        .defaultSize(width: 1000, height: 740)
        .windowResizability(.contentMinSize)
        .commands {
            // AI 2026.12.07 - Open the site and its support sections on request.
            CommandGroup(replacing: .help) {
                Button("SaveClipNote Website") {
                    NSWorkspace.shared.open(Self.website)
                }
                Button("Privacy Policy") {
                    NSWorkspace.shared.open(Self.privacyPage)
                }
                Button("Support") {
                    NSWorkspace.shared.open(Self.supportPage)
                }
            }
        }

        // AI 2026.12.07 - Add an opt-in menu bar shortcut to the same clipboard save.
        MenuBarExtra("SaveClipNote", systemImage: "doc.on.clipboard", isInserted: $showInMenuBar) {
            ForEach(ClipSaveMenuItem.allCases, id: \.self) { command in
                Button(command.title) { appDelegate.saveClipFromMenu(as: command.format) }
            }
            Divider()
            Button("Quit") { NSApp.terminate(nil) }
        }
        .menuBarExtraStyle(.menu)
    }
}

// AI 2026.12.07 - Apply the same Settings window restrictions on macOS 14.
private struct SettingsWindowControls: NSViewRepresentable {
    func makeNSView(context: Context) -> SettingsWindowAttachment {
        SettingsWindowAttachment()
    }

    func updateNSView(_ nsView: SettingsWindowAttachment, context: Context) {}
}

private final class SettingsWindowAttachment: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.styleMask.subtract([.closable, .resizable])
        window.collectionBehavior.insert(.fullScreenNone)
    }
}
