import Combine
import Foundation
@_exported import NotchNotesCore

@MainActor
final class NoteStore: ObservableObject {
    @Published private(set) var tabs: [NoteTab]
    @Published private(set) var activeTabID: UUID
    @Published private(set) var storageDirectoryURL: URL?
    @Published private(set) var isUsingCustomStorageDirectory: Bool
    @Published private var closedTabIDs: Set<UUID>

    var onStorageDirectoryChanged: ((URL) -> Void)?

    private static let saveDelay: TimeInterval = 0.18
    private static let closedTabsKey = "notchNotes.closedTabIDs.v1"

    private struct DeletedNote {
        let tab: NoteTab
        let index: Int
    }

    private let defaults: UserDefaults
    private(set) var archiveURL: URL?
    private let persistenceQueue = DispatchQueue(label: "io.github.oiloil.NotchNotes.persistence")
    private var pendingSave: DispatchWorkItem?
    private var isDirty = false
    private var recentlyDeletedNote: DeletedNote?

    init(
        defaults: UserDefaults = NoteStore.defaultUserDefaults(),
        archiveURL: URL? = nil
    ) {
        let resolvedArchiveURL = archiveURL ?? NoteStorage.activeArchiveURL(defaults: defaults)
        self.defaults = defaults
        self.archiveURL = resolvedArchiveURL
        self.storageDirectoryURL = resolvedArchiveURL?.deletingLastPathComponent().standardizedFileURL
        self.isUsingCustomStorageDirectory = NoteStorage.customDataDirectoryURL(in: defaults) != nil
        closedTabIDs = Set((defaults.stringArray(forKey: Self.closedTabsKey) ?? []).compactMap(UUID.init(uuidString:)))

        let initialState = Self.loadStateSynchronized(defaults: defaults, archiveURL: resolvedArchiveURL)
        tabs = initialState.tabs
        activeTabID = initialState.activeTabID
        activeTabID = visibleTabID(preferred: activeTabID)

        if resolvedArchiveURL == nil {
            persistNow()
        }
    }

    var displayStoragePath: String {
        guard let path = storageDirectoryURL?.path, !path.isEmpty else {
            return ""
        }
        return (path as NSString).abbreviatingWithTildeInPath
    }

    var text: String {
        tabs[activeIndex].text
    }

    var openTabs: [NoteTab] {
        tabs.filter { !closedTabIDs.contains($0.id) }
    }

    func updateText(_ nextText: String) {
        guard tabs[activeIndex].text != nextText else { return }
        tabs[activeIndex].text = nextText
        clampSelection(for: tabs[activeIndex].id)
        scheduleSave()
    }

