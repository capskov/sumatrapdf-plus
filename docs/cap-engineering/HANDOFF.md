# Codex 开发交接｜SumatraPDF Plus 工程定制 V1.0

更新日期：2026-12-02。此文件是接手入口，与 [DEVELOPMENT.md](DEVELOPMENT.md)（已批准需求、验收规范）及 [ui-reference.svg](ui-reference.svg)（已批准 GUI 概念设计）配套使用。用户已确认方案，不再重新讨论设计方向。

**实施时必须同时阅读 [IMPLEMENTATION-GUIDE.md](IMPLEMENTATION-GUIDE.md)**：具体源码入口、GUI 实现、页面事务与撤销、线程安全、性能路径及构建测试方法。

## 1. 仓库、基线及真实状态

- 工作仓库：capskov/sumatrapdf-plus，工作分支：cap-engineering。
- main 基线及当前共同祖先：875cc81d585bdc152bd522ccba074b41c72e4915。
- 本轮交接前最新已知提交：c659f924d671a7f4dd1a8e10450b590974f8ab53。
- GitHub compare 验证：交接前相对 main ahead 16、behind 0；11 个源码/配置文件、2 个文档变更。后续以实际分支 HEAD 为准。
- 已有实际源码修改，不是空项目，也不需要另建仓库、再 Fork 或重新设计 GUI。所有已知修改已进入该分支。
- 2026-12-02 本轮已在 Windows 本机完成首次真实构建：VS2022 v143 + Windows SDK 10.0.22621 + Bun + Rust（清华镜像）。`bun ./cmd/build.ts` 通过，产物 `out\dbg64\SumatraPDF-Plus.exe`。尚未执行完整回归、性能基准或 Release 打包；以下“已实现”均以源码与冒烟启动为准，不代表全部场景通过。
- GitHub Issues 当前禁用（创建返回 410），因此开发任务、状态和交接以仓库 Markdown 为准；不要误报 Issue 已发布。

## 1.1 本轮实际进展（2026-12-02）

已实现并通过编译/启动冒烟：

- 构建兼容：`cmd/build.ts` 从只探测 VS2026 改为 `detectVisualStudio()`（优先 VS2022，其次 VS2026），适配 v143 工程。
- 页面编辑引擎（`src/EngineMupdf.cpp/.h`）：新增原地替换页内容（`EngineMupdfReplacePages`）、永久旋转（`EngineMupdfRotatePages`）、插入空白页（`EngineMupdfInsertBlankPages`）、外部 PDF 页数读取；统一 undo/redo 历史，页序与页面内容快照共用一个 32 条上限的事务栈，新编辑清空 redo。
- 替换语义：等页数、目标/来源有效尺寸差 >2pt 或归一化 `/Rotate` 不同即拒绝；按 Contents/Resources/MediaBox/CropBox/Rotate/Group/UserUnit 等键 graft，保留目标 `/Parent` 与 `/Annots`，不做栅格化。
- 共享控制器（`src/PageEdit.cpp/.h`）：异步 `PageEditJob` 统一删除/撤销/重做/旋转/插入/复制/剪切/替换入口；完成回调统一刷新渲染缓存、页面结构、目录、页码、工具栏、缩略图并重绘；启动前暂停渲染、取消查找/渲染并禁用窗口。
- 命令与入口：新增 `CmdUndoPageEdit`、`CmdRedoPageEdit`、`CmdPdfInsertPages`、`CmdPdfReplacePages`、`CmdPdfRotatePagesLeft/Right`、`CmdPdfInsertBlankPage`；阅读右键与缩略图右键已接入；Ctrl+Z / Ctrl+Y / Ctrl+Shift+Z。
- 工具栏：9 个“图标 + 中文短标签”按钮（打开/保存/撤销/重做/删除/提取/插入/替换/旋转），修复 Win32 工具栏 `BTNS_SHOWTEXT` 必须使用字符串池索引的问题；自绘文本；窄窗口溢出优先级调整为优先保留撤销/重做/删除/提取/旋转，插入/替换先进入溢出菜单。
- GUI 冒烟：默认缩略图侧栏、蓝色选中、灰蓝主题、宽/窄窗口工具栏均已截图验证（本地 `build-logs/`，不提交）。
- 合成测试数据：`tests/gen_pageedit_testdata.py` 生成 6 页 base（含书签/内部链接/横纵页/矢量线/可搜索文字）、3 页 source、3 页尺寸不匹配样本及 300 页 CAD 风格性能样本。

尚未完成（继续按 HANDOFF 顺序推进）：替换/撤销/重做的真实交互回归；两套删除/提取路径（PdfTools 文件输出与内存事务）统一；模块精简；OCR 自动路径彻底关闭；缓存/线程实测；Release 便携包、性能对比报告。

## 2. 已提交改动清单

