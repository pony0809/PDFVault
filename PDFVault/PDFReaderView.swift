import SwiftUI
import PDFKit
import QuickLook
import QuickLookThumbnailing

/// 打開檔案：PDF 用 PDFKit，其他檔案用系統的 QuickLook
struct FileViewerView: View {
    let file: FileRef

    var body: some View {
        Group {
            if file.isPDF {
                PDFKitView(url: file.url)
            } else {
                QuickLookView(url: file.url)
            }
        }
        .ignoresSafeArea(edges: .bottom)
        .navigationTitle(file.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: file.url)
            }
        }
    }
}

struct PDFKitView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = PDFDocument(url: url)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url {
            view.document = PDFDocument(url: url)
        }
    }
}

/// 照片、影片、md、Word、Excel… 都交給 QuickLook
struct QuickLookView: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {
        if context.coordinator.url != url {
            context.coordinator.url = url
            controller.reloadData()
        }
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var url: URL
        init(url: URL) { self.url = url }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

/// 列表裡的縮圖：任何檔案都用 QuickLook 產生，失敗就顯示圖示
struct FileThumbnail: View {
    let file: FileRef
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(.secondarySystemBackground)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: file.symbol)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 44, height: 58)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .task(id: "\(file.url.path)|\(file.modified.timeIntervalSince1970)") {
            image = await ThumbnailCache.shared.thumbnail(for: file.url, modified: file.modified)
        }
    }
}

@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, UIImage>()

    func thumbnail(for url: URL, modified: Date) async -> UIImage? {
        let key = "\(url.path)|\(modified.timeIntervalSince1970)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let request = QLThumbnailGenerator.Request(fileAt: url,
                                                   size: CGSize(width: 88, height: 116),
                                                   scale: 3,
                                                   representationTypes: .thumbnail)
        let image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).uiImage
        if let image { cache.setObject(image, forKey: key) }
        return image
    }
}
