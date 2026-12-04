/* Copyright 2026 the SumatraPDF project authors (see AUTHORS file).
   License: GPLv3 */

#include "utils/BaseUtil.h"
#include "utils/Dpi.h"
#include "utils/ThreadUtil.h"
#include "utils/UITask.h"
#include "utils/WinUtil.h"
#include "utils/FileUtil.h"
#include "utils/Log.h"

#include "wingui/UIModels.h"
#include "wingui/Layout.h"
#include "wingui/WinGui.h"

#include "Settings.h"
#include "DocController.h"
#include "EngineBase.h"
#include "GlobalPrefs.h"
#include "AppSettings.h"
#include "SumatraPDF.h"
#include "MainWindow.h"
#include "WindowTab.h"
#include "DisplayModel.h"
#include "RenderCache.h"
#include "TableOfContents.h"
#include "Translations.h"
#include "SidebarThumbs.h"
#include "EngineAll.h"
#include "Toolbar.h"
#include "Selection.h"
#include "SelectionToolbar.h"
#include "ProgressUpdateUI.h"
#include "TextSelection.h"
#include "TextSearch.h"
#include "SearchAndDDE.h"
#include "OcrService.h"
#include "Commands.h"
#include "AppDialogTheme.h"
#include "Theme.h"
#include "PageEdit.h"
#include "EditAnnotations.h"

// Page clipboard format and size limit are shared with the thumbnail sidebar.
static constexpr size_t kMaxPageClipboardBytes = 256u * 1024u * 1024u;
static UINT PageClipboardFormat() {
    return RegisterClipboardFormatW(L"SumatraPDF-Plus.Pages.v1");
}

bool WritePageClipboardData(HWND hwnd, ByteSlice data) {
    if (!data.size() || data.size() > kMaxPageClipboardBytes || !OpenClipboard(hwnd)) return false;
    HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, data.size() + sizeof(u64));
    bool ok = false;
    if (memory) {
        auto* dst = (u8*)GlobalLock(memory);
        if (dst) {
            u64 size = data.size();
            memcpy(dst, &size, sizeof(size));
            memcpy(dst + sizeof(size), data.data(), data.size());
            GlobalUnlock(memory);
            if (EmptyClipboard() && SetClipboardData(PageClipboardFormat(), memory)) ok = true;
        }
        if (!ok) GlobalFree(memory);
    }
    CloseClipboard();
    return ok;
}

ByteSlice ReadPageClipboardData(HWND hwnd) {
    ByteSlice result;
    if (!OpenClipboard(hwnd)) return result;
    HGLOBAL memory = GetClipboardData(PageClipboardFormat());
    SIZE_T total = memory ? GlobalSize(memory) : 0;
    auto* src = memory ? (u8*)GlobalLock(memory) : nullptr;
    if (src && total >= sizeof(u64)) {
        u64 size;
        memcpy(&size, src, sizeof(size));
        if (size && size <= total - sizeof(size) && size <= kMaxPageClipboardBytes) {
            result = ByteSlice((u8*)memdup(src + sizeof(size), (size_t)size), (size_t)size);
        }
    }
    if (src) GlobalUnlock(memory);
    CloseClipboard();
    return result;
}

bool PageEditHasPageClipboard() {
    return IsClipboardFormatAvailable(PageClipboardFormat());
}

// Parse a page list like "1,3-8,13-N" (N = last page). Pages come back sorted
// and unique; false means bad syntax or a page out of range.
bool ParsePdfPageList(const char* s, int pageCount, Vec<int>& pages) {
    pages.Reset();
    if (str::IsEmptyOrWhiteSpace(s) || pageCount < 1) return false;
    StrVec parts;
    Split(&parts, s, ",", true);
    if (parts.Size() == 0) return false;
    for (char* part : parts) {
        str::TrimWSInPlace(part, str::TrimOpt::Both);
        if (str::IsEmpty(part)) return false;
        char* dash = (char*)str::FindChar(part, '-');
        if (dash) {
            *dash = 0;
            char* startStr = part;
            char* endStr = dash + 1;
            str::TrimWSInPlace(startStr, str::TrimOpt::Both);
            str::TrimWSInPlace(endStr, str::TrimOpt::Both);
            if (str::IsEmpty(startStr)) return false;
            int start = str::EqI(startStr, "N") ? pageCount : -1;
            if (start < 0) start = str::Parse(startStr, "%d%$", &start) ? start : -1;
            int end = (str::IsEmpty(endStr) || str::EqI(endStr, "N")) ? pageCount : -1;
            if (end < 0) end = str::Parse(endStr, "%d%$", &end) ? end : -1;
            if (start < 1 || start > pageCount || end < 1 || end > pageCount || start > end) return false;
            for (int i = start; i <= end; i++) pages.Append(i);
        } else {
            int page = str::EqI(part, "N") ? pageCount : -1;
            if (page < 0) page = str::Parse(part, "%d%$", &page) ? page : -1;
            if (page < 1 || page > pageCount) return false;
            pages.Append(page);
        }
    }
    if (pages.IsEmpty()) return false;
    pages.SortTyped([](const int* a, const int* b) -> int { return *a - *b; });
    Vec<int> unique;
    int prev = -1;
    for (int p : pages) {
        if (p != prev) unique.Append(p);
        prev = p;
    }
    pages = unique;
    return true;
}

TempStr FormatPdfPageListTemp(const Vec<int>& pages) {
    StrBuilder out;
    int start = -1, prev = -1;
    for (int p : pages) {
        if (start >= 0 && p == prev + 1) {
            prev = p;
            continue;
        }
        if (start >= 0) {
            out.AppendFmt("%d", start);
            if (prev != start) out.AppendFmt("-%d", prev);
            out.Append(",");
        }
        start = p;
        prev = p;
    }
    if (start >= 0) {
        out.AppendFmt("%d", start);
        if (prev != start) out.AppendFmt("-%d", prev);
    }
    return str::DupTemp(out.Get());
}

