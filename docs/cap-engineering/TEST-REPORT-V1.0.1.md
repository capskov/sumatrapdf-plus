# 测试报告 V1.0.1（2026-12-02）

本报告只记录本轮在 `cap-engineering` 新 HEAD 上的实际 Windows 编译与运行结果。V1.0 旧报告仅对应 `73dc474af`，不能证明本轮补丁。

## 1. 代码与构建基线

| 项目 | 结果 |
|---|---|
| 分支 | `cap-engineering` |
| 接手提交 | `253c717c4`（GPT 27 个审核修复提交之后） |
| 本轮源码提交 | `200f408cc` |
| 文档/证据提交 | `5eb4a675c` |
| 发布标签/Release | `v1.0.1-engineering`（预发布）<https://github.com/capskov/sumatrapdf-plus/releases/tag/v1.0.1-engineering> |
| Debug | `bun ./cmd/build.ts` 通过，0 警告 / 0 错误；`out/dbg64/SumatraPDF-Plus.exe`，55,177,216 字节 |
| Release | `bun cmd/build-release.ts` 通过，1 个 `LNK4199` 延迟加载警告 / 0 错误；`out/rel64/SumatraPDF-Plus.exe`，32,157,696 字节 |
| 构建环境 | VS2022 14.41、Windows SDK 10.0.22621、Bun 1.4.5、Windows x64 |
| 测试机 | Intel Core i7-8750H，6 核 12 线程；Windows 11；显示缩放 100% |

Release exe SHA256：

```text
912E1A921B9C3A7DA5209C6D44A734151C4875EB4D242E36086538CB98985D65
```

便携包：`dist/SumatraPDF-Plus-Engineering-V1.0.1-x64.zip`，39,149,915 字节，SHA256 `F971FE28786D7381967EC69433013CAC2F1303CBF8474F6BB68F3C7CA5324CE2`；已上传到上述 Release，GitHub 返回的资产 digest 与该值一致。

构建注意：构建前需把 `C:\Users\cg524\.cargo\bin` 加入 PATH；Debug 链接前需结束仍在运行的 `SumatraPDF-Plus`，否则 `LNK1168`。本机未安装 `clang-format`，无法执行自动格式检查；修改按项目现有风格手工保持。

## 2. 本轮源码修复

| 修复 | 位置 | 实际结果 |
|---|---|---|
| 取消关闭保存提示后窗口恢复 | `SumatraPDF.cpp` `CloseWindow` | 最后一个窗口不再隐藏成僵尸；取消后可见、可操作 |
| 回滚成功不误标脏 | `EngineMupdf.cpp` `RefreshPageContentAfterEdit(..., markDirty)` | 提交前失败并回滚后，保存命令不写原文件，SHA 不变 |
| 回滚失败 recovery-required | `EngineMupdf.cpp/.h`、`EngineAll.h`、`PageEdit.cpp` | 保存原文件被拒绝，提示另存新文件；另存路径仍允许 |
| Debug 故障注入 | `EngineMupdf.cpp` `PageEditFault`、`PageEdit.cpp` 延迟 | 仅 Debug；Release 不编译 |
| 渲染排空超时测试钩子 | `RenderCache.cpp` | Debug 注入后页面事务在结构修改前中止 |
| 非当前标签失败不再静默 | `PageEdit.cpp` `PageEditReportFailure` | 失败提示统一；非当前标签分支也报告 |
| 渲染耗时诊断 | `RenderCache.cpp` `SUMATRA_TEST_LOG_RENDER` | `-log` 可记录每次页面渲染耗时，默认关闭 |

## 3. P0 正常路径

