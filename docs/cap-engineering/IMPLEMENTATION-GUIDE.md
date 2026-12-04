# 当前实现地图与架构约束
2026-12-04，配合 [HANDOFF.md](HANDOFF.md)。不是新增任务清单。

| 层级 | 入口与责任 |
| --- | --- |
| UI 命令 | Commands.h、Toolbar.cpp、Menu.cpp、SumatraPDF.cpp；统一转发页面操作，避免不同入口各写文件 |
| 页面管理 | PageEdit.cpp/.h 的 PageEditJob、StartPageEditJob、PageEditWorker/Finished；SidebarThumbs.cpp 的 ThumbEditJob 仍负责旧缩略图操作，不能声称已经完全统一 |
| PDF 事务 | EngineMupdf.cpp/.h 的 EngineMupdfEditPageOrder/ReplacePages/RotatePages/InsertBlankPages、Undo/Redo；复用原生 MuPDF 页树和现有撤销机制 |
| 提取和保存 | PageEditWriteExtractedPages、EngineMupdfCopyPages、SaveUpdated/SaveFileAs；提取当前内存页而非旧磁盘页，临时文件完成后再替换目标；恢复另存不覆盖原件 |
| 渲染与后台 | RenderCache、SidebarThumbs、OCR、搜索；页面编辑窗口 busy/pause、取消并等待主渲染和独立缩略图 worker |
| 偏好与启动 | Settings/GlobalPrefs/AppSettings/HomePage/SumatraStartup；保留用户已定默认行为，修改生成设置同步 cmd/gen-settings.ts |
| 界面 | Win32 Toolbar、Theme、SidebarThumbs；保留矢量原稿色，GUI 深浅主题独立 |

## 不变量
- 用户页号 1-based；插入位置为前置页数 0..PageCount。事务前验证范围与来源，失败不应修改原件。禁止删光页面；等尺寸等方向等页数替换限制未放开。
- 引擎需持引用；确认框、文件选择框等消息循环前后验证窗口、tab、engine、页面版本；不能使用已销毁的 HWND/模型。只允许 UI 线程更新 UI。窗口 busy 必须在成功、取消、失败时一致恢复。
- 页面编辑前停止/排空可能读取旧页树的工作，结果交付需验证代数。EngineMupdf.h 锁次序 pagesLock -> renderLock，docLock 独立；不允许为修复一个竞态直接反转锁顺序。等待超时必须无修改退出。
- 当前有两套控制器；新功能优先 PageEdit/EngineMupdf，不能再复制第三套。若需共享逻辑，先抽取实际重复的小函数，再回归；不要为“架构完美”全面重写。
- 页面树重置仍有 arena 保留风险：旧 FzPageInfo 析构不回收 arena，反复结构编辑可能增长；与纯旋转内存趋势不能直接划等号。不要盲改分配方式、全局释放或清空 MuPDF store；先确认所有在途引用。
- 保存异常时 fail closed，保留原文件及内存恢复机会；签名、加密、外部更新必须明确提示。文件身份检查并非绝对消除竞争，不能承诺所有网络盘/硬链接/重命名并发都安全。
- 构建：按 agents.md、Visual Studio CLI、Bun 现有脚本；命令/设置生成器同步；不手改已生成头文件作为唯一来源。保留 GPL 与上游许可。