bool PageEditAvailable(MainWindow* win) {
    if (!win || win->pageEditInProgress || !win->IsDocLoaded() || !win->AsFixed()) return false;
    return EngineMupdfCanEditPdfToc(win->AsFixed()->GetEngine());
}

bool PageEditCanUndo(MainWindow* win) {
    if (!PageEditAvailable(win)) return false;
    return EngineMupdfCanUndoPageOrder(win->AsFixed()->GetEngine());
}

bool PageEditCanRedo(MainWindow* win) {
    if (!PageEditAvailable(win)) return false;
    return EngineMupdfCanRedoPageEdit(win->AsFixed()->GetEngine());
}

Vec<int> PageEditSelectedOrCurrent(MainWindow* win, int pageNo) {
    Vec<int> pages;
    // An explicit canvas page must win over a stale sidebar selection.
    if (pageNo > 0) {
        pages.Append(pageNo);
        return pages;
    }
    if (win && win->hwndSidebarThumbs && IsWindowVisible(win->hwndSidebarThumbs)) {
        pages = SidebarThumbsSelectedPages(win);
    }
    if (pages.IsEmpty()) {
        int page = pageNo > 0 ? pageNo : (win && win->ctrl ? win->ctrl->CurrentPageNo() : 1);
        pages.Append(page);
    }
    return pages;
}

// Write a complete extraction before replacing the requested output. A failed
// write must not truncate an existing PDF. The temporary file is on the same volume.
bool PageEditWriteExtractedPages(const char* dest, const char* source, ByteSlice data, bool allowOverwrite) {
    if (!data.size() || data.size() > MAXDWORD || path::IsSame(dest, source) || path::IsSameFileIdentity(dest, source)) return false;
    WCHAR staged[MAX_PATH]{};
    if (!GetTempFileNameW(ToWStrTemp(path::GetDirTemp(dest)), L"spx", 0, staged)) return false;
    AutoFreeStr stagedPath(str::Dup(ToUtf8Temp(staged)));
    if (file::WriteFile(stagedPath, data) &&
        !path::IsSame(dest, source) && !path::IsSameFileIdentity(dest, source) &&
        MoveFileExW(staged, ToWStrTemp(dest), MOVEFILE_WRITE_THROUGH | (allowOverwrite ? MOVEFILE_REPLACE_EXISTING : 0))) {
        return true;
    }
    DeleteFileW(staged);
    return false;
}

static bool IsPageEditMutation(int action) {
    return action != PageEditActCopy && action != PageEditActCut && action != PageEditActExtract;
}

struct PageEditJob {
    HWND owner = nullptr;
    MainWindow* win = nullptr;
    WindowTab* tab = nullptr;
    DisplayModel* dm = nullptr;
    EngineBase* engine = nullptr;
    Vec<int> pages, sourcePages, order;
    ByteSlice data, clipboard;
    AutoFreeStr path;
    int action = 0, at = 0, gotoPage = 1, result = 0;
    bool ok = false, ownerEnabled = false, paused = false, allowOverwrite = false;
    ~PageEditJob() {
        data.Free();
        clipboard.Free();
        if (engine) engine->Release();
    }
};

bool PageEditConfirmSignature(MainWindow* win) {
    if (!win || !win->CurrentTab()) return false;
    auto* tab = win->CurrentTab();
    if (!EngineMupdfPdfHasSignatures(tab->GetEngine())) return true;
    return AppMessageBoxW(win->hwndFrame,
                         L"本 PDF 含有数字签名。页面编辑及完整重写保存可能使签名失效。是否继续？",
                         L"数字签名 PDF", MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2) == IDYES;
}

static bool PageEditValidate(MainWindow* win, bool needsOcrSafe) {
    if (!win || win->pageEditInProgress || !win->IsDocLoaded() || !win->AsFixed()) return false;
    EngineBase* engine = win->AsFixed()->GetEngine();
    if (!EngineMupdfCanEditPdfToc(engine)) {
        MessageBoxWarning(win->hwndFrame, _TRA("The current document cannot be edited."), _TRA("Pages"));
        return false;
    }
    if (needsOcrSafe && engine->HasUnsavedOcrText()) {
        MessageBoxWarning(win->hwndFrame, _TRA("Save the recognized text before changing pages."), _TRA("Pages"));
        return false;
    }
    if (needsOcrSafe) {
        for (int p = 1; p <= engine->PageCount(); p++) {
            if (OcrPageIsPending(engine, p)) {
                MessageBoxWarning(win->hwndFrame, _TRA("Wait for text recognition to finish before editing pages."),
                                  _TRA("Pages"));
                return false;
            }
        }
    }
    return true;
}

static void PageEditRefresh(MainWindow* win, DisplayModel* dm, WindowTab* tab, int page, bool refreshToc) {
    if (!win || !dm) return;
    gRenderCache->FreeForDisplayModel(dm);
    dm->RefreshPageStructure(page);
    if (tab) tab->askedToSaveAnnotations = false;
    if (refreshToc) {
        ClearTocBox(win);
        LoadTocTree(win);
    }
    UpdateToolbarPageText(win, dm->PageCount());
    ToolbarUpdateStateForWindow(win, false);
    SidebarThumbsAfterPageEdit(win);
    win->RedrawAll(true);
}

