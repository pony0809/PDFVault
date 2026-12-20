import SwiftUI
import UniformTypeIdentifiers
import PhotosUI
import Photos

/// 顯示一個資料夾裡的子資料夾和檔案（內容直接讀磁碟）
struct FolderContentView: View {
    let folder: URL

    @Environment(\.scenePhase) private var scenePhase

    @State private var folders: [FolderRef] = []
    @State private var files: [FileRef] = []
    @State private var counts: [URL: Int] = [:]

    @State private var showImporter = false
    @State private var showPhotoPicker = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var isImporting = false
    @State private var importedPhotoIDs: [String] = []

    @State private var showNewFolder = false
    @State private var newFolderName = ""
    @State private var renameTarget: RenameTarget?
    @State private var renameText = ""
    @State private var moveItems: MoveItems?
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<URL>()
    @State private var confirmBatchDelete = false
    @State private var dropTarget: URL?
    @State private var folderToDelete: FolderRef?
    @State private var errorMessage: String?

    private var isSharedRoot: Bool { FileStore.isSameFolder(folder, FileStore.root) }
    private var isPrivateArea: Bool { FileStore.isPrivate(folder) }

    private var title: String {
        if isSharedRoot { return "共享" }
        if FileStore.isSameFolder(folder, FileStore.privateRoot) { return "私人" }
        return folder.lastPathComponent
    }

    private var isSelecting: Bool { editMode.isEditing }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if !folders.isEmpty {
                    sectionHeader("資料夾")
                    card {
                        ForEach(Array(folders.enumerated()), id: \.element.id) { index, sub in
                            folderRow(sub)
                            if index < folders.count - 1 { Divider().padding(.leading, 52) }
                        }
                    }
                }

