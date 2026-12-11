import AppKit
import MarkdownEngine
import NotchNotesCore
import SwiftUI

struct NotebookContentLayoutMetrics: Equatable {
    static let contentHorizontalPadding: CGFloat = 18
    static let contentBottomPadding: CGFloat = 12
    static let toolbarHeight: CGFloat = 30
    static let editorSpacing: CGFloat = 8
    static let fileShelfHeight: CGFloat = 72
    static let shelfSpacing: CGFloat = 8
    static let markdownToolbarHeight: CGFloat = 38
    static let markdownSeparatorHeight: CGFloat = 1
    static let minimumEditorPanelHeight: CGFloat = 96
    static let minimumTextEditorHeight: CGFloat = 57

    let toolbarTopPadding: CGFloat
    let noteEditorPanelSize: CGSize
    let textEditorHeight: CGFloat
    let totalRequiredHeight: CGFloat

    init(layout: NotchLayout, isFileShelfVisible: Bool) {
        let topPadding = layout.compactSize.height + 2
        let shelfContribution = isFileShelfVisible ? (Self.fileShelfHeight + Self.shelfSpacing) : 0
        let availablePanelHeight = layout.expandedSize.height
            - topPadding
            - Self.contentBottomPadding
            - Self.toolbarHeight
            - Self.editorSpacing
            - shelfContribution
        let panelHeight = max(availablePanelHeight, Self.minimumEditorPanelHeight)
        let editorHeight = max(
            panelHeight - Self.markdownToolbarHeight - Self.markdownSeparatorHeight,
            Self.minimumTextEditorHeight
        )
        let panelWidth = layout.expandedSize.width - Self.contentHorizontalPadding * 2

        self.toolbarTopPadding = topPadding
        self.noteEditorPanelSize = CGSize(width: panelWidth, height: panelHeight)
        self.textEditorHeight = editorHeight
        self.totalRequiredHeight = topPadding
            + Self.toolbarHeight
            + Self.editorSpacing
            + max(panelHeight, editorHeight + Self.markdownSeparatorHeight + Self.markdownToolbarHeight)
            + shelfContribution
            + Self.contentBottomPadding
    }
}

@MainActor
final class DrawerState: ObservableObject {
    @Published var isExpanded = false
    @Published var revealProgress: CGFloat = 0
}

struct NotebookView: View {
    @ObservedObject var store: NoteStore
    @ObservedObject var settingsStore: AppSettingsStore
    let imageStore: LocalImageStore
    @ObservedObject var fileShelfStore: FileShelfStore
    @ObservedObject var workspaceState: NotebookWorkspaceState
    @ObservedObject var drawerState: DrawerState
    @ObservedObject var editorInteractionState: EditorInteractionState
    @ObservedObject var slashSession: SlashCommandSession
    let layout: NotchLayout

    var body: some View {
        ZStack(alignment: .top) {
            drawer
        }
        .frame(width: layout.expandedSize.width, height: layout.expandedSize.height, alignment: .top)
        .dropDestination(for: URL.self) { urls, _ in
            guard !workspaceState.isDraggingShelfItem else {
                workspaceState.isShelfDropTargeted = false
                return false
            }
            return receiveDroppedFiles(urls)
        } isTargeted: { isTargeted in
            withAnimation(shelfAnimation) {
                workspaceState.isShelfDropTargeted = isTargeted
                    && !workspaceState.isDraggingShelfItem
            }
        }
        .environment(\.colorScheme, .dark)
        .environment(\.locale, settingsStore.language.locale)
    }

    private var drawer: some View {
        ZStack(alignment: .top) {
            expandedContent
                .frame(width: layout.expandedSize.width, height: layout.expandedSize.height)
                .opacity(expandedContentOpacity)
        }
        .frame(width: layout.expandedSize.width, height: layout.expandedSize.height, alignment: .top)
        .background(Color(red: 0.02, green: 0.02, blue: 0.025).opacity(0.98))
        .mask(revealShape)
        .overlay { revealShape.stroke(.white.opacity(0.09), lineWidth: 1) }
        .contentShape(Rectangle())
        .allowsHitTesting(drawerState.isExpanded)
    }

