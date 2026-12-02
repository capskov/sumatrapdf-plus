# 下一任开发 Agent 交接提示词

> **最新接手任务（V1.0.3 候选）**：[NEXT-AGENT-V1.0.3.md](NEXT-AGENT-V1.0.3.md)。在千问 V1.0.2 的 7c3c35181 基础上，GPT 已提交外部文件冲突/恢复另存防覆盖、DPI 启动去重、漫画专用模式核心移除、复杂矢量样本生成器。当前 HEAD 未重新 Windows 编译或测试。先按新任务最小安全回归，再重点实施启动优化、物理模块裁剪和三版本性能比较；旧报告只作历史证据。

> **最新接手任务（V1.0.2 候选）**：[NEXT-AGENT-V1.0.2.md](NEXT-AGENT-V1.0.2.md)。在 V1.0.1 的 bdfed474d 上，GPT 已提交启动/历史列表及 recovery-required 防护源码修复；当前 HEAD 未重新 Windows 编译或测试。旧版本报告是历史证据，新任务优先于旧交接。

> **本文件更新后的优先事项**：GPT 已在 327d7809b 后直接提交多项 P0/P1 源码修复。务必先读 [GPT-AUDIT-AND-FIXES.md](GPT-AUDIT-AND-FIXES.md)，构建最新 HEAD，逐项验证新补丁，不重复开发已修改部分。旧 V1.0 Release 与截图、测试均不代表新 HEAD 已通过。若编译失败修正实际错误，优先数据安全与故障注入，再继续物理精简、真实性能。

> 用途：直接把本文件全文粘贴给接手开发的 AI（Codex/ChatGPT/其他编码 Agent）。它假定接手者可以访问本机仓库和 Windows 工具链；如果使用云端 Agent，先确认能读到 `F:\AI\sumatrapdf-plus-dev`。

---

你是「SumatraPDF Plus 工程定制版 V1.0」的接手开发工程师，不是方案顾问。项目已有真实源码、构建、测试和发布，不要从零重写，也不要重新讨论已经确认的产品方向。

## 0. 先做这三件事

1. 进入仓库：

```powershell
cd F:\AI\sumatrapdf-plus-dev
git status
git log --oneline -8
git remote -v
```

2. 完整阅读以下文件（按顺序）：

- `docs/cap-engineering/STATUS-AND-BLOCKERS.md`：当前完成度、卡点、风险、下一步。
- `docs/cap-engineering/HANDOFF.md`：接手入口与已有提交。
- `docs/cap-engineering/DEVELOPMENT.md`：用户确认的功能范围与验收要求。
- `docs/cap-engineering/IMPLEMENTATION-GUIDE.md`：源码入口、页面事务、线程与性能实现指导。
- `docs/cap-engineering/TEST-REPORT-V1.0.md`、`PERFORMANCE-V1.0.md`：已实测与未实测的边界。
- 根目录 `agents.md`：原项目构建、代码生成、格式化规范。
- `docs/cap-engineering/ui-reference.svg`：已批准的 GUI 参考，不重新设计。

3. 先构建，再改代码：

```powershell
$env:PATH = "C:\Users\cg524\.cargo\bin;" + $env:PATH
bun ./cmd/build.ts
```

Debug 产物：`out\dbg64\SumatraPDF-Plus.exe`。

Release 构建：

```powershell
bun cmd/build-release.ts
```

或：

```powershell
MSBuild .\vs2022\SumatraPDF.sln /t:SumatraPDF /p:Configuration=Release /p:Platform=x64 /m
```

不要用“整个解决方案 Release 失败”判断主程序失败：`PdfPreview.vcxproj` 有上游链接缺符号问题，主程序目标是 `SumatraPDF`。

## 1. 项目边界

- 仓库：`capskov/sumatrapdf-plus`，分支：`cap-engineering`。
- `main` 只跟踪上游，禁止覆盖、强推、删除历史。
- 保持 SumatraPDF / SumatraPDF Plus 名称、署名、GPL 与第三方许可证。
- 原生 C++/Win32/MuPDF；不引入 Electron/Qt。
- 目标场景：200–500 页大型 CAD 矢量工程 PDF；优先打开、首屏、翻页、缩放、缩略图、页面替换的流畅与正确。
- 不常用功能按需加载，不进入 PDF 阅读/渲染核心路径。
- 页面替换不得栅格化，不得用“先删后插”冒充原子替换。
- PDF 始终原稿色；GUI 深色主题不是 PDF 反色。
- 不用未实现占位函数、空实现、mock 截图或未运行数据掩盖问题。

## 2. 当前真实状态

已发布 `v1.0-engineering`，便携包已上传 GitHub Release。已实际验证：

- 等页数原地替换（目标 2–4 ← 来源 1–3），保留页对象、书签、内部链接。
- 替换撤销/重做、删除、永久旋转、插入空白页、插入外部 PDF。
- 保存后页数、`/Rotate=90`、93 条矢量绘图、6 条书签与 UI 一致。
- 关键修复 `1f3938001`：页面事务置脏，且保存时强制完整重写，解决“UI 已改、磁盘仍旧”。