| 文件 | 已改内容 | 验证或剩余工作 |
| --- | --- | --- |
| src/Theme.cpp | Light-White 灰蓝配色；侧栏 #F8F9FB、分隔线 #D7DCE3、选中 #DBEAFE、强调色 #245BA6 | 校验所有原生控件、菜单、深色主题、用户自定义背景 |
| src/Toolbar.cpp | 保存、删除、提取、页面调整、缩略图、手动 OCR；移除智能文档色彩/自动 OCR/朗读内置按钮；新增 9 个“图标+中文短标签”按钮与自绘文本；溢出优先级按页面工具优先 | 已在 800/1100/1500/1900px 与 100% DPI 截屏检查，125/150/200% DPI 与深色主题待测 |
| src/SvgIcons.h / .cpp | 增加 PageExtract 枚举与匹配 SVG 图标（末尾追加） | 确认枚举和图标数组一一对应、DPI 下清晰 |
| src/SidebarThumbs.cpp | 缩略图选中背景与边框 | 保留原有多选、拖动、页面操作，核实背景绘制和缓存，不重写成熟逻辑 |
| src/SumatraPDF.cpp | DefaultSidebarForLoadedTab 中 PDF 优先缩略图，不再在该路径为决定侧栏读取目录 | 核查 LoadTabSidebarView / ResolveRestoredSidebarVisibility / 会话恢复 / 手动关闭的交互，避免覆盖明确的历史选择 |
| src/Menu.cpp | 阅读画面右键增加删除、提取；直接传入鼠标所在页；调用前检查当前 tab/model | 完善中文翻译、空白区域命中、加密/不可编辑、右键连续模式；其余页面操作未接入 |
| src/PdfTools.h / .cpp | 删除/提取对话框新增可选 initialPage 参数；默认预填右键所在页 | 原有 PdfTools 删除/提取走文件输出/pdfclean 流程，不是已经统一的内存事务；验证与缩略图编辑的一致性 |
| cmd/gen-settings.ts / src/Settings.h | 默认 SidebarView=thumbnails、DefaultDisplayMode=single page、Theme/LastLightTheme=Light-White、DocumentColorMode=original、AutoOcrScanPages=false；源生成器和生成头同步 | 运行生成流程核对无漂移；已有用户配置仍可能覆盖默认值，自动 OCR 旧状态和颜色转换逻辑并未彻底删除 |

主要提交：
- a7dfcf3c3b4cae51a4ee2aa2f3d6c2a454e13c1e：主题
- 32477a3f9abf3ab4da62caaf20bcabfdb68cc2f5：默认 PDF 侧栏
- 4b14e7a4155f1813731f8841ff11aa78c4b9996f / 5fb565c198acda3bc57040fbdb280ded066c866c：默认设置和生成器
- 512c83628161d8a25acc147f75919bc3785f8d43 / 7e7cad2c66c58d2523939cd6222fddb2c4032c7c：图标
- b134c0fb34dc4a563d09a34adc720cf919630f14 / 02d6ea637286cc1ec3451e6a2f2ea9874d2ec055：工具栏、缩略图选中
- 0480b1cb0c2a7eef07ed4516a54e15661fe5dd1d / 8e9805110085d69c2b715027c12e42ef9185dd5f / 0aa5f039d54e297253b0568a724088deb374f6ce：右键所在页预填
- 26efcb17b03df5c6ade4babc9c335587fe46050c：工具栏页面调整
- c659f924d671a7f4dd1a8e10450b590974f8ab53：更新规范状态

## 3. 接手执行顺序（不要再次从需求讨论开始）

### A. 首次构建与真实基准
- [ ] 在当前工作区直接检出/更新 cap-engineering，不重新创建仓库；如已有用户改动先保留，勿 reset --hard、force push。阅读根目录 agents.md，按现有 Bun/VS C++ 生成、格式化、构建和测试流程。先构建原始 Plus 基线及当前分支，确认差异和编译错误；官方原版另做对照，不回退定制提交。
- [ ] 检查实际 GUI 截图，对照 SVG，修正已有实现的编译与交互问题，建立冷/热打开、首屏、随机翻页、缩略图、缩放、内存与空闲 CPU 的真实基准。

### B. 完成 GUI（优先）
- [ ] 继续 Theme.cpp / Toolbar.cpp / SidebarThumbs.cpp 等现有代码。整体接近参考图：紧凑工具栏、统一线性图标、必要中文标签、合理间距、浅灰蓝界面；保留深色 GUI，不能重着色 PDF。完整保留打印、搜索、批注、签名、测量、书签；不需要机械照搬 SVG，也不要引入新 GUI 框架。
- [ ] PDF 工具栏突出保存、撤销、重做、删除、提取、插入、替换、永久旋转；页码、缩放稳定；窄窗口按优先级溢出。验证 100/125/150/200% DPI、浅/深色、单/多标签、未打开文件、只读文件。
- [ ] 新文件默认缩略图优先，手动切换/关闭后记住；恢复同一文件、会话、切换标签、打开有/无书签 PDF 都要测试。默认适合整页时滚轮翻页，放大后正常平移滚动，不意外跳页；不要牺牲原版阅读交互。
- [ ] 阅读画面及缩略图右键直接暴露常用页面操作；中文命令清楚，操作当前点击页或明确多选，不误删其他页。