    private var expandedContent: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: editorSpacing) {
                TabPagerControl(
                    store: store,
                    workspaceState: workspaceState,
                    editorInteractionState: editorInteractionState,
                    availableWidth: tabControlWidth,
                    language: settingsStore.language
                )
                .frame(
                    width: tabControlWidth,
                    height: toolbarHeight,
                    alignment: .center
                )

                VStack(spacing: shelfSpacing) {
                    MarkdownEditorPanel(
                        store: store,
                        settingsStore: settingsStore,
                        imageStore: imageStore,
                        workspaceState: workspaceState,
                        editorInteractionState: editorInteractionState,
                        slashSession: slashSession,
                        size: noteEditorSize,
                        drawerSize: layout.expandedSize
                    )
                    .frame(width: noteEditorSize.width, height: noteEditorSize.height)
                    .background(Color(red: 0.06, green: 0.06, blue: 0.07))

                    if isFileShelfVisible {
                        FileShelfView(
                            store: fileShelfStore,
                            workspaceState: workspaceState,
                            size: fileShelfSize,
                            language: settingsStore.language
                        )
                        .frame(width: fileShelfSize.width, height: fileShelfSize.height)
                        .transition(
                            .move(edge: .bottom)
                                .combined(with: .opacity)
                                .combined(with: .scale(scale: 0.97, anchor: .bottom))
                        )
                    }
                }
                .animation(shelfAnimation, value: isFileShelfVisible)
            }
        }
        .padding(.top, toolbarTopPadding)
        .padding(.horizontal, contentHorizontalPadding)
        .padding(.bottom, contentBottomPadding)
        .onAppear {
            editorInteractionState.onSelectionChange = { [weak store] range in
                guard let store else { return }
                store.updateSelection(for: store.activeTabID, range: range)
            }
            editorInteractionState.onEditorSnapshotChange = { [weak slashSession, weak editorInteractionState] snapshot in
                slashSession?.update(
                    text: snapshot.text,
                    selectedRange: snapshot.selectedRange,
                    hasMarkedText: snapshot.hasMarkedText
                )
                editorInteractionState?.onSlashSessionDidUpdate?()
            }
            editorInteractionState.restoreSelection(store.selectionRange(for: store.activeTabID))
        }
        .onChange(of: store.activeTabID) { _, newTabID in
            slashSession.reset()
            editorInteractionState.onSlashSessionDidUpdate?()
            editorInteractionState.restoreSelection(
                store.selectionRange(for: newTabID),
                reveal: false
            )
        }
        .onChange(of: drawerState.isExpanded) { _, isExpanded in
            if !isExpanded {
                slashSession.reset()
                editorInteractionState.onSlashSessionDidUpdate?()
            }
        }
        .onDisappear {
            slashSession.reset()
            workspaceState.isShelfDropTargeted = false
            workspaceState.isDraggingShelfItem = false
        }
    }

    private var revealShape: NotchRevealShape {
        NotchRevealShape(compact: layout.compactSize, progress: drawerState.revealProgress)
    }

    private var expandedContentOpacity: CGFloat {
        let progress = drawerState.revealProgress
        return min(max((progress - 0.42) / 0.34, 0), 1)
    }

    private var contentMetrics: NotebookContentLayoutMetrics {
        NotebookContentLayoutMetrics(layout: layout, isFileShelfVisible: isFileShelfVisible)
    }

    private var noteEditorSize: CGSize {
        contentMetrics.noteEditorPanelSize
    }

    private var fileShelfSize: CGSize {
        CGSize(
            width: layout.expandedSize.width - contentHorizontalPadding * 2,
            height: fileShelfHeight
        )
    }

    private var toolbarTopPadding: CGFloat {
        contentMetrics.toolbarTopPadding
    }

    private var contentHorizontalPadding: CGFloat {
        NotebookContentLayoutMetrics.contentHorizontalPadding
    }

    private var contentBottomPadding: CGFloat {
        NotebookContentLayoutMetrics.contentBottomPadding
    }

    private var tabControlWidth: CGFloat {
        max(layout.expandedSize.width - contentHorizontalPadding * 2, 220)
    }

    private var toolbarHeight: CGFloat {
        NotebookContentLayoutMetrics.toolbarHeight
    }

    private var editorSpacing: CGFloat {
        NotebookContentLayoutMetrics.editorSpacing
    }

    private var fileShelfHeight: CGFloat {
        NotebookContentLayoutMetrics.fileShelfHeight
    }

    private var shelfSpacing: CGFloat {
        NotebookContentLayoutMetrics.shelfSpacing
    }

    private var isFileShelfVisible: Bool {
        workspaceState.isShelfDropTargeted || !fileShelfStore.items.isEmpty
    }

    private var shelfAnimation: Animation {
        .spring(response: 0.30, dampingFraction: 0.84)
    }

    private func receiveDroppedFiles(_ urls: [URL]) -> Bool {
        let didAcceptDrop = fileShelfStore.acceptDrop(urls)
        workspaceState.isShelfDropTargeted = false
        return didAcceptDrop
    }

}

private struct SettingsMenu: View {
    @ObservedObject var store: NoteStore
    @ObservedObject var settingsStore: AppSettingsStore
    @ObservedObject var workspaceState: NotebookWorkspaceState
    let currentExpandedSize: NSSize
    @State private var isHovering = false

    private var strings: AppStrings {
        settingsStore.strings
    }

