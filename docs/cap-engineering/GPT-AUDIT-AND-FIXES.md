# GPT 独立审核及源码修复记录（2026-12-02）

## 范围与证据

审核基线：327d7809b7dd0c2e3c432177a5d0115692e916bd（DeepSeek 提交，发布 v1.0-engineering 对应更早代码 73dc474af）。本轮直接读取 GitHub 文件内容，未在 Windows 编译或运行。旧 Release、截图、测试数据不能作为本轮补丁通过的证据。实际审核了 EngineMupdf.cpp/.h、EngineAll.h、PageEdit.cpp/.h、SidebarThumbs.cpp、SumatraPDF.cpp、MainWindow.h、RenderCache.cpp/.h、Toolbar.cpp、Menu.cpp、PdfDarkModeColor.cpp、OcrService.cpp 及 V1.0 状态/测试/性能/交接文档。未完成完整上游差异、MuPDF 所有内部 API 和依赖审计。

结论：旧版本可作为合成 PDF 冒烟验证基线，但不能作为无备份的大型工程册生产编辑器。本轮已直接提交静态修复，必须重新构建、运行和验证后方可发布。不要将本次静态修复标成已通过测试。

## 已修改源码及审核证据

以下行号指审核基线 327d7809b；当前分支行号随补丁变化。P0/P1 指风险与验证优先级，不代表已复现全部故障。

