# 工程定制版 V1.0 测试报告

日期：2026-12-02
分支：`cap-engineering`
测试提交：`1f3938001`（页面保存修复）及之前的 `939c0ffd1`、`9e99671d4`
构建：Debug x64（`out/dbg64/SumatraPDF-Plus.exe`）与 Release x64（`out/rel64/SumatraPDF-Plus.exe`，32,182,272 字节）
测试机：Windows，VS2022 BuildTools MSVC 14.41，Windows SDK 10.0.22621，Bun 1.4.5

## 1. 构建基线

| 项目 | 结果 |
|---|---|
| `bun ./cmd/build.ts` Debug x64 | 通过，`build16`–`build20.log` |
| MSBuild `/t:SumatraPDF` Release x64 | 通过，`release2`–`release4.log` |
| 整个解决方案 Release | 失败：`PdfPreview.vcxproj` 链接缺少 25 个符号（上游工程配置问题，不影响主程序） |
| Release 启动 300 页 PDF | 通过，主窗口正常，进程存活 |

## 2. 页面替换与事务

测试文件：`testdata/cap-engineering/pageedit-base.pdf`（6 页，A4/A3 混合，含 6 条书签、内部链接、93 条矢量线/页、可搜索文字）。
来源：`pageedit-source.pdf`（3 页 A4，文字 “Design change A/B/C”）。

| 用例 | 操作 | 结果 |
|---|---|---|
| 等页数替换 | 目标 2–4 ← 来源 1–3 | 页面 2/3/4 显示 Design change A/B/C，页数仍 6，页面 1 不变 |
| 替换撤销 | 替换后命令 506 | 页面 2 恢复 “Water supply plan - sheet 2”，缩略图恢复 |
| 替换重做 | 撤销后命令 507 | 页面 2 再次显示 “Design change A - sheet 1” |
| 尺寸/方向不匹配 | 目标 5–6（A3 横）← 来源 1–2（A4 纵） | 弹出“页面”警告，文档未修改 |
| 替换后保存 | 命令 272 保存 `repltest.pdf` | 6 页；页 1–2 为 Design change A/B；每页 93 条 drawings；6 条书签保留；矢量未栅格化 |
| 替换后保存并重开 | 保存后引擎重载 | 页数、文字、尺寸正确 |

## 3. 删除 / 旋转 / 插入统一路径

删除对话框已改为直接修改当前文档的内存事务（不再走 `pdfclean` 生成新文件），
仍保留“删除页面”范围输入与二次确认。

| 用例 | 操作 | 结果 |
|---|---|---|
| 删除单页 | `memtest2.pdf` 第 2 页，确认“是” | 页数 5；第 2 页变为原第 3 页；标题出现修改标记 |
| 删除撤销 | 命令 506 | 页数恢复 6，原第 2 页恢复 |
| 永久旋转 | 第 2 页顺时针 90° | 页面与缩略图横向，`/Rotate=90`，宽高互换 |
| 旋转撤销 | 命令 506 | 恢复纵向 |
| 插入空白页 | 命令 512 | 页数 +1，插入页为空白 A4，缩略图空白 |
| 插入 PDF | 命令 508，来源 2 页 | 页数增加，插入页显示 Design change，源 PDF 正常解析 |
| 删除+旋转后保存 | 命令 272 保存 `memtest2.pdf` | **5 页**；第 2 页 `841.9×595.3`、`/Rotate=90`；93 条 drawings；书签重映射到 5 页 |

### 发现并修复的保存缺陷

加入页面事务后，`EngineMupdfHasUnsavedPdfChanges()` 只检查批注/TOC/Deskew 标志，
页面树修改没有置脏；同时保存走 MuPDF 增量写，未启用 journal，写出的文件仍保留
旧页面树（UI 已是 5 页，磁盘仍 6 页）。

修复（提交 `1f3938001`）：

1. `EngineMupdf::modifiedPages` 标志，在 `PushPageEdit()` 与撤销/重做提交后置 `true`。
2. `EngineMupdfHasUnsavedPdfChanges()` 与 `EngineMupdfHasUnsavedAnnotations()` 纳入该标志。
3. 页面事务保存时强制 `do_incremental=0`、`do_garbage=1`，完整重写页面树；保存成功后清标志。

修复后 `memtest2.pdf` 与 `repltest.pdf` 的页数、旋转、矢量内容均与 UI 一致。

## 4. GUI

| 用例 | 结果 |
|---|---|
| 797×1032 | 默认缩略图侧栏；第 1 页蓝色选中；中文标签工具栏；窄窗保留撤销/重做/删除/提取/旋转与页码/翻页，插入/替换进入溢出 |
| 1900×1000 | 9 个中文标签按钮全部显示；批注/搜索工具栏正常 |
| 缩略图默认 | 打开含书签 PDF 仍显示页面缩略图，不强制切目录 |
| 深色 GUI | 未实测 |
| DPI 125/150/200% | 未实测 |

截图：`build-logs/release-1900.png`、`release-ui.png`、`n3-800.png`、`afterreplace.png`、
`afterundo.png`、`afterredo.png`、`afterdelete.png`、`afterdeleteundo.png`、`afterrotate.png`、
`afterinsertblank.png`、`n3-800.png`。

## 5. 功能精简

| 项目 | 状态 |
|---|---|
| 自动 OCR（打开/翻页/恢复旧配置） | 代码路径关闭；`EnableAutoOcrIfTextlessScanPdf()` 直接返回 false；恢复 `autoOcrOn` 置 false；Debug 编译通过 |
| 默认原稿色快路径 | 默认 Light + 原稿色时不再每 tile 构建 DarkModeProfile；Debug/Release 编译通过 |
| AI 聊天 / AI 自动目录 | 菜单、右键、命令面板统一移除；`EnableAskAI` 默认 false |
| 划词翻译 / 离线词典 / 朗读 | 菜单入口移除；`EnableInlineTranslate` 默认 false |
| 源文件/依赖删除 | 未完成；模块源码仍存在但无入口，后续再物理删除并清理构建依赖 |
| 漫画专用模式 | 未系统移除；普通图片/漫画阅读未做回归 |

## 6. 尚未覆盖

- 加密 PDF、只读文件、原文件被占用、数字签名文档编辑提示。
- 多标签同时编辑、后台任务执行中关闭文档/切换标签。
- 200–500 页真实 CAD 图纸的打开、首屏、翻页、跳页、缩放、缩略图滚动。
- 125%/150%/200% DPI、深色 GUI、会话恢复的多标签侧栏状态。
- 撤销回到初始状态后修改标记是否自动清除（当前保存前保持置脏）。
- 页面替换不同尺寸/不同旋转的第二版兼容。
