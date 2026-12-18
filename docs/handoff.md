# 跨模型接力会带上什么？

[English](#english)

`/gemini`、`/codex` 和 `/review gemini` 都先在本机生成预览。新问题不会按长度裁剪。发送前仍会尝试遮盖可能的密钥，建议检查文件路径、代码和其他敏感内容。

- 新会话优先保留最初要求、最近问答、明确限制和更正。提到「按第二个方案」时，也会尝试带上之前列出的选项。其余消息按文件名、关键词、失败记录和时间挑选，最后按原顺序排列。
- 续接时只从上次交接之后的记录中挑选。按 `W` 仍然只看新增记录。需要从头交代时，按 `N` 另开会话。
- 审查大改动时会优先找指定路径和行号，尽量保留其他文件的代表性片段。省略处有标记。想审查某段代码，建议在 `/diff` 里选中后按 `g`。
- 按 `W` 切换篇幅只读取同一份快照。编辑后会阻止切换，避免覆盖你的修改。展开仍可能省略内容，关键条件可以直接写进本次问题。选取过程不调用模型，也不改写原生会话。

下表是五组合成样例的完整预览文本。每组检查若干固定短语，例如纠正后的边界值、失败的测试行号和靠后文件的代码。长对话和大改动里故意加了许多无关内容。短语全部出现也可能遗漏语义，实际节省量取决于会话和模型。

| 样例 / Fixture | 旧版 / Before | 精简 / Compact | 预设短语命中 / Matches |
| --- | ---: | ---: | ---: |
| 短对话 / Short chat | 179 | 139 | 4/4 → 4/4 |
| 120 轮对话 / 120 turns | 3,412 | 397 | 7/8 → 8/8 |
| 17 轮续接 / 17 new turns | 1,796 | 744 | 4/4 → 4/4 |
| 大改动 / Large diff | 10,196 | 760 | 5/7 → 7/7 |
| 选区和批注 / Selection and note | 3,522 | 507 | 6/6 → 6/6 |

用 `o200k_base` 对预览文本离线计数。样例不含 Git 项目元数据、模型内部历史和服务端开销，数字不代表实际账单。下面的字节对比只需要包含旧版提交的 Git 仓库和 Neovim。可选的 token 对比需要 Python、`tiktoken` 和预先缓存的词表，详见 [Python 脚本](../checks/trim_bench.py)。

## English

Moon builds handoff and review previews locally. It keeps your current question uncut and tries to mask credentials. Check any private paths and code before sending.

- Fresh handoffs favor the initial request, recent exchanges, corrections and constraints. When you choose an option by number, Moon looks for the preceding list. It ranks other turns by filenames, keywords, failures and recency, then restores chronological order.
- A resumed thread only gets excerpts from new turns. Press `W` to see more of those turns or `N` to preview a fresh thread.
- Large reviews prioritize requested paths and line numbers and mark gaps. To target a section directly, select it in `/diff` and press `g`.
- Press `W` before editing to switch sizes using the same snapshot. Edits lock the size to protect your draft. Both views have limits. Include critical details in the current question. Selection uses no model calls and leaves the native thread intact.

The table above compares whole editable prompts against [968d09b](https://github.com/VicWang17/moon-desk/commit/968d09b62f8de5ce5f7859e23f8e95ade680c89b). The long chat and diff deliberately contain irrelevant material. Matching a predefined phrase only verifies that the text survived. Counts use `o200k_base` offline and exclude Git metadata, provider history and overhead. Actual usage will vary.

Run the first command for byte counts in a checkout containing the baseline commit. For optional token counts, cache the vocabulary as described in [the script](../checks/trim_bench.py) and run the second command.

```sh
nvim --clean -i NONE -n --headless -l checks/trim_bench.lua
python3 checks/trim_bench.py
```
