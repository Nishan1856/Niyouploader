import SwiftUI
import UniformTypeIdentifiers
import ZIPFoundation

private struct PackHistory: Codable, Identifiable {
    var id: UUID
    var name: String
    var date: Date
    var backupFolder: String
    var appliedPaths: [String]
}

private struct Release: Decodable, Identifiable {
    let id: Int
    let name: String?
    let tag_name: String
    let html_url: URL
    let assets: [ReleaseAsset]
}
private struct ReleaseAsset: Decodable, Identifiable {
    let id: Int
    let name: String
    let size: Int
    let browser_download_url: URL
}

struct ContentView: View {
    @AppStorage("niyo.theme") private var theme = "System"
    @AppStorage("niyo.githubOwner") private var githubOwner = "LongOfficial19"
    @AppStorage("niyo.githubRepo") private var githubRepo = "Long-ML-Skin"
    @AppStorage("niyo.includeHidden") private var includeHidden = false

    @State private var selectedTab = 0
    @State private var zipURL: URL?
    @State private var targetURL: URL?
    @State private var picker: PickerKind?
    @State private var status = "Ready. Import a ZIP pack to begin."
    @State private var history: [PackHistory] = []
    @State private var releases: [Release] = []
    @State private var loadingReleases = false
    @State private var busy = false
    @State private var showConfirmApply = false
    @State private var showConfirmRestore = false
    @State private var errorMessage: String?

    private enum PickerKind: Identifiable {
        case zip, folder
        var id: Int { self == .zip ? 1 : 2 }
    }
    private let accent = Color(red: 0.30, green: 0.43, blue: 0.98)
    private var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    private var historyURL: URL { documents.appendingPathComponent("niyo-history.json") }

    var body: some View {
        TabView(selection: $selectedTab) {
            home.tabItem { Label("Uploader", systemImage: "shippingbox") }.tag(0)
            downloads.tabItem { Label("Downloads", systemImage: "arrow.down.circle") }.tag(1)
            historyView.tabItem { Label("History", systemImage: "clock.arrow.circlepath") }.tag(2)
            settings.tabItem { Label("Settings", systemImage: "gearshape") }.tag(3)
        }
        .tint(accent)
        .preferredColorScheme(theme == "Light" ? .light : theme == "Dark" ? .dark : nil)
        .fileImporter(isPresented: Binding(get: { picker != nil }, set: { if !$0 { picker = nil } }),
                      allowedContentTypes: picker == .zip ? [.zip] : [.folder],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                if picker == .zip { zipURL = url; status = "Selected pack: \(url.lastPathComponent)" }
                else { targetURL = url; status = "Target folder selected: \(url.lastPathComponent)" }
            case .failure(let error): status = "Picker error: \(error.localizedDescription)"
            }
            picker = nil
        }
        .alert("Confirm action", isPresented: $showConfirmApply) {
            Button("Cancel", role: .cancel) {}
            Button("Apply pack", role: .destructive) { Task { await applyPack() } }
        } message: {
            Text("Files in the selected folder may be replaced. Existing files will be backed up first.")
        }
        .alert("Restore latest backup?", isPresented: $showConfirmRestore) {
            Button("Cancel", role: .cancel) {}
            Button("Restore", role: .destructive) { restoreLatestBackup() }
        } message: {
            Text("This restores overwritten files and removes files added by the last applied pack.")
        }
        .alert("NIYOUploader", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
        .onAppear(perform: loadHistory)
    }

