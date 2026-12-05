---
name: windows-kit
description: On Windows, run its scripts for PC status (memory, disk, battery), screenshots, reminders (no Gateway needed), notes, to-dos, volume, apps, windows, files.
metadata: { "openclaw": { "emoji": "🪟", "os": ["win32"] } }
---

# Windows kit

**Use this skill whenever the user is on Windows and asks for something on their own PC**, even if they never name it:

- a screenshot of the screen or of one window — "截个屏", "截一下微信的窗口"
- a reminder or a to-do — "10 分钟后提醒我开会", "明天 9 点提醒我交报告", "加个待办", "今天还有什么没做"
- a note — "记一下……", "找找我记的那条笔记"
- volume, mute, brightness, dark mode, media keys, lock — "把音量调到 30", "静音", "调暗一点", "切到深色模式", "下一首"
- how the PC is doing — "电脑怎么样", "内存用了多少", "C 盘还剩多少", "给龙虾做个体检"
- opening, closing, switching or operating apps and windows — "打开计算器", "切到微信", "点一下确定", "在搜索框里输入……"
- finding files by name or content — "找一下下载里的 PDF", "哪个文件里写着发票"
- the clipboard, reading text aloud, a notification, a long command in the background, AI token usage, showing a page
- setting up OpenClaw itself on Windows — "这个技能怎么装", "子代理", "OpenClaw 哪里不对"

Prefer these scripts to generic shell commands, browser tools or the `computer` tool for these jobs: they need no
Gateway, print JSON, keep Chinese intact, and ask before anything risky. Run them as shown under "How to run a command".
- "How much memory / disk / battery?" is `status.ps1`, not a hand-written `Get-CimInstance` line: it answers the
  follow-up questions (which apps use the most memory, Wi-Fi, uptime) in the same call.
- "Remind me in 20 minutes" is `remind.ps1` (or `todo.ps1 -Due` for a to-do): it is a Windows Task Scheduler toast
  that works with the Gateway stopped and OpenClaw closed. OpenClaw's own automations need a running Gateway.


Many of OpenClaw's bundled desktop skills only run on macOS (peekaboo, Apple Notes, Reminders, Things, tmux, model-usage
…). This skill gives a Windows user the same abilities with nothing to install: every command is a Windows PowerShell 5.1
script using only what ships with Windows (.NET, UI Automation, Task Scheduler, Windows Search, SAPI voices, Edge).
It also unlocks the bundled skills whose installers only know Homebrew (`deps.ps1`), sets up subagents and coding
workers (`agents.ps1`), and checks and fixes what trips OpenClaw up on Windows (`check.ps1`).

| Mac skill in OpenClaw | Windows command here |
| --- | --- |
| peekaboo (see and drive the screen) | `window.ps1` |
| apple-notes, bear-notes | `notes.ps1` |
| apple-reminders, things-mac | `todo.ps1` (+ `remind.ps1`, `notify.ps1`) |
| tmux (long-running terminal sessions) | `jobs.ps1` |
| model-usage | `usage.ps1` |
| sag, sherpa-onnx-tts (read aloud) | `speak.ps1` |
| Spotlight / mdfind | `search.ps1` (index) and `find.ps1` (names) |
| Control Center, `defaults`, media keys | `settings.ps1` |
| canvas (show a page in its own panel) | `canvas.ps1` |
| pbcopy / pbpaste, screencapture, open | `clipboard.ps1`, `screenshot.ps1`, `apps.ps1` |

