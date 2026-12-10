# NotchNotes

![NotchNotes 预览](docs/assets/readme-hero.png)

NotchNotes 是一款原生 macOS 刘海笔记应用。将鼠标移到或点击屏幕顶部，即可快速记录 Markdown 笔记和暂存文件。

## 下载与安装

- [下载最新版](https://github.com/RayneSun/NotchNotes/releases/latest/download/NotchNotes.zip)
- [查看历史版本与校验文件](https://github.com/RayneSun/NotchNotes/releases)

下载包同时支持 Apple Silicon 和 Intel，要求 macOS 14 或更高版本。

1. 解压 `NotchNotes.zip`，将 `NotchNotes.app` 移入“应用程序”。
2. 首次启动时右键点击应用，选择“打开”。
3. 如果 macOS 仍然拦截，请前往“系统设置 → 隐私与安全性”，点击“仍要打开”。

当前公开构建使用临时签名，尚未经过 Apple 公证，因此首次启动会出现安全提示。正式免提示分发需要 Developer ID Application 证书和 Apple 公证。

v0.4.0 移除了防休眠功能。从带防休眠功能的旧版升级时，请先在旧版关闭咖啡杯并退出应用，再覆盖安装。如果旧服务仍出现在系统设置的“登录项与扩展”中，可在确认旧版已恢复休眠后关闭该后台项目。登录时启动仍可通过菜单单独设置。

## 使用

启动后，将鼠标移到或点击屏幕顶部中央。可直接记录 Markdown 笔记；将文件拖入底部暂存区即可快速取用，再拖到 Finder、应用或网页上传区。暂存区只保留文件引用，不会移动或删除原文件。

- **页面标题与应用绑定**：双击页面胶囊即可输入新标题，回车保存，Esc 取消。留空时使用正文第一行有内容的文字。右键选择「绑定当前应用」可以绑定打开刘海前的前台 App，胶囊会显示该 App 的图标。之后从该 App 打开刘海会自动切到对应页面。
- **链接与代码块**：链接显示为胶囊，使用斜杠菜单或 Markdown 围栏插入的代码块有独立背景、语言标签和复制按钮。
- **`/` 斜杠快捷菜单**：在行首或空格后输入 `/` 即可呼出插入菜单（一级至三级标题、待办/无序/有序列表、引用、代码块、分割线、今日日期、当前时间、链接），支持中英文关键词与语法符号实时过滤，`↑` / `↓` 切换、`Enter` / `Tab` 插入、`Esc` 仅关闭菜单而不收起刘海面板。
- **常用 Markdown 快捷键**：支持 `⌘B` 加粗、`⌘I` 斜体、`⌘E` 行内代码、`⌘K` 链接、`⇧⌘X` 删除线、`⇧⌘L` 待办清单、`⇧⌘U` 无序列表、`⇧⌘O` 有序列表、`⇧⌘'` 引用，以及 `⌥⌘1`–`⌥⌘3` 切换一至三级标题。
- **开机自启**：可在编辑器右下角齿轮菜单或菜单栏图标右键菜单中切换 `Launch at Login`（应用需位于 `/Applications`；若系统要求审批，前往“系统设置 → 通用 → 登录项与扩展”允许即可）。

如果顶部触发区影响菜单栏操作，可点击菜单栏的 NotchNotes 图标打开笔记，再在编辑器的齿轮菜单中选择 `Menu Bar Only`。此模式会隐藏顶部触发区，停用顶部悬停、点击和拖入唤起；点击菜单栏图标仍可打开笔记、使用文件暂存区，按 Esc 或 ⌘W 收起。设置会在重启后保留，也可随时切回 `Hover` 或 `Click`。

在菜单栏图标的右键菜单或编辑器的齿轮菜单中选择「隐藏菜单栏图标」，即可隐藏图标，设置会在重启后保留。要恢复图标，从屏幕顶部打开笔记，再在齿轮菜单中选择「显示菜单栏图标」。如果当前是「仅菜单栏」模式，隐藏图标时会切换为「点击」打开，再次选择「仅菜单栏」会恢复图标。

笔记和暂存记录保存在本机，不会因覆盖安装应用而删除。

## CLI 与 Agent Skill

在编辑器右下角齿轮菜单（或顶部菜单栏图标右键菜单）点击 `Install CLI Command…`，可将内置 `notch-notes` 命令链接到 `/usr/local/bin/notch-notes`（无写权限时自动回退至 `~/.local/bin/notch-notes`）。也可点击 `复制 Agent Skill 安装提示词` / `Copy Agent Skill Prompt` 配置 Agent。应用运行时，CLI 通过私有 Unix Domain Socket 实时同步界面。应用退出后，CLI 通过文件锁读写笔记目录。

每页正文以独立的 `.md` 文件保存在笔记目录根层。文件名首次写入时确定，之后可在应用里修改页面标题。图片放在 `Images/`，应用绑定和页面顺序等信息保存在 `Metadata/index.json`。首次打开旧目录时会拆分已有页面，并保留原 `notes.json`。在外部 Markdown 编辑器保存已有笔记后，收起并重新打开刘海即可刷新。

```bash
# 查看、读取与搜索笔记（所有命令均支持 --json）
notch-notes list --json
notch-notes get 1
notch-notes search "TODO"

# 新建、追加、更新与删除笔记
notch-notes add --text $'# 会议纪要\n- [ ] 跟进发布' --select
notch-notes append --active --text "- [ ] 补充测试"
notch-notes update "<uuid>" --text $'# 新标题\n正文'
notch-notes delete "<uuid>"

# 管理文件暂存区与控制刘海抽屉
notch-notes shelf list
notch-notes shelf add ./report.pdf
notch-notes panel toggle
```

`SKILL.md` 源码位于仓库 `Skills/notch-notes/SKILL.md`，并随应用打包内置在 `NotchNotes.app/Contents/Resources/Skills/notch-notes/SKILL.md`。可将其复制到 `~/.claude/skills/notch-notes/SKILL.md`、`~/.codex/skills/notch-notes/SKILL.md` 或 `~/.agents/skills/notch-notes/SKILL.md` 等技能目录（或直接点击菜单中的“复制 Agent Skill 安装提示词”交由 Agent 自动安装），供 Agent 按“先读后改”的安全规范读写刘海笔记与暂存文件。

CLI 使用页面标题查找笔记。`update` 替换正文，已有的自定义标题会保留。

## 本地运行

```bash
swift run NotchNotes
```

## 构建发布包

```bash
./Scripts/package-app.sh
open dist.noindex/NotchNotes.app
```

脚本会生成 Apple Silicon + Intel 通用应用、ZIP 附件和 SHA-256 校验文件。正式签名和公证时可设置：

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="notary-profile" \
./Scripts/package-app.sh
```

## 自动发布

- 每次推送 `main`，GitHub Actions 会先运行测试，再构建通用应用，并自动覆盖 `latest` Release。
- 发版时同步更新 `Resources/Info.plist` 中的版本号和构建号，并推送对应的 `v*` 标签。GitHub Actions 会生成该版本的快照 Release。
- 下载链接固定指向 `releases/latest`。产品页源码位于 `docs/`，可通过 GitHub Pages 发布。

如果测试或构建失败，Release 不会被覆盖，用户仍会下载上一份验证通过的版本。

## 技术栈

- Swift + AppKit：浮层、窗口层级、屏幕定位和顶部触发行为。
- SwiftUI：笔记和文件暂存界面。
- UserDefaults：轻量本地数据存储。
- MarkdownEngine：Markdown 编辑和内嵌图片。

本项目基于 [oil-oil/NotchNotes](https://github.com/oil-oil/NotchNotes)。
