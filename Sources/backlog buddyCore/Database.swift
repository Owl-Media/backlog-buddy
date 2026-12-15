import CoreData
import Foundation

public enum CoreError: LocalizedError {
    case Storage(String)
    case NotFound(String)
    case InvalidInput(String)
    case Import(String)
    public var errorDescription: String? {
        switch self {
        case .Storage(let m), .InvalidInput(let m), .Import(let m): m
        case .NotFound(let id): "No item with ID \(id)."
        }
    }
}

func require(_ test: Bool, _ reason: String) throws {
    if !test { throw CoreError.InvalidInput(reason) }
}
func nameOf(_ value: String) throws -> String {
    let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
    try require(!name.isEmpty, "Enter a name or title.")
    return name
}
func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
func uuid() -> String { UUID().uuidString.lowercased() }
typealias Row = [String: Any]
func encode<T: Encodable>(_ object: T) throws -> Data {
    let encoder = JSONEncoder()
    encoder.keyEncodingStrategy = .convertToSnakeCase
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(object)
}
func decode<T: Decodable>(_ type: T.Type, _ object: Any) throws -> T {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try decoder.decode(type, from: JSONSerialization.data(withJSONObject: object))
}

public func defaultStorePath() -> String {
    storePath(in: .applicationSupportDirectory)
}

// Keep using an existing store in place, including its WAL, device paths and backups.
func storePath(in root: URL) -> String {
    let current = root.appending(path: "backlog buddy/backlog buddy.sqlite")
    let previous = root.appending(path: "OpenBoard/OpenBoard.sqlite")
    for file in [current, previous] {
        let managed = file.deletingPathExtension().appendingPathExtension("coredata").appending(path: "Board.sqlite")
        if FileManager.default.fileExists(atPath: managed.path) || FileManager.default.fileExists(atPath: file.path) {
            return file.path
        }
    }
    return current.path
}
public func adoptPreviousData(storePath: String) -> Bool {
    let fm = FileManager.default
    let target = URL(fileURLWithPath: storePath).deletingLastPathComponent()
    let old = target.deletingLastPathComponent().appending(path: "OpenAgile")
    guard !fm.fileExists(atPath: storePath),
        !fm.fileExists(atPath: URL(fileURLWithPath: storePath).deletingPathExtension().appendingPathExtension("coredata").path),
        fm.fileExists(atPath: old.appending(path: "OpenAgile.sqlite").path)
    else { return false }
    do {
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        for file in try fm.contentsOfDirectory(at: old, includingPropertiesForKeys: nil).sorted(by: {
            $0.lastPathComponent > $1.lastPathComponent
        }) {
            let dest = target.appending(
                path: file.lastPathComponent.replacingOccurrences(
                    of: "OpenAgile.sqlite", with: URL(fileURLWithPath: storePath).lastPathComponent))
            if !fm.fileExists(atPath: dest.path) { try fm.copyItem(at: file, to: dest) }
        }
        return true
    } catch { return false }
}

// A private context serializes writes from the UI and the board move worker.
// Nested operations share the outer save so a failed import cannot partially commit.
public final class ProjectStore: @unchecked Sendable {
    let persistence: PersistenceController
    var context: NSManagedObjectContext { persistence.context }
    private var depth = 0
    public var storagePath: String { persistence.directory?.appending(path: "Board.sqlite").path ?? ":memory:" }
    public var cloudEnabled: Bool { persistence.cloudEnabled }
    public var cloudWarning: String? { persistence.loadWarning }
    init(_ persistence: PersistenceController) { self.persistence = persistence }

    public static func open(path: String, cloudSync: Bool = false) throws -> ProjectStore {
        if path == ":memory:" { return try ProjectStore(PersistenceController(directory: nil, cloud: false)) }
        let legacy = URL(fileURLWithPath: path)
        let folder = legacy.deletingPathExtension().appendingPathExtension("coredata")
        try prepareStore(legacy: legacy, directory: folder)
        let useCloud =
            cloudSync && CloudSync.available && path == defaultStorePath()
            && ProcessInfo.processInfo.environment["APP_STORE"] == nil
            && ProcessInfo.processInfo.environment["APP_SCREEN"] == nil
        do {
            let store = try ProjectStore(PersistenceController(directory: folder, cloud: useCloud))
            if useCloud { try store.reconcileImportedRecords() }
            return store
        } catch  where useCloud {
            let local = try PersistenceController(directory: folder, cloud: false)
            local.loadWarning = "Saving locally. Reopen backlog buddy to retry iCloud. " + error.localizedDescription
            return ProjectStore(local)
        }
    }

    func transaction<T>(_ body: @Sendable () throws -> T) throws -> T {
        try context.performAndWait {
            if depth > 0 { return try body() }
            depth += 1
            defer {
                depth -= 1
                context.reset()
            }
            do {
                let value = try body()
                if context.hasChanges { try context.save() }
                return value
            } catch {
                context.rollback()
                throw error
            }
        }
    }

