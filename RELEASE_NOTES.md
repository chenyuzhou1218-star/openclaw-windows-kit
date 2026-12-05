# windows-kit v1.0.0

## 中文

windows-kit 的第一个正式版本：让 OpenClaw（龙虾）在 Windows 上和在 Mac 上一样能干，**不用装任何东西**。

**Mac 技能的 Windows 版**

- 窗口自动化：`window.ps1`，对应 peekaboo。
- 笔记：`notes.ps1`。
- 待办和提醒：`todo.ps1`、`remind.ps1`。
- 后台任务：`jobs.ps1`，对应 tmux。
- AI 用量：`usage.ps1`。
- 离线朗读：`speak.ps1`。
- 全盘搜索：`search.ps1`。
- 快捷设置：`settings.ps1`。
- 画布窗口：`canvas.ps1`。
- 剪贴板、截屏、应用：`clipboard.ps1`、`screenshot.ps1`、`apps.ps1`。

**让 OpenClaw 在 Windows 上更好用**

- `deps.ps1`：解锁自带技能。其中 25 个原本只写了 brew 安装方式，现在给出 Windows 的来源（GitHub 官方 Windows 版、npm、PyPI、winget、Go），装之前先给你看方案，你同意了才装。
- `agents.ps1`：子代理和编程助手。可以打开 coding-agent、调整子代理的模型和上限、建四人团队；还能用 Windows 能用的写法，把编程任务交给 Claude Code / Codex / Antigravity 在后台跑。
- `check.ps1`：针对 Windows 的体检和修复。能查出启动器失效、npm 跳过安装脚本、旧的 Gateway 计划任务、Node 安全版本、PowerShell 5.1、商店版 python 等问题。
- `setup.ps1 -AutoUse`：让龙虾不用你点名就自己用这个技能，可以撤销。

**界面**：Windows 11 风格的面板、窗口总览、待办、用量和画布页面，支持深色模式和手机宽度。

**安全**：会改动你东西的操作默认只预览，要 `-Yes` 才执行；数据不离开你的电脑。

**测试环境**：Windows 11 中文版、Windows PowerShell 5.1、OpenClaw 2026.12.3。“不提技能名”的测试在 Haiku 上做过。

## English

The first release of windows-kit: OpenClaw on Windows as capable as on a Mac, **with nothing to install**.

**Windows versions of the Mac-only skills**

- UI automation: `window.ps1`, for peekaboo.
- Notes: `notes.ps1`.
- To-dos and reminders: `todo.ps1`, `remind.ps1`.
- Background jobs: `jobs.ps1`, for tmux.
- AI usage: `usage.ps1`.
- Offline speech: `speak.ps1`.
- Search: `search.ps1`.
- Quick settings: `settings.ps1`.
- Canvas window: `canvas.ps1`.
- Clipboard, screenshots and apps: `clipboard.ps1`, `screenshot.ps1`, `apps.ps1`.

**OpenClaw on Windows**

- `deps.ps1` unlocks bundled skills: Windows sources (GitHub Windows builds, npm, PyPI, winget, Go) for 25 skills whose
  installers only knew Homebrew, with a plan shown before any install.
- `agents.ps1` handles subagents and coding workers: enable coding-agent, tune subagent model and limits, create a team, and
  hand coding tasks to Claude Code / Codex / Antigravity as Windows-safe background jobs.
- `check.ps1` is a Windows-specific health check and fixer. It finds a broken launcher, skipped npm install scripts, a
  stale Gateway task, the Node security level, PowerShell 5.1, and a Store-only python.
- `setup.ps1 -AutoUse` lets the agent use the skill without being told to; it can be undone.

**Pages**: panel, windows overview, to-dos, usage and canvas in a Windows 11 style, with dark mode and phone widths.

**Safety**: changes preview first and need `-Yes`; nothing leaves the PC.

**Tested on**: Windows 11 (Chinese), Windows PowerShell 5.1, OpenClaw 2026.12.3, including no-name tests on Haiku.
