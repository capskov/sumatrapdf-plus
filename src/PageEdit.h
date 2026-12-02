/* Copyright 2026 the SumatraPDF project authors (see AUTHORS file).
   License: GPLv3 */

struct MainWindow;
struct WindowTab;

// Shared page-editing entry point used by the toolbar, the reader context
// menu and the thumbnail sidebar. All actions run off the UI thread and come
// back through one completion path, so every surface gets the same saving,
// undo and cache-refresh semantics.
enum PageEditAction {
    PageEditActDelete = 1,
    PageEditActRotateLeft,
    PageEditActRotateRight,
    PageEditActInsert,
    PageEditActReplace,
    PageEditActInsertBlank,
    PageEditActUndo,
    PageEditActRedo,
    PageEditActCopy,
    PageEditActCut,
};

// Page ranges accepted by the dialogs: "1", "3-7", "2,5-9,12-N".
bool ParsePdfPageList(const char* s, int pageCount, Vec<int>& pages);
TempStr FormatPdfPageListTemp(const Vec<int>& pages);

bool PageEditAvailable(MainWindow* win);
bool PageEditConfirmSignature(MainWindow* win);
bool PageEditCanUndo(MainWindow* win);
bool PageEditCanRedo(MainWindow* win);
bool PageEditHasPageClipboard();

void PageEditDelete(MainWindow* win, Vec<int> pages);
void PageEditRotate(MainWindow* win, Vec<int> pages, bool clockwise);
// path: a PDF whose sourcePages are inserted at 0-based position `at`.
void PageEditInsert(MainWindow* win, int at, const char* path, Vec<int> sourcePages);
void PageEditReplace(MainWindow* win, Vec<int> targets, const char* path, Vec<int> sourcePages);
void PageEditInsertBlank(MainWindow* win, int at, int count);
void PageEditUndo(MainWindow* win);
void PageEditRedo(MainWindow* win);

// Dialogs that ask for a source PDF and page ranges.
void PageEditShowInsertDialog(MainWindow* win, int pageNo = 0);
void PageEditShowReplaceDialog(MainWindow* win, int pageNo = 0);

// Page clipboard shared with the thumbnail sidebar.
bool WritePageClipboardData(HWND hwnd, ByteSlice data);
ByteSlice ReadPageClipboardData(HWND hwnd);

// Selected pages in the thumbnail sidebar, or the current page.
Vec<int> PageEditSelectedOrCurrent(MainWindow* win, int pageNo);
