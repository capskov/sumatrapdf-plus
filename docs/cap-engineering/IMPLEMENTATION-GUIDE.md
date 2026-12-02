# 实现指导书｜DeepSeek / Codex 接手工程定制 V1.0

配合 [HANDOFF.md](HANDOFF.md)、[DEVELOPMENT.md](DEVELOPMENT.md)、[ui-reference.svg](ui-reference.svg) 使用。以下是基于当前源码的实现路线与技术提醒，不是已编译验证的补丁。遇到与当前 HEAD 不一致的函数，以实际源码为准。目标是可用、快速、稳定，不能为了照搬本文而破坏原有功能。

## 0. 工作方式

在现有 cap-engineering 分支继续；读取 git status、git log、git diff main...HEAD，保留未提交用户修改。不重建仓库、不重做 GUI 设计、不强推 main。用户已经明确授权该分支分阶段 commit/push；根目录 agents.md 要求显式授权提交，此处按用户本次授权执行。先取得可编译基线，再小步实施，每阶段编译、最小回归、提交并记录结果；遇到卡点优先完成其他可验证阶段，不把未测标成完成。

仓库是 C++/Win32，使用自有 Vec、ByteSlice、AutoFreeStr 等而非全面引入 STL；MuPDF 位于 mupdf/。agents.md 明确：Visual Studio CLI（cl.exe、msbuild.exe）+ Bun；构建 bun ./cmd/build.ts，默认调试产物 out/dbg64/SumatraPDF-Plus.exe；改 C/C++ 后 clang-format。新增命令在 cmd/gen-commands.ts 末尾 CmdNone 之前添加，运行 bun cmd/gen-commands.ts，更新 docs/md/Commands.md 和 Version-history.md next；改设置用 cmd/gen-settings.ts，运行 bun cmd/gen-settings.ts（生成头/实际生成产物以仓库为准）。不要只手改生成的 Commands.h、Settings.h。Git Bash 用 2>/dev/null，勿用 2>nul。先阅读构建脚本确定 release/x64/test 的真实参数，不猜命令。

## 1. GUI：保留原生控件，完成参考图

- Theme.cpp 已修改 Light-White 基础 palette、选中与分隔线；Settings 默认该主题。ThemeChromeBackgroundColor、ThemeMainWindowBackgroundColor、ThemeSidebarColors、ThemeInspectorSelectedBackgroundColor 是现有颜色入口。通过这些统一配色，避免在各窗口硬编码色值。深色 GUI 独立，PDF 原色独立。
- Toolbar.cpp 的 gToolbarButtons、TbButtonFromButtonInfo、ToolbarUpdateStateForWindow、IsCmdAvailable/Enabled、LayoutToolbarOverflow、ToolbarOverflowPriority、UpdateToolbarButtonsToolTipsForWindow 是重点；保留原生 toolbar 和自绘/现有 SVG 路径。新增图标必须同步 SvgIcons.h 的 TbIcon 枚举与 SvgIcons.cpp 图标数组，现有 PageExtract 已添加。
- 现有工具栏已加保存、删除、提取、调整页、缩略图和手动 OCR，移除三个不需要的内置按钮。不要重复加。补插入/替换/撤销/重做、永久旋转；使用真实命令状态和同一页面编辑入口。优先常用页面工具，窄窗自动折叠低优先级按钮。不要用死按钮假装实现。
- 工具栏短标签和长 tooltip 分开；现有 TbButtonFromButtonInfo 只为 TbIcon::Text 启用 BTNS_SHOWTEXT/BTNS_AUTOSIZE，直接全设可能破坏布局、显示长 tooltip 或截断页码控件。先审查原生 custom draw / TB_SETBUTTONSIZE / mixed buttons / DPI 布局；如需自绘短标签，复用现有图标和文字测量，只在布局变动时重新计算，勿在每次绘制时重复加载 SVG。保持键盘导航、屏幕阅读器/tooltip、焦点及禁用状态。
- SVG 是整体参考，允许合理调整：强调 #245BA6、选中 #DBEAFE、画布 #E6E8EC、侧栏 #F8F9FB、文字 #26313C、分隔线 #D7DCE3。用 DpiScale/现有布局工具，测试 100/125/150/200%、最大化/小窗/多标签/空白首页。保留搜索、打印、批注、签名、测量、书签，不为视觉牺牲功能。
- SidebarThumbs.cpp 已有选中背景改动。LayoutMetrics/ThumbRect/PaintThumbs/DrawThumbPageLabel 负责布局和绘制。若把页码从图内移至图下，必须同步行高、滚动范围、命中区域、拖动插入线及缩略图请求，不可只改绘图坐标。横纵混合图纸按实际比例适配，不拉伸。先做稳定的近似风格，再迭代实际截图。
- 默认缩略图逻辑已改 SumatraPDF.cpp DefaultSidebarForLoadedTab 及设置；验证 DefaultShowTocForPath、LoadTabSidebarView、ResolveRestoredSidebarVisibility、RememberTabSidebarView、SetSidebarVisibility 及会话恢复，明确用户手动关闭或选择书签应优先于默认值。测试新文件、旧文件、无书签、有书签、跨标签、重启。若侧栏关闭，不主动启动缩略图任务。滚轮行为先查现有设置和处理路径，整页适配翻页、放大后滚动/平移，避免回归。

