import SwiftUI
import LocalAuthentication

@main
struct PDFVaultApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

extension Notification.Name {
    /// 有新 PDF 從其他 App 進來時通知列表重新讀取
    static let pdfVaultDidChange = Notification.Name("pdfVaultDidChange")
}

/// 主畫面：共享區（也在「檔案」App）與私人區（Face ID）
struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase

    @State private var path = NavigationPath()
    @State private var privateOpen = false
    @State private var sharedCount = 0
    @State private var openError: String?
    @State private var authError: String?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    NavigationLink(value: FolderRef(url: FileStore.root)) {
                        AreaRow(title: "共享",
                                subtitle: "也會出現在「檔案」App",
                                icon: "folder.fill",
                                color: .blue,
                                count: sharedCount)
                    }
                }
                Section {
                    Button {
                        unlockPrivate()
                    } label: {
                        AreaRow(title: "私人",
                                subtitle: "只在這個 App 裡，需要 Face ID",
                                icon: "lock.fill",
                                color: .orange,
                                count: nil)
                    }
                    .foregroundStyle(.primary)
                } footer: {
                    Text("長按 PDF 或資料夾，可以在共享和私人之間移動。私人區不會出現在「檔案」App，離開 App 後會自動上鎖。")
                }
            }
            .navigationTitle("我的 PDF")
            .navigationDestination(for: FolderRef.self) { ref in
                FolderContentView(folder: ref.url)
            }
            .navigationDestination(for: PDFRef.self) { pdf in
                PDFReaderView(pdf: pdf)
            }
            .onAppear { refreshCount() }
            .refreshable { refreshCount() }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                // 離開 App 就把私人區鎖起來
                if privateOpen {
                    path = NavigationPath()
                    privateOpen = false
                }
            case .active:
                refreshCount()
            default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .pdfVaultDidChange)) { _ in refreshCount() }
        // 從其他 App「分享 / 用 PDF 收納打開」的 PDF 一律放進共享區
        .onOpenURL { url in
            guard url.isFileURL, url.pathExtension.lowercased() == "pdf" else { return }
            if FileStore.isInsideInbox(url) {
                FileStore.collectInbox()
                NotificationCenter.default.post(name: .pdfVaultDidChange, object: nil)
                return
            }
            // 已經在自己資料夾裡的檔案（從「檔案」App 點開）就不再複製
            guard !FileStore.isSameFolder(url.deletingLastPathComponent(), FileStore.root),
                  !FileStore.isInside(url, FileStore.root) else { return }
            do {
                try FileStore.importPDF(from: url, into: FileStore.root)
                NotificationCenter.default.post(name: .pdfVaultDidChange, object: nil)
            } catch {
                openError = "無法匯入「\(url.lastPathComponent)」：\(error.localizedDescription)"
            }
        }
        .alert("發生錯誤", isPresented: Binding(get: { openError != nil }, set: { if !$0 { openError = nil } })) {
            Button("好") { openError = nil }
        } message: {
            Text(openError ?? "")
        }
        .alert("無法打開私人區", isPresented: Binding(get: { authError != nil }, set: { if !$0 { authError = nil } })) {
            Button("好") { authError = nil }
        } message: {
            Text(authError ?? "")
        }
    }

    private func refreshCount() {
        FileStore.collectInbox()
        sharedCount = FileStore.pdfCount(in: FileStore.root)
    }

    private func unlockPrivate() {
        let context = LAContext()
        var error: NSError?
        // deviceOwnerAuthentication：Face ID 失敗時可以改用手機密碼
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            authError = "這支手機沒有設定 Face ID 或密碼，無法使用私人區。"
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "打開私人區") { success, err in
            DispatchQueue.main.async {
                if success {
                    privateOpen = true
                    path.append(FolderRef(url: FileStore.privateRoot))
                } else if let laError = err as? LAError,
                          ![.userCancel, .appCancel, .systemCancel].contains(laError.code) {
                    authError = laError.localizedDescription
                }
            }
        }
    }
}

struct AreaRow: View {
    let title: String
    let subtitle: String
    let icon: String
    let color: Color
    let count: Int?

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let count {
                Text("\(count)").foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}
