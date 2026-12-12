# tern-session-hub

Tern 插件：一个面板里创建、切换会话，并集中展示所有会话下正在运行的 agent。

<img src="docs/panel.png" width="380" alt="Session Hub 面板：按会话分组列出活跃 agent">

## 安装

需要 Tern（插件 API 含 `cx.agents`、`cx.sessions`、`tern.kv` 的版本）。

```sh
git clone https://github.com/Lamb-Yang/tern-session-hub.git ~/Documents/github/tern-session-hub
tern plugin link ~/Documents/github/tern-session-hub
```

- 修改源码后 Tern 会自动热重载；也可以 `tern plugin reload tern-session-hub`
- 状态栏 widget 需要手动添加一次：底栏空白处右键或命令面板搜「编辑小组件」，把 **Session Hub** 放进去
- 卸载：`tern plugin unlink tern-session-hub`

## 使用

| 操作 | 方式 |
| --- | --- |
| 打开面板 | `ctrl+alt+shift+h`，或命令面板搜「Session Hub」 |
| 再按一次快捷键 | 只聚焦已打开的面板，不会重复打开 |
| 切换 agent | 点击行，或 `j` / `k` 选中后 `Enter` |
| 新建会话 | 面板头部「会话」，或按 `n` |
| 新建 agent | 面板头部「Agent」，或按 `a`，`←` / `→` 选 omp / claude / pi / codex / opencode |
| 手动刷新 | `r` |
| 关闭面板 | `Esc` |

面板按会话分组，每行是该会话下的一个活跃 agent：

- 行首 badge：`work` / `wait` / `idle` / `exit`
- 第二行显示 agent 所在 tab 的标题，用于区分同一会话里的多个对话
- 行尾显示模型（推断行没有）

状态栏只挂一个段：`N working · M idle`，点击打开面板。widget 的悬停卡片逐行列出 agent，行按钮「切到」直接跳转。

## 数据来源

- 活动 agent：`cx.agents:list()`（跨所有会话）
- 非 ACP agent（pi、claude、codex、opencode、gemini、aider）：Tern 不跟踪，按 pane 标题前缀识别（如 `π - vibe`），状态由 pane 的 busy 推断为 working / idle
- 会话与 tab 归属：来自窗口半边的 `cx.sessions:list()`、`cx.session:panes()`、`cx.session:tabs()`
- 两个半边通过 `tern.kv` 通信：`win:<window>` 是快照，`cmd:<window>` 是命令队列

## 限制

- 一个面板只显示它所在窗口的会话；多窗口各开一个面板
- Tern 没有「侧栏插件」扩展点，面板是一个 block（右侧 split），不是左侧栏
- agent 状态来自各 agent 的 OSC 9;4 进度报告；没有报告的 agent 显示为 idle
- 靠标题识别的 agent 只有 working / idle 两态，没有模型和最后消息；标题不含 agent 名的进程不会出现
- 行点击即切换会话并聚焦；面板因此失去焦点
- 新建 agent 时会话与目录取当前聚焦 pane；跨会话新建需要先切过去

## License

[MIT](LICENSE)
