import AppKit
import Observation
import OSLog
import UniformTypeIdentifiers
import UserNotifications

func feedbackDebugLog(_ message: @autoclosure () -> String) {
    #if DEBUG
    FileHandle.standardError.write(Data("[SaveClipNote] \(message())\n".utf8))
    #endif
}

enum WatchFolder: String, CaseIterable, Identifiable {
    case desktop = "Desktop"
    case downloads = "Downloads"
    case documents = "Documents"

    // AI 2026.12.07 - Localize display names while preserving paths and defaults keys.
    var title: String {
        switch self {
        case .desktop: String(localized: "Desktop")
        case .downloads: String(localized: "Downloads")
        case .documents: String(localized: "Documents")
        }
    }

    var id: String { rawValue }
    var watchKey: String { "Watch" + rawValue }
    var bookmarkKey: String { rawValue + "Bookmark" }

    var location: URL {
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home, isDirectory: true).appendingPathComponent(rawValue, isDirectory: true)
    }
}

struct AddedWatchFolder: Codable, Identifiable {
    var id = UUID()
    var path: String
    var bookmark: Data
    var isPaused: Bool?

    var title: String { URL(fileURLWithPath: path).lastPathComponent }
    var isEnabled: Bool { isPaused != true }
}

@MainActor
@Observable
final class ClipFeedback {
    private enum WatchID: Hashable {
        case builtIn(WatchFolder)
        case added(UUID)
    }

    private struct ActiveWatch {
        let path: String
        let monitor: FolderMonitor
    }
    private let defaults = UserDefaults.standard
    private let logger = Logger(subsystem: "com.metatheory.SaveClipNote", category: "Feedback")
    private var monitors: [WatchID: ActiveWatch] = [:]
    private var currentSound: NSSound?
    private(set) var addedFolders: [AddedWatchFolder] = []
    private(set) var enabledFolders: Set<WatchFolder> = []
    var foldersWatching: Set<WatchFolder> {
        Set(enabledFolders.filter { monitors[.builtIn($0)] != nil })
    }
    private(set) var authorization: UNAuthorizationStatus = .notDetermined

    var message: String?
    var beepEnabled = false { didSet { defaults.set(beepEnabled, forKey: "BeepEnabled") } }
    var beepVolume = 0.25 {
        didSet {
            defaults.set(beepVolume, forKey: "BeepVolume")
            currentSound?.volume = Float(beepVolume)
        }
    }
    private(set) var notificationsEnabled = true { didSet { defaults.set(notificationsEnabled, forKey: "NotificationsEnabled") } }
    private(set) var selectedSound = "Glass" { didSet { defaults.set(selectedSound, forKey: "SelectedSound") } }
    private(set) var importedSoundName: String?
    var hasImportedSound: Bool { importedSoundName != nil }

    init() {
        defaults.register(defaults: [
            "BeepEnabled": false, "BeepVolume": 0.25,
            "NotificationsEnabled": true, "SelectedSound": "Glass"
        ])
        beepEnabled = defaults.bool(forKey: "BeepEnabled")
        let storedVolume = defaults.double(forKey: "BeepVolume")
        beepVolume = storedVolume.isFinite ? min(max(storedVolume, 0), 1) : 0.25
        notificationsEnabled = defaults.bool(forKey: "NotificationsEnabled")
        selectedSound = defaults.string(forKey: "SelectedSound") ?? "Glass"
        importedSoundName = defaults.string(forKey: "ImportedSoundName")
        enabledFolders = Set(WatchFolder.allCases.filter { folder in
            defaults.object(forKey: folder.watchKey) as? Bool ?? (folder == .desktop)
        })
        let folders = enabledFolders.map(\.rawValue).sorted().joined(separator: ", ")
        feedbackDebugLog("Settings loaded. Enabled folders: " + (folders.isEmpty ? "none" : folders))
        for folder in enabledFolders { start(folder) }
        if let data = defaults.data(forKey: "AddedWatchFolders") {
            do {
                addedFolders = try JSONDecoder().decode([AddedWatchFolder].self, from: data)
                for folder in addedFolders where folder.isEnabled { startAddedFolder(folder) }
            } catch {
                feedbackDebugLog("Couldn’t load added watch folders: \(error.localizedDescription)")
                message = String(localized: "Couldn’t read saved watch folders. \(error.localizedDescription)")
            }
        }
    }