static void PageEditReportFailure(PageEditJob* job) {
    const char* msg = job->action == PageEditActExtract ? _TRA("Failed to extract pages from PDF file.")
                                                        : _TRA("Unable to edit the selected pages.");
    if (job->action == PageEditActReplace) {
        switch (job->result) {
            case kPageReplaceNotAvailable:
                msg = _TRA("This document cannot be edited.");
                break;
            case kPageReplaceBadArgs:
                msg = _TRA("The page ranges are not valid.");
                break;
            case kPageReplaceSourceError:
                msg = _TRA("The source PDF could not be read (it may be encrypted).");
                break;
            case kPageReplaceSizeMismatch:
                msg = "目标页和来源页的尺寸、方向及坐标变换必须一致。";
                break;
            default:
                msg = "替换失败。请检查页面状态；如有异常，请勿覆盖原文件。";
                break;
        }
    }
    if (EngineMupdfPageEditRecoveryRequired(job->engine)) {
        msg = "页面编辑或缓存刷新异常。已禁止继续页面编辑及覆盖原文件；请另存为新文件并重新打开检查。";
    }
    MessageBoxWarning(job->win->hwndFrame, msg, _TRA("Pages"));
}

static void PageEditFinished(PageEditJob* job) {
    AutoDelete cleanup(job);
    if (!IsMainWindowValid(job->win)) return;
    job->win->pageEditInProgress = false;
    if (job->ownerEnabled && IsWindow(job->owner)) EnableWindow(job->owner, TRUE);
    // A tab may cease to be current while remaining alive. Restore its own
    // model before deciding whether to touch current-window UI.
    WindowTab* tab = nullptr;
    for (WindowTab* candidate : job->win->Tabs()) {
        if (candidate == job->tab && candidate->AsFixed() == job->dm && candidate->GetEngine() == job->engine) {
            tab = candidate;
            break;
        }
    }
    if (!tab) return;
    logfa("PageEditFinished: action=%d ok=%d tab=%p current=%p dm=%p\n", (int)job->action, (int)job->ok,
          (void*)tab, (void*)job->win->CurrentTab(), (void*)job->dm);
    job->dm->pauseRendering = job->paused;
    if (EngineMupdfPageEditRecoveryRequired(job->engine)) {
        // The document may have committed but its cached page indices may be
        // invalid. Do not refresh or resume rendering from that stale state.
        job->dm->pauseRendering = true;
        PageEditReportFailure(job);
        ToolbarUpdateStateForWindow(job->win, false);
        return;
    }
    if (tab != job->win->CurrentTab()) {
        if (job->ok && IsPageEditMutation(job->action)) {
            gRenderCache->FreeForDisplayModel(job->dm);
            job->dm->RefreshPageStructure(job->gotoPage);
            tab->askedToSaveAnnotations = false;
        }
        // The owning tab is no longer visible. Do not silently swallow a failed
        // transaction: the user can switch away while the worker is running and
        // still needs to know that the original file must be checked.
        if (!job->ok) {
            PageEditReportFailure(job);
            if (job->win->hwndSidebarThumbs) {
                InvalidateRect(job->win->hwndSidebarThumbs, nullptr, FALSE);
            }
        }
        return;
    }

    if (job->action == PageEditActCopy || job->action == PageEditActCut) {
        if (job->ok) {
            job->ok = WritePageClipboardData(job->win->hwndFrame, job->clipboard);
        }
        if (job->ok && job->action == PageEditActCut) {
            // Only remove pages after the clipboard owns the copied PDF.
            PageEditDelete(job->win, job->pages);
            return;
        }
    }

    if (job->ok && job->action == PageEditActExtract) {
        // Preserve the original toolbar extraction behavior: open the output.
        LoadArgs args(job->path, job->win);
        StartLoadDocument(&args);
        return;
    }
    if (job->ok && IsPageEditMutation(job->action)) {
        PageEditRefresh(job->win, job->dm, job->tab, job->gotoPage, true);
    }

    if (!job->ok) {
        PageEditReportFailure(job);
    }
    if (!job->ok && job->win->hwndSidebarThumbs) {
        InvalidateRect(job->win->hwndSidebarThumbs, nullptr, FALSE);
    }
    ToolbarUpdateStateForWindow(job->win, false);
}

static void PageEditWorker(PageEditJob* job) {
    EngineBase* engine = job->engine;
#ifndef NDEBUG
    // Test-only delay so lifecycle tests can close, switch or reload while the
    // worker is still inside the page transaction. Not compiled into Release.
    char delaySpec[32]{};
    if (GetEnvironmentVariableA("SUMATRA_TEST_PAGEEDIT_DELAY_MS", delaySpec, dimof(delaySpec)) > 0) {
        int delayMs = atoi(delaySpec);
        if (delayMs > 0 && delayMs < 60000) {
            Sleep((DWORD)delayMs);
        }
    }
#endif
    if (IsPageEditMutation(job->action) &&
        (!gRenderCache->WaitForRenderingComplete(job->dm) || !SidebarThumbsWaitForRendering(engine))) {
        uitask::Post(MkFunc0<PageEditJob>(PageEditFinished, job), "PageEditFinished");
        return;
    }
    switch (job->action) {
        case PageEditActUndo:
            job->ok = EngineMupdfUndoPageOrder(engine);
            break;
        case PageEditActRedo:
            job->ok = EngineMupdfRedoPageEdit(engine);
            break;
        case PageEditActRotateLeft:
            job->ok = EngineMupdfRotatePages(engine, job->pages, -90);
            break;
        case PageEditActRotateRight:
            job->ok = EngineMupdfRotatePages(engine, job->pages, 90);
            break;
        case PageEditActInsertBlank:
            job->ok = EngineMupdfInsertBlankPages(engine, job->at, (int)job->pages.Size());
            break;
        case PageEditActCopy:
            job->clipboard = EngineMupdfCopyPages(engine, job->pages);
            job->ok = job->clipboard.size() > 0;
            break;
        case PageEditActCut:
            job->clipboard = EngineMupdfCopyPages(engine, job->pages);
            job->ok = job->clipboard.size() > 0;
            break;
        case PageEditActExtract:
            job->clipboard = EngineMupdfCopyPages(engine, job->pages);
            job->ok = PageEditWriteExtractedPages(job->path, engine->FilePath(), job->clipboard, job->allowOverwrite);
            break;
        case PageEditActDelete:
            job->ok = EngineMupdfEditPageOrder(engine, job->order, ByteSlice(), 0);
            break;
        case PageEditActInsert: {
            // This dialog accepts PDF files only. The engine validates the PDF and
            // selected pages; do not duplicate the entire source via image import.
            ByteSlice source = file::ReadFile(job->path);
            if (!source.size()) break;
            job->ok = EngineMupdfEditPageOrder(engine, job->order, source, job->at, &job->sourcePages);
            source.Free();
            break;
        }
        case PageEditActReplace: {
            job->data = file::ReadFile(job->path);
            if (!job->data.size()) {
                job->result = kPageReplaceSourceError;
                break;
            }
            job->result = EngineMupdfReplacePages(engine, job->pages, job->data, job->sourcePages);
            job->ok = job->result == kPageReplaceOk;
            break;
        }
    }
    uitask::Post(MkFunc0<PageEditJob>(PageEditFinished, job), "PageEditFinished");
}

