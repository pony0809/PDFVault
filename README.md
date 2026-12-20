# PDF 收納 (PDFVault)

一個用 SwiftUI 寫的 iPhone app，用資料夾整理 PDF。

## 功能

- **兩個區域**
  - 共享：檔案存在 App 的 Documents，也會出現在 iPhone「檔案」App →「我的 iPhone」→「PDF 收納」
  - 私人：檔案存在 Application Support，只在 App 裡看得到；進入要 Face ID（可改用手機密碼），離開 App 自動上鎖
  - 長按 PDF 或資料夾可在兩區之間移動
- 匯入 PDF（可一次多選），保留原檔名，重名時自動加編號
- 從其他 App 分享 PDF 進來（自動從系統的 Inbox 搬到共享區）
- 建立、改名、刪除資料夾，支援子資料夾
- 第一頁縮圖、日期與檔案大小
- 用 PDFKit 閱讀，可分享
- 長按或左滑：改名、搬移、刪除
- 在「檔案」App 裡的改動，切回 App 會自動同步

## 開發環境

- Xcode 26 以上
- iOS 17 以上
- 自行建置時，請在 Signing & Capabilities 換成自己的 Team 和 Bundle Identifier

## 專案結構

| 檔案 | 說明 |
| --- | --- |
| `PDFVaultApp.swift` | App 進入點、主畫面（共享 / 私人）、Face ID、接收分享進來的 PDF |
| `FileStore.swift` | 讀寫兩個區域裡的資料夾與 PDF |
| `Models.swift` | `FolderRef`、`PDFRef` |
| `FolderContentView.swift` | 資料夾內容列表 |
| `MoveSheet.swift` | 搬移 PDF 的選單 |
| `PDFReaderView.swift` | PDF 閱讀與縮圖 |
| `Info.plist` | 開放給「檔案」App、PDF 文件類型、Face ID 說明 |
