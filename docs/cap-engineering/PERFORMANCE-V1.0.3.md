# V1.0.3 启动性能与三版本对比

机器：本机 Windows x64，96 DPI，Release x64 构建。样本：`testdata/cap-engineering/stress-200.pdf`
（200 页 A3 合成工程图，每页 1002 条绘制路径 / 2573 个绘制项 / 1 张内嵌图，13.0 MB，
manifest 见 `stress-200.manifest.json`；**合成 CAD 类比语料，不是真实图纸导出**）。

## 一、测量方法

两套口径，分开报告，不混用：

1. **用户可见口径（首屏到屏幕）**：`tests/v103/startup_ruler.ps1`。
   每轮独立 `-appdata`、独立 PDF 副本、只操作自己启动的 PID；启动后每 40 ms 轮询，
   用 GDI 从**屏幕**取窗口客户区中部（不 WM_PRINT，不强制重绘），统计页面区域深色像素比例，
   首次超过阈值即记为"用户看到页面"。
   注意：Plus 自定义标题栏在启动期会销毁并重建一次 frame，早期版本脚本缓存了第一个 HWND，
   导致读数偏高；已改为每轮重新枚举窗口，下表为修正后的数据。
2. **内部分段口径**：`SUMATRA_TEST_STARTUP_TRACE=1` + `-log-to-file`，读 `STARTUPTRACE` 行。
   只能用于自建版本，用于定位时间花在哪一段。

## 二、三版本同机对比（首屏到屏幕，5 轮中位数）

| 版本 | 二进制 | 中位数 | 样本 | 启动后私有内存 |
|---|---|---|---|---|
| A 官方 SumatraPDF 3.6.1 | `SumatraPDF-3.6.1-64.exe` (20.3 MB) | **277 ms** | 4/5 有效（264–300） | 14–15 MB |
| B 未修改 SumatraPDF Plus 3.7.126 | 由 `dengxibo/sumatrapdf-plus@407720107` 本地 Release 构建（11.7 MB） | **396 ms** | 2/5 有效（391–402） | 26 MB |
| C 本定制版 V1.0.3 | `out/rel64/SumatraPDF-Plus.exe` (32.1 MB) | **2409 ms** | 5/5（2331–3748） | 20–43 MB |

结论：**定制版比官方慢约 8.7 倍，比未修改的 Plus 慢约 6 倍**，不是"基本一致"。
差异不在 MuPDF（打开+解析+首页渲染合计 <50 ms），而在本 fork 自有的 Win32 外壳初始化。

有效样本不足的原因：B 的部分轮次窗口出现后又被重建，枚举到的 HWND 在重建间隙取不到像素，
脚本按"未检出"处理而不是记 0；A/C 基本无此问题。这个缺陷如实保留，未用估算值填充。

## 三、定制版启动分段（Release，`stress-200.pdf`，run1，ms 相对进程起点）

| 阶段 | 时刻 | 增量 | 归属 |
|---|---|---|---|
| settings-history-loaded | 375 | 375 | CRT + 静态初始化 + 设置/历史读取 |
| build-menu-done | 391 | 16 | BuildMenu |
| ct-after-icons → create-toolbar-done | 453→781 | 328 | 工具栏按钮/页框/查找/字体等控件创建 |
| window-create-end | 906 | 125 | 深色 chrome + 页框收尾 |
| casmw-showhide-toolbar-done | 1250 | 344 | ShowOrHideToolbar + 工具栏状态刷新 |
| casmw-sidebar-done / home-tab | 1438 | 188 | 侧栏可见性 + 首页标签（已在带文件启动时跳过创建，此处仅为 sidebar） |
| plt-update-ui-done | 1891 | 438 | `UpdateUiForCurrentTab`（加载中即重建菜单/工具栏状态） |
| smw-showwindow-done | 2250 | 359 | ShowMainWindow 内 DeferWindowPos/RelayoutFrame/DWM/自定义标题栏 |
| smw-relayout-toolbar / setredraw / first-redraw | 2453 | 203 | 工具栏重排 + 首次重绘 + DPI chrome 刷新 |
| load-finish | 2797 | 344 | 加载线程 + DisplayModel + TOC |
| first-viewport-paint | 3516 | 719 | 首屏渲染 → 绘制完成（trace 口径） |