static void StartPageEditJob(PageEditJob* job, MainWindow* win) {
    if (!PageEditAvailable(win)) { delete job; return; }
    bool mutates = IsPageEditMutation(job->action);
    WindowTab* tab = win->CurrentTab();
    EngineBase* engine = tab->GetEngine();
    job->tab = tab;
    job->dm = tab->AsFixed();
    job->engine = engine;
    engine->AddRef();
    u32 pageVersion = EngineMupdfPageStructureVersion(engine);
    auto sameDocument = [&] {
        return IsMainWindowValid(win) && !win->pageEditInProgress && win->CurrentTab() == tab &&
               tab->AsFixed() == job->dm && tab->GetEngine() == engine &&
               EngineMupdfPageStructureVersion(engine) == pageVersion;
    };
    if (mutates && (!PageEditValidate(win, true) || !PageEditConfirmSignature(win))) { delete job; return; }
    if (!sameDocument()) { delete job; return; }
    job->owner = win->hwndFrame;
    job->win = win;
    // Insertions may deliberately select the first page beyond the old end.
    job->gotoPage = std::max(1, job->gotoPage);

    AbortFinding(win, true, true, true);
    if (!sameDocument()) { delete job; return; }
    SendMessageW(win->hwndFrame, WM_COMMAND, CmdStopReadAloud, 0);
    DeleteSelectionToolbar(win);
    DeleteOldSelectionInfo(win, true);
    win->annotationUnderCursor = nullptr;
    win->linkOnLastButtonDown = nullptr;
    win->imageDragElement = nullptr;
    if (mutates) {
        EndFreeTextInPlaceEditForTab(tab, true);
        CloseAndDeleteEditAnnotationsWindow(tab);
        tab->selectedAnnotation = nullptr;
        ClearPdfDeletedAnnotCovers(tab);
        ClearPdfMarkupOverlays(tab);
    }

    if (!sameDocument()) {
        delete job;
        return;
    }
    win->pageEditInProgress = true;
    job->paused = job->dm->pauseRendering;
    job->dm->pauseRendering = true;
    job->ownerEnabled = IsWindowEnabled(job->owner);
    EnableWindow(job->owner, FALSE);
    if (mutates) {
        EngineMupdfInvalidatePageStructurePreview(engine);
    }
    gRenderCache->CancelRendering(job->dm);
    RunAsync(MkFunc0<PageEditJob>(PageEditWorker, job), "PageEdit");
}

void PageEditDelete(MainWindow* win, Vec<int> pages) {
    if (!PageEditValidate(win, true) || pages.IsEmpty()) return;
    WindowTab* tab = win->CurrentTab();
    EngineBase* engine = tab->GetEngine();
    engine->AddRef();
    defer { engine->Release(); };
    u32 pageVersion = EngineMupdfPageStructureVersion(engine);
    int pageCount = engine->PageCount();
    Vec<int> unique;
    for (int p = 1; p <= pageCount; p++) {
        if (pages.Contains(p)) unique.Append(p);
    }
    if (unique.IsEmpty()) return;
    if ((int)unique.Size() >= pageCount) {
        MessageBoxWarning(win->hwndFrame, _TRA("Keep at least one page in the document."), _TRA("Pages"));
        return;
    }
    if (AppMessageBoxW(win->hwndFrame, ToWStrTemp(str::FormatTemp(_TRA("Delete %d selected page(s)?"), unique.Size())),
                       _TRW("Delete pages"), MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2) != IDYES) {
        return;
    }
    if (!IsMainWindowValid(win) || win->CurrentTab() != tab || tab->GetEngine() != engine ||
        EngineMupdfPageStructureVersion(engine) != pageVersion) return;
    auto* job = new PageEditJob;
    job->action = PageEditActDelete;
    job->pages = unique;
    for (int p = 1; p <= pageCount; p++) {
        if (!unique.Contains(p)) job->order.Append(p);
    }
    job->gotoPage = limitValue(unique[0], 1, pageCount - (int)unique.Size());
    StartPageEditJob(job, win);
}

void PageEditRotate(MainWindow* win, Vec<int> pages, bool clockwise) {
    if (!PageEditValidate(win, false) || pages.IsEmpty()) return;
    auto* job = new PageEditJob;
    job->action = clockwise ? PageEditActRotateRight : PageEditActRotateLeft;
    job->pages = pages;
    job->gotoPage = pages[0];
    StartPageEditJob(job, win);
}

