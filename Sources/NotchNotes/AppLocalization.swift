import Foundation

public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case chinese = "zh-Hans"
    case english = "en"
    case korean = "ko"

    public var id: String { rawValue }

    /// Always shown in the language's own native script so users can switch
    /// back regardless of which language is currently active.
    public var nativeDisplayName: String {
        switch self {
        case .chinese:
            return "简体中文"
        case .english:
            return "English"
        case .korean:
            return "한국어"
        }
    }

    public var locale: Locale {
        Locale(identifier: rawValue)
    }

    public static func defaultLanguage(forPreferredLanguages preferredLanguages: [String]) -> AppLanguage {
        guard let first = preferredLanguages.first?.lowercased() else {
            return .english
        }
        if first.hasPrefix("zh") {
            return .chinese
        }
        if first == "ko" || first.hasPrefix("ko-") {
            return .korean
        }
        return .english
    }
}

struct AppStrings: Sendable {
    let language: AppLanguage

    /// Korean copy is optional so strings added before a Korean translation
    /// exists fall back to English instead of failing to compile.
    private func localized(zh: String, en: String, ko: String? = nil) -> String {
        switch language {
        case .chinese:
            return zh
        case .english:
            return en
        case .korean:
            return ko ?? en
        }
    }

    // MARK: - Settings Menu & Trigger Modes

    var settings: String {
        localized(zh: "设置", en: "Settings", ko: "설정")
    }

    var hideMenuBarIcon: String {
        localized(zh: "隐藏菜单栏图标", en: "Hide Menu Bar Icon", ko: "메뉴 막대 아이콘 숨기기")
    }

    var renameNote: String {
        localized(zh: "重命名页面", en: "Rename Note", ko: "노트 이름 변경")
    }

    var copyCode: String {
        localized(zh: "复制代码", en: "Copy Code", ko: "코드 복사")
    }

    var noteTitleHelp: String {
        localized(zh: "留空时从正文生成标题。", en: "Leave blank to generate the title from the note.", ko: "비워 두면 본문에서 제목을 생성합니다.")
    }

    var bindCurrentApplication: String {
        localized(zh: "绑定当前应用", en: "Bind Current App", ko: "현재 앱 연결")
    }

    func bindNoteApplication(_ name: String) -> String {
        localized(zh: "绑定当前应用（\(name)）", en: "Bind Current App (\(name))", ko: "현재 앱 연결 (\(name))")
    }

    func moveNoteApplication(_ name: String) -> String {
        localized(zh: "将 \(name) 改绑到此页", en: "Move \(name) Binding Here", ko: "\(name) 연결을 이 노트로 이동")
    }

    var unbindNoteApplication: String {
        localized(zh: "解除应用绑定", en: "Unbind App", ko: "앱 연결 해제")
    }

    var showMenuBarIcon: String {
        localized(zh: "显示菜单栏图标", en: "Show Menu Bar Icon", ko: "메뉴 막대 아이콘 표시")
    }

    func openTriggerHeader(_ modeTitle: String) -> String {
        localized(
            zh: "打开方式 · \(modeTitle)",
            en: "Open NotchNotes · \(modeTitle)",
            ko: "NotchNotes 열기 · \(modeTitle)"
        )
    }

    func triggerModeTitle(_ mode: TriggerMode) -> String {
        switch mode {
        case .hover:
            return localized(zh: "悬停", en: "Hover", ko: "마우스 올리기")
        case .click:
            return localized(zh: "点击", en: "Click", ko: "클릭")
        case .menuBar:
            return localized(zh: "仅菜单栏", en: "Menu Bar Only", ko: "메뉴 막대에서만")
        }
    }

    var displayMenuTitle: String {
        localized(zh: "显示器", en: "Display", ko: "디스플레이")
    }

    func displayHeader(_ displayTitle: String) -> String {
        localized(zh: "显示器 · \(displayTitle)", en: "Display · \(displayTitle)", ko: "디스플레이 · \(displayTitle)")
    }

    var automaticDisplay: String {
        localized(zh: "自动（跟随鼠标）", en: "Automatic (Follow Pointer)", ko: "자동 (포인터 따라가기)")
    }

