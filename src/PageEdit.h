/* Copyright 2026 the SumatraPDF project authors (see AUTHORS file).
   License: GPLv3 */

struct MainWindow;
struct WindowTab;

// Shared page-editing entry point used by toolbar and reader context menu,
// and by the thumbnail sidebar for common actions. Legacy sidebar drag/drop,
// paste, copy and extraction still use ThumbEditJob in SidebarThumbs.cpp.
// Both controllers share the engine transactions and window busy guard.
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
    PageEditActExtract,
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
void PageEditExtract(MainWindow* win, Vec<int> pages, const char* path, bool allowOverwrite);
bool PageEditWriteExtractedPages(const char* dest, const char* source, ByteSlice data, bool allowOverwrite);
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
