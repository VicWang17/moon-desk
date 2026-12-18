# Moon Desk

[中文](#中文) · [English](#english)

在 Mac 上，让 Codex 写代码，喊 Gemini 来看看，再把建议交回 Codex。整个过程留在同一个聊天窗口里。

Ask Codex to write a patch, get a second opinion from Gemini, then hand it back to Codex. All in one chat on your Mac.

![Moon Desk showing a Codex → Gemini → Codex conversation about an unread badge](docs/moon-desk.png)

*Moonbar 是示例项目，图里的对话和额度都是模拟的。 / The screenshot uses a sample project, a scripted conversation and mock usage data.*

## 中文

我喜欢在终端里写代码，但大部分时间，我只想先跟 AI 把问题聊明白。需要看它具体改了哪一行，再把编辑器打开。

所以 Moon Desk 打开就是聊天。左边按项目放会话，右边按 `⌘ G` 就能展开 Neovim。选中几行代码可以直接问，遇到岔开的话题就用 `/side`，不用打断正在跑的任务。

### 先跑起来

需要 macOS、Git 和 [Neovim](https://neovim.io/) 0.11 或更新版。推荐装 [Kitty](https://sw.kovidgoyal.net/kitty/)，这样能调节窗口背景的不透明度，还能用像素图标和 Mac 快捷键。部分图标显示成方框时，可以给 Kitty 配一款 Nerd Font。

聊天用的是你自己的命令行客户端。装好并登录 [Codex CLI](https://learn.chatgpt.com/docs/codex/cli) 或 [Antigravity CLI](https://antigravity.google/docs/getting-started/?tab=cli)（`agy`，负责 Gemini）。只用一个也可以，两个都装好才能互相接力。

```sh
git clone https://github.com/VicWang17/moon-desk.git
cd moon-desk
bash install.sh
~/.local/bin/moon --demo
```

这会打开一个只有几行 Lua 的小项目 Moonbar。它不会改你 Mac 的顶栏。默认是 Codex，只有 Gemini 的话，先输入 `/new gemini`。演示项目也会查询账号额度，发消息会用到真实额度。

在主对话或侧聊的空输入框里打 `/`，上方会列出当前可用的命令和中文说明。接着打 `mo` 就能找到 `/model`。按 `↑` `↓` 选择，`Tab` 填入，`Esc` 收起提示并保留草稿。命令没打完时回车补全，打完整后回车执行。

**退出 Moon Desk** 时，在主对话或侧聊输入 `/q` 或 `/quit`，按回车即可关闭当前 Moon 窗口。有任务、排队消息或草稿时会先询问，按 `Esc` 可以返回。未保存的文件会由 Neovim 单独提示。

### 换配色、字体和背景不透明度

输入 `/theme`、`/font` 或 `/opacity`，按方向键选择，回车应用，`Esc` 取消。默认配色是 GitHub Dark，字体沿用 Kitty 的字族。Moon 专用窗口的常规字号为 15 pt，像素和混合字体保持 12 pt。

| 想要的效果 | 输入 |
| --- | --- |
| 墨黑、炭灰、深夜蓝 | `/theme github-dark`、`/theme one-dark`、`/theme tokyo-night` |
| 柔和紫、暖灰、原来的 Moon、浅色 | `/theme catppuccin-mocha`、`/theme gruvbox-dark`、`/theme moon`、`/theme github-light` |
| 中文、英文和数字都用像素字 | `/font pixel` 或 `/font 像素` |
| 中文像素字，英文用 Menlo | `/font mixed` |
| 普通等宽字体或恢复默认 | `/font menlo`、`/font monaco`、`/font default` |

Moon 专用窗口默认**完全不透明**。`/opacity` 可以选预设，也可以直接输入 0 到 100 的整数。数值越小，壁纸越明显。`/opacity 90` 恢复原来的效果，`/opacity 100` 或 `/opacity default` 恢复不透明。这个设置只影响主背景，侧栏和输入框保留实色。更换主题或字体时，原来的不透明度会保留。

专用 Kitty 窗口会自动加载新设置。用 `moon --here` 时，配色会在编辑器里生效，字体和不透明度留到下次用 `moon` 打开专用窗口。选择保存在 Moon 自己的 `appearance.conf`，默认位于 `~/.local/state/moon-desk/`。安装器把 [Fusion Pixel 12px 简体版](assets/fusion-pixel/SOURCE.md) 放进当前用户的字体目录，普通 Kitty 配置保持原样。像素字库没有收录的汉字由系统字体补上。

### 阅读回复和查看 Markdown 原文

主对话和侧聊默认开启阅读模式。标题、引用、清单和代码块会分层显示，表格按中英文的实际宽度对齐。窗口太窄时，表格会先收紧间距，再按原文换行。

输入 `/md` 就能在阅读和原文之间切换。也可以用 `/md raw` 查看完整链接和格式标记，用 `/md on` 恢复排版。Moon 会记住上次选择。复制和划词提问依然使用原文。

### 聊很长也能接着做吗？

Codex 会按模型配置[自动压缩上下文](https://learn.chatgpt.com/docs/config-file/config-reference#model_auto_compact_token_limit)。Moon 会显示压缩进度，平时不用手动操作。想提前整理时，点输入框上方的「上下文」选「提前压缩当前上下文」，或在空闲的 Codex 主对话里输入 `/compact`。压缩可能省略旧细节，仍能在聊天里翻到的内容，模型未必能逐字看到。

- `/context` 显示最近上报的用量、窗口大小、估算剩余量和输入缓存读取占比。收到同一轮的新数据时，也会显示最近一次压缩前后的用量。Gemini 仅显示 Antigravity 上报的数据。
- 输入栏的百分比表示上下文**已用**量，按最近使用量除以模型上报的窗口大小估算。它和账号剩余额度、累计 token 数、自动压缩阈值分别计算。尚未上报时显示 `—`。查账户额度用 `/usage`。
- 长回答逐段更新，左侧列表单独刷新状态。想在自己的 Mac 上对比耗时，可以跑[离线渲染测试](docs/rendering.md)。

### 只想让 Gemini 看一眼？

比如你刚让 Codex 给未读数字加了上限，在同一个输入框里发 `/review gemini 帮我看一下 99 和 100 的边界`。Codex 还没写完也可以先排队。等它结束，Moon 会把要发给 Gemini 的内容摊开给你看。

1. 核对预览，按回车确认。右侧会打开独立的只读审查，原来的 Codex 对话和 `/side` 都保留。
2. 用鼠标或空格勾选想改的几条，按 `a` 加到原对话的草稿里。你可以改完再发。
3. 按 `q` 收起，输入 `/review show` 找回本窗口里的结果。想让 Codex 自己审就用 `/review`。

### 想把整个任务交给另一个模型？

从 Codex 开始，试试下面三条。接力沿用当前项目权限。

```text
未读数超过 99 时显示 99+，保留原始数值。
/gemini 帮我看看，刚好 99 和 100 这两种情况都对吗？
/codex 按刚才的建议补上边界测试，跑一下。
```

接力和 Gemini 审查默认用**精简预览**。Moon 在本机挑出原始要求、后续更正、方案选择、相关报错和最近问答，去掉重复内容。当前问题不做长度裁剪。审查大改动时，写明 `src/badge.lua:34` 这样的文件名和行号，Moon 会优先选取对应片段。整个筛选过程不调用模型。

预览上方会显示保留的消息数和大小。**编辑前按 `W` 可以在精简和展开之间切换**。展开版也有大小限制。看到「节选」时，建议核对关键条件，必要时在 `/diff` 中选中代码再按 `g`。可以查看[离线对比和筛选规则](docs/handoff.md)。

按 `i` 可以删改内容，改完按 `Esc` 回到普通模式，按回车确认发送，或按 `q` 取消。切回原来的模型时，Moon 会尽量续上它上次的会话，只补发新增对话。看预览上方的「续接」或「新会话」就能分辨。在续接预览按 `N`，或者输入 `/codex --new 问题`、`/gemini --new 问题`，可以重新开始。

| 想做什么 | 怎么操作 |
| --- | --- |
| 打开自己的项目 | 在项目目录运行 `~/.local/bin/moon .`，或用 `--choose` 选文件夹 |
| 同时跑几个任务 | `⌘ N` 新建，`⌘ J` 切换。任务运行时请保留窗口 |
| 话还没说完 | 运行中按回车选择排队或立即补充。用 `/queue` 管理队列，`/steer 再测一下空值` 直接补充到当前 Codex 任务 |
| 找旧对话 | `/search 关键词` 搜标题、目录、分支和已加载的主对话。`/search history 关键词` 搜当前项目的 Codex 历史，可恢复会话或把可核实的短摘录放进新草稿 |
| 试另一条思路 | `/fork` 从 Codex 已完成的一轮分叉。两条对话共用文件。想独立改代码用 `/worktree`，可以选起点、复制已跟踪的改动、带上对话草稿 |
| 删除会话 | 右键会话选「删除会话」，或在主对话输入 `/delete`。在「已归档」列表中选中会话后按 `Shift + D` 也可以 |
| 顺便问一句 | `/side 这里为什么不用 >= 99？`，按 `⌘ K` 收起或展开只读侧聊 |
| 看代码和改动 | `⌘ G` 展开代码，`⌘ P` 找文件，`/diff` 看本轮。`/diff menu` 选未暂存、已暂存、对比分支或某次提交 |
| 给改动加批注 | 在差异面板按 `c` 批注，`a` 加入草稿，`g` 预览 Gemini 审查，`m` 看菜单。对可操作的文本区块，`s` 暂存或取消暂存，`u` 丢弃未暂存修改，操作前都会确认 |
| 看计划和进度 | Codex 里用 `/plan` 开关计划模式，`/goal 目标` 设置目标，`/goal pause` 暂停，`/goal resume` 继续，`/agents` 看子任务 |
| 选技能和工具 | Codex 里用 `$` 加 Tab 或 `/skills` 选技能，`/mcp` 看服务和工具，`/compact` 压缩上下文 |
| 打开终端 | `/terminal` 在项目目录打开自己的 Shell。按 `⌘ E` 回到提问。收起面板会保留进程，终端里的命令使用你自己的系统权限 |
| 切模型、看剩余额度 | `/model` 和 `/usage`，能看到哪些数据取决于客户端和账号 |
| 查看更多操作 | `F1` 或 `/help` |

删除前会弹窗确认。确认后，Moon 会清除这条会话的本地索引、接力记录和草稿，保留项目文件和 Codex、Gemini 的原始历史。如果只是想把会话从左侧收起来，用 `/archive` 就好。

队列只在当前窗口有效，支持纯文字。切走或窗口失焦时会等待，任务中止或权限变化后用 `/queue` 检查并继续。创建工作树时，复制过来的修改都处于未暂存状态，未跟踪和忽略的文件留在原目录。计划、目标、历史搜索等功能取决于本机 Codex CLI 版本和账号。

### 发出去的内容和权限

普通接力优先带上最初的要求、后续纠正、最近问答、可识别的检查状态、项目绝对路径，以及 Git 分支、改动文件名和最多五条提交的编号与标题。**Gemini 审查还会附上本轮差异、当前已跟踪改动或你选中的代码与批注。发送前请看一遍预览。** 自动遮盖只能识别部分敏感信息。审查使用 Antigravity 的 Plan 模式和 macOS 只读沙盒，缺少沙盒时会停止。

续接会核对本地配置、目录、会话 ID、最近的用户消息和权限。Codex 报告 ChatGPT 登录身份时，还会在本地保存按会话计算的摘要，用于回切校验。部分登录方式和 Gemini 无法核对云端账号。换过账号时，建议用 `--new` 并仔细检查预览。

用 `/permissions` 给每个项目单独选权限。**只读**适合看代码，**默认**允许在工作区内修改并按需审批，**完全访问**允许操作项目外的文件并跳过逐次审批。只给可信项目开完全访问。

<details>
<summary>安装位置、更新和离线测试</summary>

- Moon Desk 使用独立的 `~/.config/moon-desk`，不会改你的日常 Neovim 配置。入口在 `~/.local/bin/moon`。没装 Kitty 可用 `~/.local/bin/moon --here --demo` 在当前终端试用，快捷键和图标会有差异。
- 安装器会放入示例和像素图标字体，并尝试创建 `~/Applications/Moon Desk.app`。有 Swift 编译器时还会构建任务状态提示 Moon Pulse。用 `bash install.sh --no-extras` 可跳过应用和提示组件。
- 更新时在仓库里运行 `git pull --ff-only`，再运行 `bash install.sh`。安装器会备份上一版配置，遇到其他来源的同名配置或启动命令会停下。
- 会话索引、项目权限和用于恢复接力的明文对话片段默认放在 `~/.local/state/moon-desk/`。模型客户端也可能在自己的历史里保存完整请求。
- 在仓库里运行 `bash checks/run.sh` 可用模拟客户端离线测试。需要 Git、Neovim 和 Python 3，无需登录。

</details>

## English

I like working in a terminal, but I usually want to talk through a change before I look at the code. So Moon Desk opens to a chat. Projects and conversations sit on the left. Press `⌘ G` when you want Neovim on the right.

You can select a few lines and ask about them, or use `/side` to ask a quick question while the main task keeps running. **The interface is currently in Chinese.** You can use the slash commands below and chat in English.

### Get started

You’ll need macOS, Git and [Neovim](https://neovim.io/) 0.11 or later. [Kitty](https://sw.kovidgoyal.net/kitty/) supports adjustable background opacity, pixel icons and Mac shortcuts. If some icons appear as squares, try a Nerd Font in Kitty.

Install and sign in to [Codex CLI](https://learn.chatgpt.com/docs/codex/cli) or [Antigravity CLI](https://antigravity.google/docs/getting-started/?tab=cli) (`agy`, for Gemini). Either works on its own. To hand a conversation back and forth, you’ll need both.

```sh
git clone https://github.com/VicWang17/moon-desk.git
cd moon-desk
bash install.sh
~/.local/bin/moon --demo
```

This opens Moonbar, a tiny Lua project you can edit without touching your Mac’s menu bar. Moon Desk starts with Codex. If you only have Gemini, type `/new gemini` first. The demo checks your account limits and uses your actual quota when you send a message.

Type `/` in an empty main or side prompt to see commands for that chat. Keep typing to filter, for example `/mo` for `/model`. Use the arrow keys to select, `Tab` to fill in and `Esc` to dismiss without losing your draft. Enter completes a partial name and runs a fully typed command.

**To quit Moon Desk**, type `/q` or `/quit` in the main or side chat and press Enter. This closes the current Moon window. If there are running tasks, queued messages or drafts, Moon asks first. Press `Esc` to go back. Neovim prompts separately for unsaved files.

### Choose a theme, font or background opacity

Type `/theme`, `/font` or `/opacity`, select with the arrow keys, then press Enter to apply or Esc to cancel. GitHub Dark is the default. The original purple palette is still available as `/theme moon`. Dedicated Moon windows use your Kitty font family at 15 pt by default. Pixel and mixed fonts stay at 12 pt.

| Look | Commands |
| --- | --- |
| Near-black, charcoal or midnight blue | `/theme github-dark`, `/theme one-dark`, `/theme tokyo-night` |
| Soft purple, warm gray, classic Moon or light | `/theme catppuccin-mocha`, `/theme gruvbox-dark`, `/theme moon`, `/theme github-light` |
| Pixel Chinese and English | `/font pixel` |
| Pixel Chinese with Menlo for English | `/font mixed` |
| System fonts or your usual Kitty font | `/font menlo`, `/font monaco`, `/font default` |

Moon windows are **fully opaque by default**. Type `/opacity` for presets or enter a whole percentage from 0 to 100. Lower values show more of the wallpaper. Use `/opacity 90` for the previous look or `/opacity 100` or `/opacity default` for a solid background. The sidebar and prompt stay solid. Switching themes or fonts preserves your choice.

Dedicated Kitty windows reload Moon’s settings automatically. With `moon --here`, colors apply inside Neovim and the font and opacity are saved for the next dedicated window. Moon stores these preferences in its own `appearance.conf`, normally under `~/.local/state/moon-desk/`. The installer adds [Fusion Pixel 12px Simplified Chinese](assets/fusion-pixel/SOURCE.md) to your user fonts and leaves your regular Kitty configuration alone. Characters outside the pixel font’s coverage use system fallback.

### Read replies or view Markdown source

Reading mode is on by default in the main chat and side chat. It styles headings, quotes, checklists and code blocks. Tables account for the width of Chinese and English text. In narrow panes, they drop extra padding first, then fall back to wrapping.

Type `/md` to toggle views, `/md raw` to see full URLs and Markdown markers, or `/md on` to return to reading mode. Moon remembers your choice. Copying or asking about a selection still uses the source text.

### Keep going in long chats

Codex [compacts context automatically](https://learn.chatgpt.com/docs/config-file/config-reference#model_auto_compact_token_limit) according to the model configuration. Moon shows progress as it happens. To compact early, click **上下文** above the prompt and select **提前压缩当前上下文**, or use `/compact` in an idle Codex main chat. Earlier details can fall out of the model’s working context even while they remain visible in the chat.

- `/context` shows the latest reported usage, window size, estimated room left and share of input read from cache. When same-turn samples are available, it also compares usage before and after the latest compaction. Gemini shows the data reported by Antigravity.
- The prompt shows the estimated percentage **used** in the reported window. The automatic threshold, cumulative tokens and account limits are separate. Missing values appear as `—`. Use `/usage` for account limits.
- Moon updates only the changed portion of streaming replies and refreshes sidebar badges separately. Try the [offline rendering benchmark](docs/rendering.md) on your Mac.

### Ask for a second opinion

Try `/review gemini Check the boundary at 99 and 100` in your Codex chat. You can queue it while Codex is still working. When the turn ends, check the preview and press Enter to open a separate read-only review on the right. Your main chat and `/side` stay intact.

Click a finding or press Space to select it. Press `a` to append the selected findings to your original draft. You decide when to send it. Press `q` to hide the panel and use `/review show` to reopen it in the same window. Use `/review` for Codex’s own review.

### Hand the whole task over

Start in Codex. Send these one at a time, waiting for each reply. Handoffs keep the current project’s permissions.

```text
Show unread counts above 99 as 99+. Keep the original count intact.
/gemini Can you check what happens at exactly 99 and 100?
/codex Add the boundary tests Gemini suggested and run them.
```

Handoffs and Gemini reviews start with a **compact preview**. Moon picks out the original request, corrections, decisions, relevant errors and recent exchanges locally. It removes duplicates and leaves the current question uncut. Mention a filename and line such as `src/badge.lua:34` to prioritize that section of a large diff. Selection requires no model call.

The preview shows the message count and size. **Press `W` before editing** to switch between compact and expanded previews. Both have limits. If you see **节选** (excerpt), check the important details or select the exact code in `/diff` and press `g`. See the [offline comparison and selection rules](docs/handoff.md#english).

Press `i` to edit it and `Esc` to leave insert mode. Press `Enter` to send or `q` to cancel. When you switch back, Moon tries to resume the original thread and pass along only the new conversation. The preview says **续接** for a returning thread or **新会话** for a fresh one. Press `N` in a resume preview or use `/codex --new …` or `/gemini --new …` for a fresh start.

| Task | How |
| --- | --- |
| Open your own project | Run `~/.local/bin/moon .` in its directory or use `--choose` to pick a folder |
| Run tasks in parallel | `⌘ N` for a new chat, `⌘ J` to switch. Keep the window open while tasks run |
| Follow up mid-task | Press Enter to queue a message or steer a running Codex turn. Use `/queue` to manage messages or `/steer Also test empty input` to add a requirement now |
| Find a chat | `/search term` searches titles, paths, branches and loaded main chats. `/search history term` searches the current project’s Codex history. Resume a thread or bring a verified short excerpt into a new draft |
| Try a different approach | `/fork` branches a completed Codex turn and shares the files. `/worktree` creates a separate checkout with your choice of starting point, tracked edits and chat context |
| Delete a chat | Right-click a chat and choose **删除会话**, or type `/delete` in the main chat. In **已归档** (archived chats), select a chat and press `Shift + D` |
| Ask a quick question | `/side Why not use >= 99 here?` · `⌘ K` toggles the read-only side chat |
| Inspect a change | `⌘ G` for code, `⌘ P` to find a file, `/diff` for the last turn. Use `/diff menu` for unstaged or staged changes, a branch comparison or a commit |
| Comment on a diff | `c` adds a note, `a` adds it to your draft, `g` previews a Gemini review and `m` opens the menu. On eligible text hunks, `s` stages or unstages and `u` discards unstaged edits after confirmation |
| Plan and track work | In Codex, toggle `/plan`, set `/goal objective`, use `/goal pause` or `/goal resume`, and check `/agents` for subtasks |
| Use skills and tools | In Codex, type `$` and press Tab or use `/skills`. Inspect tools with `/mcp` or compact the context with `/compact` |
| Open a shell | `/terminal` opens your shell in the project. `⌘ E` returns to chat. Hiding the panel keeps the shell running. Shell commands run with your own system permissions |
| Pick a model or check limits | `/model` and `/usage`. Available data varies by account and CLI |
| See more commands | `F1` or `/help` |

Moon asks for confirmation before deleting the local entry, handoff history and drafts for that chat. Your project files and the original Codex and Gemini histories stay intact. To hide a chat and keep it for later, use `/archive`.

The text queue lives in this window and waits while the chat or window is inactive. Check `/queue` after a stop or permission change. Copied worktree edits arrive unstaged. Untracked and ignored files stay behind. Features such as planning, goals and history search depend on your Codex CLI version and account.

### What gets shared

Handoffs prioritize the original request, corrections, recent exchanges and recognizable check results. The preview includes your question, the absolute project path and, when available, the Git branch, changed paths and up to five commit IDs and titles. **Gemini reviews can also include a diff or selected code and notes. Check the preview before sending.** Automatic redaction can miss sensitive details. Reviews use Antigravity’s Plan mode and the macOS read-only sandbox. Moon stops if that sandbox is unavailable.

To resume a thread, Moon checks your local profile, project, thread ID, recent user message and permissions. When Codex reports a ChatGPT identity, Moon also saves a per-chat digest locally to check on return. Some login methods and Gemini cannot verify a cloud account. After switching accounts, use `--new` and check the preview carefully.

Use `/permissions` to save an access level for each project. **只读** is read-only. **默认** allows workspace edits and asks for approval when needed. **完全访问** allows actions outside the project without individual approvals. Reserve full access for projects you trust.

<details>
<summary>Install locations, updates and offline tests</summary>

- Moon Desk uses its own `~/.config/moon-desk` and leaves your regular Neovim config alone. The launcher lives at `~/.local/bin/moon`. Without Kitty, try `~/.local/bin/moon --here --demo` in your terminal. Shortcuts and icons may differ.
- The installer copies the sample project and pixel font, then tries to create `~/Applications/Moon Desk.app`. With a Swift compiler, it also builds a small task indicator called Moon Pulse. Use `bash install.sh --no-extras` to skip both helpers.
- To update, run `git pull --ff-only` in this repo, then `bash install.sh`. The installer backs up the previous configuration. It stops if it encounters an unrelated config or launcher at the same path.
- By default, `~/.local/state/moon-desk/` holds the session index, project permissions and plain-text chat excerpts for restoring handoffs. Each CLI may also retain the full prompt in its own history.
- Run `bash checks/run.sh` in this repo for offline tests with mock clients. You need Git, Neovim and Python 3. No login required.

</details>
