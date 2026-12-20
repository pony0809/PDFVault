import SwiftUI

struct MoveSheet: View {
    let pdf: PDFRef
    let onSelect: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var folders: [FolderRef] = []

    private var currentFolder: URL { pdf.url.deletingLastPathComponent() }

    var body: some View {
        NavigationStack {
            List {
                row(title: "最上層", icon: "tray", destination: FileStore.root)
                ForEach(folders) { folder in
                    row(title: FileStore.displayPath(of: folder.url), icon: "folder", destination: folder.url)
                }
            }
            .navigationTitle("搬移「\(pdf.title)」")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear {
                folders = FileStore.allFolders().sorted {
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
                if FileStore.isSameFolder(currentFolder, destination) {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
        }
        .foregroundStyle(.primary)
    }
}