void PageEditInsertBlank(MainWindow* win, int at, int count) {
    if (!PageEditValidate(win, false) || count < 1) return;
    auto* job = new PageEditJob;
    job->action = PageEditActInsertBlank;
    job->at = limitValue(at, 0, win->ctrl->PageCount());
    for (int i = 0; i < count; i++) job->pages.Append(0);
    job->gotoPage = job->at + 1;
    StartPageEditJob(job, win);
}

void PageEditInsert(MainWindow* win, int at, const char* path, Vec<int> sourcePages) {
    if (!PageEditValidate(win, true) || str::IsEmpty(path) || sourcePages.IsEmpty()) return;
    auto* job = new PageEditJob;
    job->action = PageEditActInsert;
    job->path.Set(str::Dup(path));
    job->at = limitValue(at, 0, win->ctrl->PageCount());
    job->sourcePages = sourcePages;
    for (int p = 1; p <= win->ctrl->PageCount(); p++) job->order.Append(p);
    job->gotoPage = job->at + 1;
    StartPageEditJob(job, win);
}

void PageEditReplace(MainWindow* win, Vec<int> targets, const char* path, Vec<int> sourcePages) {
    if (!PageEditValidate(win, false)) return;
    if (targets.IsEmpty() || sourcePages.IsEmpty() || str::IsEmpty(path)) {
        MessageBoxWarning(win->hwndFrame, _TRA("The page ranges are not valid."), _TRA("Pages"));
        return;
    }
    auto* job = new PageEditJob;
    job->action = PageEditActReplace;
    job->path.Set(str::Dup(path));
    job->pages = targets;
    job->sourcePages = sourcePages;
    job->gotoPage = targets[0];
    StartPageEditJob(job, win);
}

void PageEditExtract(MainWindow* win, Vec<int> pages, const char* path, bool allowOverwrite) {
    if (!PageEditAvailable(win) || pages.IsEmpty() || str::IsEmpty(path)) return;
    auto* engine = win->CurrentTab()->GetEngine();
    if (path::IsSame(path, engine->FilePath()) || path::IsSameFileIdentity(path, engine->FilePath())) {
        MessageBoxWarning(win->hwndFrame, _TRA("Choose a different file for extracted pages."), _TRA("Pages"));
        return;
    }
    auto* job = new PageEditJob;
    job->action = PageEditActExtract;
    job->allowOverwrite = allowOverwrite;
    job->pages = pages;
    job->path.Set(str::Dup(path));
    StartPageEditJob(job, win);
}

void PageEditUndo(MainWindow* win) {
    if (!PageEditCanUndo(win)) return;
    auto* job = new PageEditJob;
    job->action = PageEditActUndo;
    job->gotoPage = win->ctrl->CurrentPageNo();
    StartPageEditJob(job, win);
}

void PageEditRedo(MainWindow* win) {
    if (!PageEditCanRedo(win)) return;
    auto* job = new PageEditJob;
    job->action = PageEditActRedo;
    job->gotoPage = win->ctrl->CurrentPageNo();
    StartPageEditJob(job, win);
}

// --- "Insert pages / Replace pages" dialog ---

struct PagesFromFileDlg {
    MainWindow* win = nullptr;
    WindowTab* tab = nullptr;
    EngineBase* engine = nullptr;
    u32 pageVersion = 0;
    ~PagesFromFileDlg() {
        if (engine) engine->Release();
    }
    HWND hwnd = nullptr, hTarget = nullptr, hPath = nullptr, hSource = nullptr;
    HWND hBrowse = nullptr, hOk = nullptr, hCancel = nullptr, hHint = nullptr, hPreview = nullptr;
    int sourceCount = -1;
    bool pageCountChanges = false;
    HFONT font = nullptr;
    int mode = 0; // 0 = insert after page, 1 = replace selected range
    Vec<int> targets;
    Vec<int> outTargets, outSourcePages;
    AutoFreeStr outPath;
    bool confirmed = false;
};

static constexpr const WCHAR* kPagesFromFileClass = L"SUMATRA_PAGES_FROM_FILE";

static void PagesFromFileLayout(PagesFromFileDlg* dlg) {
    if (!dlg || !dlg->hwnd) return;
    RECT rc{};
    GetClientRect(dlg->hwnd, &rc);
    int pad = DpiScale(dlg->hwnd, 14);
    int rowH = DpiScale(dlg->hwnd, 26);
    int gap = DpiScale(dlg->hwnd, 10);
    int labelW = DpiScale(dlg->hwnd, 120);
    int btnW = DpiScale(dlg->hwnd, 92);
    int btnH = DpiScale(dlg->hwnd, 28);
    int browseW = DpiScale(dlg->hwnd, 34);
    int w = rc.right - 2 * pad;
    int x = pad, y = pad;
    int editX = pad + labelW + gap;
    int editW = rc.right - pad - editX;
    MoveWindow(GetDlgItem(dlg->hwnd, 1001), x, y + DpiScale(dlg->hwnd, 4), labelW, rowH, TRUE);
    MoveWindow(dlg->hTarget, editX, y, editW, rowH, TRUE);
    y += rowH + gap;
    MoveWindow(GetDlgItem(dlg->hwnd, 1002), x, y + DpiScale(dlg->hwnd, 4), labelW, rowH, TRUE);
    MoveWindow(dlg->hPath, editX, y, editW - browseW - gap, rowH, TRUE);
    MoveWindow(dlg->hBrowse, editX + editW - browseW, y, browseW, rowH, TRUE);
    y += rowH + gap;
    MoveWindow(GetDlgItem(dlg->hwnd, 1003), x, y + DpiScale(dlg->hwnd, 4), labelW, rowH, TRUE);
    MoveWindow(dlg->hSource, editX, y, editW, rowH, TRUE);
    y += rowH + gap;
    if (dlg->hPreview) {
        MoveWindow(dlg->hPreview, x, y, w, rowH * 2, TRUE);
        y += rowH * 2 + gap;
    }
    MoveWindow(dlg->hHint, x, y, w, rowH * 2, TRUE);
    int by = rc.bottom - pad - btnH;
    int bx = rc.right - pad - btnW;
    MoveWindow(dlg->hCancel, bx, by, btnW, btnH, TRUE);
    bx -= btnW + gap;
    MoveWindow(dlg->hOk, bx, by, btnW, btnH, TRUE);
}