| 用例 | 操作 | 结果 |
|---|---|---|
| 插入指定来源页 | 6 页目标末尾插入 5 页来源的第 2、4 页 | 8 页；第 7 页 `SOURCE-P2`、第 8 页 `SOURCE-P4`；TOC 仍 6 条；保存后磁盘 8 页 |
| 插入撤销/重做 | 插入后撤销、重做 | 6→8 页往返；保存后结构正确 |
| 替换指定来源页 | 目标 2–4 替换为来源 2–4 | 6 页；第 2/3/4 页 `SOURCE-P2/P3/P4`；尺寸 595×842、旋转 0；保存后磁盘一致 |
| 替换撤销/重做 | 撤销、重做、保存 | 页面内容随历史正确恢复；保存结构正确 |
| 删除 | 第 2 页确认删除 | 6→5 页；TOC 重映射；保存结构正确 |
| 永久旋转 | 第 2 页右旋 | `/Rotate=90`，宽高互换；保存后一致 |
| 插入空白页 | 当前页前插入 | 页数 +1，空白页可显示；保存后一致 |
| 数字签名提示 | 签名 PDF 旋转第 2 页 | 弹出“数字签名 PDF”；选“否”后 SHA 完全不变 |
| 只读文件保存 | 只读副本旋转后保存，取消 | “保存”TaskDialog 含重试/另存为/取消；原文件 SHA 不变；恢复文件 13,644 字节保留 |
| 文件占用保存 | 占住文件后插入空白页并保存 | 原文件 SHA 不变；释放句柄后“重试”成功，7 页、第 2 页空白 |

## 4. P0 异常注入与数据安全

故障注入变量：`SUMATRA_TEST_PAGEEDIT_FAIL`；可用注入点见 `GPT-AUDIT-AND-FIXES.md` 和本轮提交。所有结果均使用测试副本，保存前后比较 SHA256。

| 注入点 | 预期 | 实测 |
|---|---|---|
| `replace_before_commit` | 提交前失败并完整回滚 | 仍 6 页、第 2 页 `TARGET-P2`、无脏标记；`cmd 272` 不写文件，SHA 保持 |
| `replace_after_commit,rollback_fail` | 提交后失败、回滚失败，进入 recovery-required | UI 提示回滚失败；保存原文件被拒绝；SHA 不变；页面缓存可能仍显示旧内容，禁止覆盖是正确策略 |
| `replace_before_commit,rollback_fail` | 事务已放弃但显式 inverse 回滚失败 | 仍置 recovery-required；保存原文件被拒；SHA 不变 |
| `apply_after_commit,rollback_fail`（撤销） | 撤销提交后失败、回滚失败 | 页面仍为重做态 `SOURCE-P2`；保存原文件被拒；SHA 不变 |
| `edit_before_commit`（删除） | 页序提交前失败 | 仍 6 页；保存不写文件；SHA 不变 |
| `rotate_before_commit` | 旋转提交前失败 | 仍 6 页、旋转 0；保存不写文件；SHA 不变 |
| `blank_before_commit` | 插入空白页提交前失败 | 仍 6 页；保存不写文件；20 轮关闭循环中均未产生脏文件 |
| `edit_after_first_graft` | 插入第一页 graft 后失败 | 仍 6 页、无脏标记；保存不写文件；SHA 不变 |
| `SUMATRA_TEST_RENDER_WAIT_TIMEOUT=1` | 渲染排空超时，worker 不进入结构编辑 | 弹出“页面”失败提示；页面不变；保存不写文件；SHA 不变 |
| 非零 MediaBox 原点来源 | 坐标变换不一致 | 替换被拒绝，弹出“页面”错误；目标 SHA 不变（`p0-offset.pdf`：MediaBox 10,20,605,862） |
| 剪贴板被占用 | 剪切先复制后删除 | 未出现删除确认，仍 2/6；SHA 不变；对照剪贴板可用时正常删除并重映射 TOC |

Post-commit 与 rollback-fail 场景下，UI 缓存可能仍显示旧页面；本轮没有伪造“已恢复”。产品策略是拒绝覆盖原文件并提示另存新文件后重新检查，这是当前可接受的安全边界。

## 5. 生命周期与并发

| 用例 | 方法 | 结果 |
|---|---|---|
| 编辑中关闭窗口 | Debug 注入 3 秒延迟，插入空白页后发 `WM_CLOSE` | `CanCloseWindow`/`CloseWindow` 拒绝关闭；窗口保持可见；任务完成后可正常关闭 |
| 取消关闭保存提示 | 有未保存修改时关闭，选“取消” | 窗口恢复可见、可操作；不是隐藏僵尸 |
| 20 轮关闭压力 | 每轮新建隔离 appdata，启动 → 插入空白页（提交前失败注入）→ 300ms 内 `WM_CLOSE` → 等任务结束 → 关闭 | 20/20 通过；无崩溃、无残留进程、无脏文件 |
| 编辑中切标签 | 延迟插入后 `CmdPrevTab` | 页面编辑保护会拦截切换；本轮未构造出“非当前标签编辑”的用户路径。非当前标签失败报告分支已静态修复，但缺少真实路径证据 |
| 渲染超时 | 故障注入 | 中止于结构修改前；见第 4 节 |