    var builtInDisplay: String {
        localized(zh: "内建显示器", en: "Built-in Display", ko: "내장 디스플레이")
    }

    var disconnectedDisplay: String {
        localized(zh: "已断开的显示器", en: "Disconnected Display", ko: "연결 해제된 디스플레이")
    }

    // MARK: - Window Size

    var windowSizeMenuTitle: String {
        localized(zh: "窗口大小", en: "Window Size", ko: "창 크기")
    }

    func windowSizeHeader(_ summary: String) -> String {
        localized(zh: "窗口大小 · \(summary)", en: "Window Size · \(summary)", ko: "창 크기 · \(summary)")
    }

    func drawerSizePresetTitle(_ preset: DrawerSizePreset) -> String {
        switch preset {
        case .small:
            return localized(zh: "小", en: "Small", ko: "작게")
        case .medium:
            return localized(zh: "中", en: "Medium", ko: "보통")
        case .large:
            return localized(zh: "大", en: "Large", ko: "크게")
        case .custom:
            return localized(zh: "自定义", en: "Custom", ko: "사용자 지정")
        }
    }

    func drawerSizeSummary(_ preference: DrawerSizePreference) -> String {
        switch preference.preset {
        case .small, .medium, .large:
            return drawerSizePresetTitle(preference.preset)
        case .custom:
            let w = Int(preference.customSize.width.rounded())
            let h = Int(preference.customSize.height.rounded())
            return localized(zh: "自定义 (\(w)×\(h))", en: "Custom (\(w)×\(h))", ko: "사용자 지정 (\(w)×\(h))")
        }
    }

    func drawerSizePresetMenuItem(_ preset: DrawerSizePreset) -> String {
        let title = drawerSizePresetTitle(preset)
        guard let size = preset.referenceSize else {
            return customWindowSizeMenuItem
        }
        return "\(title) (\(Int(size.width)) × \(Int(size.height)))"
    }

    var customWindowSizeMenuItem: String {
        localized(zh: "自定义大小…", en: "Custom Size…", ko: "사용자 지정 크기…")
    }

    func customWindowSizeActiveMenuItem(width: CGFloat, height: CGFloat) -> String {
        let w = Int(width.rounded())
        let h = Int(height.rounded())
        return localized(zh: "自定义 (\(w) × \(h))…", en: "Custom (\(w) × \(h))…", ko: "사용자 지정 (\(w) × \(h))…")
    }

    var customWindowSizeTitle: String {
        localized(zh: "自定义窗口大小", en: "Custom Window Size", ko: "사용자 지정 창 크기")
    }

    var customWindowSizeMessage: String {
        let minW = Int(DrawerSizeBounds.minWidth)
        let maxW = Int(DrawerSizeBounds.maxWidth)
        let minH = Int(DrawerSizeBounds.minHeight)
        let maxH = Int(DrawerSizeBounds.maxHeight)
        return localized(
            zh: "输入窗口宽度（\(minW)–\(maxW) pt）与高度（\(minH)–\(maxH) pt）。超出当前屏幕范围的尺寸会自动适配。",
            en: "Enter window width (\(minW)–\(maxW) pt) and height (\(minH)–\(maxH) pt). Sizes larger than the active screen are clamped automatically.",
            ko: "창 너비(\(minW)–\(maxW) pt)와 높이(\(minH)–\(maxH) pt)를 입력하세요. 현재 화면보다 큰 크기는 화면에 맞게 자동으로 조정됩니다."
        )
    }

    var widthLabel: String {
        localized(zh: "宽度", en: "Width", ko: "너비")
    }

    var heightLabel: String {
        localized(zh: "高度", en: "Height", ko: "높이")
    }

    var apply: String {
        localized(zh: "应用", en: "Apply", ko: "적용")
    }

    var cancel: String {
        localized(zh: "取消", en: "Cancel", ko: "취소")
    }

    var invalidWindowSizeTitle: String {
        localized(zh: "无效的窗口尺寸", en: "Invalid Window Size", ko: "잘못된 창 크기")
    }

