/* Copyright 2022 the SumatraPDF project authors (see AUTHORS file).
   License: GPLv3 */

struct MainWindow;

void ShowPdfBakeDialog(MainWindow* win);
void ShowPdfExtractTextDialog(MainWindow* win);
void ShowPdfCompressDialog(MainWindow* win);
void ShowPdfDecompressDialog(MainWindow* win);
void ShowPdfDeletePageDialog(MainWindow* win, int initialPage = 0);
void ShowPdfExtractPagesDialog(MainWindow* win, int initialPage = 0);
void ShowPdfRotatePagesDialog(MainWindow* win);
void RefreshPdfRotatePagesTheme();
void ShowPdfEncryptDialog(MainWindow* win);
void ShowPdfDecryptDialog(MainWindow* win);
