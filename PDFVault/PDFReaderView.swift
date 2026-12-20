import SwiftUI
import PDFKit

struct PDFReaderView: View {
    let pdf: PDFRef

    var body: some View {
        PDFKitView(url: pdf.url)
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(pdf.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: pdf.url)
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

struct PDFThumbnail: View {
    let url: URL
    let modified: Date
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(.secondarySystemBackground)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "doc.richtext")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 44, height: 58)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .task(id: "\(url.path)|\(modified.timeIntervalSince1970)") {
            image = await ThumbnailCache.shared.thumbnail(for: url, modified: modified)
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
        let image = await Task.detached(priority: .utility) { () -> UIImage? in
            guard let page = PDFDocument(url: url)?.page(at: 0) else { return nil }
            return page.thumbnail(of: CGSize(width: 132, height: 174), for: .mediaBox)
        }.value
        if let image { cache.setObject(image, forKey: key) }
        return image
    }
}