## 2. 页面编辑：统一现有业务，不复制两套

实际已有两条路径：
- SidebarThumbs.cpp：ThumbPageAction、ThumbStartAction、ThumbEditJob、ThumbEditWorker、ThumbEditFinished、ThumbContextMenu。已支持删除、插入、提取、剪贴板、移动、撤销，后台 worker，持有 engine 引用，等待渲染完成后修改，UI task 回调刷新。
- PdfTools.cpp：ShowPdfPageRangeDialog / PdfDeletePageDoIt 使用 pdfclean_main 文件输出；本分支增加 initialPage 及 Menu.cpp 右键页预填，工具栏也已接入原命令。这并不等于统一内存编辑，更不能假定它已支持同一撤销栈。

建议从已有 ThumbEditJob/EngineMupdf 实现抽取可由工具栏、主画面、缩略图、键盘共用的页面编辑控制器（名称自定），让请求显式包含所属 tab/engine、动作、选中页、插入位置、来源范围；不通过伪造鼠标事件或强制显示缩略图实现。缩略图多选仍由当前 UI 管理。普通画面按鼠标点击页、工具栏按当前页或明确选区；没有有效页面时不误用其他页。保留“提取另存为”语义，删除/插入/替换统一在内存文档修改并可撤销，保存时才写原文件。若用户明确需要旧式另存输出，可保留独立入口。

实际 EngineMupdf.cpp 尾部已有 EngineMupdfCopyPages、EngineMupdfImportPageData、EngineMupdfEditPageOrder、EngineMupdfCanUndoPageOrder、EngineMupdfUndoPageOrder、CapturePageOrder、RestorePageOrder、RestorePageLabels、RemapPageLabels、ResetPageStructureCaches，PdfPageOrderUndo 在 EngineMupdf.h。现有编辑通过 pdf_begin_operation、RestorePageOrder、PdfGraftPageWithAnnotations、pdf_end_operation；保留页面引用和 PageLabels，最多32条历史。使用本仓库 MuPDF headers 确认实际 API，不能根据网上其他版本臆造签名。注意 UI 1-based、MuPDF 页索引/插入槽通常 0-based，明确转换。解析范围、排序/去重、边界、加密/权限、源路径、全部删光限制，操作前验证。

## 3. 一键替换与撤销：核心技术难点

### 3.1 替换
先实现稳定等页数 PDF→PDF 替换。对话框目标范围默认选中页、来源文件、来源范围、预览、尺寸警告，默认保留目标页上的书签/链接/批注。源 PDF 与目标 PDF 同文件时先读取快照，勿在修改中再读取原页。来源文件先验证可打开、页数、权限、密码及范围。可选非等页数以后实现，不能未经确认自动多删多插。

为了维持目标页对象 identity（书签、内部目的地可能引用旧 Page 对象），优先研究在同一目标 Page 字典中替换页面内容而非删掉旧 Page 引用。可能的实现：用 MuPDF graft map 将来源的 Contents、Resources 等必要对象导入目标文档，明确处理继承属性（MediaBox/CropBox/Rotate/Resources 等），写回目标 Page 字典并保留其 Parent、必要 Annots/页面引用；检查 Group/UserUnit/其他页面属性、表单、链接、结构树等适用性。禁止把来源 pdf_obj 直接跨 document 赋值；不能仅复制 Contents 忽略 Resources；不可擅自覆盖目标 Annots 或 Parent。不同尺寸/旋转可能使批注位置错位，必须明确变换/限制/提示，不能保证所有复杂 PDF 都可无损保留。必要时先支持同尺寸、同方向普通工程页，其余明确拒绝或另行实现。数字签名编辑可能失效，提前告知。

### 3.2 事务和历史
现有 PdfPageOrderUndo 只记录页面引用和 PageLabels；原地改 Page 字典后，这些引用指向的内容也变了，旧栈不能恢复原内容！替换必须设计真正的内容快照/统一历史：对修改的字典键保留旧、新值及存在性（注意可变对象引用和深拷贝语义），或者使用已验证的 MuPDF journal 原子撤销，并证明与现有注释/页面顺序历史兼容。不要简单将替换塞进现有 order undo 然后假称能恢复。重做需要 redo stack 或统一 before/after 记录，Undo 成功才移动历史，新编辑成功才清 redo；失败保持原状态；上限及内存预算、对象释放在关闭时完整处理。不能把整份500页PDF每步完整复制为默认方案。