    var invalidWindowSizeMessage: String {
        let minW = Int(DrawerSizeBounds.minWidth)
        let maxW = Int(DrawerSizeBounds.maxWidth)
        let minH = Int(DrawerSizeBounds.minHeight)
        let maxH = Int(DrawerSizeBounds.maxHeight)
        return localized(
            zh: "请输入有效的正整数，宽度范围 \(minW)–\(maxW) pt，高度范围 \(minH)–\(maxH) pt。",
            en: "Please enter valid positive numbers (width \(minW)–\(maxW) pt, height \(minH)–\(maxH) pt).",
            ko: "올바른 양수를 입력하세요 (너비 \(minW)–\(maxW) pt, 높이 \(minH)–\(maxH) pt)."
        )
    }

    // MARK: - Document Storage Location

    var storageLocationMenuTitle: String {
        localized(zh: "文档保存位置", en: "Storage Location", ko: "저장 위치")
    }

    func storageLocationPathHeader(_ displayPath: String) -> String {
        localized(zh: "当前位置：\(displayPath)", en: "Current: \(displayPath)", ko: "현재 위치: \(displayPath)")
    }

    var revealStorageInFinder: String {
        localized(zh: "在访达中显示", en: "Show in Finder", ko: "Finder에서 보기")
    }

    var changeStorageLocation: String {
        localized(zh: "更改保存位置…", en: "Change Location…", ko: "위치 변경…")
    }

    var resetStorageLocation: String {
        localized(zh: "恢复默认位置", en: "Reset to Default", ko: "기본 위치로 재설정")
    }

    var chooseStorageFolderPrompt: String {
        localized(zh: "选择", en: "Choose", ko: "선택")
    }

    var chooseStorageFolderMessage: String {
        localized(
            zh: "选择用于保存 NotchNotes 笔记文件的文件夹。",
            en: "Choose a folder to store your NotchNotes notes.",
            ko: "NotchNotes 노트를 저장할 폴더를 선택하세요."
        )
    }

    var storageLocationSwitchedTitle: String {
        localized(zh: "已切换文档保存位置", en: "Storage Location Updated", ko: "저장 위치를 변경했습니다")
    }

    func storageLocationLoadedExistingMessage(
        directoryPath: String,
        noteCount: Int,
        previousDirectoryPath: String?
    ) -> String {
        let hasPreviousDirectory = previousDirectoryPath.map { !$0.isEmpty } ?? false
        switch language {
        case .chinese:
            if hasPreviousDirectory, let previousDirectoryPath {
                return "已加载 \(directoryPath) 中现有的 \(noteCount) 篇笔记，未覆盖目标目录内容。原有笔记仍完整保留在 \(previousDirectoryPath)。"
            }
            return "已加载 \(directoryPath) 中现有的 \(noteCount) 篇笔记。"
        case .korean:
            if hasPreviousDirectory, let previousDirectoryPath {
                return "\(directoryPath)에 있는 기존 노트 \(noteCount)개를 덮어쓰지 않고 불러왔습니다. 이전 노트는 \(previousDirectoryPath)에 그대로 남아 있습니다."
            }
            return "\(directoryPath)에 있는 기존 노트 \(noteCount)개를 불러왔습니다."
        case .english:
            break
        }
        let noteNoun = noteCount == 1 ? "note" : "notes"
        if let previousDirectoryPath, !previousDirectoryPath.isEmpty {
            return "Loaded \(noteCount) existing \(noteNoun) from \(directoryPath) without overwriting them. Your previous notes remain saved at \(previousDirectoryPath)."
        }
        return "Loaded \(noteCount) existing \(noteNoun) from \(directoryPath)."
    }

    var storageLocationSwitchFailedTitle: String {
        localized(zh: "无法更改文档保存位置", en: "Couldn’t Change Storage Location", ko: "저장 위치를 변경할 수 없음")
    }