trace 口径的 3516 ms 与屏幕口径的 2409 ms 差异，来自 trace 的 `first-viewport-paint`
标记在绘制排队排空后才写出，且包含窗口重建前后的重复刷新；两者都指向同一结论：
**约 1.9 s 花在文档加载完成之前的 Win32 外壳初始化**，MuPDF 只占极小部分。

## 四、V1.0.3 阶段 B 实际做了哪些改动、值多少

1. 带文件启动时不再预先创建随后会被删掉的首页标签（`SkipHomeTabOnStartup()`），
   保留无文件启动的历史列表与正常"主頁"访问。
2. `ShowMainWindow` 把 `SWP_FRAMECHANGED` 从 `ShowWindow` 之后提到之前，使 DWM 重算
   移出首屏关键路径。

同一口径（trace `first-viewport-paint`，`perf-500p.pdf`，多轮 A/B）：
改动前中位数 ≈3780 ms，改动后 ≈3516 ms，**约 −265 ms（−7%）**。
屏幕口径在本次三版本对比中未测改动前二进制（未保留该构建），故不给该口径的前后差值，
不虚构。

## 五、剩余大头与下一步（未在本轮实施）

按增量排序：`CreateToolbar` 控件创建 328 ms、`ShowOrHideToolbar`+状态刷新 344 ms、
`UpdateUiForCurrentTab` 438 ms、`ShowMainWindow` 布局/DWM 359 ms、首屏渲染 719 ms。
下一步应先做两件事再动手：
- 确认 Plus 外壳与官方 3.6.1 的差距里，有多少来自 WebView2/富工具栏/自定义标题栏的**必要**成本；
- 对 `UpdateUiForCurrentTab` 在"加载中"状态下做可开关的延迟刷新，测量是否影响菜单可用性反馈。

## 六、连续旋转的内存增长（补充，非本轮主线）

`stress-200.pdf`，Release，256 次 `CmdPdfRotatePagesRight`（每次间隔 120 ms）：

| 时点 | 私有内存 | 工作集 | 句柄 | GDI |
|---|---|---|---|---|
| baseline | 38.4 MB | 75.8 MB | 569 | 115 |
| 32 次 | 49.5 MB | 88.8 MB | 569 | 118 |
| 128 次 | 56.2 MB | 95.3 MB | 569 | 118 |
| 256 次 | 74.7 MB | 113.2 MB | 561 | 118 |
| 空闲 6 s | 69.7 MB | 108.2 MB | 561 | 116 |

约 0.14 MB/次，句柄与 GDI 计数稳定，空闲后回落有限。与 V1.0.2 报告 1024 次 +86 MB 同一形态。
现已排除"对象计数持续增长"，但尚未证明是撤销栈/页面事务记录的正常保留，还是堆碎片；
需要 ETW/heap snapshot 才能定论，本轮未做，如实记录为未完成项。

## 七、500 页 / 10000 路径样本（stress-500.pdf，248 MB）补充

生成耗时约 50 min（uild-logs/gen500.log），manifest 见 `stress-500.manifest.json`。
每轮把样本复制到独立临时目录再启动，首轮为冷缓存，后续走系统缓存；表中给出冷/暖两组。

| 版本 | 冷（第 1 轮） | 暖（第 2/3 轮） | 私有内存 |
|---|---|---|---|
| A 官方 3.6.1 | 1242 ms | 297 / 330 ms | 15 MB |
| B 未修改 Plus | 1526 ms | 564 / 577 ms | 18 MB |
| C 本定制版 | 3953 ms | 2347 / 2438 ms | 20 MB |

结论与 200 页样本一致：**本版比官方慢 8 倍左右，比未修改 Plus 慢 4 倍左右**，
且这个倍数不随页面规模变小——说明差距在固定成本（GUI 外壳），而不是每页渲染。
"每页只有几十条线"的旧样本不能作为唯一依据，这条已在本轮修正。
