import CoreData
import Foundation
import SQLite3

// Version numbers and SQL match the original backlog buddy SQLite files.
// Steps 2 and 3 also backfill existing rows inside the migration transaction.
let schemaSteps: [[String]] = [
    [  // 1
        """
        CREATE TABLE project (
            id          TEXT PRIMARY KEY,
            name        TEXT NOT NULL,
            notes       TEXT NOT NULL DEFAULT '',
            archived    INTEGER NOT NULL DEFAULT 0,
            sort_order  INTEGER NOT NULL,
            created_at  INTEGER NOT NULL
        );
        CREATE TABLE task (
            id            TEXT PRIMARY KEY,
            project_id    TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
            title         TEXT NOT NULL,
            notes         TEXT NOT NULL DEFAULT '',
            status        TEXT NOT NULL CHECK (status IN ('todo', 'doing', 'done')),
            priority      TEXT NOT NULL CHECK (priority IN ('low', 'normal', 'high')),
            due_date      TEXT,
            sort_order    INTEGER NOT NULL,
            created_at    INTEGER NOT NULL,
            completed_at  INTEGER
        );
        CREATE INDEX task_by_project ON task (project_id, sort_order);
        CREATE INDEX task_by_due_date ON task (due_date) WHERE status != 'done';
        """
    ],
    [  // 2
        """
        CREATE TABLE lane (
            id          TEXT PRIMARY KEY,
            project_id  TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
            name        TEXT NOT NULL,
            status      TEXT NOT NULL CHECK (status IN ('backlog', 'todo', 'doing', 'done')),
            sort_order  INTEGER NOT NULL
        );
        CREATE INDEX lane_by_project ON lane (project_id, sort_order);
        """,
        """
        CREATE TABLE task_with_lane (
            id            TEXT PRIMARY KEY,
            project_id    TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
            lane_id       TEXT NOT NULL REFERENCES lane(id) ON DELETE CASCADE,
            title         TEXT NOT NULL,
            notes         TEXT NOT NULL DEFAULT '',
            status        TEXT NOT NULL CHECK (status IN ('backlog', 'todo', 'doing', 'done')),
            priority      TEXT NOT NULL CHECK (priority IN ('low', 'normal', 'high')),
            due_date      TEXT,
            sort_order    INTEGER NOT NULL,
            created_at    INTEGER NOT NULL,
            completed_at  INTEGER
        );
        INSERT INTO task_with_lane
            SELECT t.id, t.project_id,
                   (SELECT l.id FROM lane l
                     WHERE l.project_id = t.project_id AND l.status = t.status
                     ORDER BY l.sort_order LIMIT 1),
                   t.title, t.notes, t.status, t.priority, t.due_date, t.sort_order, t.created_at, t.completed_at
              FROM task t;
        DROP TABLE task;
        ALTER TABLE task_with_lane RENAME TO task;
        CREATE INDEX task_by_lane ON task (lane_id, sort_order);
        CREATE INDEX task_by_due_date ON task (due_date) WHERE status != 'done';
        """,
    ],
    [  // 3
        """
        ALTER TABLE project ADD COLUMN key TEXT NOT NULL DEFAULT '';
        ALTER TABLE project ADD COLUMN icon TEXT NOT NULL DEFAULT '';
        ALTER TABLE project ADD COLUMN color TEXT NOT NULL DEFAULT '';
        ALTER TABLE project ADD COLUMN next_number INTEGER NOT NULL DEFAULT 1;
        CREATE TABLE label (
            id          TEXT PRIMARY KEY,
            project_id  TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
            name        TEXT NOT NULL,
            color       TEXT NOT NULL,
            sort_order  INTEGER NOT NULL
        );
        CREATE INDEX label_by_project ON label (project_id, sort_order);
        CREATE TABLE task_numbered (
            id            TEXT PRIMARY KEY,
            project_id    TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
            lane_id       TEXT NOT NULL REFERENCES lane(id) ON DELETE CASCADE,
            number        INTEGER NOT NULL DEFAULT 0,
            title         TEXT NOT NULL,
            notes         TEXT NOT NULL DEFAULT '',
            status        TEXT NOT NULL,
            priority      TEXT NOT NULL,
            due_date      TEXT,
            sort_order    INTEGER NOT NULL,
            created_at    INTEGER NOT NULL,
            completed_at  INTEGER
        );
        INSERT INTO task_numbered
            SELECT id, project_id, lane_id, 0, title, notes, status,
                   CASE priority WHEN 'normal' THEN 'none' ELSE priority END,
                   due_date, sort_order, created_at, completed_at
              FROM task;
        DROP TABLE task;
        ALTER TABLE task_numbered RENAME TO task;
        CREATE INDEX task_by_lane ON task (lane_id, sort_order);
        CREATE INDEX task_by_due_date ON task (due_date) WHERE status != 'done';
        CREATE TABLE task_label (
            task_id   TEXT NOT NULL REFERENCES task(id) ON DELETE CASCADE,
            label_id  TEXT NOT NULL REFERENCES label(id) ON DELETE CASCADE,
            PRIMARY KEY (task_id, label_id)
        );
        CREATE INDEX task_label_by_label ON task_label (label_id);
        """
    ],
    [  // 4
        """
        CREATE TABLE cycle (
            id          TEXT PRIMARY KEY,
            project_id  TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
            name        TEXT NOT NULL,
            start_date  TEXT NOT NULL,
            end_date    TEXT NOT NULL,
            sort_order  INTEGER NOT NULL
        );
        CREATE INDEX cycle_by_project ON cycle (project_id, start_date);
        CREATE TABLE module (
            id           TEXT PRIMARY KEY,
            project_id   TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
            name         TEXT NOT NULL,
            description  TEXT NOT NULL DEFAULT '',
            sort_order   INTEGER NOT NULL
        );
        CREATE INDEX module_by_project ON module (project_id, sort_order);
        ALTER TABLE task ADD COLUMN kind TEXT NOT NULL DEFAULT 'task';
        ALTER TABLE task ADD COLUMN cycle_id TEXT REFERENCES cycle(id) ON DELETE SET NULL;
        ALTER TABLE task ADD COLUMN module_id TEXT REFERENCES module(id) ON DELETE SET NULL;
        """
    ],
    [  // 5
        """
        ALTER TABLE project ADD COLUMN theme_colors TEXT NOT NULL DEFAULT '';
        ALTER TABLE project ADD COLUMN theme_mode TEXT NOT NULL DEFAULT 'auto';
        ALTER TABLE project ADD COLUMN theme_intensity INTEGER NOT NULL DEFAULT 50;
        ALTER TABLE project ADD COLUMN theme_grain INTEGER NOT NULL DEFAULT 0;
        """
    ],
    [  // 6
        """
        CREATE TABLE pin (
            id          TEXT PRIMARY KEY,
            project_id  TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
            task_id     TEXT REFERENCES task(id) ON DELETE CASCADE,
            cycle_id    TEXT REFERENCES cycle(id) ON DELETE CASCADE,
            module_id   TEXT REFERENCES module(id) ON DELETE CASCADE,
            sort_order  INTEGER NOT NULL,
            CHECK ((task_id IS NOT NULL) + (cycle_id IS NOT NULL) + (module_id IS NOT NULL) = 1)
        );
        CREATE UNIQUE INDEX pin_by_item ON pin (coalesce(task_id, cycle_id, module_id));
        CREATE INDEX pin_by_project ON pin (project_id, sort_order);
        """
    ],
    [  // 7
        """
        CREATE TABLE task_change (
            seq        INTEGER PRIMARY KEY AUTOINCREMENT,
            task_id    TEXT NOT NULL REFERENCES task(id) ON DELETE CASCADE,
            at         INTEGER NOT NULL,
            field      TEXT NOT NULL,
            old_value  TEXT NOT NULL DEFAULT '',
            new_value  TEXT NOT NULL DEFAULT ''
        );
        CREATE INDEX task_change_by_task ON task_change (task_id, at);
        """
    ],
    [  // 8
        """
        ALTER TABLE task ADD COLUMN archived_at INTEGER;
        """
    ],
    [  // 9
        """
        ALTER TABLE task ADD COLUMN agent TEXT NOT NULL DEFAULT '';
        ALTER TABLE task ADD COLUMN agent_session TEXT NOT NULL DEFAULT '';
        """
    ],
    [  // 10
        """
        ALTER TABLE task ADD COLUMN agent_claim TEXT NOT NULL DEFAULT '';
        """
    ],
    [  // 11
        """
        ALTER TABLE task ADD COLUMN commit_id TEXT; ALTER TABLE task ADD COLUMN commit_date TEXT;
        """
    ],
    [  // 12
        """
        CREATE TABLE project_repository (project_id TEXT PRIMARY KEY REFERENCES project(id) ON DELETE CASCADE, path TEXT NOT NULL);
        """
    ],
]

