import Foundation
import UniformTypeIdentifiers

/// 磁碟上的一個資料夾
struct FolderRef: Hashable, Identifiable {
    let url: URL
    var id: URL { url }
    var name: String { url.lastPathComponent }
}

/// 磁碟上的一個檔案（PDF、照片、影片、md…都可以）
struct FileRef: Hashable, Identifiable {
    let url: URL
    let size: Int64
    let modified: Date
    var id: URL { url }

    var ext: String { url.pathExtension.lowercased() }
    var isPDF: Bool { ext == "pdf" }
    var title: String { url.deletingPathExtension().lastPathComponent }
    var typeLabel: String { ext.isEmpty ? "檔案" : ext.uppercased() }

    /// 沒有縮圖時顯示的圖示
    var symbol: String {
        guard let type = UTType(filenameExtension: ext) else { return "doc" }
        if type.conforms(to: .pdf) { return "doc.richtext" }
        if type.conforms(to: .image) { return "photo" }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return "film" }
        if type.conforms(to: .audio) { return "waveform" }
        if type.conforms(to: .archive) { return "doc.zipper" }
        if type.conforms(to: .spreadsheet) { return "tablecells" }
        if type.conforms(to: .presentation) { return "rectangle.on.rectangle" }
        if type.conforms(to: .text) { return "doc.plaintext" }
        return "doc"
    }
}