    func storageDirectoryErrorMessage(_ error: StorageDirectoryError) -> String {
        switch error {
        case let .notADirectory(path):
            return localized(
                zh: "所选路径不是文件夹：\(path)",
                en: "Selected path is not a folder: \(path)",
                ko: "선택한 경로가 폴더가 아닙니다: \(path)"
            )
        case let .cannotCreateDirectory(path, reason):
            return localized(
                zh: "无法创建文件夹 \(path)：\(reason)",
                en: "Could not create folder \(path): \(reason)",
                ko: "\(path) 폴더를 만들 수 없습니다: \(reason)"
            )
        case let .notWritable(path):
            return localized(
                zh: "没有该文件夹的写入权限：\(path)",
                en: "Folder is not writable: \(path)",
                ko: "폴더에 쓰기 권한이 없습니다: \(path)"
            )
        case let .corruptedArchive(path):
            return localized(
                zh: "目标位置已存在的笔记文件无法读取（\(path)），为避免数据丢失已取消切换。",
                en: "Existing notes file at \(path) could not be read and was left untouched.",
                ko: "\(path)에 있는 기존 노트 파일을 읽을 수 없어, 데이터 손실을 막기 위해 변경을 취소했습니다."
            )
        case .defaultDirectoryUnavailable:
            return localized(
                zh: "无法定位默认的 NotchNotes 文档保存位置。",
                en: "Could not resolve the default NotchNotes storage folder.",
                ko: "NotchNotes 기본 저장 폴더를 찾을 수 없습니다."
            )
        case let .migrationFailed(reason):
            return localized(
                zh: "无法将笔记保存到目标文件夹：\(reason)",
                en: "Could not save notes to the selected folder: \(reason)",
                ko: "선택한 폴더에 노트를 저장할 수 없습니다: \(reason)"
            )
        }
    }

    var languageHeader: String {
        localized(
            zh: "语言 · \(language.nativeDisplayName)",
            en: "Language · \(language.nativeDisplayName)",
            ko: "언어 · \(language.nativeDisplayName)"
        )
    }

    var languageMenuTitle: String {
        localized(zh: "语言", en: "Language", ko: "언어")
    }

    var launchAtLogin: String {
        localized(zh: "开机自启", en: "Launch at Login", ko: "로그인 시 실행")
    }

    var installCLICommand: String {
        localized(zh: "安装 CLI 命令…", en: "Install CLI Command…", ko: "CLI 명령어 설치…")
    }

    var copyAgentSkillPrompt: String {
        localized(zh: "复制 Agent Skill 安装提示词", en: "Copy Agent Skill Prompt", ko: "Agent Skill 설치 프롬프트 복사")
    }

    var quitNotchNotes: String {
        localized(zh: "退出 NotchNotes", en: "Quit NotchNotes", ko: "NotchNotes 종료")
    }

    // MARK: - Alerts & System Actions

    var openSystemSettings: String {
        localized(zh: "打开系统设置", en: "Open System Settings", ko: "시스템 설정 열기")
    }

    var ok: String {
        localized(zh: "好", en: "OK", ko: "확인")
    }

    var couldNotUpdateLaunchAtLoginTitle: String {
        localized(zh: "无法更新开机自启设置", en: "Couldn’t Update Launch at Login", ko: "로그인 시 실행 설정을 변경할 수 없음")
    }

    var cliInstalledTitle: String {
        localized(zh: "CLI 命令已安装", en: "CLI Command Installed", ko: "CLI 명령어를 설치했습니다")
    }

    var couldNotInstallCLITitle: String {
        localized(zh: "无法安装 CLI 命令", en: "Couldn’t Install CLI Command", ko: "CLI 명령어를 설치할 수 없음")
    }

    var agentSkillPromptCopiedTitle: String {
        localized(zh: "已复制 Agent 安装提示词", en: "Agent Skill Prompt Copied", ko: "Agent Skill 설치 프롬프트를 복사했습니다")
    }

    var agentSkillPromptCopiedMessage: String {
        localized(
            zh: "安装提示词已复制到剪贴板。直接粘贴发给你的 AI Agent（如 Claude Code、Codex、Cursor 等），即可自动完成 CLI 与 NotchNotes Skill 配置。",
            en: "The setup prompt has been copied to your clipboard. Paste and send it to your AI agent (Claude Code, Codex, Cursor, etc.) to install and configure the NotchNotes CLI and Skill automatically.",
            ko: "설치 프롬프트를 클립보드에 복사했습니다. AI 에이전트(Claude Code, Codex, Cursor 등)에 붙여넣어 보내면 NotchNotes CLI와 Skill이 자동으로 설치·설정됩니다."
        )
    }