    // CloudKit has no uniqueness constraints. Two offline devices can allocate
    // the same number. Keep the older task and use a stable ID to break ties.
    // A lane may arrive in a later import, so defer repairs for missing parents.
    func reconcileImportedRecords() throws {
        try transaction {
            for project in try projects(includeArchived: true) {
                let lanes = try lanes(projectId: project.id)
                let items: [TaskItem] = try read("task", "project_id", project.id, order: ["created_at"])
                let record = try object("project", project.id)
                let maximum = items.map(\.number).max() ?? 0
                try require(maximum < Int64.max, "Task number exhausted.")
                var next = max(record.value(forKey: "v_next_number") as? Int64 ?? 1, maximum + 1)
                var used = Set<Int64>()
                for var item in items {
                    var changed = false
                    if !used.insert(item.number).inserted {
                        try require(next < Int64.max, "Task number exhausted.")
                        item.number = next
                        next += 1
                        changed = true
                    }
                    if let lane = lanes.first(where: { $0.id == item.laneId }), lane.status != item.status {
                        item.status = lane.status
                        item.completedAt = lane.status == .done ? (item.completedAt ?? now()) : nil
                        changed = true
                    }
                    if changed { try save("task", item) }
                }
                if (record.value(forKey: "v_next_number") as? Int64 ?? 1) != next {
                    record.setValue(next, forKey: "v_next_number")
                }
            }
        }
    }

    private var lastToken: NSPersistentHistoryToken?
    private var revision: Int64 = 0
    public func dataVersion() throws -> Int64 {
        context.performAndWait {
            if persistence.directory != nil {
                let token = persistence.container.persistentStoreCoordinator.currentPersistentHistoryToken(
                    fromStores: nil)
                if token != lastToken {
                    lastToken = token
                    revision &+= 1
                }
            }
            return revision
        }
    }

    // Managed objects stay on the context queue. Public methods return value types only.
    func objects(_ table: String, _ key: String? = nil, _ value: String? = nil, order: [String] = []) throws
        -> [NSManagedObject]
    {
        let request = NSFetchRequest<NSManagedObject>(entityName: BoardModel.entityName(table))
        if let key, let value { request.predicate = NSPredicate(format: "%K == %@", "v_" + key, value) }
        request.sortDescriptors = (order + ["id"]).map { NSSortDescriptor(key: "v_" + $0, ascending: true) }
        request.returnsObjectsAsFaults = false
        return try context.fetch(request)
    }
    func object(_ table: String, _ id: String) throws -> NSManagedObject {
        guard let item = try objects(table, "id", id).first else { throw CoreError.NotFound(id) }
        return item
    }
    func read<T: Decodable & Sendable>(
        _ table: String, _ key: String? = nil, _ value: String? = nil, order: [String] = ["sort_order"]
    ) throws -> [T] {
        try transaction {
            let rows = try objects(table, key, value, order: order).map { item in
                var row: Row = [:]
                for field in item.entity.attributesByName.keys {
                    let key = String(field.dropFirst(2))
                    if key == "archived" {
                        row[key] = (item.value(forKey: field) as? NSNumber)?.boolValue
                    } else if let bytes = item.value(forKey: field) as? Data {
                        row[key] = try JSONDecoder().decode([String].self, from: bytes)
                    } else {
                        row[key] = item.value(forKey: field)
                    }
                }
                return row
            }
            return try decode([T].self, rows)
        }
    }
    func one<T: Decodable & Sendable>(_ table: String, _ id: String) throws -> T {
        guard let item: T = try read(table, "id", id, order: []).first else { throw CoreError.NotFound(id) }
        return item
    }
    @discardableResult func save<T: Encodable>(_ table: String, _ item: T) throws -> T {
        guard let row = try JSONSerialization.jsonObject(with: encode(item)) as? Row else {
            throw CoreError.Storage("Invalid record.")
        }
        let id = row["id"] as? String ?? uuid()
        let record =
            try objects(table, "id", id).first
            ?? NSEntityDescription.insertNewObject(forEntityName: BoardModel.entityName(table), into: context)
        record.setValue(id, forKey: "v_id")
        for field in record.entity.attributesByName.keys {
            let key = String(field.dropFirst(2))
            if ["id", "next_number", "seq"].contains(key) { continue }
            if let list = row[key] as? [String] {
                record.setValue(try JSONEncoder().encode(list), forKey: field)
            } else {
                record.setValue(row[key], forKey: field)
            }
        }
        if table == "task_change" {
            let last =
                try objects(table, "task_id", row["task_id"] as? String).compactMap {
                    $0.value(forKey: "v_seq") as? Int64
                }.max() ?? 0
            record.setValue(last + 1, forKey: "v_seq")
        }
        return item
    }
    func remove(_ table: String, _ key: String, _ id: String) throws {
        for item in try objects(table, key, id) { context.delete(item) }
    }
    func syncNumbers() throws {
        for project in try objects("project") {
            let current = project.value(forKey: "v_next_number") as? Int64 ?? 1
            let items = try objects("task", "project_id", project.value(forKey: "v_id") as? String)
            let highest = items.compactMap { $0.value(forKey: "v_number") as? Int64 }.max() ?? 0
            try require(highest < Int64.max, "Task number exhausted.")
            project.setValue(max(current, highest + 1), forKey: "v_next_number")
        }
    }
}
