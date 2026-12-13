import SwiftUI
import UniformTypeIdentifiers
import ZIPFoundation

struct ContentView: View {
    @State private var archiveURL: URL?
    @State private var destinationURL: URL?
    @State private var isChoosingArchive = false
    @State private var isChoosingFolder = false
    @State private var status = "Import a ZIP pack to get started."
    @State private var history: [String] = UserDefaults.standard.stringArray(forKey: "appliedHistory") ?? []
    @State private var includeHiddenFiles = false

    private let accent = Color(red: 0.35, green: 0.42, blue: 0.98)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    header
                    statusCard
                    sectionCard(title: "Skin pack", systemImage: "archivebox") {
                        Button { isChoosingArchive = true } label: {
                            Label(archiveURL?.lastPathComponent ?? "Import ZIP file", systemImage: "doc.zipper")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(accent)
                    }
                    sectionCard(title: "Target folder", systemImage: "folder") {
                        Button { isChoosingFolder = true } label: {
                            Label(destinationURL?.lastPathComponent ?? "Choose accessible folder", systemImage: "folder.badge.plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    HStack(spacing: 12) {
                        actionButton("Apply pack", icon: "arrow.down.doc.fill", disabled: archiveURL == nil || destinationURL == nil) {
                            applyPack()
                        }
                        actionButton("Restore backup", icon: "arrow.uturn.backward", disabled: destinationURL == nil) {
                            restoreBackup()
                        }
                    }
                    sectionCard(title: "Applied history", systemImage: "clock.arrow.circlepath") {
                        if history.isEmpty {
                            Text("No packs applied yet.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(history, id: \.self) { item in
                                HStack {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                    Text(item).lineLimit(1)
                                    Spacer()
                                }
                            }
                        }
                    }
                    sectionCard(title: "Options", systemImage: "slider.horizontal.3") {
                        Toggle("Include hidden files when scanning", isOn: $includeHiddenFiles)
                        Text("Only folders selected through the iOS Files picker are accessible.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Text("NIYOUploader can only modify folders that iPadOS grants access to. It cannot directly open another app's private container on a standard, non-jailbroken device.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("NIYOUploader")
            .navigationBarTitleDisplayMode(.inline)
            .fileImporter(isPresented: $isChoosingArchive, allowedContentTypes: [.zip], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls): archiveURL = urls.first; status = "ZIP pack selected."
                case .failure(let error): status = error.localizedDescription
                }
            }
            .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls): destinationURL = urls.first; status = "Target folder selected."
                case .failure(let error): status = error.localizedDescription
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "shippingbox.fill")
                .font(.system(size: 42, weight: .semibold))
                .foregroundStyle(accent)
            Text("Skin & Resource Uploader")
                .font(.title2.bold())
            Text("Import • Backup • Apply • Restore")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    private var statusCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill").foregroundStyle(accent)
            Text(status).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }

    private func sectionCard<Content: View>(title: String, systemImage: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage).font(.headline)
            content()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }

    private func actionButton(_ title: String, icon: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.borderedProminent)
        .tint(accent)
        .disabled(disabled)
    }

    private func withAccess<T>(_ url: URL, _ body: () throws -> T) rethrows -> T? {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    private func applyPack() {
        guard let zip = archiveURL, let target = destinationURL else { return }
        do {
            try withAccess(zip) {
                try withAccess(target) {
                    let fm = FileManager.default
                    let root = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    let staging = root.appendingPathComponent("Staging", isDirectory: true)
                    let backupRoot = root.appendingPathComponent("Backups", isDirectory: true)
                    let stagedPack = staging.appendingPathComponent(UUID().uuidString, isDirectory: true)
                    try fm.createDirectory(at: stagedPack, withIntermediateDirectories: true)
                    try fm.createDirectory(at: backupRoot, withIntermediateDirectories: true)
                    try fm.unzipItem(at: zip, to: stagedPack)

                    let backup = backupRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
                    try fm.createDirectory(at: backup, withIntermediateDirectories: true)
                    let files = try fm.subpathsOfDirectory(atPath: stagedPack.path)
                    for relative in files {
                        let source = stagedPack.appendingPathComponent(relative)
                        var isDirectory: ObjCBool = false
                        guard fm.fileExists(atPath: source.path, isDirectory: &isDirectory), !isDirectory.boolValue else { continue }
                        let destination = target.appendingPathComponent(relative)
                        let saved = backup.appendingPathComponent(relative)
                        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                        if fm.fileExists(atPath: destination.path) {
                            try fm.createDirectory(at: saved.deletingLastPathComponent(), withIntermediateDirectories: true)
                            try fm.copyItem(at: destination, to: saved)
                        }
                        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
                        try fm.copyItem(at: source, to: destination)
                    }
                    let label = zip.deletingPathExtension().lastPathComponent
                    history.insert(label, at: 0)
                    UserDefaults.standard.set(history, forKey: "appliedHistory")
                    status = "Applied \(label). Original files were backed up where they existed."
                }
            }
        } catch {
            status = "Apply failed: \(error.localizedDescription)"
        }
    }

    private func restoreBackup() {
        guard let target = destinationURL else { return }
        do {
            try withAccess(target) {
                let fm = FileManager.default
                let root = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
                let backupRoot = root.appendingPathComponent("Backups", isDirectory: true)
                let backups = (try? fm.contentsOfDirectory(at: backupRoot, includingPropertiesForKeys: nil)) ?? []
                guard let latest = backups.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).first else {
                    status = "No backup found in this app."
                    return
                }
                for relative in try fm.subpathsOfDirectory(atPath: latest.path) {
                    let saved = latest.appendingPathComponent(relative)
                    var isDirectory: ObjCBool = false
                    guard fm.fileExists(atPath: saved.path, isDirectory: &isDirectory), !isDirectory.boolValue else { continue }
                    let destination = target.appendingPathComponent(relative)
                    try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
                    try fm.copyItem(at: saved, to: destination)
                }
                status = "Restored files found in the latest backup. Newly added files without originals are not removed."
            }
        } catch {
            status = "Restore failed: \(error.localizedDescription)"
        }
    }
}