    func cliInstallSuccessMessage(for result: CLIInstallResult) -> String {
        let isOnPATH = result.isInPATH || !result.usedLocalBinFallback
        switch language {
        case .english:
            return result.message
        case .chinese:
            if isOnPATH {
                return "已将 '\(CLIInstaller.binaryName)' 安装到 \(result.destinationURL.path)。可在终端运行 'notch-notes --help' 验证。"
            }
            return """
            已将 '\(CLIInstaller.binaryName)' 安装到 \(result.destinationURL.path)。

            将 ~/.local/bin 加入 PATH 后即可在任意位置运行 'notch-notes'：
            export PATH="$HOME/.local/bin:$PATH"
            """
        case .korean:
            if isOnPATH {
                return "'\(CLIInstaller.binaryName)'을(를) \(result.destinationURL.path)에 설치했습니다. 터미널에서 'notch-notes --help'를 실행해 확인할 수 있습니다."
            }
            return """
            '\(CLIInstaller.binaryName)'을(를) \(result.destinationURL.path)에 설치했습니다.

            ~/.local/bin을 PATH에 추가하면 어디서든 'notch-notes'를 실행할 수 있습니다:
            export PATH="$HOME/.local/bin:$PATH"
            """
        }
    }

    func cliInstallErrorMessage(for error: Error) -> String {
        let systemMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        guard let installerError = error as? CLIInstallerError else {
            return systemMessage
        }
        switch installerError {
        case let .bundledBinaryNotFound(path):
            return localized(
                zh: "未找到内置的 notch-notes 可执行文件：\(path)",
                en: systemMessage,
                ko: "내장된 notch-notes 실행 파일을 찾을 수 없습니다: \(path)"
            )
        case let .existingFileIsNotSymlink(path):
            return localized(
                zh: "\(path) 已存在非软链文件，请先移除或重命名该文件。",
                en: systemMessage,
                ko: "\(path)에 심볼릭 링크가 아닌 파일이 이미 있습니다. 먼저 해당 파일을 삭제하거나 이름을 바꾸세요."
            )
        case let .symlinkCreationFailed(reason):
            return localized(
                zh: "创建 notch-notes 软链失败：\(reason)",
                en: systemMessage,
                ko: "notch-notes 심볼릭 링크를 만들지 못했습니다: \(reason)"
            )
        }
    }

    func launchAtLoginErrorMessage(_ error: LaunchAtLoginError) -> String {
        switch error {
        case .approvalRequired:
            return localized(
                zh: "请在“系统设置 → 通用 → 登录项与扩展”中允许 NotchNotes，以开启开机自启。",
                en: "Allow NotchNotes in System Settings → General → Login Items & Extensions to enable Launch at Login.",
                ko: "로그인 시 실행을 켜려면 ‘시스템 설정 → 일반 → 로그인 항목 및 확장 프로그램’에서 NotchNotes를 허용하세요."
            )
        case .notPackaged:
            return localized(
                zh: "请将 NotchNotes 放入“应用程序”文件夹后运行，以启用开机自启。",
                en: "Run NotchNotes from the Applications folder to enable Launch at Login.",
                ko: "로그인 시 실행을 켜려면 ‘응용 프로그램’ 폴더에서 NotchNotes를 실행하세요."
            )
        case .registrationFailed(let message):
            if message.isEmpty {
                return localized(zh: "无法开启开机自启。", en: "Couldn’t enable Launch at Login.", ko: "로그인 시 실행을 켤 수 없습니다.")
            }
            return localized(
                zh: "无法开启开机自启。\(message)",
                en: "Couldn’t enable Launch at Login. \(message)",
                ko: "로그인 시 실행을 켤 수 없습니다. \(message)"
            )
        case .unregistrationFailed(let message):
            if message.isEmpty {
                return localized(zh: "无法关闭开机自启。", en: "Couldn’t disable Launch at Login.", ko: "로그인 시 실행을 끌 수 없습니다.")
            }
            return localized(
                zh: "无法关闭开机自启。\(message)",
                en: "Couldn’t disable Launch at Login. \(message)",
                ko: "로그인 시 실행을 끌 수 없습니다. \(message)"
            )
        }
    }