                sectionHeader("檔案")
                card {
                    if files.isEmpty {
                        Text("還沒有檔案，點右上角 ＋ 匯入")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(Array(files.enumerated()), id: \.element.id) { index, file in
                        fileRow(file)
                        if index < files.count - 1 { Divider().padding(.leading, 72) }
                    }
                }

                if !isSelecting && !folders.isEmpty && !files.isEmpty {
                    Text("長按檔案拖到資料夾上，就能搬進去。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .overlay {
            if isImporting {
                ProgressView("匯入中…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(isSelecting ? "完成" : "選取") {
                    withAnimation {
                        editMode = isSelecting ? .inactive : .active
                        selection.removeAll()
                    }
                }
                .disabled(!isSelecting && folders.isEmpty && files.isEmpty)
            }
            if isSelecting {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("搬移", systemImage: "folder") {
                        moveItems = MoveItems(urls: Array(selection))
                    }
                    .disabled(selection.isEmpty)
                    Spacer()
                    Button(isPrivateArea ? "移到共享" : "移到私人",
                           systemImage: isPrivateArea ? "folder" : "lock") {
                        runBatch(Array(selection)) { try FileStore.moveToOtherArea($0) }
                    }
                    .disabled(selection.isEmpty)
                    Spacer()
                    Button("刪除", systemImage: "trash", role: .destructive) {
                        confirmBatchDelete = true
                    }
                    .disabled(selection.isEmpty)
                }
                ToolbarItem(placement: .status) {
                    Text(selection.isEmpty ? "選擇項目" : "已選取 \(selection.count) 個")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("從照片匯入", systemImage: "photo.on.rectangle") { showPhotoPicker = true }
                    Button("匯入檔案", systemImage: "doc.badge.plus") { showImporter = true }
                    Button("新增資料夾", systemImage: "folder.badge.plus") {
                        newFolderName = ""
                        showNewFolder = true
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .disabled(isSelecting)
            }
        }
        .refreshable { reload() }
        .onAppear { reload() }
        .onReceive(NotificationCenter.default.publisher(for: .pdfVaultDidChange)) { _ in reload() }
        .onChange(of: scenePhase) { _, phase in
            // 從「檔案」App 改完切回來時重新讀取
            if phase == .active { reload() }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.item],
                      allowsMultipleSelection: true) { result in
            handleImport(result)
        }
        .photosPicker(isPresented: $showPhotoPicker,
                      selection: $photoItems,
                      matching: .any(of: [.images, .videos]),
                      photoLibrary: .shared())
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await importPhotos(items) }
        }
        .alert("新增資料夾", isPresented: $showNewFolder) {
            TextField("資料夾名稱", text: $newFolderName)
            Button("取消", role: .cancel) {}
            Button("建立") {
                perform { try FileStore.createFolder(named: newFolderName, in: folder) }
            }
        }
        .alert("重新命名", isPresented: renameBinding) {
            TextField("名稱", text: $renameText)
            Button("取消", role: .cancel) { renameTarget = nil }
            Button("儲存") { applyRename() }
        }
        .confirmationDialog("刪除資料夾？", isPresented: deleteFolderBinding, titleVisibility: .visible) {
            Button("刪除資料夾與裡面所有檔案", role: .destructive) {
                if let f = folderToDelete { perform { try FileStore.delete(f.url) } }
                folderToDelete = nil
            }
            Button("取消", role: .cancel) { folderToDelete = nil }
        } message: {
            Text("「\(folderToDelete?.name ?? "")」裡的 \(folderToDelete.map { counts[$0.url] ?? 0 } ?? 0) 個檔案會一起刪除，無法復原。")
        }
        .confirmationDialog("也要從「照片」App 刪除嗎？", isPresented: deletePhotosBinding, titleVisibility: .visible) {
            Button("從「照片」刪除 \(importedPhotoIDs.count) 個項目", role: .destructive) {
                let ids = importedPhotoIDs
                importedPhotoIDs = []
                Task { await deleteFromPhotos(ids) }
            }
            Button("保留在「照片」", role: .cancel) { importedPhotoIDs = [] }
        } message: {
            Text("已經複製一份到這裡了。從「照片」刪除後，原檔會先進「最近刪除」，30 天內還能救回來。")
        }
        .sheet(item: $moveItems) { items in
            MoveSheet(items: items.urls) { destination in
                runBatch(items.urls) { try FileStore.move($0, to: destination) }
            }
        }
        .confirmationDialog("刪除 \(selection.count) 個項目？", isPresented: $confirmBatchDelete, titleVisibility: .visible) {
            Button("刪除", role: .destructive) {
                runBatch(Array(selection)) { try FileStore.delete($0) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("選取的資料夾會連同裡面的檔案一起刪除，無法復原。")
        }
        .alert("發生錯誤", isPresented: errorBinding) {
            Button("好") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }


    // MARK: - 列

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .padding(.top, 16)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private func selectionMark(_ url: URL) -> some View {
        Image(systemName: selection.contains(url) ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(selection.contains(url) ? Color.accentColor : Color.secondary)
    }

    private func toggleSelection(_ url: URL) {
        if selection.contains(url) { selection.remove(url) } else { selection.insert(url) }
    }

    @ViewBuilder
    private func folderRow(_ sub: FolderRef) -> some View {
        let content = HStack(spacing: 12) {
            if isSelecting { selectionMark(sub.url) }
            Image(systemName: "folder.fill")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)
            Text(sub.name)
                .foregroundStyle(.primary)
            Spacer()
            Text("\(counts[sub.url] ?? 0)")
                .foregroundStyle(.secondary)
            if !isSelecting {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(dropTarget == sub.url ? Color.accentColor.opacity(0.25) : Color.clear)
        .contentShape(Rectangle())

        Group {
            if isSelecting {
                content.onTapGesture { toggleSelection(sub.url) }
            } else {
                NavigationLink(value: sub) { content }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("重新命名", systemImage: "pencil") { startRename(.folder(sub)) }
                        Button("搬移到…", systemImage: "folder") { moveItems = MoveItems(urls: [sub.url]) }
                        areaButton(for: sub.url)
                        Button("刪除", systemImage: "trash", role: .destructive) { folderToDelete = sub }
                    }
                    // 資料夾本身也可以拖進別的資料夾
                    .draggable(sub.url.path) {
                        Label(sub.name, systemImage: "folder.fill")
                            .padding(10)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                    }
            }
        }
        // 把檔案或資料夾拖到這一列放開，就搬進這個資料夾
        .dropDestination(for: String.self) { paths, _ in
            handleDrop(paths, into: sub.url)
        } isTargeted: { targeted in
            if targeted { dropTarget = sub.url }
            else if dropTarget == sub.url { dropTarget = nil }
        }
    }

    @ViewBuilder
    private func fileRow(_ file: FileRef) -> some View {
        let content = HStack(spacing: 12) {
            if isSelecting { selectionMark(file.url) }
            FileRow(file: file)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())

        if isSelecting {
            content.onTapGesture { toggleSelection(file.url) }
        } else {
            NavigationLink(value: file) { content }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("重新命名", systemImage: "pencil") { startRename(.file(file)) }
                    Button("搬移到…", systemImage: "folder") { moveItems = MoveItems(urls: [file.url]) }
                    areaButton(for: file.url)
                    ShareLink(item: file.url) { Label("分享", systemImage: "square.and.arrow.up") }
                    Button("刪除", systemImage: "trash", role: .destructive) {
                        perform { try FileStore.delete(file.url) }
                    }
                }
                .draggable(file.url.path) {
                    FileRow(file: file)
                        .frame(width: 260, alignment: .leading)
                        .padding(10)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                }
        }
    }

    // MARK: - 列表

    /// 「移到私人」或「移到共享」
    @ViewBuilder
    private func areaButton(for url: URL) -> some View {
        if isPrivateArea {
            Button("移到共享", systemImage: "folder") { perform { try FileStore.moveToOtherArea(url) } }
        } else {
            Button("移到私人", systemImage: "lock") { perform { try FileStore.moveToOtherArea(url) } }
        }
    }

    private func reload() {
        if isSharedRoot { FileStore.collectInbox() }
        let contents = FileStore.contents(of: folder)
        folders = contents.folders
        files = contents.files
        counts = Dictionary(uniqueKeysWithValues: contents.folders.map { ($0.url, FileStore.fileCount(in: $0.url)) })
        let existing = Set(folders.map(\.url) + files.map(\.url))
        selection = selection.intersection(existing)
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            errorMessage = error.localizedDescription
        }
        reload()
    }

    /// 對多個項目做同一件事；有失敗的會列出來，最後離開選取模式
    private func runBatch(_ urls: [URL], _ action: (URL) throws -> Void) {
        var failures: [String] = []
        for url in urls {
            do {
                try action(url)
            } catch {
                failures.append("「\(url.lastPathComponent)」：\(error.localizedDescription)")
            }
        }
        if !failures.isEmpty {
            errorMessage = failures.joined(separator: "\n")
        }
        selection.removeAll()
        editMode = .inactive
        reload()
    }

    /// 拖曳放到資料夾上
    private func handleDrop(_ paths: [String], into destination: URL) -> Bool {
        dropTarget = nil
        let area = FileStore.areaRoot(of: destination)
        let urls = paths
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) && FileStore.isInside($0, area) }
        guard !urls.isEmpty else { return false }
        runBatch(urls) { try FileStore.move($0, to: destination) }
        return true
    }

    // MARK: - 匯入

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for url in urls {
                do {
                    try FileStore.importFile(from: url, into: folder)
                } catch {
                    errorMessage = "無法匯入「\(url.lastPathComponent)」：\(error.localizedDescription)"
                }
            }
            reload()
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func importPhotos(_ items: [PhotosPickerItem]) async {
        isImporting = true
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        var importedIDs: [String] = []
        var failed = 0
        for (index, item) in items.enumerated() {
            do {
                guard let picked = try await item.loadTransferable(type: PickedMedia.self) else {
                    failed += 1
                    continue
                }
                let name = items.count > 1 ? "照片 \(stamp)-\(index + 1)" : "照片 \(stamp)"
                try FileStore.importFile(from: picked.url, into: folder, preferredName: name)
                try? FileManager.default.removeItem(at: picked.url)
                if let id = item.itemIdentifier { importedIDs.append(id) }
            } catch {
                failed += 1
            }
        }
        photoItems = []
        isImporting = false
        reload()
        if failed > 0 {
            errorMessage = "有 \(failed) 個項目無法匯入。"
        } else if !importedIDs.isEmpty {
            importedPhotoIDs = importedIDs   // 跳出「也要從照片刪除嗎？」
        }
    }

    @MainActor
    private func deleteFromPhotos(_ ids: [String]) async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else {
            errorMessage = "沒有權限修改「照片」。可以到「設定」→ PDF 收納 → 照片，允許完整取用。"
            return
        }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        guard assets.count > 0 else {
            errorMessage = "找不到要刪除的照片。如果只允許部分照片存取，請到「設定」改成完整取用。"
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets)
            }
        } catch {
            // 在系統的確認視窗按「不允許」不算錯誤
            if (error as? PHPhotosError)?.code != .userCancelled {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - 改名

    private func startRename(_ target: RenameTarget) {
        switch target {
        case .folder(let f): renameText = f.name
        case .file(let f): renameText = f.title
        }
        renameTarget = target
    }

    private func applyRename() {
        guard let target = renameTarget else { return }
        renameTarget = nil
        let url: URL
        switch target {
        case .folder(let f): url = f.url
        case .file(let f): url = f.url
        }
        perform { try FileStore.rename(url, to: renameText) }
    }

    // MARK: - Bindings

    private var renameBinding: Binding<Bool> {
        Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })
    }
    private var deleteFolderBinding: Binding<Bool> {
        Binding(get: { folderToDelete != nil }, set: { if !$0 { folderToDelete = nil } })
    }
    private var deletePhotosBinding: Binding<Bool> {
        Binding(get: { !importedPhotoIDs.isEmpty }, set: { if !$0 { importedPhotoIDs = [] } })
    }
    private var errorBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }
}

enum RenameTarget {
    case folder(FolderRef)
    case file(FileRef)
}

/// 從「照片」選到的照片或影片，先複製到暫存資料夾
struct PickedMedia: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            try PickedMedia(copying: received.file)
        }
        FileRepresentation(importedContentType: .image) { received in
            try PickedMedia(copying: received.file)
        }
    }

    init(copying file: URL) throws {
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(file.pathExtension)
        try FileManager.default.copyItem(at: file, to: destination)
        url = destination
    }
}

struct FileRow: View {
    let file: FileRef

    var body: some View {
        HStack(spacing: 12) {
            FileThumbnail(file: file)
            VStack(alignment: .leading, spacing: 4) {
                Text(file.title)
                    .lineLimit(2)
                Text("\(file.typeLabel) · \(file.modified.formatted(date: .abbreviated, time: .omitted)) · \(ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

/// 要搬移的項目（給 .sheet(item:) 用）
struct MoveItems: Identifiable {
    let id = UUID()
    let urls: [URL]
}
