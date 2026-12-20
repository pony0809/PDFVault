import Foundation

/// 磁碟上的一個資料夾
struct FolderRef: Hashable, Identifiable {
    let url: URL
    var id: URL { url }
    var name: String { url.lastPathComponent }
}

/// 磁碟上的一個 PDF 檔
struct PDFRef: Hashable, Identifiable {
    let url: URL
    let size: Int64
    let modified: Date
    var id: URL { url }
    var title: String { url.deletingPathExtension().lastPathComponent }
}
