# PDF 收納 (PDFVault)

一個用 SwiftUI 寫的 iPhone app，用資料夾整理 PDF。

## 功能

- 匯入 PDF（可一次多選），保留原檔名
- 建立、改名、刪除資料夾，支援子資料夾
- 第一頁縮圖、日期與檔案大小
- 用 PDFKit 閱讀，可分享
- 長按或左滑：改名、搬移、刪除
- 檔案直接存在 App 的 Documents 資料夾，也會出現在 iPhone「檔案」App →「我的 iPhone」→「PDF 收納」

## 開發環境

- Xcode 16 以上
- iOS 17 以上

## 專案結構

| 檔案 | 說明 |
| --- | --- |
| `PDFVaultApp.swift` | App 進入點與導覽 |
| `FileStore.swift` | 讀寫 Documents 裡的資料夾與 PDF |
| `Models.swift` | `FolderRef`、`PDFRef` |
| `FolderContentView.swift` | 資料夾內容列表 |
| `MoveSheet.swift` | 搬移 PDF 的選單 |
| `PDFReaderView.swift` | PDF 閱讀與縮圖 |
