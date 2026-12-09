import AppKit
import SwiftUI
import UniformTypeIdentifiers

private struct WorkflowArchive: FileDocument {
    static let readableContentTypes: [UTType] = [.zip]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// AI 2026.12.08 - Accept one Finder folder while the dropped URL grant is available.
private struct ClipFolderDropTarget: ViewModifier {
    @State private var targeted = false
    @State private var activeDrop: UUID?
    let receive: (URL) -> Void
    let invalidDrop: () -> Void

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(targeted ? Color.accentColor.opacity(0.13) : .clear)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(targeted ? Color.accentColor : .clear, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .allowsHitTesting(false)
            }
            .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
                guard providers.count == 1, let provider = providers.first,
                      provider.canLoadObject(ofClass: NSURL.self) else {
                    invalidDrop()
                    return false
                }
                let drop = UUID()
                activeDrop = drop
                _ = provider.loadObject(ofClass: NSURL.self) { item, _ in
                    let url = (item as? NSURL).map { $0 as URL }
                    Task { @MainActor in
                        guard activeDrop == drop else { return }
                        activeDrop = nil
                        guard let url, url.isFileURL else {
                            invalidDrop()
                            return
                        }
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
                              values.isDirectory == true, values.isPackage != true else {
                            invalidDrop()
                            return
                        }
                        receive(url)
                    }
                }
                return true
            }
    }
}

