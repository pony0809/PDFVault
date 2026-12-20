import Foundation

/// 檔案分兩區：
/// - 共享：App 的 Documents。Info.plist 開了 UIFileSharingEnabled + LSSupportsOpeningDocumentsInPlace，
///   所以 iPhone「檔案」App →「我的 iPhone」→「PDF 收納」看到的就是這裡。
/// - 私人：Application Support/Private，只有這個 App 看得到。
enum FileStore {
    static let root: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let privateRoot: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Private", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    /// 從其他 App 分享進來時，iOS 會先把檔案放在 Documents/Inbox。
    /// 這個資料夾歸系統管理，App 不能刪，所以不顯示，裡面的檔案會搬到共享區最上層。
    static let inbox: URL = root.appendingPathComponent("Inbox", isDirectory: true)
    private static var fm: FileManager { .default }

    // MARK: - 位置判斷

    static func isSameFolder(_ a: URL, _ b: URL) -> Bool {
        a.resolvingSymlinksInPath().standardizedFileURL == b.resolvingSymlinksInPath().standardizedFileURL
    }

    static func isInside(_ url: URL, _ folder: URL) -> Bool {
        let folderPath = folder.resolvingSymlinksInPath().path + "/"
        return url.resolvingSymlinksInPath().path.hasPrefix(folderPath)
    }

    static func isPrivate(_ url: URL) -> Bool {
        isSameFolder(url, privateRoot) || isInside(url, privateRoot)
    }

    static func areaRoot(of url: URL) -> URL {
        isPrivate(url) ? privateRoot : root
    }

    static func isAreaRoot(_ url: URL) -> Bool {
        isSameFolder(url, root) || isSameFolder(url, privateRoot)
    }

    static func isInbox(_ url: URL) -> Bool { isSameFolder(url, inbox) }
    static func isInsideInbox(_ url: URL) -> Bool { isInside(url, inbox) }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
    }

    // MARK: - 讀取

    static func contents(of folder: URL) -> (folders: [FolderRef], files: [FileRef]) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .totalFileSizeKey, .contentModificationDateKey]
        let urls = (try? fm.contentsOfDirectory(at: folder,
                                                includingPropertiesForKeys: keys,
                                                options: [.skipsHiddenFiles])) ?? []
        var folders: [FolderRef] = []
        var files: [FileRef] = []
        for url in urls {
            let values = try? url.resourceValues(forKeys: Set(keys))
            // .pages、.key 這類「套件」實際上是資料夾，但要當成一個檔案
            if values?.isDirectory == true && values?.isPackage != true {
                if isInbox(url) { continue }
                folders.append(FolderRef(url: url))
            } else {
                let size = values?.totalFileSize ?? values?.fileSize ?? 0
                files.append(FileRef(url: url,
                                     size: Int64(size),
                                     modified: values?.contentModificationDate ?? .distantPast))
            }
        }
        folders.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        files.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return (folders, files)
    }

    /// 資料夾裡（含子資料夾）的檔案數量
    static func fileCount(in folder: URL) -> Int {
        guard let e = fm.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                                    options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return 0 }
        var count = 0
        for case let url as URL in e {
            if isInbox(url) { e.skipDescendants(); continue }
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values?.isDirectory != true || values?.isPackage == true { count += 1 }
        }
        return count
    }

    /// 某一區裡所有資料夾（不含最上層），給「搬移到…」用
    static func allFolders(in areaRoot: URL) -> [FolderRef] {
        guard let e = fm.enumerator(at: areaRoot, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                                    options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var result: [FolderRef] = []
        for case let url as URL in e {
            if isInbox(url) { e.skipDescendants(); continue }
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values?.isDirectory == true && values?.isPackage != true {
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

    // MARK: - 寫入

    /// 把 Inbox 裡的檔案搬到共享區最上層，回傳搬了幾個
    @discardableResult
    static func collectInbox() -> Int {
        let urls = (try? fm.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil,
                                                options: [.skipsHiddenFiles])) ?? []
        var moved = 0
        for url in urls {
            if (try? move(url, to: root)) != nil { moved += 1 }
        }
        return moved
    }

    @discardableResult
    static func createFolder(named name: String, in parent: URL) throws -> URL {
        let clean = sanitize(name)
        let url = uniqueURL(base: clean.isEmpty ? "新資料夾" : clean, ext: nil, in: parent)
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    /// 把外部的檔案複製一份到指定資料夾。保留副檔名；名稱重複時自動加編號。
    @discardableResult
    static func importFile(from source: URL, into folder: URL, preferredName: String? = nil) throws -> URL {
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        let parts = splitName(source)
        let base = sanitize(preferredName ?? parts.base)
        let destination = uniqueURL(base: base.isEmpty ? "未命名" : base, ext: parts.ext, in: folder)
        try fm.copyItem(at: source, to: destination)
        return destination
    }

    /// 重新命名（副檔名自動保留）
    static func rename(_ url: URL, to newName: String) throws {
        let clean = sanitize(newName)
        let parts = splitName(url)
        guard !clean.isEmpty, clean != parts.base else { return }
        let destination = uniqueURL(base: clean, ext: parts.ext, in: url.deletingLastPathComponent())
        try fm.moveItem(at: url, to: destination)
    }

    static func move(_ url: URL, to folder: URL) throws {
        // 不能把資料夾搬進它自己或它的子資料夾
        if isSameFolder(url, folder) || isInside(folder, url) {
            throw FileStoreError.moveIntoItself(url.lastPathComponent)
        }
        guard !isSameFolder(url.deletingLastPathComponent(), folder) else { return }
        let parts = splitName(url)
        let destination = uniqueURL(base: parts.base, ext: parts.ext, in: folder)
        try fm.moveItem(at: url, to: destination)
    }

    /// 在共享區與私人區之間搬移（放到另一區的最上層）
    static func moveToOtherArea(_ url: URL) throws {
        try move(url, to: isPrivate(url) ? root : privateRoot)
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

    /// 拆成「名稱」與「副檔名」；一般資料夾沒有副檔名
    static func splitName(_ url: URL) -> (base: String, ext: String?) {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        let isPlainFolder = values?.isDirectory == true && values?.isPackage != true
        if isPlainFolder || url.pathExtension.isEmpty {
            return (url.lastPathComponent, nil)
        }
        return (url.deletingPathExtension().lastPathComponent, url.pathExtension)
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

enum FileStoreError: LocalizedError {
    case moveIntoItself(String)

    var errorDescription: String? {
        switch self {
        case .moveIntoItself(let name):
            return "不能把「\(name)」搬進它自己裡面。"
        }
    }
}