## How to run a command

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "{baseDir}\scripts\<script>.ps1" <arguments>
```

- Every script prints **one JSON object**. `"ok": true` means it worked; `"ok": false` comes with `error`: tell the user what
  it says and never claim success.
- **Text from the user or a web page never goes on the command line.** Write it with the `write` tool to a UTF-8 file such
  as `%TEMP%\kit-text.txt`, then pass the file: `-TextFile` (notes, to-dos, reminders, notifications, clipboard, typing,
  speech), `-CommandFile` (jobs), `-QueryFile` (search). Short fixed words you choose yourself may use `-Text` / `-Query`.
- Times: `"15:30"`, `"2026-12-31 09:00"`, `"+20m"`, `"+2h"`, `"today"`, `"tomorrow 9:00"`. Turn "下午三点" into `"15:00"`.
- Commands marked **-Yes** below only preview by default. Run without `-Yes`, tell the user what would happen, and add
  `-Yes` only after they agree. A direct request for that exact change ("把音量调到 30") is the agreement.

## What to use when

### Windows and UI automation (`window.ps1`, like peekaboo)
| The user says | Run |
| --- | --- |
| "Which windows are open?" | `window.ps1 -List` (front window first; `handle` identifies one exactly) |
| "Switch to WeChat" | `window.ps1 -Focus "微信"` (title, app name, part of the title, or handle) |
| "Screenshot just that window" | `window.ps1 -Shot "<window>" [-Out <png>]`, works even if it is covered |
| "What does this window say?" | `window.ps1 -Read "<window>"` |
| Before clicking or typing | `window.ps1 -Controls "<window>"`: type, name, id and `actions` of each control |
| "Press OK / 点一下确定" | `window.ps1 -Click "确定" -Window "<window>"` (`-Index 2` for the second match) |
| A spot with no name | `window.ps1 -ClickAt "120,48" -Window "<window>"` (pixels from its top-left; check with `-Shot` first) |
| "Type … into the search box" | write the text to a file, then `window.ps1 -Type -TextFile <file> -Window "<window>" -Field "搜索"` (`-Field 2` = 2nd box, `-Replace` clears it first) |
| "Press Ctrl+S" | `window.ps1 -Keys "ctrl+s" -Window "<window>"` (space-separated: `"ctrl+a delete"`, `enter`, `tab`, `f5` …) |
| "Put it on the left half" | `window.ps1 -Move "<window>" -Rect "0,0,960,1040"`, or `-State max|min|restore` |
| "Close that window" | `window.ps1 -Close "<window>"`, then **-Yes** (only that window, like its X) |
| "Show me all my windows" | `window.ps1 -Page`: a page with a live picture of each window |

Use the control names exactly as `-Controls` returns them; on Chinese Windows they are Chinese (计算器's buttons are
"七", "加", "等于"). Modern apps answer UI Automation; older Win32/WinForms programs fall back to MSAA (`"via": "msaa"`).
Typing goes to the window that is in front, so do not type into a window the user is using without telling them.

### Notes (`notes.ps1`, like Apple Notes / Bear)
Markdown files in `Documents\OpenClaw Notes`. `-Add -TextFile <file> [-Title "…"] [-Tag work]`, `-List [-Tag work]`,
`-Search "牛奶"`, `-Show "<name>"`, `-Edit "<name>" -TextFile <file>` (replace the text), `-Append "<name>" -TextFile <file>`,
`-Export all|"<name>" [-Out file.html|.md|.zip]` (a styled page on the Desktop by default), `-Open "<name>"`.
`-Delete "<name>"` then **-Yes**: the note goes to the Recycle Bin. A name may be any unique part of the file name.

### To-dos (`todo.ps1`, like Reminders / Things)
`-Add -TextFile <file> [-In "工作"] [-Due "tomorrow 9:00"]`: a due time also schedules a Windows notification (with
OpenClaw closed too; `-NoRemind` to skip). `todo.ps1` lists open to-dos, `-Today` (due today or overdue), `-In "工作"`,
`-All`, `-Lists`. `-Done 3`, `-Undone 3` (also `"3,4"`), `-Edit 3 [-TextFile …] [-Due … | -Due none] [-In …]`.
`-Delete 3` / `-ClearDone` then **-Yes**. `-Page` opens a to-do page. Refer to to-dos by their `#id`. Lists without a
name are `Inbox` (收件箱).

### One-off reminders and notifications
`remind.ps1 -TextFile <file> -At "15:30"` (or `-InMinutes 20`), `-List`, `-Cancel "<name>"`.
`notify.ps1 -TextFile <file> [-Title "…"]` shows a toast now.

### Background jobs (`jobs.ps1`, like tmux)
For anything that runs longer than a minute (builds, downloads, servers). Write the command to a file, then
`jobs.ps1 -Start -CommandFile <file> [-Name build] [-Cwd "D:\proj"] [-Shell cmd]` returns at once.
`-List`, `-Log <id|name> [-Tail 100]`, `-Wait <id|name> -Seconds 120` (then tell the user how it ended),
`-Stop <id|name>` then **-Yes** (stops the job and what it started, nothing else), `-Remove done -Yes` (forget old logs).
Only start commands the user asked for; never use a job to get around a confirmation.

### AI usage (`usage.ps1`, like model-usage)
`usage.ps1 [-Days 30] [-Source claude|codex]`: tokens by model, by day and by project, from the local logs of Claude Code
(`~\.claude\projects`) and Codex (`~\.codex\sessions`). `-Page` draws charts. The first run reads every log (can take
~15 s); later runs use a cache. Token counts are not money: do not turn them into a bill.

