import SQLite3
import XCTest

@testable import BacklogBuddyCore

final class MigrationTests: XCTestCase {
    func testRenamedAppFindsPreviousStores() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let current = root.appending(path: "backlog buddy/backlog buddy.sqlite").path
        let previous = root.appending(path: "OpenBoard/OpenBoard.sqlite")
        XCTAssertEqual(storePath(in: root), current)
        try FileManager.default.createDirectory(at: previous.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: previous)
        XCTAssertEqual(storePath(in: root), previous.path)
        try FileManager.default.removeItem(at: previous)
        let oldStore = try ProjectStore.open(path: previous.path)
        let project = try oldStore.createProject(name: "Before rename")
        XCTAssertEqual(storePath(in: root), previous.path)
        let reopened = try ProjectStore.open(path: storePath(in: root))
        XCTAssertEqual(try reopened.projects(includeArchived: true), [project])
        _ = try ProjectStore.open(path: current)
        XCTAssertEqual(storePath(in: root), current)
    }

    func testRenamedAppAcceptsPreviousExports() throws {
        let store = try ProjectStore.open(path: ":memory:")
        let project = try store.createProject(name: "Before rename")
        let json = try store.exportJson()
        XCTAssertEqual(try BoardFile(json: json).format, "backlogbuddy")
        for format in ["openboard", "backlog buddy", "backlogbuddy"] {
            let file = try BoardFile(json: json.replacingOccurrences(of: "backlogbuddy", with: format))
            XCTAssertEqual(file.projects, [project])
        }
    }

    func testOriginalDatabaseAndReopen() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appending(path: "fixture.sqlite").path
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &handle), SQLITE_OK)
        let seed = """
            \(schemaSteps[0][0])
            INSERT INTO project(id,name,sort_order,created_at) VALUES('p','Web',0,100);
            INSERT INTO task(id,project_id,title,status,priority,sort_order,created_at)
            VALUES('t','p','Existing','todo','normal',0,101);
            PRAGMA user_version=1;
            """
        XCTAssertEqual(sqlite3_exec(handle, seed, nil, nil, nil), SQLITE_OK)
        sqlite3_close(handle)
        let originalFile = try Data(contentsOf: URL(fileURLWithPath: path))
        let db = try ProjectStore.open(path: path)
        XCTAssertNotEqual(db.storagePath, path)
        XCTAssertEqual(try db.projects(includeArchived: false).first?.key, "WEB")
        let original = try XCTUnwrap(db.tasks(projectId: "p").first)
        XCTAssertEqual(original.priority, .noPriority)
        XCTAssertEqual(original.number, 1)
        let second = try ProjectStore.open(path: path)
        let version = try db.dataVersion()
        XCTAssertEqual(
            try second.createTask(laneId: original.laneId, title: "Next", atTop: false).number, 2)
        XCTAssertNotEqual(try db.dataVersion(), version)
        XCTAssertEqual(try db.tasks(projectId: "p").count, 2)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: path)), originalFile)
    }
    func testLegacyJSON() throws {
        let db = try ProjectStore.open(path: ":memory:")
        let json = """
            {"format":"openagile","version":1,"projects":[{"id":"p","name":"Older","archived":false,"sort_order":0,"created_at":1}],
             "tasks":[{"id":"t","project_id":"p","title":"Legacy","status":"todo","priority":"normal","sort_order":0,"created_at":2}]}
            """
        _ = try db.importJson(json: json, mode: .replace)
        let lane = try XCTUnwrap(db.lanes(projectId: "p").first { $0.status == .todo })
        XCTAssertEqual(try db.tasks(projectId: "p").first?.laneId, lane.id)
    }
    func testSearchAndProjectExport() throws {
        let db = try ProjectStore.open(path: ":memory:")
        let p = try db.createProject(name: "Web")
        _ = try db.createProject(name: "Other")
        let lane = try XCTUnwrap(db.lanes(projectId: p.id).first)
        let label = try db.createLabel(projectId: p.id, name: "Design", color: "red")
        let t = try db.saveTask(
            nil, laneId: lane.id, title: "東京", notes: "", priority: .medium, kind: .task, dueDate: nil,
            moduleId: nil, labelIds: [label.id])
        XCTAssertEqual(try db.search(query: "WEB-1 東京 design", limit: 2).tasks.map(\.id), [t.id])
        _ = try db.pinItem(kind: .task, itemId: t.id)
        _ = try db.archiveTask(id: t.id)
        XCTAssertTrue(try db.pins(projectId: p.id).isEmpty)
        XCTAssertTrue(try db.search(query: "東京", limit: 2).tasks.isEmpty)
        let export = try BoardFile(json: db.exportProjectJson(projectId: p.id))
        XCTAssertEqual(export.projects, [p])
        XCTAssertEqual(export.tasks.first?.id, t.id)
        XCTAssertFalse(export.history.isEmpty)
    }
    func testGitCommitResolution() throws {
        let db = try ProjectStore.open(path: ":memory:")
        let p = try db.createProject(name: "Repo")
        let root = FileManager.default.temporaryDirectory.appending(path: "repo " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try db.git(root.path, ["init"])
        _ = try db.git(root.path, ["-c", "user.name=Test", "-c", "user.email=test@example.com",
                                   "commit", "--allow-empty", "-m", "fixture"])
        _ = try db.git(root.path, ["remote", "add", "origin", "git@github.com:example/fixture.git"])
        _ = try db.saveProjectSettings(project: p, labels: [], newLabelName: "", newLabelColor: "blue",
                                       repository: root.path)
        let head = try db.git(root.path, ["rev-parse", "HEAD"])
        let c = try db.resolveCommit(projectId: p.id, id: String(head.prefix(9)))
        XCTAssertEqual(c.id, head)
        XCTAssertEqual(try db.commitDetails(projectId: p.id, id: c.id).githubUrl,
                       "https://github.com/example/fixture/commit/" + head)
        XCTAssertFalse(try db.exportJson().contains(root.path))
        XCTAssertEqual(c.timestamp, try db.git(root.path, ["log", "-1", "--format=%cI"]))
        XCTAssertThrowsError(try db.resolveCommit(projectId: p.id, id: "HEAD"))
        let path = try db.projectRepository(projectId: p.id)
        try FileManager.default.removeItem(at: root)
        var renamed = p
        renamed.name = "Offline"
        _ = try db.saveProjectSettings(project: renamed, labels: [], newLabelName: "", newLabelColor: "blue",
                                       repository: path)
        try db.setProjectRepository(projectId: p.id, path: nil)
        XCTAssertNil(try db.projectRepository(projectId: p.id))
    }
}

