import SwiftUI

/// 選擇要搬到哪個資料夾（可一次搬多個項目）
struct MoveSheet: View {
    let items: [URL]
    let onSelect: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var folders: [FolderRef] = []

    private var areaRoot: URL { FileStore.areaRoot(of: items[0]) }

    private var title: String {
        if items.count == 1 {
            return "搬移「\(FileStore.splitName(items[0]).base)」"
        }
        return "搬移 \(items.count) 個項目"
    }

    /// 所有項目都已經在這個資料夾裡
    private func isCurrent(_ destination: URL) -> Bool {
        items.allSatisfy { FileStore.isSameFolder($0.deletingLastPathComponent(), destination) }
    }

    /// 不能搬進自己或自己的子資料夾
    private func isAllowed(_ destination: URL) -> Bool {
        !items.contains { FileStore.isSameFolder($0, destination) || FileStore.isInside(destination, $0) }
    }

    var body: some View {
        NavigationStack {
            List {
                row(title: FileStore.isPrivate(areaRoot) ? "私人（最上層）" : "共享（最上層）",
                    icon: "tray", destination: areaRoot)
                ForEach(folders) { folder in
                    row(title: FileStore.displayPath(of: folder.url), icon: "folder", destination: folder.url)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear {
                folders = FileStore.allFolders(in: areaRoot)
                    .filter { isAllowed($0.url) }
                    .sorted {
                        FileStore.displayPath(of: $0.url).localizedStandardCompare(FileStore.displayPath(of: $1.url)) == .orderedAscending
                    }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private func row(title: String, icon: String, destination: URL) -> some View {
        Button {
            onSelect(destination)
            dismiss()
        } label: {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                if isCurrent(destination) {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
        }
        .foregroundStyle(.primary)
    }
}