    @discardableResult
    func updateText(_ nextText: String, for id: UUID) -> NoteTab? {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return nil }
        if tabs[index].text != nextText {
            tabs[index].text = nextText
            clampSelection(for: id)
            scheduleSave()
        }
        return tabs[index]
    }

    @discardableResult
    func appendText(_ appendedText: String, to id: UUID, insertNewlineIfNeeded: Bool = true) -> NoteTab? {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return nil }
        let current = tabs[index].text
        let needsNewline = insertNewlineIfNeeded && !current.isEmpty && !current.hasSuffix("\n")
        let nextText = needsNewline ? current + "\n" + appendedText : current + appendedText
        return updateText(nextText, for: id)
    }

    func clear() {
        updateText("")
        updateSelection(for: activeTabID, range: NSRange(location: 0, length: 0))
    }

    func addTab() {
        _ = addTab(text: "", select: true)
    }

    func openMarkdownFile(_ url: URL) throws {
        guard let archiveURL else { throw StorageDirectoryError.defaultDirectoryUnavailable }
        flush()
        let snapshot = try NoteStorage.openMarkdownFile(url, in: archiveURL)
        let recoveryData = try JSONEncoder().encode(snapshot)
        tabs = snapshot.tabs
        reopenTabIfNeeded(snapshot.activeTabID)
        activeTabID = snapshot.activeTabID
        NoteStorage.writeDefaultsSnapshot(snapshot, archiveData: recoveryData, defaults: defaults)
    }

    @discardableResult
    func addTab(text: String, select: Bool) -> NoteTab {
        let tab = NoteTab(text: text)
        tabs.append(tab)
        if select {
            activeTabID = tab.id
        }
        scheduleSave()
        return tab
    }

    func removeActiveTab() {
        removeTab(activeTabID)
    }

    func closeTab(_ id: UUID) {
        let open = openTabs
        guard open.count > 1, let index = open.firstIndex(where: { $0.id == id }) else { return }
        if open[index].text.allSatisfy(\.isWhitespace) {
            removeTab(id, rememberForUndo: false)
            return
        }
        closedTabIDs.insert(id)
        saveClosedTabs()
        if activeTabID == id {
            let remaining = openTabs
            selectTab(remaining[min(index, remaining.count - 1)].id)
        }
    }

    func removeTab(_ id: UUID, rememberForUndo: Bool = true) {
        guard tabs.count > 1,
              let removedIndex = tabs.firstIndex(where: { $0.id == id }) else {
            return
        }

        let wasActive = id == activeTabID
        let removed = tabs.remove(at: removedIndex)
        if rememberForUndo {
            recentlyDeletedNote = DeletedNote(tab: removed, index: removedIndex)
        }
        reopenTabIfNeeded(id)
        if wasActive {
            let nextIndex = min(removedIndex, tabs.count - 1)
            activeTabID = visibleTabID(preferred: tabs[nextIndex].id)
        }
        scheduleSave()
    }

    func restoreLastDeletedTab() {
        guard let recentlyDeletedNote else { return }
        var tab = recentlyDeletedNote.tab
        if let bundleID = tab.applicationBundleIdentifier, noteID(boundTo: bundleID) != nil {
            tab.applicationBundleIdentifier = nil
        }
        let insertionIndex = min(max(recentlyDeletedNote.index, 0), tabs.count)
        tabs.insert(tab, at: insertionIndex)
        reopenTabIfNeeded(tab.id)
        activeTabID = tab.id
        self.recentlyDeletedNote = nil
        scheduleSave()
    }

    func selectTab(_ id: UUID) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        reopenTabIfNeeded(id)
        guard activeTabID != id else { return }
        activeTabID = id
        scheduleSave()
    }

    private func visibleTabID(preferred: UUID) -> UUID {
        if !closedTabIDs.contains(preferred) { return preferred }
        if let visible = openTabs.first { return visible.id }
        reopenTabIfNeeded(preferred)
        return preferred
    }

    private func reopenTabIfNeeded(_ id: UUID) {
        guard closedTabIDs.contains(id) else { return }
        closedTabIDs.remove(id)
        saveClosedTabs()
    }

    private func saveClosedTabs() {
        defaults.set(closedTabIDs.map(\.uuidString).sorted(), forKey: Self.closedTabsKey)
    }

    func setTitle(_ value: String, for id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = normalized.isEmpty ? nil : normalized
        guard tabs[index].customTitle != title else { return }
        tabs[index].customTitle = title
        scheduleSave()
    }

    func noteID(boundTo bundleID: String) -> UUID? {
        tabs.first { $0.applicationBundleIdentifier == bundleID }?.id
    }

    @discardableResult
    func bindApplication(_ bundleID: String?, to id: UUID, moveExistingBinding: Bool = false) -> Bool {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return false }
        guard tabs[index].applicationBundleIdentifier != bundleID else { return true }
        var updated = tabs
        if let bundleID, let previousOwner = tabs.firstIndex(where: { $0.applicationBundleIdentifier == bundleID }) {
            guard moveExistingBinding else { return false }
            updated[previousOwner].applicationBundleIdentifier = nil
        }
        updated[index].applicationBundleIdentifier = bundleID
        tabs = updated
        scheduleSave()
        return true
    }

    func updateSelection(for id: UUID, range: NSRange) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let clamped = clampedRange(range, text: tabs[index].text)
        guard tabs[index].selectionLocation != clamped.location
                || tabs[index].selectionLength != clamped.length else {
            return
        }
        tabs[index].selectionLocation = clamped.location
        tabs[index].selectionLength = clamped.length
        scheduleSave()
    }

    func selectionRange(for id: UUID) -> NSRange {
        guard let tab = tabs.first(where: { $0.id == id }) else {
            return NSRange(location: 0, length: 0)
        }

        return clampedRange(
            NSRange(location: tab.selectionLocation ?? 0, length: tab.selectionLength ?? 0),
            text: tab.text
        )
    }

    func title(for id: UUID, language: AppLanguage = .english) -> String {
        let untitled = AppStrings(language: language).untitledNote
        guard let index = tabs.firstIndex(where: { $0.id == id }) else {
            return untitled
        }

        return tabs[index].displayTitle(index: index, untitledPrefix: untitled)
    }

    var canRestoreDeletedNote: Bool {
        recentlyDeletedNote != nil
    }

    func flush(waitForDisk: Bool = true) {
        pendingSave?.cancel()
        pendingSave = nil
        if isDirty {
            persistNow()
        }
        if waitForDisk {
            persistenceQueue.sync {}
        }
    }

    func flushAsync() async {
        flush(waitForDisk: false)
        await withCheckedContinuation { continuation in
            persistenceQueue.async { continuation.resume() }
        }
    }

    @discardableResult
    func switchStorageDirectory(
        to destinationDirectoryURL: URL,
        persistAsCustom: Bool = true
    ) throws -> StorageDirectorySwitchResult {
        let standardizedDestination = destinationDirectoryURL.standardizedFileURL
        let builtInDefault = NoteStorage.builtInDefaultDataDirectoryURL()?.standardizedFileURL
        let resolvedDestination = standardizedDestination.resolvingSymlinksInPath().standardizedFileURL
        let resolvedBuiltInDefault = builtInDefault?.resolvingSymlinksInPath().standardizedFileURL
        let shouldPersistCustom = persistAsCustom && resolvedDestination != resolvedBuiltInDefault

        if let currentDirectory = storageDirectoryURL?.standardizedFileURL,
           currentDirectory.resolvingSymlinksInPath().standardizedFileURL == resolvedDestination {
            NoteStorage.setCustomDataDirectoryURL(
                shouldPersistCustom ? standardizedDestination : nil,
                in: defaults,
                synchronize: true
            )
            isUsingCustomStorageDirectory = shouldPersistCustom
            return .unchanged(directoryURL: standardizedDestination)
        }

        // Validate destination before flushing or mutating any state.
        let validatedDirectory = try NoteStorage.validateWritableDirectory(standardizedDestination)

        // Ensure the current directory has the latest notes persisted on disk
        // so previous data is never lost regardless of switch outcome.
        flush(waitForDisk: true)
        let previousDirectoryURL = storageDirectoryURL?.standardizedFileURL
        let targetArchiveURL = validatedDirectory.appendingPathComponent("notes.json")

        let switchResult: StorageDirectorySwitchResult = try NoteStorage.withExclusiveFileLock(
            for: targetArchiveURL
        ) {
            var snapshot: PersistedNotes
            let result: StorageDirectorySwitchResult
            if NoteStorage.hasStoredNotes(at: targetArchiveURL) {
                snapshot = try NoteStorage.openNotes(at: targetArchiveURL)
                result = .loadedExistingNotes(
                    directoryURL: validatedDirectory,
                    noteCount: snapshot.tabs.count,
                    previousDirectoryURL: previousDirectoryURL
                )
            } else {
                snapshot = PersistedNotes(tabs: tabs, activeTabID: activeTabID, savedAt: Date())
                do {
                    try Self.migrateImagesDirectoryIfNeeded(from: previousDirectoryURL, to: validatedDirectory)
                    try NoteStorage.writeNotes(snapshot, to: targetArchiveURL, copyingNamesFrom: previousDirectoryURL)
                } catch {
                    throw StorageDirectoryError.migrationFailed(error.localizedDescription)
                }
                result = .migratedCurrentNotes(
                    directoryURL: validatedDirectory,
                    noteCount: snapshot.tabs.count
                )
            }

            if !snapshot.tabs.contains(where: { $0.id == snapshot.activeTabID }) {
                snapshot.activeTabID = snapshot.tabs[0].id
            }
            let archiveData = try JSONEncoder().encode(snapshot)
            recentlyDeletedNote = nil
            archiveURL = targetArchiveURL
            storageDirectoryURL = validatedDirectory
            tabs = snapshot.tabs
            activeTabID = visibleTabID(preferred: snapshot.activeTabID)
            NoteStorage.writeDefaultsSnapshot(snapshot, archiveData: archiveData, defaults: defaults, synchronize: true)
            NoteStorage.setCustomDataDirectoryURL(
                shouldPersistCustom ? validatedDirectory : nil, in: defaults, synchronize: true
            )
            isUsingCustomStorageDirectory = shouldPersistCustom
            return result
        }

        onStorageDirectoryChanged?(validatedDirectory)
        return switchResult
    }

    private static func migrateImagesDirectoryIfNeeded(
        from sourceBaseURL: URL?,
        to destinationBaseURL: URL
    ) throws {
        guard let sourceBaseURL else { return }
        let fileManager = FileManager.default
        let sourceImagesURL = sourceBaseURL
            .appendingPathComponent("Images", isDirectory: true)
            .resolvingSymlinksInPath()
            .standardizedFileURL
        let destinationImagesURL = destinationBaseURL
            .appendingPathComponent("Images", isDirectory: true)
            .resolvingSymlinksInPath()
            .standardizedFileURL

        guard sourceImagesURL != destinationImagesURL else { return }
        // Guard against recursive nesting if destination lies inside source Images/.
        guard !destinationImagesURL.path.hasPrefix(sourceImagesURL.path + "/") else { return }

        var sourceIsDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: sourceImagesURL.path, isDirectory: &sourceIsDirectory),
              sourceIsDirectory.boolValue else {
            return
        }

        let contents = try fileManager.contentsOfDirectory(
            at: sourceImagesURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        guard !contents.isEmpty else { return }
        try fileManager.createDirectory(at: destinationImagesURL, withIntermediateDirectories: true)

        for itemURL in contents {
            let values = try? itemURL.resourceValues(forKeys: [.isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            let targetURL = destinationImagesURL.appendingPathComponent(itemURL.lastPathComponent)
            guard !fileManager.fileExists(atPath: targetURL.path) else { continue }
            try fileManager.copyItem(at: itemURL, to: targetURL)
        }
    }

    @discardableResult
    func resetStorageDirectoryToDefault(
        defaultDirectoryURL: URL? = nil
    ) throws -> StorageDirectorySwitchResult {
        guard let target = defaultDirectoryURL ?? NoteStorage.defaultDataDirectoryURL() else {
            throw StorageDirectoryError.defaultDirectoryUnavailable
        }
        return try switchStorageDirectory(to: target, persistAsCustom: false)
    }

    func reloadFromDiskIfClean() {
        guard !isDirty, pendingSave == nil, let archiveURL else { return }
        persistenceQueue.sync {}
        guard let latest = try? NoteStorage.withExclusiveFileLock(for: archiveURL, body: {
            try NoteStorage.readArchiveSnapshot(at: archiveURL)
        }) else { return }
        if tabs != latest.tabs {
            tabs = latest.tabs
        }
        let preferredID = latest.tabs.contains(where: { $0.id == latest.activeTabID })
            ? latest.activeTabID : latest.tabs[0].id
        let resolvedID = visibleTabID(preferred: preferredID)
        if activeTabID != resolvedID {
            activeTabID = resolvedID
        }
    }

    private var activeIndex: Int {
        tabs.firstIndex { $0.id == activeTabID } ?? 0
    }

    private func clampSelection(for id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let range = NSRange(location: tabs[index].selectionLocation ?? 0, length: tabs[index].selectionLength ?? 0)
        let clamped = clampedRange(range, text: tabs[index].text)
        tabs[index].selectionLocation = clamped.location
        tabs[index].selectionLength = clamped.length
    }

    private func clampedRange(_ range: NSRange, text: String) -> NSRange {
        let clamped = NoteStorage.clampedSelection(
            location: range.location,
            length: range.length,
            for: text
        )
        return NSRange(location: clamped.0, length: clamped.1)
    }

    private func scheduleSave() {
        isDirty = true
        pendingSave?.cancel()
        let save = DispatchWorkItem { [weak self] in
            self?.pendingSave = nil
            self?.persistNow()
        }
        pendingSave = save
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.saveDelay, execute: save)
    }

    private func persistNow() {
        isDirty = false
        let savedAt = Date()
        let snapshot = PersistedNotes(tabs: tabs, activeTabID: activeTabID, savedAt: savedAt)

        guard let archiveData = try? JSONEncoder().encode(snapshot) else { return }
        NoteStorage.writeDefaultsSnapshot(snapshot, archiveData: archiveData, defaults: defaults)

        guard let targetArchiveURL = archiveURL else { return }
        persistenceQueue.async { [weak self] in
            do {
                try NoteStorage.withExclusiveFileLock(for: targetArchiveURL) {
                    try NoteStorage.writeNotes(snapshot, to: targetArchiveURL)
                }
            } catch {
                Task { @MainActor in
                    guard let self, self.archiveURL == targetArchiveURL else { return }
                    self.isDirty = true
                }
            }
        }
    }

    private static func loadStateSynchronized(
        defaults: UserDefaults,
        archiveURL: URL?
    ) -> (tabs: [NoteTab], activeTabID: UUID) {
        guard let archiveURL else {
            return NoteStorage.loadInitialState(defaults: defaults, archiveURL: nil)
        }
        guard let snapshot = try? NoteStorage.withExclusiveFileLock(for: archiveURL, body: {
            try NoteStorage.openNotes(at: archiveURL, defaults: defaults)
        }) else {
            return NoteStorage.loadInitialState(defaults: defaults, archiveURL: archiveURL)
        }
        let activeID = snapshot.tabs.contains(where: { $0.id == snapshot.activeTabID })
            ? snapshot.activeTabID : snapshot.tabs[0].id
        return (snapshot.tabs, activeID)
    }

    static func defaultUserDefaults() -> UserDefaults {
        NoteStorage.resolveUserDefaults()
    }

    static func defaultArchiveURL(defaults: UserDefaults = defaultUserDefaults()) -> URL? {
        NoteStorage.activeArchiveURL(defaults: defaults)
    }
}