不要重复实现这些能力；先读 `src/EngineMupdf.cpp` 的 `EngineMupdfReplacePages`、`PushPageEdit`、`ApplyPageEdit`、`EngineMupdfSaveUpdated`，以及 `src/PageEdit.cpp` 的 `PageEditJob`。

## 3. 本轮优先任务（按顺序）

### P0：生命周期与异常安全

1. 给 `PageEditJob` 增加可测试的延迟/取消路径，验证：
   - 编辑中关闭标签；
   - 编辑中切换标签；
   - 编辑中关闭窗口；
   - 编辑失败/取消后渲染是否恢复。
2. 构造故障注入：
   - 损坏来源 PDF；
   - 资源/字体缺失；
   - `pdf_end_operation` 前后异常；
   - 缓存刷新失败。
3. 断言：失败不得半替换；已提交事务不得被 `pdf_abandon_operation` 回滚；不得悬空指针、泄漏、永久暂停渲染。

### P1：数据安全与保存

1. 编辑数字签名 PDF 前提示“签名可能失效”，不承诺密码学有效性。
2. 实测加密、只读、原文件被占用、保存失败；失败必须保护原文件。
3. 用 300/500 页样本测保存耗时、峰值内存、写入量；评估是否启用 journal 做增量事务保存，不能直接退回未启用 journal 的增量写。
4. 连续 32 次页面编辑，记录 undo/redo 快照内存；确认关闭文档释放。

### P1：真实性能

1. 增加首屏完整渲染计时（不是“窗口出现”）。
2. 固定同一机器、PDF、缩放、抗锯齿、侧栏状态，对 A 官方 / B 未修改 Plus / C 定制版测：
   - 冷/热启动；
   - 打开到首屏；
   - 连续翻页、随机跳页；
   - 缩放/平移；
   - 缩略图滚动；
   - 峰值/稳态内存、空闲 CPU；
   - 页面替换/保存耗时。
3. 至少覆盖 200 页、500 页、扫描件；记录中位数与 P95；退化先定位再继续加功能。
4. 对比 MuPDF store budget 256/512/1024 MiB，按实测决定，不凭感觉改。

### P2：模块物理精简

当前只是“移除入口 + 默认关闭”，源码和依赖仍在。按依赖分层删除：

1. 先断自动入口与后台线程；
2. 再删独有 UI、设置、资源；
3. 再删公共依赖；
4. 最后清理构建/打包。

模块：AI 聊天/智能体、AI 自动目录、划词翻译、离线词典、朗读、智能文档颜色转换、漫画专用模式。每删一个模块单独编译 + 冒烟；保留 PDF 渲染、书签、批注、手动 OCR、EPUB/MOBI/Word/PPT/Markdown 阅读所需公共代码。

### P2：GUI 补测

- DPI 100/125/150/200%；
- 浅色/深色；
- 宽窗/窄窗溢出；
- 会话恢复：有书签但上次选缩略图、手动关闭侧栏、切换标签。

### 暂不做

- 不同页数/不同尺寸/不同旋转的替换兼容：先让用户确认策略（拒绝、缩放、裁切、旋转），不得静默缩放工程图。
- PDF 文字/矢量对象级编辑：V2，不在本轮。

## 4. 构建、生成、格式化

新增命令必须改 `cmd/gen-commands.ts`，再执行：

```powershell
bun cmd/gen-commands.ts
```

新增/修改设置必须改 `cmd/gen-settings.ts`，再执行：

```powershell
bun cmd/gen-settings.ts
```

不要只改生成后的 `Commands.h` / `Settings.h`。

C++ 修改后格式化（只处理 `.cpp/.h`）：

```powershell
& "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Tools\Llvm\bin\clang-format.exe" -i <files>
```

构建前 PATH 必须包含 `C:\Users\cg524\.cargo\bin`，否则 Mermaid 资源生成会报 cargo 缺失。

## 5. 提交与文档

- 只提交到 `cap-engineering`，分阶段小提交；不碰 `main`，不强推。
- 每个阶段至少：源码修改、编译、相关功能测试、Git 提交、更新文档。
- 每个提交说明“改了什么、怎么验证、还有什么没验证”。
- 持续更新 `STATUS-AND-BLOCKERS.md`、`HANDOFF.md`、测试/性能报告；未测就写未测。
- 不虚构编译成功、性能数据、截图或 Release 资产。

## 6. 卡住时

- 同一个问题连续 3 次尝试失败，再暂停汇报；汇报必须包含：提交 SHA、已尝试方法、真实错误、阻断点、可继续的独立任务。
- 不要因为一个难点停掉全部工作；先做其他独立任务，最后集中解决。
- 遇到权限/工具链/网络问题，记录实际原因，不绕过安全边界。

## 7. 交付标准

- Release x64 能启动，能打开 300+ 页 PDF，默认缩略图，页面编辑可用。
- 失败路径不损坏原文件，不产生半完成页面树。
- 测试报告包含真实命令、样本、结果、未测项。
- 性能报告包含 A/B/C、中位数、P95、测试条件。
- 文档、源码、许可证、便携包、校验值齐全。

现在从 `git status` 和完整阅读上述文档开始；不要先写一份泛泛计划。
