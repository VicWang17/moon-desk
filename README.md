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

需要 macOS、Git 和 [Neovim](https://neovim.io/) 0.11 或更新版。推荐装 [Kitty](https://sw.kovidgoyal.net/kitty/)，这样能直接用图里的半透明窗口、像素图标和 Mac 快捷键。部分图标显示成方框时，可以给 Kitty 配一款 Nerd Font。

聊天用的是你自己的命令行客户端。装好并登录 [Codex CLI](https://learn.chatgpt.com/docs/codex/cli) 或 [Antigravity CLI](https://antigravity.google/docs/getting-started/?tab=cli)（`agy`，负责 Gemini）。只用一个也可以，两个都装好才能互相接力。

```sh
git clone https://github.com/VicWang17/moon-desk.git
cd moon-desk
bash install.sh
~/.local/bin/moon --demo
```

这会打开一个只有几行 Lua 的小项目 Moonbar。它不会改你 Mac 的顶栏。默认是 Codex，只有 Gemini 的话，先输入 `/new gemini`。演示项目也会查询账号额度，发消息会用到真实额度。

### 让 Gemini 帮 Codex 查漏补缺

从 Codex 开始，每次等它答完再发下一条。接力沿用当前项目权限。

```text
未读数超过 99 时显示 99+，保留原始数值。
/gemini 帮我看看，刚好 99 和 100 这两种情况都对吗？
/codex 按刚才的建议补上边界测试，跑一下。
```

每次接力都会弹出预览。按 `i` 可以删改内容，改完按 `Esc` 回到普通模式，按回车确认发送，或按 `q` 取消。接手的模型会新开一个会话，Moon Desk 把前后两段对话接在一起显示。接下来直接打字，就在跟接手的模型聊。

| 想做什么 | 怎么操作 |
| --- | --- |
| 打开自己的项目 | 在项目目录运行 `~/.local/bin/moon .`，或用 `--choose` 选文件夹 |
| 同时跑几个任务 | `⌘ N` 新建，`⌘ J` 切换。任务运行时请保留窗口 |
| 删除会话 | 右键会话选「删除会话」，或在主对话输入 `/delete`。在「已归档」列表中选中会话后按 `Shift + D` 也可以 |
| 顺便问一句 | `/side 这里为什么不用 >= 99？`，按 `⌘ K` 收起或展开只读侧聊 |
| 看代码和改动 | `⌘ G` 展开代码，`⌘ P` 找文件，`/diff` 看本轮改动 |
| 切模型、看剩余额度 | `/model` 和 `/usage`，能看到哪些数据取决于客户端和账号 |
| 查看更多操作 | `F1` 或 `/help` |

删除前会弹窗确认。确认后，Moon 会清除这条会话的本地索引、接力记录和草稿，保留项目文件和 Codex、Gemini 的原始历史。如果只是想把会话从左侧收起来，用 `/archive` 就好。

### 发出去的内容和权限

接力预览里有你的新问题、最近的主对话、项目绝对路径，以及 Git 分支、改动文件名和最多五条提交的编号与标题。它不会自动附上完整文件或 diff，但聊天里可能已经贴过代码。**发给另一家服务前，请自己看一遍预览。** 自动遮盖只能识别部分敏感信息。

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

You’ll need macOS, Git and [Neovim](https://neovim.io/) 0.11 or later. [Kitty](https://sw.kovidgoyal.net/kitty/) gives you the translucent window, pixel icons and Mac shortcuts shown above. If some icons appear as squares, try a Nerd Font in Kitty.

Install and sign in to [Codex CLI](https://learn.chatgpt.com/docs/codex/cli) or [Antigravity CLI](https://antigravity.google/docs/getting-started/?tab=cli) (`agy`, for Gemini). Either works on its own. To hand a conversation back and forth, you’ll need both.

```sh
git clone https://github.com/VicWang17/moon-desk.git
cd moon-desk
bash install.sh
~/.local/bin/moon --demo
```

This opens Moonbar, a tiny Lua project you can edit without touching your Mac’s menu bar. Moon Desk starts with Codex. If you only have Gemini, type `/new gemini` first. The demo checks your account limits and uses your actual quota when you send a message.

### Try a handoff

Start in Codex. Send these one at a time, waiting for each reply. Handoffs keep the current project’s permissions.

```text
Show unread counts above 99 as 99+. Keep the original count intact.
/gemini Can you check what happens at exactly 99 and 100?
/codex Add the boundary tests Gemini suggested and run them.
```

You’ll see a preview before each handoff. Press `i` to edit it and `Esc` to leave insert mode. Press `Enter` to send or `q` to cancel. The receiving agent starts a fresh thread. Moon Desk keeps both parts of the conversation on screen, and your next message goes to the agent that just took over.

| Task | How |
| --- | --- |
| Open your own project | Run `~/.local/bin/moon .` in its directory or use `--choose` to pick a folder |
| Run tasks in parallel | `⌘ N` for a new chat, `⌘ J` to switch. Keep the window open while tasks run |
| Delete a chat | Right-click a chat and choose **删除会话**, or type `/delete` in the main chat. In **已归档** (archived chats), select a chat and press `Shift + D` |
| Ask a quick question | `/side Why not use >= 99 here?` · `⌘ K` toggles the read-only side chat |
| Inspect a change | `⌘ G` for code, `⌘ P` to find a file, `/diff` for the latest changes |
| Pick a model or check limits | `/model` and `/usage`. Available data varies by account and CLI |
| See more commands | `F1` or `/help` |

Moon asks for confirmation before deleting the local entry, handoff history and drafts for that chat. Your project files and the original Codex and Gemini histories stay intact. To hide a chat and keep it for later, use `/archive`.

### What gets shared

The preview includes your question, recent messages from the main chat, the absolute project path and, when available, the Git branch, changed paths and up to five commit IDs and titles. Moon Desk doesn’t automatically attach file contents or a full diff, but your chat may already contain code. **Read the preview before sending it to another provider.** Automatic redaction can miss sensitive details.

Use `/permissions` to save an access level for each project. **只读** is read-only. **默认** allows workspace edits and asks for approval when needed. **完全访问** allows actions outside the project without individual approvals. Reserve full access for projects you trust.

<details>
<summary>Install locations, updates and offline tests</summary>

- Moon Desk uses its own `~/.config/moon-desk` and leaves your regular Neovim config alone. The launcher lives at `~/.local/bin/moon`. Without Kitty, try `~/.local/bin/moon --here --demo` in your terminal. Shortcuts and icons may differ.
- The installer copies the sample project and pixel font, then tries to create `~/Applications/Moon Desk.app`. With a Swift compiler, it also builds a small task indicator called Moon Pulse. Use `bash install.sh --no-extras` to skip both helpers.
- To update, run `git pull --ff-only` in this repo, then `bash install.sh`. The installer backs up the previous configuration. It stops if it encounters an unrelated config or launcher at the same path.
- By default, `~/.local/state/moon-desk/` holds the session index, project permissions and plain-text chat excerpts for restoring handoffs. Each CLI may also retain the full prompt in its own history.
- Run `bash checks/run.sh` in this repo for offline tests with mock clients. You need Git, Neovim and Python 3. No login required.

</details>