    func setWatching(_ enabled: Bool, folder: WatchFolder) {
        feedbackDebugLog("Watch \(folder.rawValue): \(enabled ? "on" : "off")")
        defaults.set(enabled, forKey: folder.watchKey)
        if enabled {
            enabledFolders.insert(folder)
            start(folder)
        } else {
            enabledFolders.remove(folder)
            monitors[.builtIn(folder)] = nil
        }
    }

    func grantAccess(to folder: WatchFolder) {
        feedbackDebugLog("Requesting folder access: " + folder.rawValue)
        let panel = NSOpenPanel()
        panel.title = String(localized: "Allow SaveClipNote to Watch \(folder.title)")
        panel.prompt = String(localized: "Allow")
        panel.directoryURL = folder.location
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else {
            feedbackDebugLog("Folder access picker cancelled: " + folder.rawValue)
            return
        }
        guard url.resolvingSymlinksInPath().standardizedFileURL.path == folder.location.resolvingSymlinksInPath().standardizedFileURL.path else {
            feedbackDebugLog("Folder access selection did not match: " + folder.rawValue)
            message = String(localized: "Select your \(folder.title) folder to grant access.")
            return
        }
        do {
            try saveBookmark(for: url, folder: folder)
            feedbackDebugLog("Folder access saved: " + folder.rawValue)
            setWatching(true, folder: folder)
        } catch {
            feedbackDebugLog("Couldn’t save folder access for \(folder.rawValue): \(error.localizedDescription)")
            message = String(localized: "Couldn’t save folder access. \(error.localizedDescription)")
        }
    }

    // AI 2026.12.07 - The save folder picker can also grant access for its watcher.
    func useSaveFolderAccess(_ url: URL, bookmark: Data) {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        guard let folder = WatchFolder.allCases.first(where: {
            $0.location.resolvingSymlinksInPath().standardizedFileURL.path == path
        }) else { return }
        defaults.set(bookmark, forKey: folder.bookmarkKey)
        if enabledFolders.contains(folder) { start(folder) }
    }

    private func saveBookmark(for url: URL, folder: WatchFolder) throws {
        let bookmark = try watchBookmark(for: url)
        defaults.set(bookmark, forKey: folder.bookmarkKey)
    }

    // AI 2026.12.08 - Capture Finder’s temporary grant before asking for confirmation.
    func prepareWatchFolder(_ url: URL) throws -> AddedWatchFolder {
        AddedWatchFolder(path: folderPath(for: url), bookmark: try watchBookmark(for: url))
    }

    func addWatchFolder(_ folder: AddedWatchFolder) {
        if let builtIn = WatchFolder.allCases.first(where: { folderPath(for: $0.location) == folder.path }) {
            defaults.set(folder.bookmark, forKey: builtIn.bookmarkKey)
            setWatching(true, folder: builtIn)
            return
        }

        var candidate = folder
        if let existing = addedFolders.first(where: { $0.path == folder.path }) {
            guard !isWatching(existing) else { return }
            candidate.id = existing.id
        }
        startAddedFolder(candidate)
    }

    func setWatching(_ enabled: Bool, folder: AddedWatchFolder) {
        guard let index = addedFolders.firstIndex(where: { $0.id == folder.id }) else { return }
        addedFolders[index].isPaused = enabled ? nil : true
        persistAddedFolders()
        if enabled {
            startAddedFolder(addedFolders[index])
        } else {
            monitors[.added(folder.id)] = nil
        }
    }

    func isWatching(_ folder: AddedWatchFolder) -> Bool {
        monitors[.added(folder.id)] != nil
    }

    func removeWatchFolder(_ folder: AddedWatchFolder) {
        monitors[.added(folder.id)] = nil
        addedFolders.removeAll { $0.id == folder.id }
        persistAddedFolders()
    }

