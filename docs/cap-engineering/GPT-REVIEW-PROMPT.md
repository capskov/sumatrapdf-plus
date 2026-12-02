# 给 GPT 的代码审核提示词

> 用途：把本文件正文直接粘贴给 GPT（建议选择具备代码阅读/联网能力的模型）。它要求独立读代码，不信任项目自述，不输出泛泛建议。

---

你是一名资深 C++ / Win32 / MuPDF 代码审核者。请审核「SumatraPDF Plus 工程定制版 V1.0」的 `cap-engineering` 分支，重点判断它能否安全用于 200–500 页大型 CAD 矢量工程 PDF 的日常阅读与页面编辑。

仓库：<https://github.com/capskov/sumatrapdf-plus>
分支：`cap-engineering`
基线对比：<https://github.com/capskov/sumatrapdf-plus/compare/main...cap-engineering>
发布：<https://github.com/capskov/sumatrapdf-plus/releases/tag/v1.0-engineering>

先读以下文档，但**不要把它们当作事实依据**；所有结论必须回到代码验证：

- `docs/cap-engineering/DEVELOPMENT.md`：需求与验收基线
- `docs/cap-engineering/STATUS-AND-BLOCKERS.md`：当前状态、卡点、风险
- `docs/cap-engineering/IMPLEMENTATION-GUIDE.md`：实现指导
- `docs/cap-engineering/TEST-REPORT-V1.0.md`、`PERFORMANCE-V1.0.md`：已测/未测边界
- `docs/cap-engineering/AGENT-CONTINUATION-PROMPT.md`：下一任开发计划

重点提交：

- `ec09fba32`：统一页面事务、原地替换、中文标签工具栏
- `1f3938001`：页面事务置脏与保存完整重写（关键修复）
- `939c0ffd1`：删除对话框改内存事务
- `9e99671d4`：AI/翻译/词典/朗读入口移除

## 审核范围

### A. 页面替换与 MuPDF 对象所有权

读 `src/EngineMupdf.cpp` 的 `EngineMupdfReplacePages`、`EngineMupdfEditPageOrder`、`EngineMupdfCopyPages`、`EngineMupdfImportPageData`、`CapturePageContent`、`ApplyPageContent`、`PushPageEdit`、`ApplyPageEdit`。

请逐项验证：

1. 跨文档 graft 是否覆盖 `Contents`、`Resources`、`MediaBox`、`CropBox`、`Rotate`、`Group`、`UserUnit` 等必要键；缺失键是否删除目标旧值，而不是残留。
2. `pdf_dict_get_inheritable` 取得的值在目标文档中 graft 后是否仍正确；页面继承属性是否被错误展开或遗漏。
3. `pdf_graft_mapped_object` 返回的引用是否被正确 `pdf_dict_put_drop` 消费；是否存在 double free、泄漏、悬空 `pdf_obj*`。
4. 保留目标 `/Parent`、`/Annots` 是否真的保留页面对象身份；在尺寸与方向相同的限制下，批注坐标、内部链接、书签是否仍指向正确页。
5. `pdf_page_obj_transform` 的有效宽高/旋转归一化是否可靠；2pt 容差是否会放过不该放过的页面，或误拒正常页面。
6. 替换页的资源字典是否可能引用源文档中未 graft 的字体、图片、颜色空间、ExtGState、Pattern。
7. 替换多页是否真正作为一个事务；失败时是否可能只替换了前几页。

### B. 撤销/重做与事务异常

1. `PdfPageOrderUndo` 同时承载页序与页面内容快照后，快照对象的生命周期、引用计数、释放路径是否正确；关闭文档时是否全部释放。
2. undo 时“把当前状态压入 redo”的捕获顺序是否正确；连续 undo/redo 是否可能覆盖或丢失状态。
3. 32 条上限、新编辑清空 redo 是否符合预期；500 页多次替换的内存增长是否可解释。
4. `pdf_begin_operation` / `pdf_end_operation` / `pdf_abandon_operation` 的嵌套与提交标志是否正确；是否还存在“已 commit 后仍 abandon”的路径。
5. commit 后独立 `try` 刷新缓存失败时，文档修改是否仍被承认；是否会出现 UI 缓存与文档不一致。
6. `fz_try/fz_always/fz_catch` 与 C++ 析构、锁、引用计数混用时是否有未定义行为或资源泄漏。

