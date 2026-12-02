# V1.0.1 回归证据（2026-12-02）

这些截图来自本轮 Debug/Release 构建和测试，不代表 V1.0 旧包。

| 文件 | 证明内容 |
|---|---|
| `close-cancel-restores-window.png` | 取消关闭保存提示后窗口恢复可见、可操作 |
| `replace-offset-coords-rejected.png` | 非零 MediaBox 原点来源替换被拒绝，未修改目标 |
| `delete-fail-closed.png` | 删除提交前注入失败后仍为 6 页 |
| `undo-fail-source-state.png` | 撤销提交后失败/回滚失败，页面仍处于重做态，保存被拒 |
| `render-timeout-abort.png` | 渲染排空超时后页面事务中止，页面未变 |
| `gui-dark.png` | Dark-Dracula 深色主题，PDF 原稿白底 |
| `gui-session-restore.png` | 会话恢复：目标文件、页码、缩略图侧栏恢复 |
| `perf-500-interactions.png` | 500 页 A3 随机跳转/缩放/缩略图滚动后的页面 200 |
| `portable-v1.0.1.png` | V1.0.1 便携包内 exe 启动 500 页样本 |

保存失败的只读/占用用例没有单独截图；SHA256 与恢复文件大小记录在 `TEST-REPORT-V1.0.1.md`。