    var body: some View {
        let language = settingsStore.language
        let strings = AppStrings(language: language)

        Menu {
            Text(strings.openTriggerHeader(settingsStore.triggerMode.title(for: language)))

            ForEach(TriggerMode.allCases) { mode in
                Button {
                    settingsStore.triggerMode = mode
                } label: {
                    Label(
                        mode.title(for: language),
                        systemImage: settingsStore.triggerMode == mode
                            ? "checkmark"
                            : mode.systemImage
                    )
                }
            }

            Button {
                settingsStore.setMenuBarIconHidden(!settingsStore.isMenuBarIconHidden)
            } label: {
                Label(
                    settingsStore.isMenuBarIconHidden ? strings.showMenuBarIcon : strings.hideMenuBarIcon,
                    systemImage: "menubar.rectangle"
                )
            }

            Divider()

            Menu {
                ForEach([DrawerSizePreset.small, .medium, .large]) { preset in
                    Button {
                        settingsStore.drawerSizePreset = preset
                    } label: {
                        Label(
                            strings.drawerSizePresetMenuItem(preset),
                            systemImage: settingsStore.drawerSizePreset == preset
                                ? "checkmark"
                                : preset.systemImage
                        )
                    }
                }

                Divider()

                Button {
                    SettingsDialogCoordinator.promptCustomWindowSize(
                        settingsStore: settingsStore,
                        currentExpandedSize: currentExpandedSize,
                        workspaceState: workspaceState
                    )
                } label: {
                    let title = settingsStore.drawerSizePreset == .custom
                        ? strings.customWindowSizeActiveMenuItem(
                            width: settingsStore.customDrawerWidth,
                            height: settingsStore.customDrawerHeight
                        )
                        : strings.customWindowSizeMenuItem
                    Label(
                        title,
                        systemImage: settingsStore.drawerSizePreset == .custom
                            ? "checkmark"
                            : DrawerSizePreset.custom.systemImage
                    )
                }
            } label: {
                Label(
                    strings.windowSizeHeader(strings.drawerSizeSummary(settingsStore.drawerSizePreference)),
                    systemImage: "aspectratio"
                )
            }

            Menu {
                Button {
                    settingsStore.displaySelection = .followPointer
                } label: {
                    Label(
                        strings.automaticDisplay,
                        systemImage: settingsStore.displaySelection == .followPointer
                            ? "checkmark"
                            : "rectangle.on.rectangle"
                    )
                }

                ForEach(NotchGeometry.displayOptions(language: language)) { display in
                    Button {
                        settingsStore.displaySelection = .fixed(display.id)
                    } label: {
                        Label(
                            display.name,
                            systemImage: settingsStore.displaySelection == .fixed(display.id)
                                ? "checkmark"
                                : "display"
                        )
                    }
                }
            } label: {
                Label(strings.displayHeader(selectedDisplayTitle), systemImage: "display")
            }

            Menu {
                if !store.displayStoragePath.isEmpty {
                    Text(strings.storageLocationPathHeader(store.displayStoragePath))
                    Divider()
                }

                Button {
                    SettingsDialogCoordinator.revealStorageLocation(in: store)
                } label: {
                    Label(strings.revealStorageInFinder, systemImage: "folder")
                }

                Button {
                    SettingsDialogCoordinator.chooseStorageLocation(
                        store: store,
                        settingsStore: settingsStore,
                        workspaceState: workspaceState
                    )
                } label: {
                    Label(strings.changeStorageLocation, systemImage: "folder.badge.gearshape")
                }

                Button {
                    SettingsDialogCoordinator.resetStorageLocation(
                        store: store,
                        settingsStore: settingsStore,
                        workspaceState: workspaceState
                    )
                } label: {
                    Label(strings.resetStorageLocation, systemImage: "arrow.counterclockwise")
                }
                .disabled(!store.isUsingCustomStorageDirectory)
            } label: {
                Label(strings.storageLocationMenuTitle, systemImage: "folder")
            }

            Menu {
                ForEach(AppLanguage.allCases) { option in
                    Button {
                        settingsStore.language = option
                    } label: {
                        Label(
                            option.nativeDisplayName,
                            systemImage: language == option
                                ? "checkmark"
                                : "globe"
                        )
                    }
                }
            } label: {
                Label(strings.languageHeader, systemImage: "globe")
            }

            Divider()

            Button {
                settingsStore.toggleLaunchAtLogin()
                SettingsDialogCoordinator.presentLaunchAtLoginError(
                    in: settingsStore, workspaceState: workspaceState
                )
            } label: {
                Label(
                    strings.launchAtLogin,
                    systemImage: settingsStore.isLaunchAtLoginEnabled
                        ? "checkmark"
                        : "power.circle"
                )
            }

            Button {
                installCLICommand()
            } label: {
                Label(strings.installCLICommand, systemImage: "terminal")
            }

            Button {
                copyAgentSkillPrompt()
            } label: {
                Label(strings.copyAgentSkillPrompt, systemImage: "sparkles")
            }

            Divider()

            Button {
                NSApp.terminate(nil)
            } label: {
                Label(strings.quitNotchNotes, systemImage: "power")
            }
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(isHovering ? 0.88 : 0.76))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(.white.opacity(isHovering ? 0.085 : 0.055))
                )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .tint(.white.opacity(0.76))
        .onHover { isHovering = $0 }
        .pointingHandCursor()
        .help(strings.settings)
        .accessibilityLabel(strings.settings)
    }

    private func installCLICommand() {
        let strings = settingsStore.strings
        do {
            let result = try CLIInstaller.install()
            SettingsDialogCoordinator.presentElevatedAlert(
                style: .informational, title: strings.cliInstalledTitle,
                message: strings.cliInstallSuccessMessage(for: result),
                okTitle: strings.ok, workspaceState: workspaceState
            )
        } catch {
            SettingsDialogCoordinator.presentElevatedAlert(
                style: .warning, title: strings.couldNotInstallCLITitle,
                message: strings.cliInstallErrorMessage(for: error),
                okTitle: strings.ok, workspaceState: workspaceState
            )
        }
    }

    private func copyAgentSkillPrompt() {
        let strings = settingsStore.strings
        let prompt = AgentSkillSetup.installPrompt(isChinese: settingsStore.language == .chinese)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt, forType: .string)
        SettingsDialogCoordinator.presentElevatedAlert(
            style: .informational, title: strings.agentSkillPromptCopiedTitle,
            message: strings.agentSkillPromptCopiedMessage, okTitle: strings.ok,
            workspaceState: workspaceState
        )
    }

    private var selectedDisplayTitle: String {
        let language = settingsStore.language
        let strings = AppStrings(language: language)
        guard let selectedDisplayID = settingsStore.selectedDisplayID else {
            return strings.automaticDisplay
        }
        guard let display = NotchGeometry.displayOptions(language: language).first(where: {
            $0.id == selectedDisplayID
        }) else {
            return strings.disconnectedDisplay
        }

        return display.name
    }
}

