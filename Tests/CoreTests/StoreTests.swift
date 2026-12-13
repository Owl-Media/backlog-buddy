import XCTest

@testable import BacklogBuddyCore

final class StoreTests: XCTestCase {
    func testEditorPreservesConcurrentChanges() throws {
        let db = try ProjectStore.open(path: ":memory:")
        let project = try db.createProject(name: "Web")
        let lane = try XCTUnwrap(db.lanes(projectId: project.id).first)
        let base = try db.createTask(laneId: lane.id, title: "Before", atTop: false)
        var recent = base
        recent.notes = "Updated elsewhere"
        _ = try db.updateTask(task: recent)
        var edited = base
        edited.title = "After"
        let saved = try db.updateTaskFrom(base: base, edited: edited)
        XCTAssertEqual(saved.title, "After")
        XCTAssertEqual(saved.notes, recent.notes)
    }

    func testProjectSettingsCommitTogether() throws {
        let db = try ProjectStore.open(path: ":memory:")
        let project = try db.createProject(name: "Web")
        let original = try db.createLabel(projectId: project.id, name: "UI", color: "red")
        var edited = project
        edited.name = "Mobile"
        var label = original
        label.name = "Design"
        func save(_ path: String?) throws -> Project {
            try db.saveProjectSettings(project: edited, labels: [label], newLabelName: "Bug",
                                       newLabelColor: "blue", repository: path)
        }
        XCTAssertThrowsError(try save("invalid-relative-path"))
        XCTAssertEqual(try db.projects(includeArchived: true), [project])
        XCTAssertEqual(try db.labels(projectId: project.id), [original])
        XCTAssertEqual(try save(nil).name, "Mobile")
        XCTAssertEqual(try db.labels(projectId: project.id).map(\.name), ["Design", "Bug"])
    }

    func testLaneAndHistory() throws {
        let db = try ProjectStore.open(path: ":memory:")
        let p = try db.createProject(name: "Web")
        let lanes = try db.lanes(projectId: p.id)
        XCTAssertEqual(lanes.map(\.status), [.backlog, .todo, .doing, .done])
        var task = try db.createTask(laneId: lanes[1].id, title: "First", atTop: false)
        for title in ["Second", "Third"] {
            task.title = title
            _ = try db.updateTask(task: task)
        }
        XCTAssertEqual(try db.taskHistory(taskId: task.id).map(\.field), ["title", "created"])
        XCTAssertNotNil(try db.setTaskStatus(id: task.id, status: .done).completedAt)
        XCTAssertThrowsError(try db.deleteLane(id: lanes[0].id, moveTasksTo: lanes[1].id))
    }

    func testSampleAndRoundTrip() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appending(
                path: "samples/sample-data.json")
        let db = try ProjectStore.open(path: ":memory:")
        let summary = try db.importJson(json: String(contentsOf: url, encoding: .utf8), mode: .replace)
        XCTAssertEqual(summary.projects, 5)
        XCTAssertEqual(try db.importJson(json: db.exportJson(), mode: .replace), summary)
        XCTAssertThrowsError(try db.importJson(json: "{}", mode: .replace))
        XCTAssertEqual(try db.projects(includeArchived: true).count, 5)
    }
}