    // MARK: - Tabs, Editor & Markdown Toolbar

    var untitledNote: String {
        localized(zh: "未命名", en: "Untitled", ko: "제목 없음")
    }

    var newNote: String {
        localized(zh: "新建笔记", en: "New note", ko: "새 노트")
    }

    var openMarkdownFile: String {
        localized(zh: "打开 Markdown 文件", en: "Open Markdown File", ko: "Markdown 파일 열기")
    }

    var couldNotOpenMarkdownFile: String {
        localized(zh: "无法打开 Markdown 文件", en: "Couldn’t Open Markdown File", ko: "Markdown 파일을 열 수 없음")
    }

    var deleteThisNote: String {
        localized(zh: "删除此笔记", en: "Delete This Note", ko: "이 노트 삭제")
    }

    var closeNote: String {
        localized(zh: "关闭笔记", en: "Close note", ko: "노트 닫기")
    }

    var confirmCloseNote: String {
        localized(zh: "确认关闭", en: "Confirm Close", ko: "닫기 확인")
    }

    var restoreDeletedNote: String {
        localized(zh: "恢复已删除的笔记", en: "Restore Deleted Note", ko: "삭제한 노트 복구")
    }

    func currentNoteAccessibility(_ title: String) -> String {
        localized(zh: "当前笔记：\(title)", en: "Current note: \(title)", ko: "현재 노트: \(title)")
    }

    func openNoteAccessibility(_ title: String) -> String {
        localized(zh: "打开笔记：\(title)", en: "Open note: \(title)", ko: "노트 열기: \(title)")
    }

    func closeNoteAccessibility(_ title: String) -> String {
        localized(zh: "关闭 \(title)", en: "Close \(title)", ko: "\(title) 닫기")
    }

    var startTypingPlaceholder: String {
        localized(zh: "开始输入…", en: "Start typing…", ko: "입력을 시작하세요…")
    }

    func markdownCommandTitle(_ command: MarkdownCommand) -> String {
        switch command {
        case .bold:
            return localized(zh: "加粗", en: "Bold", ko: "굵게")
        case .italic:
            return localized(zh: "斜体", en: "Italic", ko: "기울임꼴")
        case .strikethrough:
            return localized(zh: "删除线", en: "Strikethrough", ko: "취소선")
        case .inlineCode:
            return localized(zh: "行内代码", en: "Inline Code", ko: "인라인 코드")
        case .link:
            return localized(zh: "链接", en: "Link", ko: "링크")
        case .quote:
            return localized(zh: "引用", en: "Quote", ko: "인용")
        case .unorderedList:
            return localized(zh: "无序列表", en: "Bulleted List", ko: "글머리 기호 목록")
        case .orderedList:
            return localized(zh: "有序列表", en: "Numbered List", ko: "번호 목록")
        case .todoList:
            return localized(zh: "待办清单", en: "Todo List", ko: "할 일 목록")
        }
    }

    func markdownCommandHelp(_ command: MarkdownCommand) -> String {
        switch command {
        case .bold:
            return localized(zh: "加粗", en: "Bold", ko: "굵게")
        case .italic:
            return localized(zh: "斜体", en: "Italic", ko: "기울임꼴")
        case .strikethrough:
            return localized(zh: "删除线", en: "Strikethrough", ko: "취소선")
        case .inlineCode:
            return localized(zh: "行内代码", en: "Inline code", ko: "인라인 코드")
        case .link:
            return localized(zh: "链接", en: "Link", ko: "링크")
        case .quote:
            return localized(zh: "引用", en: "Quote", ko: "인용")
        case .unorderedList:
            return localized(zh: "无序列表", en: "Bulleted list", ko: "글머리 기호 목록")
        case .orderedList:
            return localized(zh: "有序列表", en: "Numbered list", ko: "번호 목록")
        case .todoList:
            return localized(zh: "待办清单", en: "Todo list", ko: "할 일 목록")
        }
    }

    // MARK: - Slash Command Menu

    func slashItemTitle(_ item: SlashCommandItem) -> String {
        switch language {
        case .chinese:
            return item.subtitle
        case .english:
            return item.title
        case .korean:
            return item.koreanTitle ?? item.title
        }
    }