struct MarkdownEditorPanel: View {
    @ObservedObject var store: NoteStore
    @ObservedObject var settingsStore: AppSettingsStore
    let imageStore: LocalImageStore
    @ObservedObject var workspaceState: NotebookWorkspaceState
    let editorInteractionState: EditorInteractionState
    @ObservedObject var slashSession: SlashCommandSession
    let size: CGSize
    let drawerSize: NSSize

    private let toolbarHeight: CGFloat = NotebookContentLayoutMetrics.markdownToolbarHeight
    private let separatorHeight: CGFloat = NotebookContentLayoutMetrics.markdownSeparatorHeight

    var body: some View {
        VStack(spacing: 0) {
            MarkdownNoteEditor(
                store: store,
                imageStore: imageStore,
                editorInteractionState: editorInteractionState,
                slashSession: slashSession,
                language: settingsStore.language,
                editorSize: CGSize(width: size.width, height: editorHeight)
            )
            .frame(width: size.width, height: editorHeight)

            Rectangle()
                .fill(.white.opacity(0.045))
                .frame(width: size.width, height: separatorHeight)

            MarkdownShortcutToolbar(
                store: store,
                settingsStore: settingsStore,
                workspaceState: workspaceState,
                editorInteractionState: editorInteractionState,
                drawerSize: drawerSize
            )
                .frame(width: size.width, height: toolbarHeight)
                .background(Color(red: 0.055, green: 0.055, blue: 0.065))
        }
    }

    private var editorHeight: CGFloat {
        max(
            size.height - toolbarHeight - separatorHeight,
            NotebookContentLayoutMetrics.minimumTextEditorHeight
        )
    }
}

struct MarkdownShortcutToolbar: View {
    @ObservedObject var store: NoteStore
    @ObservedObject var settingsStore: AppSettingsStore
    @ObservedObject var workspaceState: NotebookWorkspaceState
    let editorInteractionState: EditorInteractionState
    let drawerSize: NSSize

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            ForEach(MarkdownCommand.allCases) { command in
                Button {
                    editorInteractionState.applyMarkdownCommand(command)
                } label: {
                    MarkdownCommandLabel(command: command)
                        .frame(width: 26, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(MarkdownToolbarButtonStyle())
                .help(command.help(for: settingsStore.language))
            }

            Spacer(minLength: 0)

            SettingsMenu(
                store: store,
                settingsStore: settingsStore,
                workspaceState: workspaceState,
                currentExpandedSize: drawerSize
            )
                .fixedSize()
        }
        .frame(maxHeight: .infinity, alignment: .center)
        .padding(.horizontal, 10)
    }
}

struct MarkdownCommandLabel: View {
    let command: MarkdownCommand

    var body: some View {
        switch command {
        case .bold:
            Image(systemName: "bold")
        case .italic:
            Image(systemName: "italic")
        case .strikethrough:
            Image(systemName: "strikethrough")
        case .inlineCode:
            Text("`")
                .font(.system(size: 13, weight: .bold, design: .monospaced))
        case .link:
            Image(systemName: "link")
        case .quote:
            Image(systemName: "quote.opening")
        case .unorderedList:
            Image(systemName: "list.bullet")
        case .orderedList:
            Image(systemName: "list.number")
        case .todoList:
            Image(systemName: "checklist")
        }
    }
}

struct TabPagerControl: View {
    @ObservedObject var store: NoteStore
    @ObservedObject var workspaceState: NotebookWorkspaceState
    let editorInteractionState: EditorInteractionState
    let availableWidth: CGFloat
    var language: AppLanguage = .english

    private var strings: AppStrings {
        AppStrings(language: language)
    }