static void PagesFromFileBrowse(PagesFromFileDlg* dlg) {
    WCHAR path[MAX_PATH]{};
    OPENFILENAMEW ofn{sizeof(ofn)};
    ofn.hwndOwner = dlg->hwnd;
    ofn.lpstrFile = path;
    ofn.nMaxFile = dimof(path);
    ofn.lpstrFilter = L"PDF documents\0*.pdf\0All files\0*.*\0\0";
    ofn.lpstrDefExt = L"pdf";
    ofn.Flags = OFN_EXPLORER | OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST;
    if (!AppGetOpenFileNameW(&ofn)) return;
    SetWindowTextW(dlg->hPath, path);
}

static bool PagesFromFileReadInt(HWND hwnd, int* out) {
    WCHAR buf[128]{};
    GetWindowTextW(hwnd, buf, dimof(buf));
    const char* s = ToUtf8Temp(buf);
    if (str::IsEmptyOrWhiteSpace(s)) return false;
    int v = -1;
    if (!str::Parse(s, "%d%$", &v)) return false;
    *out = v;
    return true;
}

static bool PagesFromFileReadRange(HWND edit, int count, Vec<int>& pages, bool blankMeansAll = false) {
    if (count < 1) return false;
    WCHAR buf[256]{};
    GetWindowTextW(edit, buf, dimof(buf));
    const char* value = ToUtf8Temp(buf);
    if (blankMeansAll && str::IsEmptyOrWhiteSpace(value)) {
        for (int p = 1; p <= count; p++) pages.Append(p);
        return true;
    }
    return ParsePdfPageList(value, count, pages);
}

static void PagesFromFileUpdatePreview(PagesFromFileDlg* dlg, bool sourceChanged) {
    if (!dlg->hPreview || !dlg->hOk) return;
    WCHAR path[MAX_PATH]{};
    GetWindowTextW(dlg->hPath, path, dimof(path));
    const char* pathUtf8 = ToUtf8Temp(path);
    if (sourceChanged) {
        dlg->sourceCount = file::Exists(pathUtf8) ? EngineMupdfGetFilePageCount(dlg->engine, pathUtf8) : -1;
    }
    int total = dlg->engine->PageCount();
    Vec<int> targets, sources;
    bool valid = PagesFromFileReadRange(dlg->hTarget, total, targets) &&
                 PagesFromFileReadRange(dlg->hSource, dlg->sourceCount, sources, true);
    dlg->pageCountChanges = valid && targets.Size() != sources.Size();
    EnableWindow(dlg->hOk, valid);
    if (!valid) {
        const WCHAR* hint = str::IsEmptyOrWhiteSpace(pathUtf8) ? L"请选择源 PDF，以预览替换后的页数。"
                            : dlg->sourceCount < 1             ? L"源 PDF 无法读取或需要密码。"
                                                               : L"请输入有效的目标页码和源页码范围。";
        SetWindowTextW(dlg->hPreview, hint);
        InvalidateRect(dlg->hPreview, nullptr, FALSE);
        return;
    }
    const char* details = targets.Size() > sources.Size()
                              ? "多出的目标页及其批注将删除，指向这些页的书签或链接可能失效。"
                          : targets.Size() < sources.Size() ? "多出的源页将插在最后一个目标页之后。"
                                                            : "";
    const char* summary = str::FormatTemp("选中 %d 页，替换为 %d 页；文档总页数：%d → %d 页。\n%s", targets.Size(),
                                          sources.Size(), total, total - targets.Size() + sources.Size(), details);
    SetWindowTextW(dlg->hPreview, ToWStrTemp(summary));
    InvalidateRect(dlg->hPreview, nullptr, FALSE);
}

static bool PagesFromFileOnOk(PagesFromFileDlg* dlg) {
    if (!IsMainWindowValid(dlg->win) || dlg->win->CurrentTab() != dlg->tab ||
        dlg->tab->GetEngine() != dlg->engine ||
        EngineMupdfPageStructureVersion(dlg->engine) != dlg->pageVersion) {
        DestroyWindow(dlg->hwnd);
        return false;
    }
    EngineBase* engine = dlg->engine;
    int pageCount = engine->PageCount();
    WCHAR pathBuf[MAX_PATH]{};
    GetWindowTextW(dlg->hPath, pathBuf, dimof(pathBuf));
    const char* path = ToUtf8Temp(pathBuf);
    if (str::IsEmptyOrWhiteSpace(path)) {
        MessageBoxWarning(dlg->hwnd, "请先选择来源 PDF 文件。", "页面");
        return false;
    }
    int sourceCount = EngineMupdfGetFilePageCount(engine, path);
    if (sourceCount < 1) {
        MessageBoxWarning(dlg->hwnd, "无法读取来源 PDF（可能已加密或文件损坏）。", "页面");
        return false;
    }
    if (dlg->mode == 1 && sourceCount != dlg->sourceCount) {
        // The file changed since preview. Show the new counts before allowing it.
        dlg->sourceCount = sourceCount;
        PagesFromFileUpdatePreview(dlg, false);
        return false;
    }
    Vec<int> sourcePages;
    if (!PagesFromFileReadRange(dlg->hSource, sourceCount, sourcePages, true)) {
        MessageBoxWarning(dlg->hwnd, "来源页码范围无效。", "页面");
        return false;
    }

    Vec<int> targets;
    if (dlg->mode == 0) {
        int afterPage = 0;
        if (!PagesFromFileReadInt(dlg->hTarget, &afterPage) || afterPage < 0 || afterPage > pageCount) {
            MessageBoxWarning(dlg->hwnd, "插入位置无效。", "页面");
            return false;
        }
        targets.Append(afterPage);
    } else {
        if (!PagesFromFileReadRange(dlg->hTarget, pageCount, targets)) {
            MessageBoxWarning(dlg->hwnd, "目标页码范围无效。", "页面");
            return false;
        }
    }
    dlg->outTargets = targets;
    dlg->outSourcePages = sourcePages;
    dlg->outPath.Set(str::Dup(path));
    dlg->confirmed = true;
    DestroyWindow(dlg->hwnd);
    return true;
}

