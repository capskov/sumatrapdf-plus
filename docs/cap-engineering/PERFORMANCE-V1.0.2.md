# V1.0.2 性能分析：启动瓶颈与连续编辑内存

提交：d93b9ac1a。机器：本机 Windows x64，96 DPI。样本：`perf-500p.pdf`（500页A3合成，
每页约27简单矢量+2段文字，2.5MB；**非真实CAD工程图**，仅用于定位启动/内存机制）。
方法：`SUMATRA_TEST_STARTUP_TRACE=1`/`SUMATRA_TEST_MEM_TRACE=1` + `-log-to-file`，
`GetTickCount64` 相对首 mark 的 ms；进程 private/GDI/句柄由外部 `Get-Process`/`GetGuiResources` 采样。

## 一、启动分段计时（Release，3 轮）

首屏完整显示（first-viewport-paint）：run1 3954ms / run2 4110ms / run3 4141ms，中位数约 4110ms。
与 V1.0.1 报告 4.286s 同量级。单页渲染（RenderPage）3–9ms。

Release run1 关键分段（ms，相对进程首 mark）：

| 阶段 | 时刻 | 增量 | 说明 |
|---|---|---|---|
| settings-history-loaded | 391 | 391 | WinMain 初始化 + 设置/历史读取 |
| window-create-begin | 407 | 16 | 进入 CreateMainWindow |
| build-menu-done | 407 | 0 | BuildMenu |
| create-toolbar-done | 813 | 406 | CreateTabbar+CreateToolbar（图标段约46，按钮/页框/查找/字体约313）|
| darkmode-chrome-done | 922 | 109 | 深色 chrome 初始化 |
| casmw-toolbar-sidebar-done | 1469 | 547 | ShowOrHideToolbar+SetSidebarVisibility+ToolbarUpdateState |
| casmw-home-tab-done | 1641 | 172 | EnsureHomeTabForWindow+TabsSelect（首页标签预创建）|
| plt-update-ui-done | 1922 | 281 | UpdateUiForCurrentTab |
| smw-relayout-frame-done | 2688 | 766 | ShowMainWindow 内 RelayoutFrame（自定义标题栏+EndDeferWindowPos+DWM）|
| smw-dpi-refresh-done | 2907 | 219 | OnMainWindowDpiChanged |
| load-thread-begin | 2922 | 15 | 异步加载线程启动 |
| fz-open-end | 2938 | 16 | fz_open_accelerated_document（xref 解析）|
| engine-create-end | 2954 | 16 | 引擎创建完成 |
| toc-end | 2954 | 0 | TOC/书签解析 |
| dm-created | 2954 | 0 | new DisplayModel |
| load-finish | 3250 | 296 | UI 线程完成加载（Relayout/页面信息）|
| first-render-done | 3719 | 469 | 首屏渲染完成排队+实际渲染 |
| first-viewport-paint | 3954 | 235 | Win32 窗口完成绘制 |

**结论**：MuPDF 打开+xref+TOC+单页渲染合计约 50ms，不是瓶颈。约 2.5s 耗在文档加载前的
Win32 chrome：CreateToolbar 按钮/页框/查找/字体约 313ms、CreateAndShowMainWindow 工具栏段
约 547ms、UpdateUiForCurrentTab 约 281ms、ShowMainWindow 的 RelayoutFrame 约 766ms（启动期
RelayoutFrame 被调用约 10 次）、DPI chrome 刷新约 219ms、首页标签预创建约 172ms。
这些是丰富 Plus chrome（自定义标题栏 tabs-in-titlebar + DWM 圆角 + 多工具栏状态刷新）的
固有 Win32 开销，且与机器/DWM 相关。**模块物理精简（减少工具栏按钮/菜单/状态刷新）是改善
启动的真正杠杆**，而非改 MuPDF。

### 已实施优化
- 工具栏图标 SVG 光栅化结果按 (尺寸,前景色,背景色) 缓存（`BuildIconsBitmap`）。
  实测同进程第二窗口图标段 0ms vs 首窗 46ms；图标渲染不变（截图确认）。
  主要收益在多窗口/换主题/换 DPI；冷启动单窗口图标段本身仅约 46ms，收益有限。
- 未为追求速度取消必要缓存、降低图纸质量或错误读取页面尺寸。

## 二、连续编辑内存（同页旋转，Debug）

`measure_mem_growth.ps1`，每批旋转后采样 private/GDI/句柄，内部 MEMTRACE 记录
undo/redo/pages/dl/stext/dark/store/xref。

### 1024 次同页旋转（batch=128）

| 累计次数 | private MB | WS MB | 句柄 | GDI |
|---|---|---|---|---|
| 0 | 33.44 | 77.18 | 574 | 116 |
| 128 | 44.29 | 87.18 | 574 | 119 |
| 256 | 54.74 | 96.73 | 572 | 119 |
| 384 | 65.48 | 104.71 | 571 | 119 |
| 512 | 76.09 | 116.09 | 571 | 119 |
| 640 | 86.88 | 125.82 | 571 | 119 |
| 768 | 97.29 | 135.32 | 569 | 119 |
| 896 | 108.41 | 145.46 | 565 | 119 |
| 1024 | 119.28 | 153.62 | 565 | 119 |
| idle 10s | 119.28 | 153.62 | 565 | 117 |

每 128 次约 +10.7MB，**约 84KB/次，完美线性、无平台期** → 是真实增长（泄漏或无界保留），
不是堆碎片（碎片会趋于平台）。idle 不回落。

### 内部对象计数（全程稳定）
- `store=0.01MB`（MuPDF store 几乎为空，渲染位图不入 store）
- `undo=32`（封顶），`redo=0`
- `xref=16006`（pdf 对象表不增长，旋转就地改 /Rotate）
- `pages=500`（页 wrapper 数稳定），`dl=0 stext=0 dark=0`（无显示列表/文本/暗色分析保留）
- GDI 116→119、句柄 574→565（稳定，无 GDI/句柄泄漏）

### 排除性结论
增长**不在** MuPDF store、撤销历史、pdf xref、GDI/句柄、页 wrapper/显示列表/文本缓存。
`DropSingleFzPageCache` 已完整释放 display list/stext/page/images/links。增长在未计入的
堆保留（疑似 MuPDF pdf 值对象/编辑渲染路径的 C++ 分配保留），关闭文档/保存重载可回收。
**精确叶子未最终定位**（按用户“抓大头”要求停止深挖），列为已知 P1 问题，非 P0 数据安全阻塞。
不以“重启释放”作为最终方案；后续可用 Windows 堆 profiler（UMDH/WPA）或 fz_keep 计数埋点定位。

## 三、未完成性能项（诚实标注）
- 复杂真实工程压力样本（每页上万矢量对象、虚线/曲线/填充裁剪/CJK 嵌入字体/图层/图像混合）未生成。
- 官方原版 SumatraPDF / 未修改 Plus / 本定制版（+旧 V1.0.1）四组同机同 PDF 对比未做。
- store budget 256/512/1024MiB 对照、连续翻页/随机跳页/缩放/缩略图滚动端到端耗时未测。
- 真实系统 DPI 矩阵未测。
现有数据仅证明“启动瓶颈在 chrome 不在 MuPDF”与“编辑内存线性增长且排除主要缓存”，
不冒充完整性能对比结论。