### Read aloud (`speak.ps1`, like sag)
`speak.ps1 -TextFile <file>` speaks in the background (Chinese text picks a Chinese voice), `-Wait` blocks until done,
`-Out "D:\a.wav"` saves a file, `-Voices` lists voices, `-Stop` stops, `-Rate -2..10`, `-Volume 0..100`.

### Search (`search.ps1`, like Spotlight)
`search.ps1 -Query "发票"` searches names and contents through the Windows Search index; `-NameOnly`,
`-Kind document|picture|music|video|folder|email`, `-Ext pdf`, `-In "D:\Work"`, `-Days 30`, `-Max 50`. `how` says whether the
index or a name-only folder walk answered. `find.ps1 -Name "*.pdf"` is the plain name search.

### Quick settings (`settings.ps1`, like Control Center)
`settings.ps1` reads volume, mute, brightness and theme. Changes, each with **-Yes**: `-Volume 30`, `-Mute on|off|toggle`,
`-Brightness 60` (laptop screens), `-Theme dark|light`, `-Lock`, `-ScreenOff`. No confirmation needed: `-Media play|pause|next|previous|stop`
and `-Wifi` (networks around, read only). Say the old value back so the user can ask to undo.

### Canvas (`canvas.ps1`)
Show something in its own clean window (Edge app mode): `canvas.ps1 -File report.html`, `-File plan.md` or
`-TextFile <file.md>` (typeset Markdown: headings, tables, checklists, code), `-Url https://…`. Write the HTML or
Markdown with the `write` tool first. Close it with `window.ps1 -Close "<title>" -Yes`.

### Unlock OpenClaw's bundled skills (`deps.ps1`)
About half of the bundled skills show "needs setup" on Windows because their installer recipes say `brew`. Most of the
programs they need do exist for Windows: an official Windows build on GitHub, an npm package, a PyPI package (installed
with uv), a winget package, or a Go module.
| The user says | Run |
| --- | --- |
| "Which built-in skills can I use?" / "解锁技能" | `deps.ps1` (status of every skill that is not ready), `deps.ps1 -Check all` adds versions and sizes looked up online |
| "Set up himalaya" | `deps.ps1 -Plan himalaya`: source, version, size, folder, PATH change. Tell the user all of it |
| After the user says yes to that plan | `deps.ps1 -Install himalaya -Yes`, then report `ready_now` |
- **Installing downloads software: always show the plan and wait for the user's yes for that exact package.** Never
  install a skill's program on your own initiative, and never pick a different source than the plan shows.
- Programs go to `D:\OpenClawTools` when there is a D: drive (`-ToolsDir` to change), not the nearly full system drive;
  `bin` (and `npm`) there are added to the user PATH, with the old PATH saved. GitHub downloads are checked against the
  release's published SHA-256 when there is one; the skill's own recipes (sherpa-onnx-tts) carry their hash.
- `needs-key` skills need an API key the user sets themselves (`openclaw config set skills.entries.<skill>.apiKey ...`);
  never ask for the key in chat and never type it anywhere. `mac-only` skills have a stand-in here (the table above).
- After an install, OpenClaw (and the Gateway, if it runs) must restart to see the new PATH.

### Subagents and coding workers (`agents.ps1`)
OpenClaw can split a job across subagents (its `sessions_spawn` tool). On Windows, keep these rules:
- **Only one subagent drives the screen.** `window.ps1` clicks and typing, `settings.ps1`, `apps.ps1` and `canvas.ps1`
  share one keyboard, mouse and focus: give them to a single subagent, or do them yourself after the others report.
- Read-only windows-kit commands run fine side by side, e.g. one subagent runs `check.ps1` and `status.ps1` while another
  runs `search.ps1` / `find.ps1`, a third `usage.ps1`. Each one calls the scripts itself and reports JSON back.
- Anything longer than a minute goes to `jobs.ps1 -Start` (or `agents.ps1 -Delegate`), not a blocking command in a subagent.
- Write task text to files for subagents too; never paste user text into a command line.
| The user says | Run |
| --- | --- |
| "What are my subagents doing?" | `agents.ps1` (agents, limits, coding CLIs and sign-in, recent subagent runs, workers); `agents.ps1 -Runs -Minutes 60` |
| "Turn on coding-agent" | `agents.ps1 -CodingAgent` shows the config edit; **-Yes** after the user agrees (the config is backed up) |
| "Make subagents cheaper / calmer" | `agents.ps1 -SubagentModel "anthropic/claude-sonnet-5-5" -MaxConcurrent 4 -MaxDepth 2`, then **-Yes** |
| "Set up a team" | `agents.ps1 -Team [-Prefix work] [-WorkspaceRoot "D:\agents"]`, then **-Yes**: coordinator, researcher, writer, reviewer |
| "Let Claude Code fix this in D:\proj" | write the task to a file, `agents.ps1 -Delegate claude -TaskFile <file> -Cwd "D:\proj"` (also `codex`, `agy`, `opencode`), then **-Yes**; follow with `jobs.ps1 -Log <id>` / `-Wait <id>` |
| "Undo that config change" | `agents.ps1 -Restore latest`, then **-Yes** |
- `-Delegate` is the Windows form of the coding-agent recipes, which are written for bash (`< file`, `env -u`): the task
  is piped in as UTF-8, the worker runs as a background job, and it may only edit inside `-Cwd` (never `~\.openclaw`).
  `-Full` lets the worker run any command without asking: say so and get a separate yes for it.