extension MigrationTests {
    func testVersion12WithLiveWALMigratesOnlyOnce() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appending(path: "backlog buddy.sqlite").path
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &handle), SQLITE_OK)
        defer { sqlite3_close(handle) }
        let sql = """
            PRAGMA journal_mode=WAL;
            PRAGMA wal_autocheckpoint=0;
            \(schemaSteps.flatMap{$0}.joined(separator:"\n"))
            PRAGMA user_version=12;
            INSERT INTO project(id,name,key,sort_order,created_at,next_number) VALUES('p','Website','WEB',0,1,91);
            INSERT INTO project_repository VALUES('p','/unmounted/work');
            INSERT INTO lane VALUES('b','p','Backlog','backlog',0),('l','p','To Do','todo',1);
            INSERT INTO module VALUES('m','p','Launch','Notes',0);
            INSERT INTO cycle VALUES('c','p','First','2026-01-01','2026-01-31',0);
            INSERT INTO label VALUES('a','p','Design','red',0);
            INSERT INTO task(id,project_id,lane_id,number,title,status,priority,created_at,sort_order,module_id,cycle_id,archived_at,agent_claim)
                VALUES('t','p','l',6,'Original','todo','medium',10,1,'m','c',20,'never-transfer');
            INSERT INTO task_label VALUES('t','a');
            INSERT INTO pin(id,project_id,module_id,sort_order) VALUES('pin','p','m',0);
            INSERT INTO task_change(task_id,at,field,old_value,new_value) VALUES('t',15,'title','Before','Original'),('t',20,'archived','','');
            """
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else {
            return XCTFail(String(cString: sqlite3_errmsg(handle)))
        }
        let store = try ProjectStore.open(path: path, cloudSync: true)
        XCTAssertFalse(store.cloudEnabled)
        XCTAssertEqual(try store.projectRepository(projectId: "p"), "/unmounted/work")
        let task = try XCTUnwrap(store.archivedTasks(projectId: "p").first)
        XCTAssertEqual(task.labelIds, ["a"])
        XCTAssertEqual(task.cycleId, "c")
        XCTAssertEqual(task.moduleId, "m")
        XCTAssertEqual(try store.taskHistory(taskId: "t").map(\.field), ["archived", "title"])
        XCTAssertEqual(try store.pins(projectId: "p").first?.itemId, "m")
        XCTAssertFalse(try store.exportJson().contains("never-transfer"))
        XCTAssertEqual(try store.createTask(laneId: "l", title: "New", atTop: false).number, 91)
        try store.deleteTask(id: "t")
        let reopened = try ProjectStore.open(path: path)
        XCTAssertTrue(try reopened.archivedTasks(projectId: "p").isEmpty)
        XCTAssertEqual(try reopened.tasks(projectId: "p").map(\.title), ["New"])
    }

    func testFailedMigrationDoesNotPublishIncompleteStore() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "broken.sqlite")
        let bytes = Data("Invalid SQLite".utf8)
        try bytes.write(to: url)
        XCTAssertThrowsError(try ProjectStore.open(path: url.path))
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["broken.sqlite"])
    }
}
