import CloudKit
import Combine
import CoreData
import Foundation
import Observation
import SwiftUI

@Observable @MainActor public final class CloudSync {
    nonisolated public static var available: Bool {
        #if CLOUDKIT_ENABLED
            true
        #else
            false
        #endif
    }
    public private(set) var lastImport: Date?
    public private(set) var lastExport: Date?
    public private(set) var account: CKAccountStatus = .couldNotDetermine
    public private(set) var stalled = false
    private var active = Set<UUID>()
    private var errors: [Int: String] = [:]
    private var monitoring = false
    private(set) var pendingSave: Date?
    @ObservationIgnored private let imported = PassthroughSubject<Void, Never>()
    @ObservationIgnored private var observers = Set<AnyCancellable>()
    @ObservationIgnored private var timeout: Task<Void, Never>?

    public init() {}
    public var status: String {
        if stalled { return "Sync appears stalled. Your changes are saved locally. Reopen backlog buddy to retry." }
        if let error = errors.values.first { return "Saved locally. " + error }
        switch account {
        case .noAccount: return "Sign in to iCloud to sync."
        case .restricted: return "iCloud access is restricted."
        case .available: break
        default: return "Checking iCloud availability…"
        }
        if !active.isEmpty { return "Syncing…" }
        return pendingSave == nil ? "iCloud sync is on" : "Saved locally. Waiting for iCloud to export changes."
    }
    public func message(requested: Bool, store: ProjectStore) -> String {
        if let warning = store.cloudWarning, requested { return warning }
        if requested != store.cloudEnabled {
            return requested
                ? "Close and reopen backlog buddy to start syncing." : "Close and reopen backlog buddy to stop syncing."
        }
        return requested
            ? status : "Enable on each device to sync projects, tasks and history using private iCloud storage."
    }

    public func observe(_ store: ProjectStore, reload: @escaping @MainActor () -> Void) {
        guard store.cloudEnabled, !monitoring else { return }
        monitoring = true
        let center = NotificationCenter.default
        let container = store.persistence.container
        center.publisher(for: NSPersistentCloudKitContainer.eventChangedNotification, object: container)
            .receive(on: DispatchQueue.main).sink { [weak self] note in
                guard
                    let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                        as? NSPersistentCloudKitContainer.Event
                else { return }
                self?.record(event)
            }.store(in: &observers)
        observeStoreChanges(store, reload: reload)
        center.publisher(for: .CKAccountChanged).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }.store(in: &observers)
        refresh()
    }
    // Core Data schedules CloudKit exports on context save. Track saves separately
    // from imports so a local edit never appears as a completed round trip.
    func observeStoreChanges(_ store: ProjectStore, reload: @escaping @MainActor () -> Void) {
        let center = NotificationCenter.default
        let coordinator = store.persistence.container.persistentStoreCoordinator
        center.publisher(for: .NSManagedObjectContextDidSaveObjectIDs, object: store.context)
            .compactMap { @Sendable note -> Date? in
                for key in [NSInsertedObjectIDsKey, NSUpdatedObjectIDsKey, NSDeletedObjectIDsKey] {
                    if let ids = note.userInfo?[key] as? Set<NSManagedObjectID>,
                       ids.contains(where: { $0.persistentStore?.configurationName == "Board" }) {
                        return Date()
                    }
                }
                return nil
            }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.pendingSave = $0 }
            .store(in: &observers)

        // An import can finish without a separate remote-change notification.
        center.publisher(for: .NSPersistentStoreRemoteChange, object: coordinator)
            .map { @Sendable _ in () }
            .merge(with: imported)
            .debounce(for: .milliseconds(200), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                do {
                    try store.reconcileImportedRecords()
                    self?.errors[-2] = nil
                    reload()
                } catch { self?.errors[-2] = error.localizedDescription }
            }.store(in: &observers)
    }

    public func refresh() {
        guard monitoring else { return }
        Task {
            do {
                account = try await CKContainer(identifier: BoardModel.containerID).accountStatus()
                errors[-1] = nil
            } catch {
                account = .temporarilyUnavailable
                errors[-1] = error.localizedDescription
            }
        }
    }
    private func record(_ event: NSPersistentCloudKitContainer.Event) {
        timeout?.cancel()
        stalled = false
        if let end = event.endDate {
            active.remove(event.identifier)
            if event.succeeded {
                errors[event.type.rawValue] = nil
                if event.type == .import {
                    lastImport = end
                    imported.send()
                }
                if event.type == .export {
                    lastExport = end
                    if let pendingSave, pendingSave <= event.startDate { self.pendingSave = nil }
                }
            } else {
                errors[event.type.rawValue] =
                    event.error?.localizedDescription ?? "iCloud could not finish syncing."
            }
        } else {
            active.insert(event.identifier)
        }
        if !active.isEmpty {
            timeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(180)) } catch { return }
                self?.stalled = true
            }
        }
    }
}

public struct CloudStatus: View {
    let monitor: CloudSync
    let store: ProjectStore
    let requested: Bool
    public init(_ monitor: CloudSync, store: ProjectStore, requested: Bool) {
        self.monitor = monitor
        self.store = store
        self.requested = requested
    }
    public var body: some View {
        Text(monitor.message(requested: requested, store: store)).foregroundStyle(.secondary)
        if store.cloudEnabled {
            if let date = monitor.lastImport { LabeledContent("Last import", value: date.formatted()) }
            if let date = monitor.lastExport { LabeledContent("Last export", value: date.formatted()) }
            Button("Check iCloud Account") { monitor.refresh() }
        }
    }
}

#if DEBUG
    /// This launch path bypasses the normal model, migrations, preferences and backups.
    public struct CloudKitSchemaView: View {
        nonisolated public static var requested: Bool {
            let env = ProcessInfo.processInfo.environment
            return ProcessInfo.processInfo.arguments.contains("-initializeCloudKitSchema")
                && env["APP_STORE"] == nil && env["APP_SCREEN"] == nil && env["XCTestConfigurationFilePath"] == nil
        }
        private typealias ViewState<Value> = SwiftUI.State<Value>
        @ViewState private var result: String?
        public init() {}
        private static let work = Task.detached(priority: .utility) { initialize() }
        public var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                Text("CloudKit Development Schema").font(.title2.bold())
                if let result {
                    Text(result).textSelection(.enabled)
                } else {
                    ProgressView("Initializing schema…")
                }
            }.padding(24).task { result = await Self.work.value }
        }
        nonisolated private static func initialize() -> String {
            guard CloudSync.available else { return "Run a signed Xcode Debug build with CloudKit enabled." }
            let folder = FileManager.default.temporaryDirectory.appending(path: uuid())
            defer { try? FileManager.default.removeItem(at: folder) }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let controller = try PersistenceController(directory: folder, cloud: true)
                defer { try? controller.close() }
                try controller.container.initializeCloudKitSchema(options: [])
                return
                    "Development schema initialized. Disable -initializeCloudKitSchema, then review and deploy the schema in CloudKit Console."
            } catch {
                return
                    "Schema initialization failed. \(error.localizedDescription) Check signing and the Xcode console."
            }
        }
    }
#endif
