import CoreData
import XCTest

@testable import BacklogBuddyCore

final class SyncTests: XCTestCase {
    func fixture() throws -> (ProjectStore, BoardFile) {
        let db = try ProjectStore.open(path: ":memory:")
        let p = try db.createProject(name: "Sync")
        let lane = try XCTUnwrap(db.lanes(projectId: p.id).first)
        _ = try db.createTask(laneId: lane.id, title: "First", atTop: false)
        return try (db, db.snapshot())
    }
    @MainActor func testChangeObservationWhileOpen() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appending(path: "board.sqlite").path
        let reader = try ProjectStore.open(path: path)
        let project = try reader.createProject(name: "First")
        let writer = try ProjectStore.open(path: path)
        let monitor = CloudSync()
        var names = [String]()
        monitor.observeStoreChanges(reader) {
            names = (try? reader.projects(includeArchived: true).map(\.name)) ?? []
        }
        try reader.transaction { try reader.saveRepository(project.id, "/local-only") }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(monitor.pendingSave)
        _ = try writer.createProject(name: "Second")
        for _ in 0..<50 where !names.contains("Second") {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(names.contains("Second"))
        XCTAssertNil(monitor.pendingSave)
        _ = try reader.createProject(name: "Third")
        for _ in 0..<20 where monitor.pendingSave == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNotNil(monitor.pendingSave)
        XCTAssertNil(monitor.lastExport)
        XCTAssertFalse(reader.cloudEnabled)
    }

    func testPrivateStoreIsOptInAndFixturesStayOffline() throws {
        let db = try ProjectStore.open(path: ":memory:", cloudSync: true)
        XCTAssertFalse(db.cloudEnabled)
        let descriptions = db.persistence.container.persistentStoreDescriptions
        XCTAssertTrue(descriptions.allSatisfy { $0.cloudKitContainerOptions == nil })
        let model = db.persistence.container.managedObjectModel
        let board = try XCTUnwrap(model.entities(forConfigurationName: "Board"))
        XCTAssertEqual(board.count, 8)
        XCTAssertTrue(
            board.flatMap(\.attributesByName.values).allSatisfy {
                $0.isOptional && $0.name != "v_path" && $0.name != "v_agent_claim"
            })
        XCTAssertEqual(model.entities(forConfigurationName: "Device")?.first?.name, "OBRepository")
    }
    func testRecordsAndLocalPathsSurviveReopen() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appending(path: "fixture.sqlite").path
        let db = try ProjectStore.open(path: path)
        let p = try db.createProject(name: "One")
        let l = try XCTUnwrap(db.lanes(projectId: p.id).first)
        let item = try db.createTask(laneId: l.id, title: "A", atTop: false)
        try db.transaction { try db.saveRepository(p.id, "/device-only") }
        _ = try db.archiveTask(id: item.id)
        let other = try ProjectStore.open(path: path)
        XCTAssertEqual(try other.projectRepository(projectId: p.id), "/device-only")
        XCTAssertFalse(try other.exportJson().contains("/device-only"))
        XCTAssertEqual(try other.archivedTasks(projectId: p.id).first?.id, item.id)
        XCTAssertEqual(try other.taskHistory(taskId: item.id).first?.field, "archived")
        try other.deleteProject(id: p.id)
        XCTAssertTrue(try other.taskHistory(taskId: item.id).isEmpty)
        XCTAssertNil(try other.projectRepository(projectId: p.id))
    }
    func testInvalidImportRollsBack() throws {
        let (db, base) = try fixture()
        var incoming = base
        incoming.tasks[0].labelIds = ["missing"]
        XCTAssertThrowsError(try db.apply(incoming, mode: .replace))
        XCTAssertEqual(try db.snapshot().tasks, base.tasks)
    }
    func testAtomicSheetAndCrossProjectValidation() throws {
        let (db, base) = try fixture()
        let p = try db.createProject(name: "Other")
        let label = try db.createLabel(projectId: p.id, name: "Other", color: "red")
        XCTAssertThrowsError(
            try db.saveTask(
                nil, laneId: base.tasks[0].laneId, title: "Partial", notes: "", priority: .medium,
                kind: .task, dueDate: nil, moduleId: nil, labelIds: [label.id]))
        XCTAssertEqual(try db.snapshot().tasks, base.tasks)
        XCTAssertThrowsError(
            try db.saveTask(
                nil, laneId: base.tasks[0].laneId, title: "Invalid date", notes: "", priority: .medium,
                kind: .task, dueDate: "2026-02-29", moduleId: nil, labelIds: []))
        XCTAssertEqual(try db.snapshot().tasks, base.tasks)
    }
}

extension SyncTests {
    func testOfflineNumbersAndLaneStateConverge() throws {
        let (db, base) = try fixture()
        let first = base.tasks[0]
        var second = first
        second.id = "other"
        second.createdAt += 1
        second.status = .done
        second.completedAt = second.createdAt
        let incoming = second
        _ = try db.transaction { try db.save("task", incoming) }
        try db.reconcileImportedRecords()
        try db.reconcileImportedRecords()
        let items = try db.tasks(projectId: first.projectId)
        XCTAssertEqual(items.map(\.number), [1, 2])
        XCTAssertTrue(items.allSatisfy { $0.status == .backlog && $0.completedAt == nil })
        XCTAssertEqual(try db.createTask(laneId: first.laneId, title: "Next", atTop: false).number, 3)
    }
}
