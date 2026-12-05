<p align="center"><img src="docs/logo.svg" width="128" alt="windows-kit logo: a lobster with the Windows mark"></p>

<h1 align="center">windows-kit · OpenClaw 的 Windows 版技能</h1>

<p align="center"><a href="#中文">中文</a> · <a href="#english">English</a></p>

![Windows 助手面板](docs/panel-top.png)

---

## 中文

### 这是什么，为什么要做

[OpenClaw](https://openclaw.ai)（大家叫它“龙虾”）自带的桌面技能，大多只能在 Mac 上用：peekaboo 看屏幕和点按钮、Apple 备忘录、提醒事项、Things、tmux、model-usage……
到了 Windows 上，它们要么直接显示“只限 macOS”，要么安装说明只写了 Mac 的 `brew`，装不上。

**windows-kit 把这些能力用 Windows 原生的方式重新做了一遍**：

- 全部是 Windows PowerShell 5.1 脚本，只用 Windows 自带的 .NET、UI Automation、任务计划程序、Windows Search、系统语音和 Edge，**不用装任何东西**；
- 每个脚本只输出一个 JSON，龙虾读起来不会出错，中文也不会乱码；
- 会改动你东西的操作，默认只预览，加 `-Yes` 才真做，而且要先问你。

除此之外，它还能：

- 帮你**解锁 OpenClaw 自带的那些“需要设置”的技能**（它们在 Windows 上其实大多有办法装）；
- 管理**子代理和编程助手**；
- 检查并修好 **OpenClaw 在 Windows 上常见的坑**。

### 功能一览

| OpenClaw 的 Mac 技能 | windows-kit 命令 | 能做什么 |
|---|---|---|
| peekaboo | `window.ps1` | 列出窗口、切换聚焦、截单个窗口（被挡住也能截）、读出控件和文字、按名字点按钮、往输入框打字（中文也行）、按快捷键、移动和关闭窗口；还有一个带实时缩略图的窗口总览页 |
| apple-notes / bear-notes | `notes.ps1` | 新建、搜索、编辑、追加、按标签筛选、导出成网页 / Markdown / zip；删除只进回收站 |
| apple-reminders / things-mac | `todo.ps1`、`remind.ps1` | 待办分清单、看今天和过期的、截止时间、完成或撤销完成；到点弹 Windows 通知，龙虾关着也会响 |
| tmux | `jobs.ps1` | 后台启动长命令，随时看输出、等它跑完、拿到退出码、停止 |
| model-usage | `usage.ps1` | 读本机 Claude Code 和 Codex 的日志，按模型、按天、按项目统计 token，带图表页 |
| sag / sherpa-onnx-tts | `speak.ps1` | 用 Windows 自带语音离线朗读，中文自动换中文声音，也能存成 WAV |
| Spotlight | `search.ps1`、`find.ps1` | 用 Windows Search 索引同时搜文件名和内容；没开索引就按文件名找 |
| 控制中心 / `defaults` | `settings.ps1` | 音量、静音、亮度、深浅色、媒体键、锁屏、关屏、附近的 Wi-Fi |
| canvas | `canvas.ps1` | 用 Edge 应用窗口单独显示网页或排好版的 Markdown |
| pbcopy / pbpaste、screencapture、open | `clipboard.ps1`、`screenshot.ps1`、`apps.ps1` | 剪贴板（文字、文件、图片）、截屏、打开和关闭应用 |

另外还有：

| 命令 | 作用 |
|---|---|
| `panel.ps1` | 一页看全：电脑状态、龙虾体检、Mac → Windows 对应、可解锁的技能、子代理 |
| `status.ps1` | 只要数字：处理器、内存、电池、磁盘、网络、开机时长、最占内存的程序 |
| `check.ps1` | OpenClaw 在 Windows 上的体检，并能修几项常见问题 |
| `deps.ps1` | 解锁 OpenClaw 自带的“需要设置”的技能 |
| `agents.ps1` | 子代理、coding-agent、编程助手 |
| `setup.ps1` | 让龙虾不用你点名，自己就用这个技能 |
| `notify.ps1` | 立刻弹一条 Windows 通知 |

### 安装

需要先装好 OpenClaw。任选一种：

```powershell
# 1. 解压：把 windows-kit 文件夹放进 OpenClaw 的技能目录
Expand-Archive windows-kit.zip -DestinationPath "$HOME\.openclaw\workspace\skills"

# 2. 或者用 OpenClaw 自己的命令装本地文件夹
openclaw skills install .\windows-kit
```

检查是否就绪，看到 `✓ Ready` 就好了：

```powershell
openclaw skills info windows-kit
```

### 快速上手

直接用中文跟龙虾说要做的事，不需要提技能名：

- “截个屏，告诉我存哪了”
- “电脑现在怎么样？内存用了多少？”
- “20 分钟后提醒我站起来活动”
- “加一条待办：明天上午 10 点交报告，放到工作清单”
- “记一下：周五前把合同发给王老师”
- “把音量调到 30” / “切到深色模式” / “下一首”
- “打开计算器，帮我按 12 乘 3”
- “找一下哪个文件里写着‘发票’”
- “把这段话读出来”
- “后台跑 npm run build，好了告诉我”
- “这周 AI 用了多少 token？”
- “打开 Windows 面板”

### 自动使用（`setup.ps1`）

技能描述的开头写的就是这些日常用途，所以龙虾通常会自己选中它，比如“截个屏”。
但能力较弱的小模型遇到“内存用了多少”“20 分钟后提醒我”这类小事，可能会自己写一行命令，或者去用需要 Gateway 的 OpenClaw 定时任务。

想更稳的话，可以对龙虾说“开启自动使用规则”，它会运行 `setup.ps1 -AutoUse`：

- 先给你看要往工作区 `AGENTS.md` 的 `## Tools` 小节里加的几行规则，写明常见请求各用哪个脚本；
- 你同意后，它会加上 `-Yes` 再运行；写入之前会先备份 AGENTS.md；
- 以后不想要了，运行 `setup.ps1 -Undo -Yes` 就能撤掉。

### 解锁 OpenClaw 自带技能（`deps.ps1`）

OpenClaw 自带的 60 个技能里，在 Windows 上大约一半显示“需要设置”，因为它们的安装说明只写了 `brew`。其实其中 25 个在 Windows 上都能装：

| 获取方式 | 技能 |
|---|---|
| GitHub 上的官方 Windows 版 | blucli、camsnap、eightctl、gog、goplaces、himalaya、openhue、ordercli、sag、sonoscli、spotify-player、trello（要用的 jq）、xurl |
| npm 包 | gemini、mcporter、oracle、summarize |
| PyPI 包（用 uv 装） | nano-pdf、openai-whisper |
| winget | 1password、obsidian |
| 从源码编译（要先装 Go） | blogwatcher、gifgrep、songsee |
| 技能自带的 Windows 下载（带 SHA-256） | sherpa-onnx-tts |

具体命令：

- `deps.ps1`：列出每个技能缺什么；
- `deps.ps1 -Check all`：在线查版本和大小，只查不装；
- `deps.ps1 -Plan <技能>`：给出完整方案，包括来源、版本、大小、装到哪、PATH 怎么改；
- `deps.ps1 -Install <技能> -Yes`：**你同意之后**才真装；`-DryRun` 只演练不执行。

几点说明：

- 有 D 盘时，默认装到 `D:\OpenClawTools`，不占系统盘；可以用 `-ToolsDir` 指定别的位置。
- 改 PATH 之前会先备份旧值。
- GitHub 的发布页如果提供了 SHA-256，下载后会对照校验。
- 需要 API 密钥的技能，由你自己填，龙虾不碰。
- 只限 Mac 的 7 个技能，用上面表格里的 windows-kit 命令代替。

### 子代理和编程助手（`agents.ps1`）

- `agents.ps1`：查看代理列表、子代理上限、最近的子代理，以及 Claude Code、Codex、OpenCode、Antigravity 的安装和登录状态（只显示是或否，不显示账号）。
- `-CodingAgent`：打开 coding-agent 技能。
- `-SubagentModel … -MaxConcurrent … -MaxDepth …`：让子代理改用便宜的模型、少开一些、嵌套浅一些。
- `-Team`：建一个四人团队（协调者、研究员、写手、审稿人）。
- `-Restore latest`：撤销上一次配置改动。
- `-Delegate claude|codex|agy -TaskFile <任务文件> -Cwd <项目文件夹>`：把编程任务交给命令行编程助手，在后台跑。OpenClaw 原版的启动写法是 bash 的，在 Windows 上会坏，这里改成了 Windows 能用的写法；默认只允许改指定文件夹里的文件。

所有改配置的操作，都是先预览、再用 `config patch --dry-run` 校验；你同意后才写入，写入前自动备份。

Windows 上分派子代理的一条规矩：**只让一个子代理操作屏幕**（键盘鼠标只有一套），其他子代理并行做只读的事，比如体检、搜文件、统计用量。

### 体检和修复（`check.ps1`）

除了中文显示、Node.js 版本和安全级别、长路径、通知、磁盘空间这些基础项，还会检查 OpenClaw 在 Windows 上常见的坑：

- openclaw 启动器指向的文件不在了（比如 `dist` 被删了）；
- npm 11.16 以后默认跳过安装脚本，安装或更新 OpenClaw 时要加 `--allow-scripts=openclaw`；
- 开机自启的 Gateway 计划任务指向旧的或已删掉的安装，导致更新拒绝迁移；
- Gateway 有没有在运行；
- 是否只有 PowerShell 5.1（命令里不能用 `&&`）；
- `python` 是不是只会打开微软商店；
- Git 有没有开长路径。

`-Doctor` 会附上 OpenClaw 自己的只读检查结果。`-Fix git-longpaths|gateway-task|launcher|pwsh` 先给你看要执行的命令，加 `-Yes` 才执行。

### 页面截图

以下截图全部用示例数据生成，不含任何真实电脑的信息。

| 面板（浅色） | 面板（深色） |
|---|---|
| ![面板](docs/panel.png) | ![深色面板](docs/panel-dark.png) |

| 窗口总览 | 待办 |
|---|---|
| ![窗口总览](docs/windows.png) | ![待办](docs/todo.png) |

| AI 用量 | 画布 |
|---|---|
| ![AI 用量](docs/usage.png) | ![画布](docs/canvas.png) |

页面都是 Windows 11 风格：白色卡片、圆环、自动跟随深色模式、手机宽度也能看。打开时用 Edge 的应用窗口，没有标签栏和地址栏。

### 安全规矩

- **需要 `-Yes` 才会真做的操作**（龙虾会先问你）：关窗口或关应用；删除笔记、待办或任务日志（笔记只进回收站）；停止后台任务；改音量、亮度、主题；锁屏、关屏；安装程序；改 OpenClaw 配置或 AGENTS.md；创建代理；启动编程助手。
- 你说的话和网页上的文字，**一律先写进 UTF-8 文件**，用 `-TextFile` 传给脚本，从不拼进命令行。
- 只停自己启动的进程，按 PID 认，不按名字杀进程。
- **所有数据都留在这台电脑上，不联网上传。** 只有 `deps.ps1` 会在你要求时查 GitHub、npm、PyPI、winget 的公开信息，以及在你同意后下载安装。
- 截图、窗口缩略图、剪贴板、用量页可能包含隐私，只存在本机，不会主动发出去。
- 不碰密码和密钥：不替你登录，不要求你在聊天里贴密钥。

数据放在哪里：

| 位置 | 内容 |
|---|---|
| `~\.openclaw\windows-kit` | 生成的页面、待办、后台任务、缓存、备份 |
| `文档\OpenClaw Notes` | 笔记 |
| 任务计划程序的 `\OpenClaw\` 目录 | 提醒 |
| `D:\OpenClawTools` | 通过 `deps.ps1` 装的程序 |

### 运行要求

- Windows 10 或 11（在 Windows 11 中文版上测试）；
- 系统自带的 Windows PowerShell 5.1，不需要 PowerShell 7；
- OpenClaw 2026.12.3（测试版本）和 Node.js 24.23；
- 能用 Edge 最好（用来打开页面，没有也能用默认浏览器）。

### 怎么测试的

- 每个脚本都在真机上跑过。会改动东西的，测完都改回原值：
  - 音量、亮度、主题恢复原值，剪贴板先存后还；
  - 测试用的笔记、待办、提醒、任务都删掉；
  - 改配置在配置副本上测，用 `OPENCLAW_CONFIG_PATH` 指向副本。
- 窗口自动化在自建的测试窗口和系统计算器上测过：按名字依次按 7、+、3、=，读到“显示为 10”。
- 用 OpenClaw 真跑过多轮对话。早期功能用 Sonnet 测，最后的“不提技能名”测试用 **Haiku**：
  - “截个屏，告诉我存哪了”：只靠技能描述，Haiku 就会自己用 windows-kit 截屏。
  - “我电脑现在内存用了多少”“20 分钟后提醒我站起来”：只靠描述时，Haiku 会自己写命令，或去用需要 Gateway 的定时任务。
  - 加上 `setup.ps1 -AutoUse` 的规则后，这两句分别用了 `status.ps1` 和 `remind.ps1`，不再碰 OpenClaw 的定时任务。
- 页面在桌面宽度、手机宽度、深色模式下都截图检查过。

### 已知限制

- **摄像头拍照**：Windows 没有不装软件就能拍照的命令。可以用 `apps.ps1` 打开系统的“相机”，由你按快门。
- **离线语音识别**：要下载模型（openai-whisper 体积很大）。Windows 自带的是 Win+H 语音输入。
- 有些 OpenClaw 技能装好程序后，还要你自己的 API 密钥或账号。
- 老式 Win32/WinForms 程序的控件，用 MSAA 兜底识别，有些按钮只能模拟鼠标点击。
- 面板第一次生成要 20 多秒（每次调 OpenClaw 命令都比较慢）。

### 文件结构

```
windows-kit/
├── SKILL.md            # 给 OpenClaw 看的技能说明（英文）
├── README.md           # 本文件
├── LICENSE             # MIT
├── RELEASE_NOTES.md
├── docs/               # 截图（示例数据）
├── scripts/            # 全部 PowerShell 5.1 脚本，纯 ASCII
│   ├── lib.ps1         # 公共函数
│   ├── window.ps1  notes.ps1  todo.ps1  remind.ps1  notify.ps1  jobs.ps1
│   ├── usage.ps1  speak.ps1  search.ps1  find.ps1  settings.ps1  canvas.ps1
│   ├── clipboard.ps1  screenshot.ps1  apps.ps1  status.ps1  panel.ps1
│   └── check.ps1  deps.ps1  agents.ps1  setup.ps1
└── ui/                 # 页面模板：panel、windows、todo、usage、canvas
```

### 许可证

[MIT](LICENSE) © 2026 chenyuzhou1218-star

---

## English

### What and why

Most of [OpenClaw](https://openclaw.ai)'s bundled desktop skills only run on macOS: peekaboo (see and drive the screen),
Apple Notes, Reminders, Things, tmux, model-usage… On Windows they are either marked macOS-only or their installer only
knows Homebrew.

**windows-kit rebuilds those abilities natively for Windows**:

- Every command is a Windows PowerShell 5.1 script that uses only what ships with Windows (.NET, UI Automation, Task
  Scheduler, Windows Search, the system voices, Edge). **Nothing to install.**
- Each script prints one JSON object and keeps Chinese text intact.
- Anything that changes your things only previews until it gets `-Yes`, after the agent has asked you.

It also unlocks the bundled skills that "need setup" on Windows, sets up subagents and coding workers, and checks and
fixes the usual OpenClaw-on-Windows problems.

### Features

| OpenClaw Mac skill | windows-kit | What it does |
|---|---|---|
| peekaboo | `window.ps1` | list, focus, capture, read (UI Automation, with an MSAA fallback), click by name, type (any language), keys, move, close; a live windows overview page |
| apple-notes / bear-notes | `notes.ps1` | add, search, edit, append, tags, export (HTML / Markdown / zip); delete goes to the Recycle Bin |
| apple-reminders / things-mac | `todo.ps1`, `remind.ps1` | lists, today, due times, done / undone; Windows toasts on time, even with OpenClaw closed |
| tmux | `jobs.ps1` | background jobs: start, log, wait, exit code, stop |
| model-usage | `usage.ps1` | local Claude Code and Codex logs: tokens by model, day and project, with charts |
| sag / sherpa-onnx-tts | `speak.ps1` | offline text-to-speech with the Windows voices (Chinese picks a Chinese voice), or save a WAV |
| Spotlight | `search.ps1`, `find.ps1` | Windows Search index (names and contents), with a name-only fallback |
| Control Center / `defaults` | `settings.ps1` | volume, mute, brightness, dark mode, media keys, lock, screen off, Wi-Fi list |
| canvas | `canvas.ps1` | HTML or typeset Markdown in a clean Edge app window |
| pbcopy / pbpaste, screencapture, open | `clipboard.ps1`, `screenshot.ps1`, `apps.ps1` | clipboard (text, files, pictures), screenshots, open and close apps |

Plus:

- `panel.ps1`: everything on one page.
- `status.ps1`: PC status.
- `check.ps1`: health check and fixes.
- `deps.ps1`: unlock bundled skills.
- `agents.ps1`: subagents and coding workers.
- `setup.ps1`: automatic use.
- `notify.ps1`: a toast now.

### Install

```powershell
Expand-Archive windows-kit.zip -DestinationPath "$HOME\.openclaw\workspace\skills"   # or:
openclaw skills install .\windows-kit
openclaw skills info windows-kit     # should say ✓ Ready
```

### Quick start

Just ask, in Chinese or English, without naming the skill:

- "take a screenshot"
- "how much memory is in use?"
- "remind me in 20 minutes to stand up"
- "add a to-do: send the report tomorrow 10:00"
- "set the volume to 30"
- "open Calculator and press 12 × 3"
- "find the file that mentions invoice"
- "read this aloud"
- "run npm run build in the background"
- "how many tokens did AI use this week?"
- "open the Windows panel"

### Automatic use

The description leads with these everyday jobs, so OpenClaw usually picks the skill on its own. Small models may still
answer quick questions with their own commands.

`setup.ps1 -AutoUse` previews a short rule for the workspace `AGENTS.md` (under `## Tools`, read in every session) that
maps common requests to the scripts. With `-Yes`, after you agree, it is added and AGENTS.md is backed up first.
`setup.ps1 -Undo -Yes` removes it.

### Unlocking bundled skills

25 of the bundled skills that "need setup" can be installed on Windows:

- official Windows builds from GitHub;
- npm, PyPI (via uv) and winget packages;
- Go modules;
- the skill's own Windows download.

Use `deps.ps1` (what each skill lacks), `deps.ps1 -Check all` (versions and sizes, looked up online), `deps.ps1 -Plan <skill>`
(source, size, folder, PATH change), then `deps.ps1 -Install <skill> -Yes` once you agree (`-DryRun` to rehearse).

- Programs go to `D:\OpenClawTools` when there is a D: drive.
- The PATH is backed up before it changes.
- GitHub downloads are checked against published SHA-256 sums where they exist.
- API keys are yours to set.

### Subagents and coding workers

`agents.ps1` shows:

- agents and subagent limits;
- recent subagent runs;
- whether claude, codex, opencode and agy are installed and signed in (yes or no only).

Options:

- `-CodingAgent`: turn on the coding-agent skill.
- `-SubagentModel / -MaxConcurrent / -MaxDepth`: cheaper and tamer subagents.
- `-Team`: coordinator, researcher, writer, reviewer.
- `-Restore`: undo the last config change.
- `-Delegate claude|codex|agy`: a Windows-safe background coding worker.

Config edits are previewed, validated with `config patch --dry-run` and backed up. On Windows, let only one subagent drive
the screen.

### Health check and fixes

`check.ps1` checks:

- the launcher pointing at deleted files;
- npm 11.16+ skipping install scripts;
- a Gateway task left from an old install;
- whether the Gateway runs;
- PowerShell 5.1 vs 7;
- a Store-only `python`;
- Git long paths;
- the Node security level.

`-Doctor` adds OpenClaw's own lint findings. `-Fix <id> -Yes` applies one fix.

### Pages

See the screenshots above (sample data only).

The pages use a Windows 11 look with light and dark mode, and fit a phone screen. They open in an Edge app window.

### Safety

- **`-Yes` is required, after asking you**, for:
  - closing windows or apps;
  - deleting notes, to-dos or job logs (notes go to the Recycle Bin);
  - stopping jobs;
  - changing volume, brightness or theme;
  - locking the PC or turning the screen off;
  - installing programs;
  - editing OpenClaw's config or AGENTS.md;
  - creating agents;
  - starting coding workers.
- User text always travels in UTF-8 files (`-TextFile`), never on the command line.
- Only processes the skill started are stopped, by PID.
- **Nothing leaves the PC.** The only network use is `deps.ps1` looking up public package information, and downloading
  once you agree.
- Screenshots, window pictures, the clipboard and usage pages stay local.
- No passwords or keys are handled.

### Requirements

- Windows 10 or 11 (tested on Windows 11, Chinese).
- Windows PowerShell 5.1.
- OpenClaw 2026.12.3 (tested) with Node.js 24.23.
- Edge recommended.

### Testing

- Every script was run on a real PC, and everything it changed was restored: volume, brightness, theme, clipboard; test
  notes, to-dos, reminders and jobs were deleted; config edits were tested on a copy.
- Window automation was tested on a test form and on Windows Calculator (7 + 3 = 10 by button names).
- Real OpenClaw turns: Sonnet for the feature rounds, **Haiku** for the "never name the skill" test.
  - "take a screenshot" worked from the description alone.
  - "how much memory" and "remind me in 20 minutes" needed the `setup.ps1 -AutoUse` rule; with it, Haiku used
    `status.ps1` and `remind.ps1`.

### Known limits

- No camera capture without extra software; `apps.ps1` can open the Camera app instead.
- No offline speech recognition without a model download; Windows has Win+H voice typing.
- Some unlocked skills still need your own API key or account.
- Old Win32/WinForms controls are read through MSAA, and some can only be clicked with the mouse.
- The panel takes about 20 s the first time.

### Layout

See the tree in the Chinese section: `SKILL.md`, `scripts/` (PowerShell 5.1, ASCII only), `ui/` (page templates),
`docs/` (screenshots).

### License

[MIT](LICENSE) © 2026 chenyuzhou1218-star