static LRESULT CALLBACK PagesFromFileProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    auto* dlg = (PagesFromFileDlg*)GetWindowLongPtrW(hwnd, GWLP_USERDATA);
    switch (msg) {
        case WM_COMMAND: {
            if (!dlg) break;
            HWND control = (HWND)lp;
            if (control && HIWORD(wp) == EN_CHANGE &&
                (control == dlg->hPath || control == dlg->hTarget || control == dlg->hSource)) {
                PagesFromFileUpdatePreview(dlg, control == dlg->hPath);
                return 0;
            }
            if (control == dlg->hBrowse && HIWORD(wp) == BN_CLICKED) {
                PagesFromFileBrowse(dlg);
                return 0;
            }
            if ((HWND)lp == dlg->hOk) {
                PagesFromFileOnOk(dlg);
                return 0;
            }
            if ((HWND)lp == dlg->hCancel) {
                DestroyWindow(hwnd);
                return 0;
            }
            break;
        }
        case WM_DRAWITEM: {
            auto* item = (DRAWITEMSTRUCT*)lp;
            if (!dlg || item->hwndItem != dlg->hPreview) break;
            HDC dc = item->hDC;
            int saved = SaveDC(dc);
            SetDCBrushColor(dc, AppDialogPanelBackgroundColor());
            FillRect(dc, &item->rcItem, (HBRUSH)GetStockObject(DC_BRUSH));
            SetBkMode(dc, TRANSPARENT);
            COLORREF warning = ThemeUsesDarkChrome() ? RGB(255, 138, 128) : RGB(165, 20, 20);
            SetTextColor(dc, dlg->pageCountChanges ? warning : ThemeWindowTextColor());
            SelectObject(dc, GetWindowFont(dlg->hPreview));
            WCHAR value[256]{};
            GetWindowTextW(dlg->hPreview, value, dimof(value));
            RECT box = item->rcItem;
            DrawTextW(dc, value, -1, &box, DT_NOPREFIX | DT_WORDBREAK);
            RestoreDC(dc, saved);
            return TRUE;
        }
        case WM_SIZE:
            PagesFromFileLayout(dlg);
            return 0;
        case WM_CLOSE:
            DestroyWindow(hwnd);
            return 0;
        case WM_NCDESTROY:
            // GetDefaultGuiFont() returns a font owned by the shared font cache.
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
            return DefWindowProc(hwnd, msg, wp, lp);
    }
    return DefWindowProc(hwnd, msg, wp, lp);
}

