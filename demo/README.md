# Moonbar

这是个练手用的小项目。改动只影响这里的 Lua 代码，不会改你 Mac 上的顶栏。

1. 试着问「把超过 99 的未读数显示成 99+，保留原始数值」。
2. 输入 `/side 为什么要在 format 里改？`，边等边问。
3. 按 `⌘ G` 看代码，点「改动」看这一轮改了什么。

Moonbar is a tiny Lua project for trying out Moon Desk. It leaves your Mac’s menu bar alone.

1. Ask “Show unread counts above 99 as 99+ and keep the original value intact.”
2. Try `/side Why make this change in format()?` while the task runs.
3. Press `⌘ G` to open the code or click **改动** to see the changes.

## 测试 / Tests

```sh
nvim -l tests/badge.lua
```