    var body: some View {
        let openTabs = store.openTabs
        HStack(alignment: .center, spacing: 6) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(openTabs) { tab in
                            let isSelected = tab.id == store.activeTabID
                            let title = store.title(for: tab.id, language: language)
                            let application = workspaceState.bindingApplication
                            let bindingOwner = application.flatMap { store.noteID(boundTo: $0.bundleIdentifier) }
                            let movesBinding = bindingOwner != nil && bindingOwner != tab.id
                            NoteTabCapsuleView(
                                workspaceState: workspaceState,
                                title: title,
                                titleBeingEdited: workspaceState.renamingNoteID == tab.id ? tab.customTitle ?? title : nil,
                                applicationBundleIdentifier: tab.applicationBundleIdentifier,
                                bindApplicationTitle: application.map {
                                    movesBinding ? strings.moveNoteApplication($0.name) : strings.bindNoteApplication($0.name)
                                } ?? strings.bindCurrentApplication,
                                canBindApplication: application != nil && bindingOwner != tab.id,
                                language: language,
                                isSelected: isSelected,
                                canClose: openTabs.count > 1,
                                canDelete: store.tabs.count > 1,
                                isConfirmingClose: workspaceState.confirmingNoteCloseID == tab.id,
                                canRestoreDeletedNote: store.canRestoreDeletedNote,
                                onRename: {
                                    workspaceState.confirmingNoteCloseID = nil
                                    workspaceState.renamingNoteID = tab.id
                                },
                                onRenameCommit: { value in
                                    guard workspaceState.renamingNoteID == tab.id else { return }
                                    workspaceState.renamingNoteID = nil
                                    if tab.customTitle != nil || value != title {
                                        store.setTitle(value, for: tab.id)
                                    }
                                },
                                onRenameCancel: {
                                    if workspaceState.renamingNoteID == tab.id {
                                        workspaceState.renamingNoteID = nil
                                    }
                                },
                                onBindApplication: {
                                    guard let application, workspaceState.bindingApplication == application else { return }
                                    store.bindApplication(
                                        application.bundleIdentifier, to: tab.id, moveExistingBinding: movesBinding
                                    )
                                },
                                onUnbindApplication: { store.bindApplication(nil, to: tab.id) },
                                onSelect: {
                                    workspaceState.confirmingNoteCloseID = nil
                                    rememberCurrentSelection()
                                    withAnimation(tabSwitchAnimation) {
                                        store.selectTab(tab.id)
                                    }
                                },
                                onRequestClose: {
                                    workspaceState.confirmingNoteCloseID = tab.id
                                },
                                onConfirmClose: {
                                    guard workspaceState.confirmingNoteCloseID == tab.id else { return }
                                    workspaceState.confirmingNoteCloseID = nil
                                    rememberCurrentSelection()
                                    withAnimation(tabSwitchAnimation) {
                                        store.closeTab(tab.id)
                                    }
                                },
                                onDelete: {
                                    workspaceState.confirmingNoteCloseID = nil
                                    rememberCurrentSelection()
                                    withAnimation(tabSwitchAnimation) {
                                        store.removeTab(tab.id)
                                    }
                                },
                                onRestoreDeleted: {
                                    workspaceState.confirmingNoteCloseID = nil
                                    rememberCurrentSelection()
                                    withAnimation(tabSwitchAnimation) {
                                        store.restoreLastDeletedTab()
                                    }
                                }
                            )
                            .id(tab.id)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onAppear {
                    proxy.scrollTo(store.activeTabID)
                }
                .onChange(of: store.activeTabID) { _, newTabID in
                    workspaceState.confirmingNoteCloseID = nil
                    scrollToTab(newTabID, using: proxy)
                }
                .onChange(of: openTabs.map(\.id)) { _, _ in
                    workspaceState.confirmingNoteCloseID = nil
                    scrollToTab(store.activeTabID, using: proxy)
                }
            }

            Button {
                workspaceState.confirmingNoteCloseID = nil
                rememberCurrentSelection()
                SettingsDialogCoordinator.openMarkdownFile(store: store, workspaceState: workspaceState, strings: strings)
                editorInteractionState.focusCurrentEditor()
            } label: {
                Image(systemName: "folder")
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TabIconButtonStyle())
            .fixedSize()
            .help(strings.openMarkdownFile)
            .accessibilityLabel(strings.openMarkdownFile)

            Button {
                workspaceState.confirmingNoteCloseID = nil
                rememberCurrentSelection()
                withAnimation(tabSwitchAnimation) {
                    store.addTab()
                }
            } label: {
                Image(systemName: "plus")
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TabIconButtonStyle())
            .fixedSize()
            .help(strings.newNote)
            .accessibilityLabel(strings.newNote)
        }
        .frame(width: availableWidth, height: 30)
        .contentShape(Rectangle())
    }

    private var tabSwitchAnimation: Animation {
        .spring(response: 0.26, dampingFraction: 0.82)
    }

    private func scrollToTab(_ id: UUID, using proxy: ScrollViewProxy) {
        withAnimation(tabSwitchAnimation) {
            proxy.scrollTo(id)
        }
        DispatchQueue.main.async {
            withAnimation(tabSwitchAnimation) {
                proxy.scrollTo(id)
            }
        }
    }

    private func rememberCurrentSelection() {
        guard let range = editorInteractionState.currentSelectionRange() else { return }
        store.updateSelection(for: store.activeTabID, range: range)
    }
}

private struct NoteCloseConfirmationAnchor: NSViewRepresentable {
    let workspaceState: NotebookWorkspaceState

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ view: NSView, context: Context) {
        workspaceState.noteCloseConfirmationView = view
    }
}

private struct NoteTabCapsuleView: View {
    let workspaceState: NotebookWorkspaceState
    let title: String
    let titleBeingEdited: String?
    let applicationBundleIdentifier: String?
    let bindApplicationTitle: String
    let canBindApplication: Bool
    let language: AppLanguage
    let isSelected: Bool
    let canClose: Bool
    let canDelete: Bool
    let isConfirmingClose: Bool
    let canRestoreDeletedNote: Bool
    let onRename: () -> Void
    let onRenameCommit: (String) -> Void
    let onRenameCancel: () -> Void
    let onBindApplication: () -> Void
    let onUnbindApplication: () -> Void
    let onSelect: () -> Void
    let onRequestClose: () -> Void
    let onConfirmClose: () -> Void
    let onDelete: () -> Void
    let onRestoreDeleted: () -> Void

    @State private var isHovering = false
    @State private var isHoveringClose = false
    @State private var applicationIcon: NSImage?

