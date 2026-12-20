import SwiftUI
import UniformTypeIdentifiers

/// 顯示一個資料夾裡的子資料夾和 PDF（內容直接讀磁碟）
struct FolderContentView: View {
    let folder: URL

    @Environment(\.scenePhase) private var scenePhase

    @State private var folders: [FolderRef] = []
    @State private var pdfs: [PDFRef] = []
    @State private var counts: [URL: Int] = [:]

    @State private var showImporter = false
    @State private var showNewFolder = false
    @State private var newFolderName = ""
    @State private var renameTarget: RenameTarget?
    @State private var renameText = ""
    @State private var moveTarget: PDFRef?
    @State private var folderToDelete: FolderRef?
    @State private var errorMessage: String?

    private var isSharedRoot: Bool { FileStore.isSameFolder(folder, FileStore.root) }
    private var isPrivateArea: Bool { FileStore.isPrivate(folder) }

    private var title: String {
        if isSharedRoot { return "共享" }
        if FileStore.isSameFolder(folder, FileStore.privateRoot) { return "私人" }
        return folder.lastPathComponent
    }

    /// 「移到私人」或「移到共享」
    @ViewBuilder
    private func areaButton(for url: URL) -> some View {
        if isPrivateArea {
            Button("移到共享", systemImage: "folder") { perform { try FileStore.moveToOtherArea(url) } }
        } else {
            Button("移到私人", systemImage: "lock") { perform { try FileStore.moveToOtherArea(url) } }
        }
    }

    var body: some View {
        List {
            if !folders.isEmpty {
                Section("資料夾") {
                    ForEach(folders) { sub in
                        NavigationLink(value: sub) {
                            HStack {
                                Label(sub.name, systemImage: "folder.fill")
                                Spacer()
                                Text("\(counts[sub.url] ?? 0)")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contextMenu {
                            Button("重新命名", systemImage: "pencil") { startRename(.folder(sub)) }
                            areaButton(for: sub.url)
                            Button("刪除", systemImage: "trash", role: .destructive) { folderToDelete = sub }
                        }
                        .swipeActions {
                            Button("刪除", systemImage: "trash") { folderToDelete = sub }
                                .tint(.red)
                        }
                    }
                }
            }

            Section("PDF") {
                if pdfs.isEmpty {
                    Text("還沒有 PDF，點右上角 ＋ 匯入")
                        .foregroundStyle(.secondary)
                }
                ForEach(pdfs) { pdf in
                    NavigationLink(value: pdf) {
                        PDFRow(pdf: pdf)
                    }
                    .contextMenu {
                        Button("重新命名", systemImage: "pencil") { startRename(.pdf(pdf)) }
                        Button("搬移到…", systemImage: "folder") { moveTarget = pdf }
                        areaButton(for: pdf.url)
                        ShareLink(item: pdf.url) { Label("分享", systemImage: "square.and.arrow.up") }
                        Button("刪除", systemImage: "trash", role: .destructive) {
                            perform { try FileStore.delete(pdf.url) }
                        }
                    }
                    .swipeActions {
                        Button("刪除", systemImage: "trash") { perform { try FileStore.delete(pdf.url) } }
                            .tint(.red)
                        Button("搬移", systemImage: "folder") { moveTarget = pdf }
                            .tint(.blue)
                    }
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("匯入 PDF", systemImage: "doc.badge.plus") { showImporter = true }
                    Button("新增資料夾", systemImage: "folder.badge.plus") {
                        newFolderName = ""
                        showNewFolder = true
                    }
                } label: {
                    Image(systemName: "plus")
                }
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
                      allowedContentTypes: [.pdf],
                      allowsMultipleSelection: true) { result in
            handleImport(result)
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
            Button("刪除資料夾與裡面所有 PDF", role: .destructive) {
                if let f = folderToDelete { perform { try FileStore.delete(f.url) } }
                folderToDelete = nil
            }
            Button("取消", role: .cancel) { folderToDelete = nil }
        } message: {
            Text("「\(folderToDelete?.name ?? "")」裡的 \(folderToDelete.map { counts[$0.url] ?? 0 } ?? 0) 個 PDF 會一起刪除，無法復原。")
        }
        .sheet(item: $moveTarget) { pdf in
            MoveSheet(pdf: pdf) { destination in
                perform { try FileStore.move(pdf.url, to: destination) }
            }
        }
        .alert("發生錯誤", isPresented: errorBinding) {
            Button("好") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: - Actions

    private func reload() {
        if isSharedRoot { FileStore.collectInbox() }
        let contents = FileStore.contents(of: folder)
        folders = contents.folders
        pdfs = contents.pdfs
        counts = Dictionary(uniqueKeysWithValues: contents.folders.map { ($0.url, FileStore.pdfCount(in: $0.url)) })
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            errorMessage = error.localizedDescription
        }
        reload()
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for url in urls {
                do {
                    try FileStore.importPDF(from: url, into: folder)
                } catch {
                    errorMessage = "無法匯入「\(url.lastPathComponent)」：\(error.localizedDescription)"
                }
            }
            reload()
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }

    private func startRename(_ target: RenameTarget) {
        switch target {
        case .folder(let f): renameText = f.name
        case .pdf(let p): renameText = p.title
        }
        renameTarget = target
    }

    private func applyRename() {
        guard let target = renameTarget else { return }
        renameTarget = nil
        let url: URL
        switch target {
        case .folder(let f): url = f.url
        case .pdf(let p): url = p.url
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
    private var errorBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }
}

enum RenameTarget {
    case folder(FolderRef)
    case pdf(PDFRef)
}

struct PDFRow: View {
    let pdf: PDFRef

    var body: some View {
        HStack(spacing: 12) {
            PDFThumbnail(url: pdf.url, modified: pdf.modified)
            VStack(alignment: .leading, spacing: 4) {
                Text(pdf.title)
                    .lineLimit(2)
                Text("\(pdf.modified.formatted(date: .abbreviated, time: .omitted)) · \(ByteCountFormatter.string(fromByteCount: pdf.size, countStyle: .file))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