| ID | 优先级 | 原代码证据（基线） | 已提交处理 | 验证状态 |
|---|---|---|---|---|
| R01 | P0 | PageEdit.cpp:313–321, 413–423：保存 sourcePages 但 worker 插入整个 imported；gotoPage 使用来源页号 | EngineAll.h + EngineMupdfEditPageOrder 增加可选来源页列表；事务前校验、按列表 graft；页标签映射纳入事务；定位插入第一页；释放 imported | 静态已改，待编译/测试 |
| R02 | P0 | PageEdit.cpp:245–252, 303–308：Cut worker 删除后 UI 写剪贴板，写入失败时编辑已发生 | 先复制、确认剪贴板成功，随后调用删除；缩略图旧 Cut 已有类似保护 | 静态已改；主 PageEdit Cut 路径当前可能没有公开入口 |
| R03 | P0 | EngineMupdf.cpp:17980–18022, 18133–18134：ApplyPageEdit 仅 abandon，没有用 inverse 显式恢复；本引擎未开启 journal；局部变量缺 fz_var | 增加 inverse 恢复及 fz_var，失败时若回滚失败置脏；原页标签重映射移至提交前 | 待故障注入；回滚本身失败时仍需统一故障状态与防覆盖 |
| R04 | P0 | EngineMupdf.cpp:15499–15537：完整重写首先直接写目标；SumatraPDF.cpp:8104–8134 有 Delete(dest)+Rename、Copy 覆盖和清只读属性 | 结构编辑优先写同目录完整 sidecar，再尝试同卷替换；移除危险 delete/copy 兜底，不擅自解除只读；锁定文件另存使用同目录 staging | 待磁盘满、权限、共享锁、网络盘、重开测试 |
| R05 | P0 | SumatraPDF.cpp:8290–8350：关闭旧引擎后取消替换会删除已写好的临时文件 | 保留恢复文件，报告实际路径；不再默默丢弃修改结果 | 待验证；取消后仍可能重开原件，用户须另行打开恢复文件 |
| R06 | P0 | PageEdit.cpp:181–195, 237–244, 281–365；SidebarThumbs.cpp:792–829：两个异步入口无共享 guard；切标签回调提前返回导致 pause/busy 未恢复；引擎引用并不等于 dm 生命周期 | MainWindow 共享 pageEditInProgress，正常关闭/重载/命令受保护；回调按窗口、tab/model/engine 校验；仍存活的旧 model 恢复暂停状态、更新页面结构；旧/新编辑路径共用 guard | 待关闭/切换/强制退出压力测试；未证明所有强制销毁、DDE、外部重载及窗口句柄复用路径安全 |
| R07 | P0 | RenderCache.cpp:994–1028：等待超时返回 void；PageEditWorker 对 Undo/Redo/Rotate/Blank 没有等待；两 worker 可能超时仍继续改页 | WaitForRenderingComplete 返回 bool（原调用者可忽略），两编辑 worker 超时中止；所有新 mutating action 等待主渲染排空 | 待故障注入；其他原有调用者不变，缩略图 worker 的排空/引擎锁仍需确认 |
| R08 | P0 | PageEdit.cpp:337–364：新入口未按旧缩略图流程关闭批注编辑窗口、清 selectedAnnotation 等；EngineMupdf.cpp:17937–17957 删除旧批注 wrapper | 复用 EditAnnotations.h 的关闭/清理函数，防止旧 UI 持有失效对象；所有新结构编辑在启动时检查 OCR pending/unsaved | 待活动批注/自由文字/OCR 交互测试 |
| R09 | P1 | EngineMupdf.cpp:18169–18200, 18248–18257：只比较有效宽高、旋转；对全部 key 用 inheritable；源缺 key 删除目标值可能重新继承旧属性 | 替换只 graft Contents、Resources、Group；保留目标 geometry、Parent、Annots；校验完整坐标变换（线性分量 1e-5、平移 0.1pt、尺寸 2pt）；缺 Resources 写空字典；失配明确拒绝；清 OCR/scanned 缓存 | 待继承属性、非零 CropBox 原点、UserUnit、不同坐标系、透明组、表单与复杂资源测试；不保证所有 PDF 结构树/可选内容/表单语义 |
| R10 | P1 | PageEdit.cpp:199–221 / SidebarThumbs.cpp:855–892 缺数字签名检查 | 使用已有 EngineMupdfPdfHasSignatures，编辑前提示完整重写可能使签名失效；保留签名功能 | 待签名 PDF 验证，不能声称签名有效性保留 |
| R11 | P1 | Menu.cpp:2410–2442、PageEdit.cpp:169–179：画布空白回退当前页；侧栏历史选择优先显式页 | 空白区域不执行页操作；显式页优先，工具栏/侧栏多选仍使用当前选择 | 待连续模式、侧栏关闭、选中多页测试 |
| R12 | P1 | OcrService.cpp:193–201, SumatraPDF.cpp:13274–13290：旧命令仍可重新开启 autoOcrOn | 强制自动门禁 false，旧 toggle 只关闭；手动 OCR 不变 | 待老配置、快捷键、区域/全页 OCR 测试 |
| R13 | P1 | RenderCache.cpp:1123–1190，PdfDarkModeColor.cpp:105–110：默认 Light 才快路径，旧配置/深色仍进入分析 | document mode 统一 original；PDF tile/缩略图跳过 palette 和 post-color；保留增强与非 PDF 共享功能 | 待深浅主题、旧配置、增强、EPUB/DjVu 测试；全局 document-color 策略可能影响其他固定版式格式 |
| R14 | P2 | Toolbar.cpp:879–887：TB_ADDSTRINGW wParam=0 需要双 NUL 字符串列表 | 显式分配双 NUL 缓冲；保持已有短标签和 tooltip | 待 DPI/窄窗/长中文测试 |
| R15 | P2 | SidebarThumbs.cpp:263–285, 392–475：缓存实际超 80；旧结果颜色处理在校验前；隐藏/编辑时仍可能排队 | 缓存上限 80；先校验代次、engine、可见、busy，再后处理和缓存；隐藏/编辑时不新建任务 | 待快速滚动、侧栏关闭、主渲染争抢及任务取消测试 |

代码提交以分支历史为准；本轮使用 GitHub 文件接口分批提交，各中间 commit 不保证独立可编译，务必构建最新 HEAD，不能只 cherry-pick 声明或实现其中之一。

## 仍需本机完成的 P0/P1 验证及修复