    private var strings: AppStrings {
        AppStrings(language: language)
    }

    private var showsCloseButton: Bool {
        titleBeingEdited == nil && canClose && (isHovering || isSelected || isConfirmingClose)
    }

    var body: some View {
        HStack(spacing: 2) {
            if let titleBeingEdited {
                capsuleLabel {
                    InlineNoteTitleField(
                        title: titleBeingEdited, label: strings.renameNote, help: strings.noteTitleHelp,
                        onCommit: onRenameCommit, onCancel: onRenameCancel
                    )
                    .frame(width: 104, height: 16)
                }
            } else {
                Button(action: onSelect) {
                    capsuleLabel {
                        Text(title)
                            .font(.system(size: 11.5, weight: isSelected ? .medium : .regular))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture(count: 2).onEnded { onRename() })
                .accessibilityLabel(
                    isSelected
                        ? strings.currentNoteAccessibility(title)
                        : strings.openNoteAccessibility(title)
                )
            }

            if showsCloseButton {
                Button(action: onRequestClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(isHoveringClose ? 0.92 : (isSelected ? 0.66 : 0.54)))
                        .frame(width: 15, height: 15)
                        .background(
                            Circle()
                                .fill(.white.opacity(isHoveringClose ? 0.14 : 0))
                        )
                        .frame(width: 18, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.trailing, 4)
                .onHover { isHoveringClose = $0 }
                .help(strings.closeNote)
                .accessibilityLabel(strings.closeNoteAccessibility(title))
            }
        }
        .opacity(isConfirmingClose ? 0 : 1)
        .allowsHitTesting(!isConfirmingClose)
        .accessibilityHidden(isConfirmingClose)
        .frame(maxWidth: 150)
        .frame(height: 26)
        .overlay {
            if isConfirmingClose {
                Button(action: onConfirmClose) {
                    Text(strings.confirmCloseNote)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            Capsule().fill(Color(red: isHovering ? 0.71 : 0.61, green: 0.16, blue: 0.20))
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .background {
                    NoteCloseConfirmationAnchor(workspaceState: workspaceState)
                        .allowsHitTesting(false)
                }
                .accessibilityLabel(strings.confirmCloseNote + " " + title)
            }
        }
        .background(
            Capsule(style: .continuous)
                .fill(.white.opacity(backgroundOpacity))
        )
        .overlay {
            Capsule(style: .continuous)
                .stroke(.white.opacity(borderOpacity), lineWidth: 1)
        }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .animation(.easeOut(duration: 0.14), value: isSelected)
        .onHover { hovering in
            isHovering = hovering
            if !hovering {
                isHoveringClose = false
            }
        }
        .pointingHandCursor(isEnabled: titleBeingEdited == nil)
        .help(isConfirmingClose ? strings.confirmCloseNote : (titleBeingEdited == nil ? title : strings.noteTitleHelp))
        .task(id: applicationBundleIdentifier) {
            let workspace = NSWorkspace.shared
            applicationIcon = applicationBundleIdentifier
                .flatMap { workspace.urlForApplication(withBundleIdentifier: $0) }
                .map { workspace.icon(forFile: $0.path) }
        }
        .contextMenu {
            Button(action: onRename) {
                Label(strings.renameNote, systemImage: "pencil")
            }
            .disabled(titleBeingEdited != nil)
            Button(action: onBindApplication) {
                Label(bindApplicationTitle, systemImage: "app")
            }
            .disabled(!canBindApplication)
            if applicationBundleIdentifier != nil {
                Button(action: onUnbindApplication) {
                    Label(strings.unbindNoteApplication, systemImage: "link.badge.minus")
                }
            }
            Divider()

            Button(role: .destructive) {
                onDelete()
            } label: {
                Label(strings.deleteThisNote, systemImage: "trash")
            }
            .disabled(!canDelete)

            if canRestoreDeletedNote {
                Button {
                    onRestoreDeleted()
                } label: {
                    Label(strings.restoreDeletedNote, systemImage: "arrow.uturn.backward")
                }
            }
        }
    }

    private func capsuleLabel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 5) {
            Group {
                if let applicationIcon, applicationBundleIdentifier != nil {
                    Image(nsImage: applicationIcon)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(systemName: "doc.text")
                        .font(.system(size: 10, weight: .medium))
                }
            }
            .frame(width: 13, height: 13)
            .accessibilityHidden(true)
            content()
        }
        .foregroundStyle(.white.opacity(titleOpacity))
        .padding(.leading, 8)
        .padding(.trailing, showsCloseButton ? 2 : 10)
        .frame(height: 26)
        .contentShape(Rectangle())
    }

    private var titleOpacity: CGFloat {
        if isSelected {
            return 0.95
        }
        return isHovering ? 0.80 : 0.56
    }

    private var backgroundOpacity: CGFloat {
        if isSelected {
            return isHovering ? 0.155 : 0.135
        }
        return isHovering ? 0.068 : 0.028
    }

    private var borderOpacity: CGFloat {
        if isSelected {
            return 0.18
        }
        return isHovering ? 0.08 : 0.035
    }
}

