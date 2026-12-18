# Moon Desk 渲染测试 / Rendering benchmark

回答逐字出现时，Moon 会保留聊天区里没变的行。工具状态、前面的回复或代码差异改变时，从第一处受影响的位置重画。左侧会话的排列和标题没变时，只更新状态图标。

Moon reuses unchanged chat rows while an answer streams in. If an earlier tool, reply or diff changes, the update starts at the first affected row. Sidebar badges update independently of the list of chats.

## 在本机复测 / Run locally

在仓库根目录运行。第一行测当前版本。其余命令把上一版的 Lua 模块解压到临时目录，用同一个脚本对比，不切换工作区。

Run from the repository root. The first command measures the current version. The rest load the previous Lua modules from a temporary directory and use the same benchmark without changing your checkout.

```sh
nvim --clean -n -i NONE --headless -l checks/bench.lua
baseline=$(mktemp -d)
git archive b2fbbab config/lua | tar -xf - -C "$baseline"
nvim --clean -n -i NONE --headless -l checks/bench.lua "$baseline/config/lua"
```

## 一次本机测量 / One local run

macOS · Neovim 0.13 · 最左两列数字是同步渲染耗时中位数，单位为毫秒。The two timing columns show median synchronous rendering time in milliseconds.

| 场景 / Scenario | b2fbbab | 更新后 / Updated | 每次改写的文本行 / Rows rewritten |
| --- | ---: | ---: | ---: |
| 12 条消息 / Short chat | 0.137 | 0.113 | 44 → 6 |
| 2,000 条消息 / Long chat | 2.065 | 0.120 | 3,512 → 38 |
| 长对话附 5,200 行改动 / Long chat with a large static diff | 3.056 | 0.144 | 3,514 → 40 |
| 250 个会话 / Sidebar with 250 chats | 3.254 | 0.011 | 277 → 0 |

聊天测试先预热 20 次，再追加 180 次中文片段。长对话显示末尾 180 条消息。侧栏测试刷新 200 次，每五次改变一次运行图标。全部输入由脚本生成。测试仅计同步更新 Neovim 缓冲区和标记的耗时，未计入异步高亮、终端绘制、网络或模型推理时间。不同机器和多次运行会有差异。

Each chat case warms up for 20 updates and measures 180 frames. The streaming cases append a short Chinese phrase per frame. Long chats render the last 180 messages. The sidebar test refreshes 200 times and changes a running badge every fifth frame. All data is synthetic. Measurements cover synchronous Neovim buffer and decoration updates only. They exclude deferred highlighting, terminal painting, network latency and model inference. Timings vary between machines and runs.