### P0 编译与保护原文件
1. 先构建当前最新 HEAD：bun ./cmd/build.ts，clang-format 修改的 C++，再 bun cmd/build-release.ts。核对所有新的声明/定义、Win32/MuPDF API、项目警告。旧 Release 未被替换。
2. 使用副本，目标 6 页，来源 5 页，每页带唯一文字。只插入来源 2、4 到目标末尾；验证恰好增加两页、顺序正确、选中第一插入页、撤销/重做、页标签、保存重开。
3. 令 OpenClipboard/SetClipboardData 失败，剪切不能删除。检查两条编辑路径。
4. 在多页替换、删除、Undo/Redo 的第一个 graft/字典操作之后、提交前、提交后缓存重建分别注入失败。必须验证完整前态或完整后态、dirty/history/cache 一致；回滚本身失败时不得提示“未改变”或允许无提示覆盖原件。若发现部分状态，优先建立明确 recovery-required 状态并禁止覆盖。检查 fz_try 的 longjmp 与局部变量、对象引用释放。
5. 注入等待超时；worker 不能执行结构编辑。每种操作循环 20 次：启动编辑立即切标签、关闭、重载、外部文件更新、强制关闭/退出。普通关闭被拒绝是允许的安全策略，任务完成必须恢复窗口与渲染；不能因强制退出造成 UAF。用 ASan/调试器/日志实际验证；若仍有风险，统一 job ownership 与 shutdown join，避免直接依赖原始 DisplayModel 指针。
6. 测活动批注窗、自由文字、手动 OCR 正在执行/未保存文字。保证不丢编辑，不访问失效 wrapper。
7. 测保存失败（磁盘满、目标只读、占用、目录权限、跨卷/网络盘），校验原件 SHA256 不变、恢复文件完整且路径提示明确。另存为已存在文件失败也不损坏旧目标。成功后重开检查页树；暂存文件落盘不等于目标已成功覆盖。检查同卷 staging、加密策略、签名提示与重开。
8. 检查替换资源和坐标：使用继承 MediaBox/CropBox/Rotate/Resources、非零原点、UserUnit、缺 Resources、字体/图案/透明组的样本，验证坐标拒绝或正确替换，目标 Page identity、Annots、内部链接、书签、矢量文字正确；禁止静默缩放。需补不同页数/尺寸的策略时先明确用户需求。

### P1 性能和范围
- 真实 200–500 页样本：冷/热、首屏完整、翻页、随机跳页、缩放、缩略图滚动、P95、保存全量重写耗时/峰值内存、32 次撤销历史。A/B/C 相同侧栏和渲染设置，不复用老报告的窗口出现时间冒充首屏。
- 核对 MuPDF 1GiB 缓存预算及析构等待循环；保留正确性，不盲改超时或启用 journal 增量保存。
- 深浅主题原稿色像素一致、工程显示增强、手动 OCR、EPUB/MOBI/Office/Markdown 兼容、DPI、侧栏历史状态。
- 物理裁剪 AI、翻译、词典、朗读、漫画专用模式和智能色相关独有代码/资源/依赖仍未完成。必须在可编译环境逐模块操作；不能只隐藏入口便标记已删除。现有 PDF/注释/书签/OCR/电子书共用代码不盲删。
- 阅读旧 V1.0 发行报告应注意旧结果不能证明当前 HEAD；保留旧 Release，验证完成后另发补丁版本，更新 SHA256、测试证据与真实完成度。

## 本轮未完成的原因

当前 ChatGPT 可直接读写 GitHub，但不能运行 Windows/MSVC/Win32 GUI、构建当前完整 C++ 工程、执行故障注入或获得用户真实 CAD PDF 性能数据。继续大范围裁剪和重写无法在本环境确认编译及安全性，故没有声称全部完成。所有本轮改动须通过上述回归后才能作为生产工具使用。

## 本机验证结果（2026-12-02，HEAD `200f408cc`）

- Debug/Release 均编译通过：Debug 0 警告/0 错误，Release 1 个 `LNK4199`/0 错误。
- R01 指定来源页：目标 6 页插入来源 2、4，结果 8 页且顺序正确；保存/撤销/重做通过。
- R02 剪切：剪贴板被占用时未删除页面，SHA 不变；对照正常路径通过。
- R03/R04 回滚与保存：提交前失败并回滚成功不置脏；提交后/撤销后失败且回滚失败进入 recovery-required，保存原文件被拒、SHA 不变。
- R05 取消关闭：窗口恢复可见；20 轮编辑中关闭压力 20/20 通过。
- R07 渲染排空超时：故障注入后 worker 未进入结构编辑，页面/文件不变。
- R09 非零 MediaBox 原点：替换被拒绝，目标 SHA 不变。
- R10 签名提示：反向选择后 SHA 完全不变。
- R12/R13：默认原稿色/自动 OCR 门禁沿用；未做物理删除。
- R14/R15：窄窗/深色/缩略图滚动冒烟通过；DPI 布局与真实滚动争抢未完成。
- 500 页 A3：首屏 4.20/4.37/4.29 s；渲染 P95 9.71 ms；保存 1.689 s；32 次编辑 +16.5 MB WS / +17.9 MB private，保存后回落。

未完成项与测试边界见 `TEST-REPORT-V1.0.1.md` 第 8 节。模块物理删除仍未开始，不能把“入口移除”算作“源码删除”。