    private func persistAddedFolders() {
        do {
            defaults.set(try JSONEncoder().encode(addedFolders), forKey: "AddedWatchFolders")
        } catch {
            message = String(localized: "Couldn’t save watch folders. \(error.localizedDescription)")
        }
    }

    private func startAddedFolder(_ folder: AddedWatchFolder) {
        let id = WatchID.added(folder.id)
        guard monitors[id] == nil else { return }
        do {
            var updated = folder
            let path = try startMonitor(id: id, bookmark: folder.bookmark, title: folder.title) { url in
                updated.bookmark = try watchBookmark(for: url)
            }
            updated.path = path
            if let index = addedFolders.firstIndex(where: { $0.id == folder.id }) {
                let existing = addedFolders[index]
                if path != existing.path || updated.bookmark != existing.bookmark || updated.isPaused != existing.isPaused {
                    addedFolders[index] = updated
                    persistAddedFolders()
                }
            } else {
                addedFolders.append(updated)
                persistAddedFolders()
            }
        } catch {
            presentWatchError(title: folder.title, error: error)
        }
    }

    private func start(_ folder: WatchFolder) {
        let id = WatchID.builtIn(folder)
        guard monitors[id] == nil else { return }
        guard let data = defaults.data(forKey: folder.bookmarkKey) else {
            feedbackDebugLog("Folder access needed: " + folder.rawValue)
            return
        }
        do {
            _ = try startMonitor(id: id, bookmark: data, title: folder.title) { url in
                try saveBookmark(for: url, folder: folder)
            }
        } catch {
            presentWatchError(title: folder.title, error: error)
        }
    }