struct CompactNotchView: View {
    let layout: NotchLayout
    @ObservedObject var settingsStore: AppSettingsStore
    @State private var isHoveringActivationArea = false

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                ZStack(alignment: .bottom) {
                    Color.clear

                    if settingsStore.triggerMode == .click,
                       isHoveringActivationArea {
                        Capsule()
                            .fill(.white.opacity(0.72))
                            .frame(width: 48, height: 2)
                            .shadow(color: .white.opacity(0.32), radius: 4)
                            .padding(.bottom, 1)
                            .transition(.opacity.combined(with: .scale(scale: 0.82)))
                    }
                }
                .frame(width: activationSize.width, height: activationSize.height)
                .contentShape(Rectangle())
                .onHover { isHoveringActivationArea = $0 }
                .pointingHandCursor()

                Spacer(minLength: 0)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
        .animation(.easeOut(duration: 0.12), value: isHoveringActivationArea)
    }

    private var activationSize: NSSize {
        NSSize(width: layout.notchSize.width, height: layout.notchSize.height)
    }
}

struct MarkdownNoteEditor: View {
    @ObservedObject var store: NoteStore
    let imageStore: LocalImageStore
    let editorInteractionState: EditorInteractionState
    @ObservedObject var slashSession: SlashCommandSession
    var language: AppLanguage = .english
    let editorSize: CGSize
    @State private var isWikiLinkActive = false
    @State private var pendingInlineReplacement: InlineReplacementRequest?
    @State private var codeBlocks: [CodeBlockSelection] = []

    var body: some View {
        let noteID = store.activeTabID
        ZStack(alignment: .topLeading) {
            NativeTextViewWrapper(
                text: Binding(
                    get: { store.tabs.first(where: { $0.id == noteID })?.text ?? "" },
                    set: { _ = store.updateText($0, for: noteID) }
                ),
                isWikiLinkActive: $isWikiLinkActive,
                pendingInlineReplacement: $pendingInlineReplacement,
                configuration: configuration,
                fontName: "SF Pro",
                fontSize: 15,
                documentId: noteID.uuidString,
                isEditable: true,
                onPasteImage: savePastedImage,
                onCodeBlockSelectionChange: { blocks in
                    DispatchQueue.main.async {
                        guard store.activeTabID == noteID, codeBlocks != blocks else { return }
                        codeBlocks = blocks
                    }
                },
                onCommandSelector: handleCommandSelector,
                onResignFirstResponder: {
                    editorInteractionState.handleEditorDidResignFirstResponder()
                }
            )
            .background {
                EditorFocusBinder(state: editorInteractionState)
            }

            ForEach(codeBlocks.filter { $0.rect.minY >= 0 && $0.rect.minY < editorSize.height }) { block in
                CodeBlockButton(
                    selection: block, topInset: 1, trailingInset: 6,
                    copyLabel: AppStrings(language: language).copyCode
                ) {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(block.code, forType: .string)
                }
            }

            if store.text.isEmpty {
                Text(AppStrings(language: language).startTypingPlaceholder)
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.24))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 12)
                    .allowsHitTesting(false)
            }
        }
        .clipped()
        .onChange(of: noteID) { codeBlocks = [] }
    }

    private func handleCommandSelector(_ selector: Selector) -> Bool {
        guard slashSession.isPresented else { return false }
        switch slashSession.handleCommandSelector(selector) {
        case .ignored:
            return false
        case .handled:
            return true
        case .commit(let item):
            return commitSlashCommand(item)
        }
    }

    @discardableResult
    private func commitSlashCommand(_ item: SlashCommandItem) -> Bool {
        editorInteractionState.commitSlashCommand(
            item,
            slashSession: slashSession,
            fallbackText: store.text
        )
    }

    private func savePastedImage(_ pasteboard: NSPasteboard) -> String? {
        imageStore.saveImage(from: pasteboard)
    }

    private var configuration: MarkdownEditorConfiguration {
        let theme = MarkdownEditorTheme(
            bodyText: NSColor(white: 0.92, alpha: 1),
            mutedText: NSColor(white: 0.58, alpha: 1),
            disabledText: NSColor(white: 0.38, alpha: 1),
            headingMarker: NSColor(white: 0.44, alpha: 1),
            link: NSColor.systemBlue,
            incompleteLink: NSColor.systemBlue.withAlphaComponent(0.75),
            findMatchHighlight: NSColor.systemYellow.withAlphaComponent(0.55),
            findCurrentMatchHighlight: NSColor.systemYellow,
            latexLightModeText: .white,
            latexDarkModeText: .white,
            strikethroughColor: NSColor(white: 0.62, alpha: 1)
        )

        let services = MarkdownEditorServices(images: imageStore)

        return MarkdownEditorConfiguration(
            theme: theme,
            services: services,
            locale: language == .chinese ? .chinese : .english,
            codeBlock: CodeBlockStyle(
                fontSizeScale: 0.9, paragraphSpacing: 4, horizontalIndent: 12,
                backgroundColor: NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.17, alpha: 1),
                showsFencesOnlyAtCaret: true
            ),
            lists: ListStyle(indentPerLevel: 18, extraLineHeight: 1),
            headings: HeadingStyle(
                fontMultipliers: [1.45, 1.26, 1.12, 1.0, 0.94, 0.88],
                topSpacingEm: [0.28, 0.24, 0.20, 0.16, 0.12, 0.10]
            ),
            imageEmbed: ImageEmbedStyle(
                fallbackMaxWidth: max(240, editorSize.width - 24),
                paragraphSpacing: 6,
                imageGap: 6
            ),
            link: LinkStyle(showsCapsules: true),
            overscroll: OverscrollPolicy(percent: 0, maxPoints: 0, minPoints: 0),
            dragSelection: DragSelectionPolicy(movementThreshold: 8, edgeTriggerDistance: 8, scrollStepPerTick: 4, ticksPerSecond: 30),
            scrollers: .vertical,
            textInsets: TextInsets(horizontal: 12, vertical: 12)
        )
    }
}