    func slashItemHelp(_ item: SlashCommandItem) -> String {
        switch language {
        case .chinese:
            return "\(item.subtitle) · \(item.title)"
        case .english:
            return "\(item.title) · \(item.subtitle)"
        case .korean:
            guard let korean = item.koreanTitle else {
                return item.title
            }
            return "\(korean) · \(item.title)"
        }
    }

    // MARK: - Temporary File Shelf

    var removeAllShelfItems: String {
        localized(zh: "清空暂存区", en: "Remove All Shelf Items", ko: "보관함 비우기")
    }

    var releaseToAdd: String {
        localized(zh: "松开以添加", en: "Release to add", ko: "놓아서 추가")
    }

    var removeFromShelfKeepDisk: String {
        localized(
            zh: "从暂存区移除（磁盘原文件保留）",
            en: "Remove from shelf (file stays on disk)",
            ko: "보관함에서 제거 (디스크의 원본 파일은 유지)"
        )
    }

    var folderKind: String {
        localized(zh: "文件夹", en: "Folder", ko: "폴더")
    }

    var fileKind: String {
        localized(zh: "文件", en: "File", ko: "파일")
    }

    func shelfItemPreviewHelp(name: String, kind: String) -> String {
        localized(
            zh: "\(name) · \(kind) · 按空格键预览",
            en: "\(name) · \(kind) · Press Space to preview",
            ko: "\(name) · \(kind) · 스페이스 바를 눌러 미리보기"
        )
    }

    func shelfItemUnavailableHelp(_ name: String) -> String {
        localized(zh: "\(name) 不可用", en: "\(name) is unavailable", ko: "\(name)을(를) 사용할 수 없음")
    }

    var openItem: String {
        localized(zh: "打开", en: "Open", ko: "열기")
    }

    var showInFinder: String {
        localized(zh: "在访达中显示", en: "Show in Finder", ko: "Finder에서 보기")
    }

    var removeFromShelf: String {
        localized(zh: "从暂存区移除", en: "Remove from Shelf", ko: "보관함에서 제거")
    }

    // MARK: - App & Menu Bar Menus

    var openNotchNotes: String {
        localized(zh: "打开 NotchNotes", en: "Open NotchNotes", ko: "NotchNotes 열기")
    }

    var newNoteMenu: String {
        localized(zh: "新建笔记", en: "New Note", ko: "새 노트")
    }

    var showNotes: String {
        localized(zh: "显示笔记", en: "Show Notes", ko: "노트 보기")
    }

    var hideNotes: String {
        localized(zh: "隐藏笔记", en: "Hide Notes", ko: "노트 숨기기")
    }

    var editMenu: String {
        localized(zh: "编辑", en: "Edit", ko: "편집")
    }

    var undo: String {
        localized(zh: "撤销", en: "Undo", ko: "실행 취소")
    }

    var redo: String {
        localized(zh: "重做", en: "Redo", ko: "실행 복귀")
    }

    var cut: String {
        localized(zh: "剪切", en: "Cut", ko: "오려두기")
    }

    var copy: String {
        localized(zh: "拷贝", en: "Copy", ko: "복사하기")
    }

    var paste: String {
        localized(zh: "粘贴", en: "Paste", ko: "붙여넣기")
    }

    var selectAll: String {
        localized(zh: "全选", en: "Select All", ko: "전체 선택")
    }

    var headingMenu: String {
        localized(zh: "标题", en: "Heading", ko: "제목")
    }

    func headingLevel(_ level: Int) -> String {
        localized(zh: "标题 \(level)", en: "Heading \(level)", ko: "제목 \(level)")
    }

    var findMenu: String {
        localized(zh: "查找", en: "Find", ko: "찾기")
    }

    var findEllipsis: String {
        localized(zh: "查找…", en: "Find…", ko: "찾기…")
    }

    var findNext: String {
        localized(zh: "查找下一个", en: "Find Next", ko: "다음 찾기")
    }

    var findPrevious: String {
        localized(zh: "查找上一个", en: "Find Previous", ko: "이전 찾기")
    }
}