    private func startMonitor(id: WatchID, bookmark: Data, title: String,
                              renewBookmark: (URL) throws -> Void) throws -> String {
        var isStale = false
        let url = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                          bookmarkDataIsStale: &isStale)
        guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
        do {
            if isStale { try renewBookmark(url) }
            let path = folderPath(for: url)
            let displayName = switch id {
            case .builtIn: title
            case .added: url.lastPathComponent
            }
            let monitor = try FolderMonitor(url: url) { [weak self] added in
                Task { @MainActor in
                    guard let self, self.monitors[id] != nil else { return }
                    await self.report(added, watchID: id, folderName: displayName)
                }
            }
            monitors[id] = ActiveWatch(path: path, monitor: monitor)
            feedbackDebugLog("Watching " + displayName)
            return path
        } catch {
            url.stopAccessingSecurityScopedResource()
            throw error
        }
    }

    private func presentWatchError(title: String, error: Error) {
        feedbackDebugLog("Couldn’t start watching \(title): \(error.localizedDescription)")
        message = String(localized: "Couldn’t watch \(title). Grant access again. \(error.localizedDescription)")
    }

    private func folderPath(for url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    private func watchBookmark(for url: URL) throws -> Data {
        try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
    }

    func refreshNotificationPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorization = settings.authorizationStatus
    }

    func setNotifications(_ enabled: Bool) {
        notificationsEnabled = enabled
        feedbackDebugLog("Notifications: \(enabled ? "on" : "off")")
        if enabled { Task { await previewNotification() } }
    }

    func previewNotification() async {
        await refreshNotificationPermission()
        if authorization == .notDetermined { await requestNotificationPermission() }
        guard notificationsEnabled, canNotify else {
            feedbackDebugLog("Sample notification skipped. Authorization status: \(authorization.rawValue)")
            return
        }
        #if DEBUG
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        feedbackDebugLog("Sending sample notification. Alert setting: \(settings.alertSetting.rawValue), style: \(settings.alertStyle.rawValue)")
        #endif
        await postNotification(filenames: ["Sample Clip.rtf"], folderName: WatchFolder.desktop.title, isPreview: true)
    }

    // AI 2026.12.07 - Report setup complete when enabled features are ready to use.
    var areWatchFoldersReady: Bool {
        let enabledAddedFolders = addedFolders.filter(\.isEnabled)
        return (!enabledFolders.isEmpty || !enabledAddedFolders.isEmpty)
            && enabledFolders.isSubset(of: foldersWatching) && enabledAddedFolders.allSatisfy { isWatching($0) }
    }

    var isNewFileFeedbackReady: Bool {
        let canPlaySound = beepEnabled && beepVolume > 0
        return notificationsEnabled ? canNotify : canPlaySound
    }

    func willShowNewFileNotification(in directory: URL) -> Bool {
        guard notificationsEnabled, canNotify else { return false }
        let path = folderPath(for: directory)
        return monitors.values.contains { $0.path == path }
    }

    private var canNotify: Bool {
        authorization == .authorized || authorization == .provisional
    }

    private func requestNotificationPermission() async {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
            await refreshNotificationPermission()
        } catch {
            await refreshNotificationPermission()
            let notificationError = error as NSError
            if notificationError.domain == UNError.errorDomain,
               notificationError.code == UNError.Code.notificationsNotAllowed.rawValue {
                authorization = .denied
            } else {
                message = String(localized: "Couldn’t request notifications. \(error.localizedDescription)")
            }
        }
    }

    private func report(_ files: [URL], watchID: WatchID, folderName: String) async {
        feedbackDebugLog("Detected \(files.count) new file(s) in \(folderName)")
        if beepEnabled { playSound() }
        guard notificationsEnabled else { return }
        await refreshNotificationPermission()
        guard notificationsEnabled, monitors[watchID] != nil, canNotify else { return }
        await postNotification(filenames: files.map(\.lastPathComponent), folderName: folderName)
    }

    private func postNotification(filenames: [String], folderName: String, isPreview: Bool = false) async {
        let content = UNMutableNotificationContent()
        let heading = String(localized: "\(filenames.count) new files", comment: "Notification heading. The number is the count of new files.")
        content.title = "\(heading) /\(folderName)/"
        // AI 2026.12.07 - Leave a blank line above the filenames.
        content.body = "\n" + filenames.prefix(3).map { "'\($0)'" }.joined(separator: "\n")
        content.sound = nil
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
            logger.info("Notification submitted. Preview: \(isPreview)")
            feedbackDebugLog(isPreview ? "Sample notification submitted" : "New-file notification submitted")
        } catch {
            feedbackDebugLog("Notification delivery failed: " + error.localizedDescription)
            logger.error("Notification delivery failed: \(error.localizedDescription, privacy: .public)")
            if isPreview { message = String(localized: "Couldn’t show the example notification. \(error.localizedDescription)") }
        }
    }

    func pickSound() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import Feedback Sound")
        panel.prompt = String(localized: "Import")
        panel.allowedContentTypes = [.audio]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            guard NSSound(contentsOf: url, byReference: true) != nil else { throw CocoaError(.fileReadCorruptFile) }
            let previous = try importedSoundURL()
            let name = url.lastPathComponent
            guard let destination = try importedSoundURL(named: name) else { return }
            try Data(contentsOf: url).write(to: destination, options: .atomic)
            if let previous, previous != destination { try? FileManager.default.removeItem(at: previous) }
            importedSoundName = name
            defaults.set(name, forKey: "ImportedSoundName")
            selectSound("Imported")
        } catch {
            message = String(localized: "Couldn’t import the sound. \(error.localizedDescription)")
        }
    }

    private func importedSoundURL(named name: String? = nil) throws -> URL? {
        guard let name = name ?? importedSoundName else { return nil }
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
        let sounds = support.appendingPathComponent("SaveClipNote Sounds", isDirectory: true)
        try FileManager.default.createDirectory(at: sounds, withIntermediateDirectories: true)
        return sounds.appendingPathComponent(name)
    }

    func selectSound(_ name: String) {
        selectedSound = name
        playSound()
    }

    func playSound() {
        currentSound?.stop()
        guard beepVolume > 0 else { return }
        let sound: NSSound?
        if selectedSound == "Imported", let url = try? importedSoundURL() {
            sound = NSSound(contentsOf: url, byReference: true)
        } else {
            sound = NSSound(named: NSSound.Name(selectedSound))?.copy() as? NSSound
        }
        currentSound = sound ?? (NSSound(named: NSSound.Name("Glass"))?.copy() as? NSSound)
        currentSound?.volume = Float(beepVolume)
        if currentSound?.play() != true {
            feedbackDebugLog("Unable to play feedback sound")
        }
    }
}