现有 EngineMupdfEditPageOrder/UndoPageOrder 有 pdf_end_operation 后 ResetPageStructureCaches 仍在内层 try 的形态，若缓存重建抛异常，catch 中 pdf_abandon_operation 可能已经不处于活动事务。此为静态审查风险，非已复现 Bug；明确区分 precommit/commit/postcommit，事务标志和回滚路径，加入失败注入验证。缓存重建失败不能假装文件未改，也不能不加区分 abandon 已结束操作。MuPDF fz_try/fz_always/fz_catch 和 fz_var 生命周期遵守现有模式，注意 longjmp/C++ RAII、对象 keep/drop、线程锁顺序。

### 3.3 线程/UI
复用 worker/job 生命周期和引擎 docLock；修改前 pause/取消并等待旧渲染任务结束，别在 UI 线程阻塞长时间；持有必要引擎引用，捕获 tab/model identity 或代次。后台不直接访问 HWND；UI 回调核对窗口、tab、model、generation，对切换、关闭、失败恢复 pause/busy/enable 状态。不能只因当前 tab 切换就泄漏资源或永久暂停原文档。成功/失败都要释放数据、恢复状态。ResetPageStructureCaches 及 ThumbEditFinished 现有刷新逻辑为参考；同步页数、缩略图、目录、搜索文本、注释、当前页和缩放。避免旧页渲染结果写入新页面索引。

### 3.4 保存
检查 SaveAnnotationsToExistingFile、EngineMupdfSaveUpdated、SaveFileAs 与 pageOrder/替换 dirty 标记。工具栏保存现接 CmdSaveAnnotations，需核实确实涵盖结构编辑。源文件勿原地截断；复用安全临时文件写入并校验后替换，失败保留原文件和未保存状态。覆盖、只读、签名、密码、被占用、网络/同步盘需回归。不要为了速度取消文件安全保护。

## 4. 精简/性能的具体落点

- 智能色：Settings 目前只改默认 original；旧配置仍可能启用。先将正常 PDF rendering path 直接走原色，检查 RenderCache.cpp BuildViewDarkModeProfile、ShouldUpdateBitmapColorsLegacy、EngineMupdf.cpp darkModeEngineCache 初始化、PdfDarkMode*、缩略图主题色。再删独有分支、缓存、命令/设置/UI/资源；保留公共 API 或兼容迁移，不能破坏 EPUB 或工程图增强。测试深浅主题 PDF 渲染像素一致（不含 GUI）。
- OCR：默认已关闭但旧 per-tab 状态恢复仍存在。检查 SumatraPDF.cpp LoadDocumentFinish、页面变化、autoOcrOn 恢复、设置刷新；OcrService.cpp OcrScheduleForPage 的 ignoreAutoPref 明确区分手动入口，保留手动区域/单页/全文及可搜索 PDF；移除自动扫描/触发路径，确保 OCR 保存不触发自动目录、不默认覆盖原件。检查模型 DLL/资源是否确实按需加载。
- AI/智能目录/朗读/词典/翻译/漫画专用模式：用全仓库搜索列出命令、菜单、侧栏、settings generator、启动/退出/事件钩子、打包依赖和测试。先断自动入口，再解除依赖，再移除独有文件；一组一编译。普通手动书签、文本选择、搜索、注释、EPUB 等共享能力不受损。注意普通双页/连续阅读并不等于漫画专用模式。
- 性能：EngineMupdf 初始化的 1 GiB store budget 是容量上限而不是预分配；测试不同容量和多文档，不能一律改小。RenderCache/DisplayModel 已有可见页优先、相邻页等当前页缓存后预取、取消过时请求；保留。SidebarThumbs 只渲染可见区/必要邻页，快速滚动淘汰过时任务，限缓存，避免争抢主图锁。析构等待循环排查线程所有权与取消，不盲目减少 timeout。保持下载文件安全标记及数据隐私。
- 先通过日志/计时定位热路径，再优化；普通 GUI 重绘不得触发逐页文档解析、模型加载、网络或磁盘写入。区分代码体积、启动开销、首屏延时与内存，分别实测。

## 5. 验收方式

使用自制或用户允许的 PDF 副本，禁止上传私人图纸。先用小型合成文档（带可识别页码、不同尺寸、矢量线、书签、批注、链接）验证插入/删除/替换/撤销/重做/保存重开；故意取消、错误页范围、加密、无权限、源同目标、失败注入；再用200–500页复杂工程图。保存后确认页数顺序、书签目标、原有批注、页面尺寸/方向、内容仍是矢量、可搜索文字、未改页渲染一致。数字签名不可声称继续有效。测试多文档、快速切页、关闭中的后台任务。GUI 截图必须来自实编译运行，不以 mock 代替。

性能固定同机、同文件、同设置/侧栏/缓存条件，官方原版/Plus 基线/定制版；记录版本 SHA、CPU/RAM、分辨率、DPI、测试次数和中位数、足够样本 P95、首次与热缓存分别统计。记录启动、打开至首屏、跳页、缩放、缩略图、内存、空闲 CPU、编辑保存。无样本数据不宣称提速。发布前按实际 build script 生成 x64 便携程序，核对依赖、许可证、OCR 可选资源、可复现构建。更新 HANDOFF 或阶段记录并推送分支，不虚构测试结果。原始文字/矢量对象级编辑不属 V1 强制范围。