struct SettingsView: View {
    private struct SaveToast: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        let success: Bool
    }

    @Bindable var feedback: ClipFeedback
    @Bindable var capture: ClipHotkey
    let takeSaveFolderSetupPreview: () -> Bool
    @AppStorage("DidShowSaveFolderSetup") private var didShowSaveFolderSetup = false
    @AppStorage("ShowInMenuBar") private var showInMenuBar = false
    @AppStorage("QuickActionsExported") private var quickActionsExported = false
    @State private var hotkeyOpen = true
    @State private var showingSaveFolderSetup = false
    @State private var saveToast: SaveToast?
    @State private var namingOpen = true
    @State private var filenamePreviewDate = Date()
    @State private var watchPanelOpen = true
    @State private var watchOpen = true
    @State private var pendingWatchFolder: AddedWatchFolder?
    @State private var confirmingWatchFolder = false
    @State private var notificationsOpen = true
    @State private var quickActionsOpen = true
    @State private var archive: WorkflowArchive?
    @State private var exporting = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if #available(macOS 15, *) {
            settingsContent
                .containerBackground(for: .window) { settingsBackground }
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        } else {
            settingsContent.background { settingsBackground }
        }
    }

    // AI 2026.12.07 - Carry the background tint across the Settings window.
    private var settingsBackground: some View {
        Color(nsColor: .windowBackgroundColor)
            .overlay {
                LinearGradient(colors: [
                    .blue.opacity(colorScheme == .light ? 0.05 : 0),
                    .blue.opacity(colorScheme == .light ? 0.28 : 0.08)
                ], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
    }

    private var settingsContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                HStack(alignment: .top, spacing: 18) {
                    VStack(spacing: 16) {
                        hotkey
                        naming
                        if false {
                            quickActions
                        }
                    }
                    .frame(maxWidth: .infinity)
                    watchAndNotify
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(26)
        }
        .font(.system(size: 18))
        .controlSize(.large)
        .frame(minWidth: 900, minHeight: 500)
        .overlay(alignment: .bottomLeading) {
            if let saveToast {
                toastView(saveToast)
                    .padding(26)
            }
        }
        .task(id: saveToast?.id) {
            guard saveToast != nil else { return }
            do {
                try await Task.sleep(for: .seconds(4))
                saveToast = nil
            } catch {
                // A newer toast superseded this one, or Settings closed.
            }
        }
        .onChange(of: hotkeyOpen) { _, open in
            if !open { capture.stopRecording() }
        }
        .onDisappear { capture.stopRecording() }
        #if DEBUG
        .toolbar {
            ToolbarItem {
                Button { saveSettingsScreenshot() } label: {
                    Label("Save Screen", systemImage: "camera")
                }
                .help("Save a 2880 × 1800 App Store screenshot")
            }
        }
        .task { await saveRequestedScreenshot() }
        #endif
        .task { await feedback.refreshNotificationPermission() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await feedback.refreshNotificationPermission() } }
        }
        .fileExporter(isPresented: $exporting, document: archive, contentType: .zip,
                      defaultFilename: "SaveClipNote-Quick-Actions") { result in
            switch result {
            case .success:
                quickActionsExported = true
            case .failure(let error):
                feedback.message = String(localized: "Couldn’t export Quick Actions. \(error.localizedDescription)")
            }
        }
        .alert("SaveClipNote", isPresented: Binding(
            get: { feedback.message != nil },
            set: { if !$0 { feedback.message = nil } }
        )) {
            Button("OK", role: .cancel) { feedback.message = nil }
        } message: {
            Text(feedback.message ?? "")
        }
    }

    // AI 2026.12.07 - Make Settings the setup and onboarding screen.
    private var header: some View {
        HStack(spacing: 20) {
            Button(action: saveFromIcon) {
                Image(nsImage: Bundle.main.url(forResource: "SaveClipNote-icon-512-v3", withExtension: "png")
                    .flatMap(NSImage.init(contentsOf:)) ?? NSApp.applicationIconImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 88, height: 88)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Save clipboard")
            .accessibilityHint("Save the current clipboard to your save folder.")
            .help("Save clipboard")
            VStack(alignment: .leading, spacing: 5) {
                // AI 2026.12.07 - Keep the website and publisher visible in Settings.
                HStack(alignment: .top) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("SaveClipNote")
                            .font(.system(size: 38, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                            // AI 2026.12.07 - Identify the exact build from the running app bundle.
                            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
                            let displayVersion = build.map { "v\(version) (\($0))" } ?? "v\(version)"
                            let spokenVersion = build.map { String(localized: "Version \(version), build \($0)") }
                                ?? String(localized: "Version \(version)")
                            Text(verbatim: displayVersion)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .accessibilityLabel(spokenVersion)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Link("SaveClipNote.netlify.app", destination: SaveClipNoteApp.website)
                            .font(.system(size: 15, weight: .semibold))
                            .accessibilityLabel("SaveClipNote website")
                        Text("by 1AlgorithmicArtisan")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                        Text(verbatim: "Jean Tantra")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)
                }
                Text("See it. Select it. Copy it. Hotkey to save.")
                    .font(.system(size: 22, weight: .semibold))
                Text("Save an RTF file without switching apps. Preview it with Space Bar in Finder.")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            // AI 2026.12.07 - Give the top branding area its own visible gradient.
            RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(
                    colors: [.indigo.opacity(colorScheme == .light ? 0.18 : 0.28),
                             .blue.opacity(colorScheme == .light ? 0.09 : 0.14)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
        }
    }

    // AI 2026.12.07 - Confirm icon saves without a modal or a duplicate system notification.
    private func saveFromIcon() {
        guard capture.folderName != nil else {
            showingSaveFolderSetup = true
            return
        }
        do {
            let file = try capture.saveCurrentClipboard()
            let directory = file.deletingLastPathComponent()
            let notice = feedback.willShowNewFileNotification(in: directory) ? " " + String(localized: "New-file notification is on.") : ""
            saveToast = SaveToast(title: String(localized: "Saved to \(directory.lastPathComponent)"),
                                  detail: "‘\(file.lastPathComponent)’." + notice, success: true)
        } catch {
            saveToast = SaveToast(title: String(localized: "Couldn’t save clipboard"),
                                  detail: error.localizedDescription, success: false)
        }
    }

    private func toastView(_ toast: SaveToast) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: toast.success ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundStyle(toast.success ? Color.green : Color.orange)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(toast.title).font(.system(size: 17, weight: .semibold))
                Text(toast.detail).font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .padding(12)
        .frame(maxWidth: 390, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.15))
        }
        .shadow(color: .black.opacity(0.22), radius: 9, y: 3)
        .accessibilityElement(children: .combine)
        .allowsHitTesting(false)
    }

    private var hotkey: some View {
        settingsSection("Hotkey & destination folder", icon: "keyboard", expanded: $hotkeyOpen,
                        isSet: capture.isShortcutReady,
                        hint: "Set the save hotkey or show SaveClipNote in the menu bar. Drop a folder from Finder onto Save to, or use the folder picker.",
                        setupAction: capture.folderName == nil ? { showingSaveFolderSetup = true } : nil) {
            Divider()
            HStack {
                Text("Hotkey")
                Text(capture.shortcutLabel)
                    .font(.system(size: 20, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                Spacer()
                if capture.shortcutLabel != "⌃⌥⌘S" && !capture.recording {
                    Button("Reset") { capture.restoreDefault() }
                }
                Button(capture.recording ? String(localized: "Cancel") : String(localized: "Change…")) { capture.startRecording() }
                    .buttonStyle(.bordered)
            }
            if let status = capture.status {
                Text(status).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Group {
                    if let folderName = capture.folderName {
                        Text("Save to \(folderName)").lineLimit(1)
                    } else {
                        Text("Folder access required").foregroundStyle(.secondary)
                    }
                }
                .help("Drop a folder here to set the save destination.")
                Spacer()
                if capture.folderName == nil {
                    Button("Change Folder…") { capture.chooseFolder() }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Change Folder…") { capture.chooseFolder() }
                        .buttonStyle(.bordered)
                }
            }
            .contentShape(Rectangle())
            .modifier(ClipFolderDropTarget(receive: capture.setSaveFolder, invalidDrop: showInvalidFolderDrop))
            Divider()
            Toggle("Show SaveClipNote in menu bar", isOn: $showInMenuBar)
                .toggleStyle(.checkbox)
        }
        .alert("Choose a save folder", isPresented: $showingSaveFolderSetup) {
            Button("Cancel", role: .cancel) {}
            Button("Select Folder") {
                Task { @MainActor in capture.chooseFolder() }
            }
        } message: {
            Text("Choose where SaveClipNote should save clips. Desktop is suggested. Your shortcut is \(capture.shortcutLabel).")
        }
        .task {
            if takeSaveFolderSetupPreview() {
                showingSaveFolderSetup = true
                return
            }
            guard !didShowSaveFolderSetup, capture.folderName == nil else { return }
            didShowSaveFolderSetup = true
            showingSaveFolderSetup = true
        }
    }

    private var naming: some View {
        settingsSection("File naming", icon: "textformat", expanded: $namingOpen,
                        isSet: capture.hasCustomNaming,
                        hint: "Add custom text, the date, or the date and time to filenames.") {
            Divider()
            // AI 2026.12.08 - Keep the timestamp preview still while editing filename options.
            FilenameAffixRow(title: "Prefix", identifier: "prefix", value: $capture.prefix,
                             enabled: $capture.usePrefix, mode: $capture.prefixAffix,
                             favorites: $capture.prefixFavorites, example: "🔶ClipNote", date: filenamePreviewDate)
            FilenameAffixRow(title: "Postfix", identifier: "postfix", value: $capture.postfix,
                             enabled: $capture.usePostfix, mode: $capture.postfixAffix,
                             favorites: $capture.postfixFavorites, example: "makeWithClipNote", date: filenamePreviewDate)
            Text("Example: '\(capture.filenameExample(at: filenamePreviewDate))'")
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .accessibilityIdentifier("filenameExample")
        }
    }

    private func sectionHeader(_ titleResource: LocalizedStringResource, icon: String? = nil, expanded: Binding<Bool>,
                               isSet: Bool? = nil, hint: LocalizedStringResource,
                               setupAction: (() -> Void)? = nil) -> some View {
        let title = String(localized: titleResource)
        let hint = String(localized: hint)
        let disclosure = expanded.wrappedValue ? String(localized: "Expanded") : String(localized: "Collapsed")
        let status = isSet.map { $0 ? String(localized: "Set") : String(localized: "Not set") }
        let tip = status.map { $0 + ". " + hint } ?? hint

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button {
                    expanded.wrappedValue.toggle()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: expanded.wrappedValue ? "chevron.down" : "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 12)
                            .accessibilityHidden(true)
                        if let icon {
                            Label(title, systemImage: icon)
                        } else {
                            Text(title)
                        }
                        Spacer(minLength: 8)
                        if let isSet, setupAction == nil {
                            readinessIcon(isSet).accessibilityHidden(true)
                        }
                    }
                    .font(.system(size: 19, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 13)
                    .padding(.top, 9)
                    .padding(.bottom, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(status.map { $0 + ", " + disclosure.lowercased() } ?? disclosure)
                .accessibilityHint(hint)

                if let setupAction {
                    Button(action: setupAction) {
                        readinessIcon(false)
                            .frame(width: 42)
                            .padding(.top, 9)
                            .padding(.bottom, 5)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Set up save folder")
                }
            }
            Text(tip)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 13)
                .padding(.bottom, 8)
                .accessibilityHidden(true)
        }
    }

    private func readinessIcon(_ isSet: Bool) -> some View {
        Image(systemName: isSet ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(isSet ? Color.green : Color.secondary)
    }

    private func settingsSection<Content: View>(_ titleResource: LocalizedStringResource, icon: String, expanded: Binding<Bool>,
                                                isSet: Bool? = nil, hint: LocalizedStringResource, rowSpacing: CGFloat = 9,
                                                setupAction: (() -> Void)? = nil,
                                                @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(titleResource, icon: icon, expanded: expanded, isSet: isSet, hint: hint,
                          setupAction: setupAction)
            if expanded.wrappedValue {
                VStack(alignment: .leading, spacing: rowSpacing) { content() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 13)
                    .padding(.bottom, 13)
            }
        }
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.12))
                .allowsHitTesting(false)
        }
    }

    // AI 2026.12.07 - Give folder watching and notifications one shared visual group.
    private var watchAndNotify: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader("Watch & Notify", expanded: $watchPanelOpen,
                          isSet: feedback.areWatchFoldersReady && feedback.isNewFileFeedbackReady,
                          hint: "Get a beep or banner for new files.")
            if watchPanelOpen {
                VStack(spacing: 8) {
                    watchFolders
                    newFiles
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
        }
        .background(Color.teal.opacity(0.13), in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.teal.opacity(0.26))
                .allowsHitTesting(false)
        }
    }

    private var watchFolders: some View {
        settingsSection("Folders to watch", icon: "folder", expanded: $watchOpen,
                        isSet: feedback.areWatchFoldersReady,
                        hint: "Enable folders and allow access to each.", rowSpacing: 7) {
            Divider()
            ForEach(WatchFolder.allCases) { folder in
                HStack {
                    Toggle(isOn: Binding(
                        get: { feedback.enabledFolders.contains(folder) },
                        set: { feedback.setWatching($0, folder: folder) }
                    )) {
                        Label("Watch \(folder.title)", systemImage: "folder")
                    }
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("watch" + folder.rawValue)

                    Spacer()
                    if feedback.foldersWatching.contains(folder) {
                        Text("Watching").foregroundStyle(.secondary)
                    } else if feedback.enabledFolders.contains(folder) {
                        Button("Allow Access…") { feedback.grantAccess(to: folder) }
                            .buttonStyle(.borderedProminent)
                            .tint(.blue)
                            .accessibilityLabel(String(localized: "Allow access to \(folder.title)"))
                            .accessibilityIdentifier("allow" + folder.rawValue)
                    }
                }
            }
            ForEach(feedback.addedFolders) { folder in
                HStack {
                    Toggle(isOn: Binding(
                        get: { folder.isEnabled },
                        set: { feedback.setWatching($0, folder: folder) }
                    )) {
                        Label {
                            Text(verbatim: folder.title)
                        } icon: {
                            Image(systemName: "folder")
                        }
                        .lineLimit(1)
                        .truncationMode(.middle)
                    }
                    .toggleStyle(.checkbox)
                    .help(folder.path)
                    Spacer()
                    if feedback.isWatching(folder) {
                        Text("Watching").foregroundStyle(.secondary)
                    } else if folder.isEnabled {
                        Text("Drop again to allow access").foregroundStyle(.secondary)
                    }
                    Button("Remove", role: .destructive) { feedback.removeWatchFolder(folder) }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove \(folder.title)")
                }
            }
            HStack {
                Button(action: chooseWatchFolder) {
                    Label("Add Folder", systemImage: "plus")
                }
                .controlSize(.small)
                .accessibilityIdentifier("chooseWatchFolder")
                Text("Drop another folder here")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
        .modifier(ClipFolderDropTarget(
            receive: { prepareWatchFolder($0, confirmDrop: true) },
            invalidDrop: showInvalidFolderDrop
        ))
        .alert("Watch this folder?", isPresented: $confirmingWatchFolder, presenting: pendingWatchFolder) { folder in
            Button("Cancel", role: .cancel) { pendingWatchFolder = nil }
            Button("Watch Folder") {
                feedback.addWatchFolder(folder)
                pendingWatchFolder = nil
            }
        } message: { folder in
            Text(verbatim: folder.path)
        }
    }

    private func chooseWatchFolder() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Folders to watch")
        panel.prompt = String(localized: "Watch Folder")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        prepareWatchFolder(url, confirmDrop: false)
    }

    private func prepareWatchFolder(_ url: URL, confirmDrop: Bool) {
        guard !confirmingWatchFolder else { return }
        do {
            let folder = try feedback.prepareWatchFolder(url)
            if confirmDrop {
                pendingWatchFolder = folder
                confirmingWatchFolder = true
            } else {
                feedback.addWatchFolder(folder)
            }
        } catch {
            feedback.message = String(localized: "Couldn’t save folder access. \(error.localizedDescription)")
        }
    }

    private func showInvalidFolderDrop() {
        feedback.message = String(localized: "Drop one folder from Finder.")
    }

    private var newFiles: some View {
        settingsSection("New file notifications", icon: "bell", expanded: $notificationsOpen,
                        isSet: feedback.isNewFileFeedbackReady,
                        hint: "Banners need notification permission.", rowSpacing: 7) {
            Divider()
            Toggle(isOn: $feedback.beepEnabled) {
                HStack(spacing: 5) {
                    Text("Beep")
                    Image(systemName: "speaker.wave.2")
                        .accessibilityHidden(true)
                }
            }
            .toggleStyle(.checkbox)
            .accessibilityIdentifier("beep")
            HStack {
                Picker("Sound", selection: Binding(
                    get: { feedback.selectedSound },
                    set: { feedback.selectSound($0) }
                )) {
                    ForEach(["Glass", "Ping", "Tink", "Bottle", "Hero", "Pop", "Purr", "Sosumi"], id: \.self) { Text($0) }
                    if let name = feedback.importedSoundName { Text(name).tag("Imported") }
                }
                .accessibilityIdentifier("sound")
                Button("Play") { feedback.playSound() }
                    .accessibilityIdentifier("playSound")
                Button("Import Sound…") { feedback.pickSound() }
                    .accessibilityIdentifier("importSound")
            }
            LabeledContent("Beep volume") {
                HStack {
                    Slider(value: $feedback.beepVolume, in: 0...1, step: 0.01, onEditingChanged: { editing in
                        if !editing { feedback.playSound() }
                    }) {
                        Text("Beep volume")
                    }
                    .labelsHidden()
                    .accessibilityIdentifier("beepVolume")
                    Text(feedback.beepVolume, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 46, alignment: .trailing)
                }
            }
            Divider()
            Toggle("Show a notification", isOn: Binding(
                get: { feedback.notificationsEnabled },
                set: { feedback.setNotifications($0) }
            ))
                .toggleStyle(.checkbox)
                .accessibilityIdentifier("notify")
            if feedback.notificationsEnabled {
                if feedback.authorization == .notDetermined {
                    Button("Allow Notifications…") { Task { await feedback.previewNotification() } }
                        .buttonStyle(.borderedProminent)
                        .tint(.blue)
                        .accessibilityIdentifier("allowNotifications")
                } else if feedback.authorization == .denied {
                    Text("Allow SaveClipNote in System Settings → Notifications to show banners.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var quickActions: some View {
        settingsSection("Quick Actions", icon: "square.and.arrow.up", expanded: $quickActionsOpen,
                        isSet: quickActionsExported,
                        hint: "The checkmark confirms export. Install the workflows to save with SaveClipNote closed.") {
            Button("Export Quick Actions…") { export() }
                .accessibilityIdentifier("exportQuickActions")
            Text("Install in ~/Library/Services, then assign a Services shortcut in System Settings.")
                .foregroundStyle(.secondary)
        }
    }

    private func export() {
        do {
            guard let url = Bundle.main.url(forResource: "SaveClipNote-Quick-Actions", withExtension: "zip") else {
                throw CocoaError(.fileNoSuchFile)
            }
            archive = try WorkflowArchive(data: Data(contentsOf: url))
            exporting = true
        } catch {
            feedback.message = String(localized: "Couldn’t prepare the Quick Actions. \(error.localizedDescription)")
        }
    }
}
