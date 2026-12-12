# tern-session-hub

Tern 插件：一个面板里创建、切换会话，并集中展示所有会话下正在运行的 agent。

## 安装

```sh
tern plugin link ~/Documents/github/tern-session-hub
```

保存文件后 Tern 会自动热重载；也可以用 `tern plugin reload tern-session-hub`。

## 使用

- `ctrl+alt+shift+h`，或命令面板搜「Session Hub」，打开右侧面板
- 再按一次快捷键只聚焦已打开的面板，不会重复打开

面板：

- 按会话分组列出活跃 agent：状态（wait / work / idle / exit）、agent 名、cwd、模型
- `j` / `k` 或方向键移动，`Enter` 切到该 agent 所在会话并聚焦它的 pane
- `n` 新建 Tern 会话（输入名称，目录取当前聚焦 pane 的 cwd；留空用目录名）
- `a` 新建 agent（←/→ 或点击选择 omp / claude / pi / codex / opencode，输入首条消息）
- `r` 立即重读一次，`Esc` 关闭面板

状态栏只挂一个段：`N working · M idle`（点击打开面板）。agent 的逐条入口在面板行和 widget 悬停卡片里，不占状态栏。

## 数据来源

- 活动 agent：`cx.agents:list()`（跨所有会话）
- 非 ACP agent（pi、claude、codex、opencode、gemini、aider）：Tern 不跟踪，按 pane 标题前缀识别（如 `π - vibe`），状态由 pane 的 busy 推断为 working / idle，标记为推断行
- 会话与 tab 归属：`tern inspect` 不参与，全部来自窗口半边的 `cx.sessions:list()`、`cx.session:panes()`、`cx.session:tabs()`
- 每行第二行显示该 agent 所在 tab 的标题，用于区分同一会话里的多个对话
- 两个半边通过 `tern.kv` 通信：`win:<window>` 是快照，`cmd:<window>` 是命令队列

## 限制

- 一个面板只显示它所在窗口的会话；多窗口各开一个面板
- Tern 没有「侧栏插件」扩展点，面板是一个 block（右侧 split），不是左侧栏
- agent 状态来自各 agent 的 OSC 9;4 进度报告；没有报告的 agent 显示为 idle
- 靠标题识别的 agent 只有 working / idle 两态，没有模型和最后消息；标题不含 agent 名的进程不会出现
- 行点击即切换会话并聚焦；面板因此失去焦点
- 新建 agent 时会话与目录取当前聚焦 pane；跨会话新建需要先切过去