### C. 页面管理：统一已有底层能力，再补缺项
- [ ] 先检查 src/SidebarThumbs.cpp 的 ThumbPageAction、ThumbStartAction、ThumbEditJob、ThumbEditWorker、ThumbEditFinished、ThumbContextMenu；上游已有 EngineMupdfUndoPageOrder、插入、剪贴板、移动、删除、提取等流程。不要另造第二个页面编辑系统。
- [ ] 当前 PdfTools.cpp 的 ShowPdfPageRangeDialog / PdfDeletePageDoIt 仍是原有文件输出/pdfclean 路径；与缩略图的内存事务、保存及撤销语义不完全相同。检查并统一主界面/工具栏/缩略图调用，不造成错误覆盖或保存遗漏。
- [ ] 一键替换：来源 PDF、目标和来源页范围、预览、默认等页数，校验页尺寸及资源，尽量保留目标页身份、书签链接、批注等；不栅格化、不做不可逆的先删后插。一个原子事务，一次撤销；无法保留的对象明确提示。
- [ ] 补齐插入/提取/复制粘贴/永久旋转/撤销重做/空白页和范围拆分的必要入口或实现；先查上游已有代码。视图临时旋转与永久修改明确区分。编辑后刷新缓存、页码和目录，保持阅读位置；保证原文件安全、另存为和未保存提示。
- [ ] 数字签名文件编辑前说明签名可能失效，保留签名/批注功能不等于保留原签名的密码学有效性。检查加密、只读、表单、链接、资源共享、文件占用和失败回滚。

### D. 模块精简与性能
- [ ] 按 DEVELOPMENT.md 已确认清单逐项做，保留所有公共依赖和有价值的性能优化。不是仅隐藏菜单。
- [ ] 智能文档颜色：原稿色默认已设置，但旧设置和运行时颜色分析仍存在。审查 PdfDarkMode*、RenderCache.cpp、EngineMupdf.cpp、Theme.cpp，彻底绕开普通 PDF 阅读中的额外分析、display list、重着色和专用缓存；保留渲染/批注/按需工程增强。
- [ ] OCR：默认 false 已改，但 SumatraPDF.cpp 仍恢复 fs->autoOcrOn 且有 EnableAutoOcrIfTextlessScanPdf/OcrScheduleForPage 等调用。彻底取消打开、翻页、历史恢复的自动路径，保留手动 OCR 当前页/区域/全文/可搜索 PDF，模型按需加载，解除自动目录和自动覆盖保存耦合。
- [ ] 去掉 AI 聊天/智能体、自动目录、朗读、离线词典翻译、漫画专用模式及独有依赖；保留 EPUB/MOBI/Word/PPT/Markdown 按需读取和必要共享资源。
- [ ] 检查 MuPDF 1 GiB store budget、析构后台等待、缩略图与渲染锁、可见页优先/过时任务取消；按实测选择缓存预算，不凭代码行数断言提速。保留上游现有有效优化。
- [ ] 保护 Windows 下载文件安全标记与用户数据，禁止自动发送 PDF 内容；具体范围见 DEVELOPMENT.md。

### E. 测试、打包、提交
- [ ] 实际完成 Windows x64 编译与回归；工程图纸 200–500 页、复杂矢量图、扫描件、混合纸张尺寸、多标签；使用副本或合成样本，不把用户私人图纸和路径提交到公开仓库。
- [ ] 三版本同条件对比：官方/Plus 原版/定制版。重复记录中位数及足够样本的 P95，发现实质性退化先定位修复；无实际数据明确标未测。
- [ ] 分阶段小提交并推送 cap-engineering，不改 main；持续更新交接任务状态、提交 SHA、实际测试、截图与阻塞原因。完成后交付 Windows x64 便携程序、必要资源及可选 OCR 包，遵守 GPL 和第三方许可证。
- [ ] 未完成的 V2（原始文字、矢量线条/对象编辑）不纳入本次强制任务。

## 4. 开源署名与决策边界

保持 SumatraPDF Plus 名称，不另起品牌。保留原始上游和 Plus 作者的署名、历史、许可证；借鉴其他项目注明来源。权限允许才给实际借鉴项目加 Star，未执行不宣称执行。已经确认的界面风格和功能范围不用再询问；重大需求冲突、不可逆操作或真实环境卡点才反馈。不要用计划、未运行的测试或 mock 截图代替实际交付。

## 5. 状态维护

本文件是交接时的真实快照，不是永久冻结的实现细节。接手者根据实际 HEAD 核查并更新勾选项；需求以 DEVELOPMENT.md 为准，界面以 ui-reference.svg 为参考。后续已通过测试的任务标注测试证据，未完成项注明原因。