- Codex workers use their own login in `~\.codex-coding-agent`. If it is missing, the user signs in once in a terminal:
  `$env:CODEX_HOME="$HOME\.codex-coding-agent"; codex login --device-auth`. Never copy credentials.

### Windows pain points (`check.ps1`)
`check.ps1` also checks the OpenClaw install itself: the `openclaw` launcher pointing at deleted files (for example a
removed `dist`), npm 11.16+ skipping install scripts (`--allow-scripts=openclaw`), a Gateway Scheduled Task left from an old
install (updates then refuse to migrate), whether the Gateway runs, PowerShell 7 (5.1 has no `&&`), a `python` that only
opens the Microsoft Store, Git long paths, and the Node security level. `check.ps1 -Doctor` adds OpenClaw's own read-only
`doctor --lint` findings (it takes about a minute). Explain each `warn` in plain words with its fix.
`check.ps1 -Fix git-longpaths|gateway-task|launcher|pwsh` shows the exact command; run it with **-Yes** only after the
user agrees (`launcher` and `pwsh` download software).

### Automatic use (`setup.ps1`)
The description and the list at the top let OpenClaw pick this skill without the user naming it ("截个屏" works that
way). Small models may still answer quick questions ("内存用了多少", "20 分钟后提醒我") with their own one-line commands or
with OpenClaw automations that need the Gateway. `setup.ps1 -AutoUse` shows a short rule for the workspace's `AGENTS.md`
(under `## Tools`, read at the start of every session) that maps those requests to the scripts here; with **-Yes**, after
the user agrees, it is added (AGENTS.md is backed up first). `setup.ps1 -Undo -Yes` removes it again; `setup.ps1` says
whether it is there. Offer it when the user wants the lobster to use windows-kit on its own.

### The rest
| The user says | Run |
| --- | --- |
| "How is my computer doing?" / "打开 Windows 面板" | `panel.ps1` (about 25 s): status, health check, the Mac → Windows overview, skills to unlock, subagents; also tell them the main numbers |
| Only the numbers | `status.ps1` |
| "给龙虾做个体检" | `check.ps1`, then explain each `warn` and its `fix` |
| "Take a screenshot" | `screenshot.ps1` (Pictures\Screenshots) or `-Out <path>` |
| Clipboard | `clipboard.ps1 -Get` (text, files, `has_image`), `-SaveImage <png>`, `-Set -TextFile <file>` |
| "Open Calculator / a file / a site" | `apps.ps1 -Open "<name, path or URL>"`, `-Find "<name>"` |
| "Close Notepad" (the whole app) | `apps.ps1 -Close "<name>"`, then **-Yes** |

## Not covered, on purpose

- **Camera photos** (camsnap): Windows has no install-free command for it. Offer `apps.ps1 -Open "相机"` so the user takes it.
- **Offline speech recognition** (whisper): needs a model download. Point to Windows voice typing, `Win+H`.
Say so plainly; do not fake these.

## Rules

- Windows only (the frontmatter gates it to `win32`). One script call per action; report what the JSON says.
- Ask before anything marked **-Yes**: closing windows or apps, deleting notes, to-dos or job logs, stopping jobs,
  changing volume, brightness or theme, locking the PC or turning the screen off, installing a program (`deps.ps1`,
  `check.ps1 -Fix`), changing OpenClaw's config or `AGENTS.md`, creating agents, or starting a coding worker.
- Ask before clicking a button that sends, pays, deletes, installs or signs in, and before typing into a window the user
  did not name. Never type passwords or payment details.
- Screenshots, window pictures, the clipboard and usage pages can hold private things. Keep them on this PC; send or read
  them out only when the user asked.
- Never delete the user's files. Notes go to the Recycle Bin; the skill's own data lives in `~\.openclaw\windows-kit`.
