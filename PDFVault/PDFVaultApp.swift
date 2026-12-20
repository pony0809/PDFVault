import SwiftUI

@main
struct PDFVaultApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        NavigationStack {
            FolderContentView(folder: FileStore.root)
                .navigationDestination(for: FolderRef.self) { ref in
                    FolderContentView(folder: ref.url)
                }
                .navigationDestination(for: PDFRef.self) { pdf in
                    PDFReaderView(pdf: pdf)
                }
        }
    }
}