static void ShowPagesFromFileDialog(MainWindow* win, int mode, Vec<int> targets) {
    if (!PageEditAvailable(win)) return;
    static bool classRegistered = false;
    if (!classRegistered) {
        WNDCLASSEXW wc{};
        wc.cbSize = sizeof(wc);
        wc.style = CS_HREDRAW | CS_VREDRAW;
        wc.lpfnWndProc = PagesFromFileProc;
        wc.hInstance = GetModuleHandleW(nullptr);
        wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
        wc.hbrBackground = (HBRUSH)(COLOR_BTNFACE + 1);
        wc.lpszClassName = kPagesFromFileClass;
        RegisterClassExW(&wc);
        classRegistered = true;
    }

    int dlgW = DpiScale(win->hwndFrame, 620);
    int dlgH = DpiScale(win->hwndFrame, mode == 0 ? 300 : 340);
    auto* dlg = new PagesFromFileDlg;
    dlg->win = win;
    dlg->tab = win->CurrentTab();
    dlg->engine = dlg->tab->GetEngine();
    dlg->engine->AddRef();
    dlg->pageVersion = EngineMupdfPageStructureVersion(dlg->engine);
    dlg->mode = mode;
    dlg->targets = targets;
    dlg->font = GetDefaultGuiFont();
    HINSTANCE h = GetModuleHandleW(nullptr);
    HWND hwnd = CreateWindowExW(WS_EX_DLGMODALFRAME, kPagesFromFileClass, mode == 0 ? L"插入页面" : L"替换页面",
                                WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU, CW_USEDEFAULT, CW_USEDEFAULT, dlgW, dlgH,
                                win->hwndFrame, nullptr, h, dlg);
    if (!hwnd) {
        delete dlg;
        return;
    }
    dlg->hwnd = hwnd;
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, (LONG_PTR)dlg);

    TempStr targetText = mode == 0
                             ? str::FormatTemp("%d", targets.IsEmpty() ? win->ctrl->CurrentPageNo() : targets[0])
                             : FormatPdfPageListTemp(targets);
    auto makeLabel = [&](int id, const WCHAR* text) {
        HWND st = CreateWindowExW(0, L"STATIC", text, WS_CHILD | WS_VISIBLE | SS_LEFT, 0, 0, 10, 10, hwnd,
                                  (HMENU)(INT_PTR)id, h, nullptr);
        SendMessageW(st, WM_SETFONT, (WPARAM)dlg->font, TRUE);
        return st;
    };
    makeLabel(1001, mode == 0 ? L"插入到第 N 页之后：" : L"目标页码范围：");
    makeLabel(1002, L"来源 PDF 文件：");
    makeLabel(1003, L"来源页码范围：");

    dlg->hTarget = CreateWindowExW(WS_EX_CLIENTEDGE, WC_EDITW, ToWStrTemp(targetText),
                                   WS_CHILD | WS_VISIBLE | ES_AUTOHSCROLL, 0, 0, 10, 10, hwnd, nullptr, h, nullptr);
    dlg->hPath = CreateWindowExW(WS_EX_CLIENTEDGE, WC_EDITW, L"", WS_CHILD | WS_VISIBLE | ES_AUTOHSCROLL, 0, 0, 10, 10,
                                 hwnd, nullptr, h, nullptr);
    dlg->hSource = CreateWindowExW(WS_EX_CLIENTEDGE, WC_EDITW, L"1-", WS_CHILD | WS_VISIBLE | ES_AUTOHSCROLL, 0, 0, 10,
                                   10, hwnd, nullptr, h, nullptr);
    dlg->hBrowse = CreateWindowExW(0, L"BUTTON", L"...", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON, 0, 0, 10, 10, hwnd,
                                   nullptr, h, nullptr);
    for (HWND e : {dlg->hTarget, dlg->hPath, dlg->hSource, dlg->hBrowse}) {
        SendMessageW(e, WM_SETFONT, (WPARAM)dlg->font, TRUE);
    }
    if (mode == 1) {
        dlg->hPreview = CreateWindowExW(0, L"STATIC", L"", WS_CHILD | WS_VISIBLE | SS_OWNERDRAW, 0, 0, 10, 10, hwnd,
                                        (HMENU)(INT_PTR)1004, h, nullptr);
        SendMessageW(dlg->hPreview, WM_SETFONT, (WPARAM)dlg->font, TRUE);
    }
    dlg->hHint = CreateWindowExW(0, L"STATIC",
                                 L"保留目标页的书签、内部链接和批注；来源页必须与目标页尺寸、方向一致。"
                                 L"替换为整页事务，可一次撤销。",
                                 WS_CHILD | WS_VISIBLE | SS_LEFT, 0, 0, 10, 10, hwnd, nullptr, h, nullptr);
    SetWindowTextW(dlg->hHint, mode == 0 ? L"源页码可输入范围（如 1-3、5，逗号用半角）；留空表示全部。"
                                         : L"按页码顺序替换；配对页须同尺寸、同方向，保留原页书签、链接和批注。"
                                           L"整次替换可一键撤销。");
    SendMessageW(dlg->hHint, WM_SETFONT, (WPARAM)dlg->font, TRUE);
    dlg->hOk = CreateWindowExW(0, L"BUTTON", L"确定", WS_CHILD | WS_VISIBLE | BS_DEFPUSHBUTTON, 0, 0, 10, 10, hwnd,
                               nullptr, h, nullptr);
    dlg->hCancel = CreateWindowExW(0, L"BUTTON", L"取消", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON, 0, 0, 10, 10, hwnd,
                                   nullptr, h, nullptr);
    SendMessageW(dlg->hOk, WM_SETFONT, (WPARAM)dlg->font, TRUE);
    SendMessageW(dlg->hCancel, WM_SETFONT, (WPARAM)dlg->font, TRUE);

    CenterDialog(hwnd, win->hwndFrame);
    AppDialogUseStandardControls(hwnd);
    AppDialogApplyChrome(hwnd);
    PagesFromFileLayout(dlg);
    PagesFromFileUpdatePreview(dlg, true);
    ShowWindow(hwnd, SW_SHOW);
    SetFocus(dlg->hTarget);

    HWND owner = win->hwndFrame;
    bool ownerEnabled = IsWindowEnabled(owner);
    EnableWindow(owner, FALSE);
    MSG msg{};
    while (IsWindow(hwnd)) {
        BOOL status = GetMessageW(&msg, nullptr, 0, 0);
        if (status <= 0) {
            dlg->confirmed = false;
            if (status == 0) PostQuitMessage((int)msg.wParam);
            break;
        }
        if (!IsDialogMessageW(hwnd, &msg)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
    if (IsWindow(hwnd)) DestroyWindow(hwnd);
    bool sameDocument = IsMainWindowValid(win) && win->hwndFrame == owner &&
                        win->CurrentTab() == dlg->tab && dlg->tab->GetEngine() == dlg->engine &&
                        EngineMupdfPageStructureVersion(dlg->engine) == dlg->pageVersion;
    if (IsMainWindowValid(win) && win->hwndFrame == owner && ownerEnabled) {
        EnableWindow(owner, TRUE);
        SetForegroundWindow(owner);
    }

    bool confirmed = dlg->confirmed && sameDocument;
    Vec<int> outTargets = dlg->outTargets;
    Vec<int> outSourcePages = dlg->outSourcePages;
    AutoFreeStr outPath;
    outPath.Set(dlg->outPath.Release());
    delete dlg;

    if (!confirmed) return;
    if (mode == 0) {
        PageEditInsert(win, outTargets[0], outPath.Get(), outSourcePages);
    } else {
        PageEditReplace(win, outTargets, outPath.Get(), outSourcePages);
    }
}

void PageEditShowInsertDialog(MainWindow* win, int pageNo) {
    Vec<int> targets;
    targets.Append(pageNo > 0 ? pageNo : (win && win->ctrl ? win->ctrl->CurrentPageNo() : 1));
    ShowPagesFromFileDialog(win, 0, targets);
}

void PageEditShowReplaceDialog(MainWindow* win, int pageNo) {
    if (pageNo > 0) {
        Vec<int> targets;
        targets.Append(pageNo);
        ShowPagesFromFileDialog(win, 1, targets);
        return;
    }
    Vec<int> targets = PageEditSelectedOrCurrent(win, 0);
    ShowPagesFromFileDialog(win, 1, targets);
}