    private var home: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 8) {
                        Image(systemName: "shippingbox.fill").font(.system(size: 42)).foregroundStyle(accent)
                        Text("NIYOUploader").font(.largeTitle.bold())
                        Text("Skin & resource manager").font(.subheadline).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity).padding(.vertical, 18)

                    statusCard
                    panel("SKIN PACK", icon: "archivebox") {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(zipURL?.lastPathComponent ?? "No ZIP selected").font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text("Import a skin or resource ZIP").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Choose") { picker = .zip }.buttonStyle(.bordered)
                        }
                    }
                    panel("TARGET LOCATION", icon: "folder") {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(targetURL?.lastPathComponent ?? "No folder selected").font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text("Choose a folder you can access in Files").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Choose") { picker = .folder }.buttonStyle(.bordered)
                        }
                    }
                    HStack(spacing: 12) {
                        Button { showConfirmApply = true } label: {
                            Label("Apply", systemImage: "arrow.down.doc.fill").frame(maxWidth: .infinity).frame(height: 48)
                        }.buttonStyle(.borderedProminent).disabled(zipURL == nil || targetURL == nil || busy)
                        Button { showConfirmRestore = true } label: {
                            Label("Restore", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity).frame(height: 48)
                        }.buttonStyle(.bordered).disabled(targetURL == nil || history.isEmpty || busy)
                    }
                    panel("QUICK INFO", icon: "info.circle") {
                        infoRow("Applied packs", value: "\(history.count)")
                        Divider()
                        infoRow("Latest activity", value: history.first?.name ?? "None")
                    }
                    Text("Access note: iPadOS only lets this app modify locations you explicitly grant through Files, or locations available through a supported device-level file-access method. Selecting a folder does not grant access to another app's private container automatically.")
                        .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
                }.padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Uploader")
            .navigationBarTitleDisplayMode(.inline)
            .overlay { if busy { ProgressView("Working…").padding(22).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)) } }
        }
    }

    private var downloads: some View {
        NavigationStack {
            List {
                Section("GitHub release source") {
                    HStack { TextField("Owner", text: $githubOwner).textInputAutocapitalization(.never).autocorrectionDisabled() }
                    HStack { TextField("Repository", text: $githubRepo).textInputAutocapitalization(.never).autocorrectionDisabled() }
                    Button { Task { await fetchReleases() } } label: {
                        HStack { if loadingReleases { ProgressView() }; Text("Load release files") }
                    }.disabled(loadingReleases || githubOwner.isEmpty || githubRepo.isEmpty)
                }
                if releases.isEmpty {
                    emptyState("No releases loaded", icon: "arrow.down.circle", detail: "Enter a public GitHub repository and load its releases.")
                }
                ForEach(releases) { release in
                    Section(release.name ?? release.tag_name) {
                        ForEach(release.assets) { asset in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(asset.name).font(.subheadline.weight(.medium))
                                    Text(ByteCountFormatter.string(fromByteCount: Int64(asset.size), countStyle: .file)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Download") { download(asset) }.buttonStyle(.bordered)
                            }
                        }
                        Link("Open release page", destination: release.html_url).font(.caption)
                    }
                }
            }
            .navigationTitle("Downloads")
            .task { if releases.isEmpty { await fetchReleases() } }
        }
    }

    private var historyView: some View {
        NavigationStack {
            List {
                if history.isEmpty {
                    emptyState("No applied packs", icon: "clock", detail: "Your applied pack history will appear here.")
                }
                ForEach(history) { item in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.name).font(.headline)
                        Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                        Text("\(item.appliedPaths.count) files recorded").font(.caption2).foregroundStyle(.secondary)
                    }.padding(.vertical, 3)
                }
                .onDelete(perform: deleteHistory)
            }
            .navigationTitle("Applied History")
            .toolbar { EditButton() }
        }
    }

    private var settings: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $theme) {
                        Text("System").tag("System")
                        Text("Light").tag("Light")
                        Text("Dark").tag("Dark")
                    }
                }
                Section("File handling") {
                    Toggle("Include hidden files in folder scans", isOn: $includeHidden)
                    Text("Hidden-file scanning is limited to folders selected through the Files picker.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("GitHub") {
                    Text("Release downloads use the public GitHub Releases API. Set the owner and repository on the Downloads tab.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("About") {
                    LabeledContent("App", value: "NIYOUploader")
                    LabeledContent("Version", value: "1.0")
                    Text("License activation, license heartbeat, expiry lock and payment screens are not part of NIYOUploader.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle("Settings")
        }
    }

    private var statusCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill").foregroundStyle(accent)
            Text(status).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(14).background(.background, in: RoundedRectangle(cornerRadius: 14))
    }

    private func panel<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.caption.weight(.bold)).foregroundStyle(.secondary)
            content()
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }

    private func emptyState(_ title: String, icon: String, detail: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 30)).foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(.vertical, 24)
    }

    private func infoRow(_ title: String, value: String) -> some View {
        HStack { Text(title).foregroundStyle(.secondary); Spacer(); Text(value).fontWeight(.medium).lineLimit(1) }
    }

    private func withAccess<T>(_ url: URL, _ operation: () throws -> T) rethrows -> T {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        return try operation()
    }

    @MainActor
    private func applyPack() async {
        guard let zip = zipURL, let target = targetURL else { return }
        busy = true
        defer { busy = false }
        do {
            try withAccess(zip) {
                try withAccess(target) {
                    let fm = FileManager.default
                    let staging = documents.appendingPathComponent("Staging/\(UUID().uuidString)", isDirectory: true)
                    let backupID = UUID().uuidString
                    let backupFolder = documents.appendingPathComponent("Backups/\(backupID)", isDirectory: true)
                    try fm.createDirectory(at: staging, withIntermediateDirectories: true)
                    try fm.createDirectory(at: backupFolder, withIntermediateDirectories: true)
                    defer { try? fm.removeItem(at: staging) }
                    try fm.unzipItem(at: zip, to: staging)

                    let files = try fm.subpathsOfDirectory(atPath: staging.path).sorted()
                    var applied: [String] = []
                    for relative in files {
                        let safe = relative.replacingOccurrences(of: "\\", with: "/")
                        guard !safe.hasPrefix("/"), !safe.split(separator: "/").contains("..") else { continue }
                        let source = staging.appendingPathComponent(safe)
                        var isDirectory: ObjCBool = false
                        guard fm.fileExists(atPath: source.path, isDirectory: &isDirectory), !isDirectory.boolValue else { continue }
                        let destination = target.appendingPathComponent(safe)
                        let backup = backupFolder.appendingPathComponent(safe)
                        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                        if fm.fileExists(atPath: destination.path) {
                            try fm.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
                            try fm.copyItem(at: destination, to: backup)
                        }
                        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
                        try fm.copyItem(at: source, to: destination)
                        applied.append(safe)
                    }
                    let record = PackHistory(id: UUID(), name: zip.deletingPathExtension().lastPathComponent,
                                             date: Date(), backupFolder: backupID, appliedPaths: applied)
                    history.insert(record, at: 0)
                    saveHistory()
                    status = "Applied \(record.name). Backed up original files; \(applied.count) files copied."
                }
            }
        } catch {
            status = "Apply failed: \(error.localizedDescription)"
            errorMessage = status
        }
    }

    private func restoreLatestBackup() {
        guard let target = targetURL, let record = history.first else { return }
        busy = true
        defer { busy = false }
        do {
            try withAccess(target) {
                let fm = FileManager.default
                let backupFolder = documents.appendingPathComponent("Backups/\(record.backupFolder)", isDirectory: true)
                for relative in record.appliedPaths {
                    let destination = target.appendingPathComponent(relative)
                    let saved = backupFolder.appendingPathComponent(relative)
                    if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
                    if fm.fileExists(atPath: saved.path) {
                        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try fm.copyItem(at: saved, to: destination)
                    }
                }
                status = "Restored \(record.name)."
            }
        } catch {
            status = "Restore failed: \(error.localizedDescription)"
            errorMessage = status
        }
    }

    private func fetchReleases() async {
        loadingReleases = true
        defer { loadingReleases = false }
        do {
            let url = URL(string: "https://api.github.com/repos/\(githubOwner)/\(githubRepo)/releases")!
            var request = URLRequest(url: url)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("NIYOUploader/1.0", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            releases = try JSONDecoder().decode([Release].self, from: data)
            status = "Loaded \(releases.count) GitHub releases."
        } catch {
            errorMessage = "Could not load releases: \(error.localizedDescription)"
        }
    }

    private func download(_ asset: ReleaseAsset) {
        Task {
            do {
                let (temporary, _) = try await URLSession.shared.download(from: asset.browser_download_url)
                let destination = documents.appendingPathComponent(asset.name)
                if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
                try FileManager.default.moveItem(at: temporary, to: destination)
                await MainActor.run { status = "Downloaded \(asset.name) to NIYOUploader Documents." }
            } catch {
                await MainActor.run { errorMessage = "Download failed: \(error.localizedDescription)" }
            }
        }
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: historyURL),
              let saved = try? JSONDecoder().decode([PackHistory].self, from: data) else { return }
        history = saved.sorted { $0.date > $1.date }
    }

    private func saveHistory() {
        do { try JSONEncoder().encode(history).write(to: historyURL, options: .atomic) }
        catch { errorMessage = "Could not save history: \(error.localizedDescription)" }
    }

    private func deleteHistory(at offsets: IndexSet) {
        history.remove(atOffsets: offsets)
        saveHistory()
    }
}
