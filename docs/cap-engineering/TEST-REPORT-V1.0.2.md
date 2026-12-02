# SumatraPDF Plus 工程定制版 V1.0.2 测试报告

- 分支：`cap-engineering`
- 接手 HEAD：`dcdd9b47b`（GPT V1.0.2 源码补丁）
- 本轮提交：`f48719df9`（别名保护+列表PNG+order_rollback注入+tests/v102）、
  `cbc00bfdb`（外部重载guard+生命周期/保存失败/签名测试）、
  `b2b9abf9d`（启动分段计时+图标缓存）、`d93b9ac1a`（内存诊断埋点+fz_store_size）
- 编译环境：Windows x64，VS2022 BuildTools v143，Windows SDK 10.0.22621，bun 构建脚本
- Debug：`bun ./cmd/build.ts`，0 错误 0 警告（本轮新增代码）
- Release：`bun cmd/build-release.ts`，0 错误；exe 32,161,792 字节
- 候选包：`SumatraPDF-Plus-Engineering-V1.0.2-x64.zip`（39,150,719 字节）
  - zip SHA256：`44ECEFCB691799AD6D643F527E1B6071220041991B5A96E5602CB920ED0E77DA`
  - exe SHA256：`14038AE43B209A31AFCEF82E3EDB657ABE2B0D9122E21C60BCD422EEF243776F`
- GitHub 预发布：`v1.0.2-engineering`，Release id `466444671`，资产 id `822659990`
  （digest `sha256:44ecefcb…` 与本地一致），<https://github.com/capskov/sumatrapdf-plus/releases/tag/v1.0.2-engineering>
- 测试样本：`testdata/cap-engineering/p0-target.pdf`（6页，原件 SHA
  `EAF1B61C6BEBBBB406182F081FD9E520A24FBD524DAF590D70D9D2677AB5D875`）、
  `p0-source.pdf`（5页）、`perf-500p.pdf`（500页A3合成，2,493,635字节，每页约27简单矢量+2段文字，
  **不代表真实CAD工程图**）；真签名/加密 PDF 由 `tests/v102/gen_signed_pdf.py` 运行时生成（不提交私钥）。
- 测试脚本：`tests/v102/`（ui_smoke.ps1、p0_v102.ps1、p0_alias.ps1、p0_rok_edit.ps1、
  p0_savefail.ps1、p0_signed.ps1、p0_life.ps1、p0_life2.ps1、check_saved.py、gen_signed_pdf.py）；
  `build-logs/measure_mem_growth.ps1`、`trace_startup.ps1`。
- 隔离 appdata：每场景全新 `-appdata` 目录；故障注入仅 Debug（`SUMATRA_TEST_PAGEEDIT_FAIL` 等）。

## 一、GPT 本轮补丁验证（默认启动/历史）

全新 appdata 实测：
- `RestoreSession=false`：重启不自动恢复 PDF，标题回到 “Sumatra PDF Plus”。
- `HomePageViewMode=list`：首页历史为文字列表 + 系统文件类型图标，无预览缩略图。
- `LazyLoading=true`；`RememberOpenedFiles/RememberStatePerDocument/ShowStartPage` 仍 true。
- 列表模式不加载磁盘旧预览 PNG、不启动历史预览 worker、不创建临时 PDF 引擎
  （日志无 CreateThumbnailFromFile；无 thumbnails 目录/PNG）。
- 点历史行重开：恢复页 3/6 + 缩略图侧栏选中第 3 页；当前文档页面缩略图不受影响。
- `cmd/gen-settings.ts` 重新生成 `Settings.h` 无漂移；`docs/md/Advanced-options-settings.md` 同步。

## 二、P0 原文件安全（Debug 故障注入 + Release 复核）

### 2.1 recovery-required（5 类缓存刷新 + 页序回滚失败）
`rotate/blank/edit/replace/apply_cache_refresh` 与 `order_rollback`（edit_before_commit,
order_rollback_fail）均进入 recovery：
- 弹框提示；cmd 272 直接保存不写文件（原件 SHA 不变）；undo/redo 无效。
- 另存恢复副本成功且保留已提交状态（rotate→6页rot90；blank→7页；edit→5页；
  replace→6页SOURCE-P2；apply(undo)→6页TARGET-P2；order_rollback→5页，abandon 未恢复页树，
  证明注入有效且 fail-closed 正确）。
- OCR 导出/另存等写入入口同样被 recovery guard 拒绝。

### 2.2 干净回滚不误暂停
`rollback_ok`（replace_before_commit 无 rollback_fail）：干净回滚不置脏、不 recovery；
后续旋转+保存成功（`p0_rok_edit.ps1`：EDIT_AFTER_CLEAN_ROLLBACK_SAVE_CHANGED=True，6页rot90，
P2 仍 TARGET-P2）。