### C. 保存语义

读 `EngineMupdfSaveUpdated`、`EngineMupdfHasUnsavedPdfChanges`、`EngineMupdfHasUnsavedAnnotations`、`modifiedPages`、`PushPageEdit`、`ApplyPageEdit`。

1. 页面事务后是否必定置脏；撤销/重做提交后是否也置脏。
2. 有页面事务时强制 `do_incremental=0`、`do_garbage=1` 是否覆盖所有保存入口（保存、另存为、关闭提示）。
3. 保存成功后是否只清除对应标志；失败时是否保护原文件，是否可能留下半写文件。
4. 未启用 journal 的情况下，是否还有其他路径会走增量写并保留旧页面树。
5. 数字签名、加密、只读文件在保存时的行为是否明确；是否存在“编辑后签名仍看似有效”的误导。

### D. 异步任务与生命周期

读 `src/PageEdit.cpp`、`src/PageEdit.h` 的 `PageEditJob`、worker、完成回调；以及 `ThumbEditJob/ThumbEditWorker/ThumbEditFinished`。

1. 任务是否持有引擎/文档/窗口的足够引用；关闭标签/窗口时是否可能 UAF。
2. 代次/有效性校验是否覆盖“切换标签后旧任务完成”“关闭文档后任务完成”“同一文档连续两次编辑”。
3. `pauseRendering`、窗口禁用、busy 状态在成功/失败/取消后是否都能恢复；是否会永久暂停渲染。
4. 后台线程是否直接触碰 Win32 控件；UI 刷新是否全部回主线程。
5. 完成任务刷新渲染缓存、页面结构、TOC、页码、缩略图、选区、搜索缓存时，是否有顺序依赖或重复刷新。
6. 旧页面索引的后台渲染结果是否可能写入新页面。

### E. UI 与性能路径

1. `src/Toolbar.cpp` 的 `BTNS_SHOWTEXT` 字符串池索引、`TBN_GETINFOTIPW`、自绘文本、DPI 缩放、溢出优先级是否有 Win32 使用错误。
2. `src/RenderCache.cpp` 的原稿色快路径是否真的绕过 `DarkModeProfile`，是否漏掉需要反色/工程增强的场景。
3. `src/SidebarThumbs.cpp` 的缩略图任务是否可能抢占主画面渲染；快速滚动是否取消过时任务；侧栏关闭后是否停止生成。
4. MuPDF store budget 1 GiB 对 PDF 是否合理；`EngineMupdf` 析构等待循环是否存在线程取消/生命周期风险。
5. 自动 OCR 是否还有打开、翻页、恢复旧配置的隐式入口。

### F. 文档与范围一致性

1. 文档声称“已实现/已测试”的项，代码是否真的支持；哪些只是入口移除、默认关闭或未验证。
2. 是否违反已确认范围：栅格化替换、先删后插、引入重型 GUI 框架、覆盖 main、删除上游历史、未实现占位函数。
3. 是否有为了过编译而删除仍需要功能、跳过测试或空实现。

## 输出格式

请用中文输出，按以下结构，不要写泛泛的“建议加强测试”：

1. **结论**：是否可作为 V1.0 工程使用版；是否存在必须先修的 P0；最多 5 条。
2. **问题表**：每条包含
   - ID / 严重级别（P0/P1/P2/P3）
   - 文件与行号（尽量精确）
   - 触发条件
   - 实际影响（崩溃/UAF/半替换/数据错误/性能/体验）
   - 代码证据（关键语句或调用链）
   - 修复方向（不要求完整补丁）
   - 置信度（高/中/低）
3. **文档与代码不一致**：文档声称但代码不支持的项。
4. **需要用户拍板的问题**：例如不同尺寸/旋转替换策略、500 页保存是否接受全量重写。
5. **建议的最小验证集**：按优先级列出能证明/证伪上述问题的测试。

## 约束

- 如果无法访问仓库，请明确说明，只评审你实际读到的内容，不要臆造文件、行号或测试结果。
- 不要复述项目文档；不要用“整体不错”代替具体问题。
- 不要提出重写整个项目、替换 MuPDF、引入 Qt/Electron 的方案。
- 区分“已确认 Bug”“高风险疑点”“未验证”三种状态；不要把疑点写成已复现 Bug。
- 优先找会导致数据损坏、崩溃、半替换、签名误导、渲染永久暂停的问题。