// Read a consistent SQLite snapshot, including uncheckpointed WAL pages. Only the
// in-memory copy goes through the twelve historical migrations.
private final class LegacyReader {
    private let db: OpaquePointer
    private let lock = NSRecursiveLock()
    deinit { sqlite3_close(db) }
    init(url: URL) throws {
        var source: OpaquePointer?
        defer { sqlite3_close(source) }
        guard sqlite3_open_v2(url.path, &source, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw CoreError.Storage("Unable to read previous database.")
        }
        var copy: OpaquePointer?
        guard sqlite3_open(":memory:", &copy) == SQLITE_OK, let copy else {
            throw CoreError.Storage("Unable to allocate migration store.")
        }
        db = copy
        guard let backup = sqlite3_backup_init(copy, "main", source, "main") else { throw failure }
        let result = sqlite3_backup_step(backup, -1)
        let finish = sqlite3_backup_finish(backup)
        guard result == SQLITE_DONE && finish == SQLITE_OK else { throw failure }
        let store = self
        try exec("PRAGMA foreign_keys=ON")
        try store.transaction {
            let version = Int(try store.scalar("PRAGMA user_version"))
            try require((0...schemaSteps.count).contains(version), "Unsupported database version.")
            for index in version..<schemaSteps.count {
                for (part, sql) in schemaSteps[index].enumerated() {
                    try store.exec(sql)
                    if index == 1 && part == 0 {
                        for row in try store.rows("SELECT id FROM project") {
                            guard let id = row["id"] as? String else {
                                throw CoreError.Storage("Missing project ID.")
                            }
                            try store.defaultLanes(id)
                        }
                    }
                }
                if index == 2 {
                    for row in try store.rows("SELECT id,name FROM project ORDER BY sort_order,created_at") {
                        guard let id = row["id"] as? String, let name = row["name"] as? String else {
                            throw CoreError.Storage("Unreadable project.")
                        }
                        let key = try store.suggestProjectKey(name: name)
                        try store.run(
                            "UPDATE project SET key=?,icon='folder',color='indigo' WHERE id=?", [key, id])
                        try store.run(
                            "WITH ranked AS (SELECT id,row_number() OVER (ORDER BY created_at,sort_order,id) n FROM task WHERE project_id=?1) UPDATE task SET number=(SELECT n FROM ranked WHERE ranked.id=task.id) WHERE project_id=?1",
                            [id])
                        try store.syncNumbers()
                    }
                }
                try store.exec("PRAGMA user_version=\(index+1)")
            }
        }
        try require(try rows("PRAGMA foreign_key_check").isEmpty, "Broken references in previous database.")
    }
    private var failure: CoreError { .Storage(String(cString: sqlite3_errmsg(db))) }
    private func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw failure }
    }
    func transaction<T>(_ body: () throws -> T) throws -> T {
        try lock.withLock {
            if sqlite3_get_autocommit(db) == 0 { return try body() }
            try exec("BEGIN IMMEDIATE")
            do {
                let value = try body()
                try exec("COMMIT")
                return value
            } catch {
                try? exec("ROLLBACK")
                throw error
            }
        }
    }
    func rows(_ sql: String, _ args: [Any?] = []) throws -> [Row] {
        try lock.withLock {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw failure }
            defer { sqlite3_finalize(statement) }
            for (offset, value) in args.enumerated() {
                let i = Int32(offset + 1)
                let code: Int32
                switch value {
                case let v as String:
                    code = sqlite3_bind_text(
                        statement, i, v, Int32(v.utf8.count),
                        unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                case let v as NSNumber: code = sqlite3_bind_int64(statement, i, v.int64Value)
                case nil, is NSNull: code = sqlite3_bind_null(statement, i)
                default: throw CoreError.Storage("Invalid database parameter.")
                }
                guard code == SQLITE_OK else { throw failure }
            }
            var result: [Row] = []
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_DONE: return result
                case SQLITE_ROW:
                    var row: Row = [:]
                    for i in 0..<sqlite3_column_count(statement) {
                        let key = String(cString: sqlite3_column_name(statement, i))
                        switch sqlite3_column_type(statement, i) {
                        case SQLITE_INTEGER: row[key] = sqlite3_column_int64(statement, i)
                        case SQLITE_TEXT:
                            row[key] = String(
                                decoding: UnsafeBufferPointer(
                                    start: sqlite3_column_text(statement, i),
                                    count: Int(sqlite3_column_bytes(statement, i))), as: UTF8.self)
                        default: break
                        }
                    }
                    result.append(row)
                default: throw failure
                }
            }
        }
    }
    func run(_ sql: String, _ args: [Any?] = []) throws { _ = try rows(sql, args) }
    func scalar(_ sql: String, _ args: [Any?] = []) throws -> Int64 {
        try rows(sql, args).first?.values.first as? Int64 ?? 0
    }

    func syncNumbers() throws {
        try run(
            "UPDATE project SET next_number=max(next_number,coalesce((SELECT max(number)+1 FROM task WHERE project_id=project.id),1))"
        )
    }
    func read<T: Decodable>(_ table: String, _ suffix: String = "", _ args: [Any?] = []) throws -> [T] {
        var fields = "*"
        if table == "task" {
            fields +=
                ", (SELECT json_group_array(label_id) FROM task_label WHERE task_id=task.id) AS label_ids"
        }
        let values = try rows("SELECT \(fields) FROM \(table) " + suffix, args).map { row in
            var r = row
            if table == "project" {
                r["archived"] = (r["archived"] as? Int64) == 1
                r["theme_colors"] = (r["theme_colors"] as? String ?? "").split(separator: ",").map(
                    String.init)
            } else if table == "task" {
                r["label_ids"] = try JSONDecoder().decode(
                    [String].self, from: Data((r["label_ids"] as? String ?? "[]").utf8))
                r["agent_claim"] = nil
            } else if table == "pin" {
                for kind in PinKind.allCases where r[kind.rawValue + "_id"] != nil {
                    r["kind"] = kind.rawValue
                    r["item_id"] = r[kind.rawValue + "_id"]
                }
            }
            return r
        }
        return try decode([T].self, values)
    }
    private func defaultLanes(_ project: String) throws {
        for (i, status) in TaskStatus.allCases.enumerated() {
            try run(
                "INSERT INTO lane VALUES(?,?,?,?,?)",
                [uuid(), project, ["Backlog", "To Do", "In Progress", "Done"][i], status.rawValue, i])
        }
    }
    private func suggestProjectKey(name: String) throws -> String {
        try suggestedKey(name) { try self.scalar("SELECT count(*) FROM project WHERE key=?", [$0]) > 0 }
    }
    func migrate(into store: ProjectStore) throws {
        var file = BoardFile()
        file.projects = try read("project")
        file.lanes = try read("lane")
        file.tasks = try read("task")
        file.modules = try read("module")
        file.cycles = try read("cycle")
        file.labels = try read("label")
        file.pins = try read("pin")
        file.history = try read("task_change", "ORDER BY at,seq")
        let numbers = try rows("SELECT id,next_number FROM project").map { row -> (String, Int64) in
            guard let id = row["id"] as? String, let number = row["next_number"] as? Int64 else {
                throw CoreError.Storage("Invalid project counter.")
            }
            return (id, number)
        }
        let links = try rows("SELECT * FROM project_repository").compactMap { row -> (String, String)? in
            guard let id = row["project_id"] as? String, let path = row["path"] as? String else { return nil }
            return (id, path)
        }
        try store.transaction { [file] in
            try store.apply(file, mode: .replace)
            for (id, number) in numbers {
                let project = try store.object("project", id)
                project.setValue(
                    max(number, project.value(forKey: "v_next_number") as? Int64 ?? 1), forKey: "v_next_number")
            }
            for (id, path) in links { try store.saveRepository(id, path) }
        }
    }
}

extension ProjectStore {
    static func prepareStore(legacy: URL, directory: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: directory.path) {
            try require(
                fm.fileExists(atPath: directory.appending(path: "Board.sqlite").path),
                "Missing Core Data store. Restore a backup before continuing.")
            return
        }
        let stage = directory.deletingLastPathComponent().appending(path: ".backlogBuddy-migration-" + uuid())
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        let controller = try PersistenceController(directory: stage, cloud: false)
        if fm.fileExists(atPath: legacy.path) {
            try LegacyReader(url: legacy).migrate(into: ProjectStore(controller))
        }
        try controller.close()
        try fm.moveItem(at: stage, to: directory)
    }
}