/// Animate the clip inside fixed drawer bounds. Its top edge stays at the
/// screen edge even on the first render after the editor changes windows.
struct NotchRevealShape: Shape {
    let compact: CGSize
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let t = min(max(progress, 0), 1)
        let width = compact.width + (rect.width - compact.width) * t
        let height = compact.height + (rect.height - compact.height) * t
        let visible = CGRect(x: rect.midX - width / 2, y: rect.minY, width: width, height: height)
        return TopAttachedRoundedShape(radius: 12 + 6 * t).path(in: visible)
    }
}

private struct TopAttachedRoundedShape: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let radius = min(radius, rect.width / 2, rect.height / 2)
        var path = Path()

        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - radius, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - radius),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.closeSubpath()

        return path
    }
}

struct DarkIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RoundedHoverButtonBody(
            configuration: configuration,
            font: .system(size: 13, weight: .semibold),
            normalOpacity: 0.055,
            hoverOpacity: 0.085,
            pressedOpacity: 0.12,
            strokeOpacity: 0.06,
            foregroundOpacity: 0.76,
            pressedForegroundOpacity: 0.55
        )
    }
}

struct TabIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RoundedHoverButtonBody(
            configuration: configuration,
            font: .system(size: 11, weight: .bold),
            normalOpacity: 0,
            hoverOpacity: 0.065,
            pressedOpacity: 0.10,
            strokeOpacity: 0,
            foregroundOpacity: 0.72,
            pressedForegroundOpacity: 0.48
        )
    }
}

struct MarkdownToolbarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RoundedHoverButtonBody(
            configuration: configuration,
            font: .system(size: 11, weight: .semibold),
            normalOpacity: 0,
            hoverOpacity: 0.065,
            pressedOpacity: 0.10,
            strokeOpacity: 0,
            foregroundOpacity: 0.66,
            hoverForegroundOpacity: 0.84,
            pressedForegroundOpacity: 0.54
        )
    }
}

private struct RoundedHoverButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let font: Font?
    let normalOpacity: CGFloat
    let hoverOpacity: CGFloat
    let pressedOpacity: CGFloat
    let strokeOpacity: CGFloat
    let foregroundOpacity: CGFloat
    let hoverForegroundOpacity: CGFloat
    let pressedForegroundOpacity: CGFloat

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    init(
        configuration: ButtonStyle.Configuration,
        font: Font?,
        normalOpacity: CGFloat,
        hoverOpacity: CGFloat,
        pressedOpacity: CGFloat,
        strokeOpacity: CGFloat,
        foregroundOpacity: CGFloat,
        hoverForegroundOpacity: CGFloat? = nil,
        pressedForegroundOpacity: CGFloat
    ) {
        self.configuration = configuration
        self.font = font
        self.normalOpacity = normalOpacity
        self.hoverOpacity = hoverOpacity
        self.pressedOpacity = pressedOpacity
        self.strokeOpacity = strokeOpacity
        self.foregroundOpacity = foregroundOpacity
        self.hoverForegroundOpacity = hoverForegroundOpacity ?? foregroundOpacity
        self.pressedForegroundOpacity = pressedForegroundOpacity
    }

    var body: some View {
        configuration.label
            .font(font)
            .foregroundStyle(.white.opacity(currentForegroundOpacity))
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(.white.opacity(currentBackgroundOpacity))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(.white.opacity(strokeOpacity), lineWidth: 1)
            }
            .animation(.easeOut(duration: 0.10), value: isHovering)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .onHover { hovering in
                guard isEnabled else { return }
                isHovering = hovering
            }
            .pointingHandCursor(isEnabled: isEnabled)
    }

    private var currentBackgroundOpacity: CGFloat {
        guard isEnabled else { return 0 }
        if configuration.isPressed {
            return pressedOpacity
        }
        return isHovering ? hoverOpacity : normalOpacity
    }

    private var currentForegroundOpacity: CGFloat {
        guard isEnabled else { return 0.22 }
        if configuration.isPressed {
            return pressedForegroundOpacity
        }
        return isHovering ? hoverForegroundOpacity : foregroundOpacity
    }
}

private extension View {
    func pointingHandCursor(isEnabled: Bool = true) -> some View {
        modifier(PointingHandCursorModifier(isEnabled: isEnabled))
    }
}

private struct PointingHandCursorModifier: ViewModifier {
    let isEnabled: Bool
    @State private var isCursorActive = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                if hovering, isEnabled, !isCursorActive {
                    NSCursor.pointingHand.push()
                    isCursorActive = true
                } else if (!hovering || !isEnabled), isCursorActive {
                    NSCursor.pop()
                    isCursorActive = false
                }
            }
            .onChange(of: isEnabled) { _, enabled in
                if !enabled, isCursorActive {
                    NSCursor.pop()
                    isCursorActive = false
                }
            }
            .onDisappear {
                if isCursorActive {
                    NSCursor.pop()
                    isCursorActive = false
                }
            }
    }
}