### 2.3 文件别名保护（本轮新发现并修复）
原 `path::IsSame` 有 base-name 短路，不同名硬链接/8.3 短名/subst 别名被判为不同文件，
recovery 时允许另存覆盖。新增 `path::IsSameFileIdentity`（卷序列号+文件索引），
`EngineMupdfSaveUpdated` recovery guard 改用之。实测：recovery 另存到不同名硬链接被引擎拒绝，
原件与别名 SHA 均不变；另存到真正新路径仍成功。

### 2.4 保存失败矩阵（`p0_savefail.ps1`）
- 只读：拒绝 + SHA 不变 + `.sumatra-tmp` 保留。
- 占用：拒绝（锁定期间经句柄读字节算 SHA 确认不变），释放后重试成功 7 页。
- ACL deny 目录另存：失败、目标未创建、源不变。
- 跨卷 C:\TEMP 另存：成功 6 页 rot90。
- 网络盘（本地 UNC `\\localhost\SumatraP0Test`，测后 Remove-SmbShare 清理）：另存成功 6 页 rot90。
- 加密（owner pw、无 modify 权限、空 user pw）：旋转弹框、SHA 不变。

### 2.5 真数字签名（`p0_signed.ps1` + gen_signed_pdf.py）
pyhanko+cryptography 构造真实 ByteRange/CMS 签名（自签名证书运行时生成，不提交私钥）：
`intact=True valid=True trusted=False`。应用测试：取消→SHA 不变；继续编辑+保存→文件重写
6→2页rot90、签名变 `intact=False`（INVALID），符合预期。**非仅签名表单字段。**

### 2.6 生命周期（`p0_life.ps1`/`p0_life2.ps1`）
- 成功提交中关闭（300ms 延迟）：安全阻止、窗口存活、保存 7 页。
- 10 次快速旋转：净 rot270 全部生效。
- 编辑中强制 kill：原件 SHA 不变。
- 缩略图拖动排序（drag 100,200→100,640）：P1 移到 P3 位置、保存顺序正确。
- 编辑中切标签（CmdNextTab 371）：被阻止、仍停 tab-a。
- recovery 关闭：弹“保存/另存为/不保存/取消”，点不保存→退出、SHA 不变。

### 2.7 外部修改自动重载（本轮新发现并修复）
修复前：旋转未保存→外部覆盖文件→4 秒后自动重载成 SOURCE 5 页，旋转静默丢失。
修复后（`ReloadDocument` guard）：弹框确认；点否→保留旋转的 TARGET 6 页，保存后 rot90 正确。

### 2.8 Release 复核
Release exe：旋转+保存正确（P1 rot90、6 页、TOC/内容完整，save_changed=True）；
首页文字列表截图确认。recovery 注入为 Debug 专属，Release 与 Debug 同源，guard 逻辑一致。

## 三、启动瓶颈（分段计时，见 PERFORMANCE-V1.0.2.md）

500 页首屏 Release 中位数约 4.1s。MuPDF 打开+xref 约 15ms、TOC 约 16ms、单页渲染约 5ms；
约 2.5s 在 Win32 chrome（工具栏按钮、多次 RelayoutFrame/自定义标题栏/DWM、重复工具栏状态
刷新、DPI chrome 刷新、首页标签预创建）。**首屏慢不在 MuPDF。** 图标 SVG 光栅化已加缓存。

## 四、连续编辑内存（见 PERFORMANCE-V1.0.2.md）

1024 次同页旋转：private 线性增长约 84KB/次（33→119MB），无平台期；store 恒 0.01MB、
undo 封顶 32、xref 恒 16006、GDI/句柄稳定、dl/stext 计数 0。排除 store/undo/xref/GDI/页缓存；
增长在未计入堆保留，关闭/保存重载回收。列为已知 P1，非 P0 阻塞。

## 五、已通过 / 尚未完成

已通过：默认启动/历史验收；P0 recovery/回滚/别名/保存失败/真签名/生命周期/外部重载；
Release 编辑保存复核；启动分段定位；内存排除性定位。

尚未完成（诚实标注）：
- 模块物理精简（清单已备，见 MODULE-REMOVAL-INVENTORY.md）。
- 复杂真实工程压力样本 + 官方/Plus/定制三版本同机对比。
- 真实系统 DPI 125/150/200% GUI 矩阵（本机 96 DPI）。
- 磁盘满保存测试（被本机系统安全机制拦截，不绕过）。
- 活动批注窗/自由文字输入中/OCR pending 生命周期补充测试。
- 内存增长精确叶子定位。
- 不同尺寸/方向/页数替换策略仍只拒绝（留用户决定，不阻塞）。

## 六、已知问题与风险

- 连续编辑内存线性增长（约 84KB/次），长时间大量编辑后内存偏高，保存/重载可回收。
- recovery 时是否应 UI 强制另存并禁用普通保存、保存后立即撤销不可用是否符合预期、
  编辑中关闭静默拒绝是否需提示——均未由用户拍板，当前行为见源码。
- 模块未物理删净，安装包体积与启动 chrome 开销仍含未用模块代码。