## 6. 性能（Release，隔离 appdata，仅一个 PDF）

样本：`testdata/cap-engineering/perf-500p.pdf`，500 页 A3，唯一文字 `PERF-500 SHEET 001..500`；默认单页/原稿色/缩略图侧栏。

| 指标 | 结果 |
|---|---|
| 冷启动到首屏完整渲染 | 4,204 / 4,373 / 4,286 ms（3 次） |
| 翻页 20 次 + 随机跳转 8 次 + 缩放 3 进 3 出 + 缩略图滚轮 5 次 | 页面渲染 P50 4.15 ms，P95 9.71 ms，最大 12.18 ms（64 个页面渲染样本） |
| 500 页保存（第 1 页旋转后完整重写） | 1,689 ms；2,493,636 字节；磁盘第 1 页 842×595 rot 90 |
| 打开后稳态内存 | 80.4 MB WS / 31.1 MB private |
| 交互后内存 | 90.5 MB WS / 38.9 MB private |
| 连续 32 次页面旋转 | 86.0→102.6 MB WS（+16.5），37.7→55.6 MB private（+17.9） |
| 连续 64 次页面旋转 | 117.1 MB WS / 71.5 MB private（相对 32 次约再 +14.5/+15.9） |
| 保存/重载后 | 内存回落；32 次编辑后保存为 97.3 MB WS / 51.5 MB private |

结论：500 页首屏约 4.2–4.4 秒，单页渲染 P95 <10 ms，500 页保存约 1.7 秒。连续编辑内存随次数近似线性增长，保存/重载后回落；尚未确认是 MuPDF store 延迟回收还是缓存，不能宣称“内存完全稳定”。本轮没有测峰值内存。

## 7. GUI

| 用例 | 结果 |
|---|---|
| 深色主题 `Dark-Dracula` | 深色标题栏/工具栏/侧栏生效；PDF 仍按原稿白底显示 |
| 797×1032 窄窗口 | 工具栏中文短标签与溢出可用；缩略图/页面区无重叠 |
| 会话恢复 | 关闭后同一 appdata 重启，恢复 `p0-target.pdf`、第 1 页、缩略图侧栏 |
| DPI | 本机显示为 96 DPI；`CustomScreenDPI=120/144/192` 只影响页面初始比例，未产生工具栏/侧栏布局变化。125/150/200% 的真实 GUI 矩阵尚未在本机完成 |

证据见 `evidence-v1.0.1/`。

## 8. 仍未完成

- AI、自动目录、朗读、翻译、词典、漫画专用模式和智能文档颜色转换的**源码/资源/依赖物理删除尚未完成**；当前只确认入口关闭和默认关闭。没有用“删入口”冒充“删模块”。
- 磁盘满、目录 ACL、跨卷/网络盘、另存为覆盖已存在文件失败未测。
- 加密 PDF、外部文件更新、活动批注窗/自由文字/OCR pending/未保存文字未测。
- UserUnit、继承 Resources、字体/图案/透明组、表单/可选内容替换未系统测。
- 编辑中切换标签的真实路径未成立；非当前标签失败提示代码已修但缺运行证据。
- 500 页翻页/跳转/缩放的 UI 端到端 P95 只从渲染日志推导，未单独记录输入到画面完成的 wall time。
- 连续编辑内存增长未定位；保存/重载会回落，但长编辑会话仍需观察。
- `clang-format` 未安装，未执行自动格式检查。
- 保存后页面编辑历史随重新加载清空，保存后立即撤销不可用；属于当前保存实现行为，未作为缺陷修复。

## 9. 便携包

| 项目 | 值 |
|---|---|
| 目录 | `dist/SumatraPDF-Plus-Engineering-V1.0.1-x64/` |
| zip | `dist/SumatraPDF-Plus-Engineering-V1.0.1-x64.zip`，39,149,915 字节 |
| SHA256 | `F971FE28786D7381967EC69433013CAC2F1303CBF8474F6BB68F3C7CA5324CE2` |
| 启动实测 | 从包内 exe 启动 500 页 A3，窗口、缩略图、页码正常 |

该 zip 是本轮安全修复的候选便携版；在模块物理删除和剩余环境测试完成前，不应宣称是“全部验收完成版”。
