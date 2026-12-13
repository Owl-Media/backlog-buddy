import BacklogBuddyCore
import SwiftUI
import UniformTypeIdentifiers

struct Backup: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data
    init(_ json: String) { data = Data(json.utf8) }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct PhoneSettings: View {
    @Environment(PhoneModel.self) var model
    @Environment(\.dismiss) var dismiss
    @AppStorage("cloudSync") var sync = false
    @AppStorage("atTop") var atTop = false
    @AppStorage("showLabels") var showLabels = true
    @AppStorage("showDue") var showDue = true
    @AppStorage("showModule") var showModule = true
    @AppStorage("showBacklog") var showBacklog = true
    @AppStorage("dailyBackups") var daily = true
    @ViewState var importing = false
    @ViewState var exporting = false
    @ViewState var file: Backup?
    @ViewState var pending: String?
    var body: some View {
        Form {
            Section("iCloud") {
                Toggle("Sync with iCloud", isOn: $sync).disabled(!CloudSync.available)
                CloudStatus(model.cloud, store:model.store, requested:sync)
            }
            Section("Board") {
                Toggle("Add new tasks at the top", isOn: $atTop)
                Toggle("Show backlog", isOn: $showBacklog)
                Toggle("Show labels", isOn: $showLabels)
                Toggle("Show due dates", isOn: $showDue)
                Toggle("Show module", isOn: $showModule)
            }
            Section("Data") {
                Toggle("Back up daily", isOn: $daily)
                Button("Back Up Now") { model.backUp(force: true) }
                NavigationLink("Local backups") {
                    List(model.backups, id: \.self) { url in
                        ShareLink(item: url) { Text(url.deletingPathExtension().lastPathComponent) }
                    }.navigationTitle("Local backups")
                }
                Button("Export backup") {
                    do {
                        file = try Backup(model.store.exportJson())
                        exporting = true
                    } catch { model.error = error.localizedDescription }
                }
                Button("Import backup") { importing = true }
            }
        }.navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
            .fileExporter(
                isPresented: $exporting, document: file, contentType: .json, defaultFilename: "backlog buddy"
            ) { if case .failure(let e) = $0 { model.error = e.localizedDescription } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    pending = try String(contentsOf: url, encoding: .utf8)
                } catch { model.error = error.localizedDescription }
            }
            .confirmationDialog(
                "Import this backup?",
                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                titleVisibility: .visible, presenting: pending
            ) { json in
                Button("Merge") {
                    model.perform { _ = try model.store.importJson(json: json, mode: .merge) }
                }
                Button("Replace all data", role: .destructive) {
                    model.perform { _ = try model.store.importJson(json: json, mode: .replace) }
                }
            }
    }
}
