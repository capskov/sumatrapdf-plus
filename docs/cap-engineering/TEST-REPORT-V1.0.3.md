# V1.0.3 测试报告

分支 `cap-engineering`。基线：GPT 本轮 16 个提交后的 `3272761f5`。
本轮已提交：`e0c987d04`（阶段 A 测试套件 + 拒绝日志）、`2be5edba1`（阶段 B 启动优化）、
`C1`（行内翻译 / Ask AI 源码删除，见文末提交号）。

## 一、编译

| 配置 | 结果 | 产物 |
|---|---|---|
| Debug x64（`bun ./cmd/build.ts`） | 通过 | `out/dbg64/SumatraPDF-Plus.exe` 55,009,280 B |
| Release x64（`bun cmd/build-release.ts`） | 通过 | `out/rel64/SumatraPDF-Plus.exe` 32,080,384 B |

Release 体积对比：V1.0.2 32,161,792 B → V1.0.3 C1 后 32,080,384 B（**−81,408 B**）。
Debug 55,177,216 → 55,009,280（−167,936 B）。

## 二、外部修改冲突保护（阶段 A 复核，Release）

`tests/v103/ext_save_protection.ps1 -Exe out/rel64/SumatraPDF-Plus.exe`：

**RESULT pass=20 fail=0**

覆盖：普通保存、另存为同路径、另存为已存在的第三方文件、硬链接别名、8.3 短名、
关闭前保存提示、另存为全新文件（成功且恢复副本内容为旧 A 的 180° 旋转）、
以及被拒绝时原文件 SHA 不变。拒绝证据（日志原文）：

```
Save refused for '...\A.pdf': external file conflict (overwriteSelf=1)
Save refused for '...\third.pdf': protected copy target already exists
Save refused for '...\link_A.pdf': external file conflict (overwriteSelf=0)
```

普通保存回归 `tests/v103/normal_save.ps1`：sha changed=True，page1 rotate=270（3 次 90° 旋转），
页面文本与页数正确。

### 本轮修掉的测试环境问题（会直接影响结论可信度）

- 自动更新检查会在启动后弹窗并抢焦点，导致"旋转后无错误对话框"断言误判。
  现在 `tests/v103/*.ps1` 在启动前写入独立 appdata 的 `SumatraPDF-settings.txt`
  （`CheckForUpdates = false`），弹窗不再出现，20/20 在干净环境下复现。
  这不是产品缺陷，是测试隔离缺陷。
- 早期 `startup_ruler.ps1` 缓存首个窗口句柄；Plus 自定义标题栏在启动期会销毁重建 frame，
  导致读数偏高 1 s 以上。已改为每轮重新枚举，见性能报告。

## 三、阶段 C 第一批：行内翻译 + Ask AI

删除：`src/InlineTranslate.cpp`（177 KB）、`InlineTranslate.h`。
清理：`Canvas`/`MainWindow`/`Menu`/`SelectionToolbar`/`SidebarThumbs`/`SumatraPDF`/
`SumatraStartup`/`WindowTab`/`WordLookup`/`Tests`/`AppSettings` 中相关调用与字段，
vxproj 条目同步删除。合计 23 文件、+41 / −5,331 行。

保留（兼容性原因，明确记录）：`InlineTranslateLang`（语言元数据表，设置页仍引用）、
`enableInlineTranslate` 等旧 pref、`CmdTranslateSelection/427/428/490/500` 编号与名称。
设置页"翻译连通性测试"按钮改为返回"本版本已移除行内翻译"，不再调用已删除的实现。

### 这批改动踩到的坑（重要，别重犯）

第一次连 `Settings.h` 字段、`SumatraDialogs` 设置页数组、`SumatraPDF.rc` 控件一起删，
Debug 构建**启动即 0xC0000409 fastfail**（无 `sumlog.txt`，窗口句柄始终 0），
回退到 HEAD 重建则稳定。二分后确认崩溃由"设置面"这组改动引入（源码模块删除本身无问题，
恢复 `Settings.h`/`SumatraPDF.rc`/`SumatraDialogs` 并把测试按钮改成空实现后，Debug 与 Release
均正常启动、连续 20 s 稳定）。根因未定位到具体语句（本机无 cdb/windbg，无法符号化 WER dump），
如实记录；设置面的彻底清理留到后续批次，届时需要在能符号化的环境里做。

## 四、测试脚本隔离（阶段 E 部分）

- `tests/v102/trace_startup.ps1`：去掉硬编码 `F:\AI\sumatrapdf-plus-dev`，新增 `-exe`，
  每轮独立 appdata，只关闭/结束自己启动的 PID。
- `tests/v102/ui_smoke.ps1`：新增 `-procId`；不指定时仅当恰好一个实例在运行才采用，
  多个实例时报错退出，不再"按进程名抓一个"。
- `tests/v102/measure_mem_growth.ps1`：去掉全量 `Stop-Process SumatraPDF-Plus` 清扫，
  改为独立 appdata + 自己 PID，`ui_smoke` 调用带 `-procId`。
- `tests/v103/startup_ruler.ps1`：新增的通用首屏测量器（官方原版也能测）。

## 五、未完成（不虚构）

- 阶段 C 第二/三/四批（AiToc+AiTocApi、离线词典、TTS/ReadAloud、智能颜色）未开始。
- 阶段 D 的 500 页 / 10000 路径压力样本生成在后台运行超过 90 min 仍未完成（
  `build-logs/gen500.log` 停在 375/500），本轮对比使用 200 页、1000 路径/页样本。
- 三版本对比中 B 版本有效样本仅 2/5，原因见性能报告，未用估算补齐。
- 内存增长的堆级归因未做。
- DPI / 深浅主题 / 侧栏 / 手动 OCR / 页面编辑的完整兼容性回归只做了启动、打开、旋转、
  保存、外部冲突、关闭前保存这几条路径，未做全量 GUI 点检。
