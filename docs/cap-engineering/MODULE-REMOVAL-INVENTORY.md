# 模块物理精简依赖清单（V1.0.2 阶段）

状态：**清单已完成，物理删除尚未执行**。本文件是 NEXT-AGENT-V1.0.2.md D 节要求的
“全仓库依赖清单”，作为下一阶段逐模块物理删除的依据。当前 V1.0.2 候选版仅保证这些
模块入口关闭与默认关闭，**不得标记为“模块已删净”**。

统计口径：`src/*.cpp` + `src/*.h` 中正则匹配引用数 / 去重文件数（含模块自身文件）。
统计提交：d93b9ac1a。

## 待精简模块与规模

| 模块 | 匹配模式 | 引用数 | 涉及文件 | 独立度评估 |
|---|---|---|---|---|
| AI 聊天/智能体 | `AiChat\|AiAgent\|ChatProvider\|AiChatModel` | 104 | 11 | 中：散落 MainWindow/SumatraPDF/Settings/对话框，无独立源文件 |
| AI 自动目录 | `AiToc\|TocAiPrompts\|StartAiTocProofOfConcept` | 1198 | 17 | 低：AiToc.cpp/AiTocApi.cpp/TocAiPrompts.cpp 自成体系，但 AiTocApi 被翻译/设置共享 |
| 语音朗读 TTS | `TextToSpeech\|ReadAloud\|TtsIsSpeaking\|EdgeSpeech\|OfflineSpeech\|SapiSpeech\|TtsPronunciation` | 1828 | 47 | 低：规模最大，ReadAloudBar/Follow/Highlight + Edge/Offline/Sapi 多后端，深度耦合渲染高亮 |
| 离线词典/取词 | `WordLookup\|LookupAudio\|LookupSpeech\|LookupTts` | 275 | 21 | 中：WordLookup.cpp 独立，但取词朗读与 TTS 共享 |
| 行内翻译 | `InlineTranslate` | 166 | 18 | 中：InlineTranslate.cpp/.h + InlineTranslateLang，复用 AiTocApiChat |
| 漫画专用模式 | `Comic\|Manga` | 103 | 21 | 中：无独立源文件，显示模式枚举 + 渲染分支散落 |
| 智能文档颜色转换 | `DocumentEnhancer\|PdfDocumentColorMode\|SmartColor` | 184 | 25 | 低：DocumentEnhancer.cpp 独立，但 PdfDocumentColorMode 与深色 GUI/原稿色显示交织，须先拆分 |

## 关键公共依赖（必须先拆分，不能整文件盲删）

- **AiTocApi.cpp/.h**：AI API 客户端（WinHTTP + DPAPI 密钥保护）。被 AiToc、
  InlineTranslate、AppSettings（`AutoFillAiTocApiFromFile`/`NormalizeAiTocApiPrefs`/
  `AiTocApiUnprotectPrefsSecrets`/`AiTocApiProtectPrefsSecretsForSave`）、SumatraDialogs
  （连接测试/拉模型）、SumatraPDF.cpp 共同引用。删除 AI 聊天+AI 目录+翻译后方可整体移除，
  同时清理 Settings.h 中 `AiChatProvider/AiTocApiBaseUrl/AiTocApiKey/AiTocApiModel/
  AiTocApiProfiles/AiChatApiProfile/AiChatModel/AiTocApiConcurrency/AiTocBodyProvider` 等 prefs。
- **TTS 后端**：EdgeSpeech（在线）/OfflineSpeech（离线安装）/SapiSpeechWorker（系统 SAPI）
  共享 ReadAloudBar/Follow/Highlight 与渲染高亮管线；删除朗读需同步移除高亮叠加、工具栏
  朗读按钮、`CmdReadAloud/CmdPauseReadAloud`、快捷键与 `TtsIsSpeaking` 状态查询点。
- **PdfDocumentColorMode**：智能颜色转换与“PDF 始终原稿色显示 / 深色 GUI 不改图纸颜色”
  的现有保护逻辑交织。删除智能转换时必须保留原稿色显示与深色 GUI 主题，先拆分公共颜色路径。

## 必须保留（不得误删）

PDF 核心阅读/渲染、页面编辑、普通书签/目录编辑、批注/签名/测量、文本选择/搜索、
手动 OCR、按需工程图纸显示增强、浅色/深色 GUI、EPUB/MOBI/Word/PPT/Markdown 按需阅读、
普通双页/连续阅读。当前文档页面缩略图与渲染缓存。

## 建议删除顺序（独立度优先，每模块单独编译+测试+提交）

1. 漫画专用模式（显示模式分支，相对独立，先验证显示模式枚举裁剪不影响双页/连续）。
2. 行内翻译 + AI 聊天 + AI 目录（三者共享 AiTocApi，合并为一个“AI 能力”批次，
   删除后整体移除 AiTocApi 与相关 prefs/对话框/快捷键）。
3. 离线词典/取词（依赖 TTS 的部分先拆分）。
4. 语音朗读 TTS（规模最大，最后做，含高亮管线与多后端）。
5. 智能文档颜色转换（先拆分 PdfDocumentColorMode 公共路径，保留原稿色/深色 GUI）。

每步检查：旧设置/旧快捷键不会重新启用已删功能；默认无相关线程/模型/网络/资源加载；
删除独有打包资源；记录剩余公共代码为何必要；保留许可证与上游署名。
记录精简前后 exe/zip 体积、启动/空闲内存（区分安装体积与运行时内存）。