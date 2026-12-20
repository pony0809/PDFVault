import Foundation

/// 所有 PDF 和資料夾都直接存在 App 的 Documents 資料夾。
/// Info.plist 開了 UIFileSharingEnabled + LSSupportsOpeningDocumentsInPlace，
/// 所以 iPhone「檔案」App →「我的 iPhone」→「PDF 收納」看到的就是同一份內容。
enum FileStore {
    /// 共享區：Documents，「檔案」App 看得到
    static let root: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    /// 私人區：Application Support/Private，只有這個 App 看得到
    static let privateRoot: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Private", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    /// 從其他 App 分享進來時，iOS 會先把檔案放在 Documents/Inbox。
    /// 這個資料夾歸系統管理，App 不能刪，所以不顯示，裡面的 PDF 會搬到最上層。
    static let inbox: URL = root.appendingPathComponent("Inbox", isDirectory: true)
    private static var fm: FileManager { .default }

    static func isInbox(_ url: URL) -> Bool {
        isSameFolder(url, inbox)
    }

    static func isInside(_ url: URL, _ folder: URL) -> Bool {
        let folderPath = folder.resolvingSymlinksInPath().path + "/"
        return url.resolvingSymlinksInPath().path.hasPrefix(folderPath)
    }

    static func isPrivate(_ url: URL) -> Bool {
        isSameFolder(url, privateRoot) || isInside(url, privateRoot)
    }

    /// 這個檔案或資料夾所屬區域的最上層
    static func areaRoot(of url: URL) -> URL {
        isPrivate(url) ? privateRoot : root
    }

    static func isAreaRoot(_ url: URL) -> Bool {
        isSameFolder(url, root) || isSameFolder(url, privateRoot)
    }

    /// 在共享區與私人區之間搬移（放到另一區的最上層）
    static func moveToOtherArea(_ url: URL) throws {
        try move(url, to: isPrivate(url) ? root : privateRoot)
    }

    static func isInsideInbox(_ url: URL) -> Bool {
        let inboxPath = inbox.resolvingSymlinksInPath().path + "/"
        return url.resolvingSymlinksInPath().path.hasPrefix(inboxPath)
    }

    /// 把 Inbox 裡的 PDF 搬到最上層，回傳搬了幾個
    @discardableResult
    static func collectInbox() -> Int {
        let urls = (try? fm.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil,
                                                options: [.skipsHiddenFiles])) ?? []
        var moved = 0
        for url in urls where url.pathExtension.lowercased() == "pdf" {
            let base = sanitize(url.deletingPathExtension().lastPathComponent)
            let destination = uniqueURL(base: base.isEmpty ? "未命名" : base, ext: "pdf", in: root)
            if (try? fm.moveItem(at: url, to: destination)) != nil {
                moved += 1
            }
        }
        return moved
    }

    // MARK: - 讀取

    static func contents(of folder: URL) -> (folders: [FolderRef], pdfs: [PDFRef]) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let urls = (try? fm.contentsOfDirectory(at: folder,
                                                includingPropertiesForKeys: keys,
                                                options: [.skipsHiddenFiles])) ?? []
        var folders: [FolderRef] = []
        var pdfs: [PDFRef] = []
        for url in urls {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true {
                if isInbox(url) { continue }
                folders.append(FolderRef(url: url))
            } else if url.pathExtension.lowercased() == "pdf" {
                pdfs.append(PDFRef(url: url,
                                   size: Int64(values?.fileSize ?? 0),
                                   modified: values?.contentModificationDate ?? .distantPast))
            }
        }
        folders.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        pdfs.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return (folders, pdfs)
    }

    /// 資料夾裡（含子資料夾）的 PDF 數量
    static func pdfCount(in folder: URL) -> Int {
        guard let e = fm.enumerator(at: folder, includingPropertiesForKeys: nil,
                                    options: [.skipsHiddenFiles]) else { return 0 }
        var count = 0
        for case let url as URL in e where url.pathExtension.lowercased() == "pdf" {
            count += 1
        }
        return count
    }

    /// 某一區裡所有資料夾（不含最上層），給「搬移到…」用
    static func allFolders(in areaRoot: URL) -> [FolderRef] {
        guard let e = fm.enumerator(at: areaRoot, includingPropertiesForKeys: [.isDirectoryKey],
                                    options: [.skipsHiddenFiles]) else { return [] }
        var result: [FolderRef] = []
        for case let url as URL in e {
            if isInbox(url) {
                e.skipDescendants()
                continue
            }
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                result.append(FolderRef(url: url))
            }
        }
        return result
    }

    /// 例如「工作 / 合約」
    static func displayPath(of url: URL) -> String {
        let rootPath = areaRoot(of: url).resolvingSymlinksInPath().path
        let path = url.resolvingSymlinksInPath().path
        guard path.hasPrefix(rootPath) else { return url.lastPathComponent }
        return String(path.dropFirst(rootPath.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .replacingOccurrences(of: "/", with: " / ")
    }

    static func isSameFolder(_ a: URL, _ b: URL) -> Bool {
        a.resolvingSymlinksInPath().standardizedFileURL == b.resolvingSymlinksInPath().standardizedFileURL
    }

    // MARK: - 寫入

    @discardableResult
    static func createFolder(named name: String, in parent: URL) throws -> URL {
        let clean = sanitize(name)
        let url = uniqueURL(base: clean.isEmpty ? "新資料夾" : clean, ext: nil, in: parent)
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    /// 把外部選到的 PDF 複製一份到指定資料夾，保留原檔名（重複時自動加編號）
    static func importPDF(from source: URL, into folder: URL) throws {
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        let base = sanitize(source.deletingPathExtension().lastPathComponent)
        let destination = uniqueURL(base: base.isEmpty ? "未命名" : base, ext: "pdf", in: folder)
        try fm.copyItem(at: source, to: destination)
    }

    static func rename(_ url: URL, to newName: String) throws {
        let clean = sanitize(newName)
        let isPDF = url.pathExtension.lowercased() == "pdf"
        let current = isPDF ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
        guard !clean.isEmpty, clean != current else { return }
        let destination = uniqueURL(base: clean, ext: isPDF ? "pdf" : nil, in: url.deletingLastPathComponent())
        try fm.moveItem(at: url, to: destination)
    }

    static func move(_ url: URL, to folder: URL) throws {
        guard !isSameFolder(url.deletingLastPathComponent(), folder) else { return }
        let isPDF = url.pathExtension.lowercased() == "pdf"
        let base = isPDF ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
        let destination = uniqueURL(base: base, ext: isPDF ? "pdf" : nil, in: folder)
        try fm.moveItem(at: url, to: destination)
    }

    static func delete(_ url: URL) throws {
        try fm.removeItem(at: url)
    }

    // MARK: - 工具

    /// 檔名不能有 / 和 :
    static func sanitize(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
    }

    /// 名稱重複時改成「名稱 2」「名稱 3」…
    private static func uniqueURL(base: String, ext: String?, in folder: URL) -> URL {
        func fileName(_ b: String) -> String { ext.map { "\(b).\($0)" } ?? b }
        var candidate = base
        var index = 2
        var url = folder.appendingPathComponent(fileName(candidate))
        while fm.fileExists(atPath: url.path) {
            candidate = "\(base) \(index)"
            index += 1
            url = folder.appendingPathComponent(fileName(candidate))
        }
        return url
    }
}
