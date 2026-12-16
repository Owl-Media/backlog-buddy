import XCTest

@testable import BacklogBuddyCore

final class DashboardTests: XCTestCase {
    func testBucketsAcrossProjects() throws {
        let db = try ProjectStore.open(path: ":memory:")
        let web = try db.createProject(name: "Web")
        let home = try db.createProject(name: "Home")
        let w = try db.lanes(projectId: web.id)
        let h = try db.lanes(projectId: home.id)
        func add(_ title: String, _ lane: Lane, _ priority: Priority = .noPriority, due: String? = nil) throws {
            try db.saveTask(nil, laneId: lane.id, title: title, notes: "", priority: priority, kind: .task,
                            dueDate: due, moduleId: nil, labelIds: [], atTop: false)
        }
        try add("Late", w[1], due: "2026-12-10")
        try add("Later", h[0], due: "2026-12-01")
        try add("Soon", h[2], .low, due: "2026-12-16")
        try add("Today", w[1], due: "2026-12-15")
        try add("Next month", w[1], .urgent, due: "2027-01-20")
        try add("Plain", w[1], .high)
        try add("Someday", w[0], .urgent)
        try add("Finished", w[3], due: "2026-12-01")
        let archived = try db.createTask(laneId: w[1].id, title: "Archived", atTop: false)
        _ = try db.archiveTask(id: archived.id)

        let all = try db.tasks(projectId: web.id) + db.tasks(projectId: home.id) + db.archivedTasks(projectId: web.id)
        let board = Dashboard(tasks: all, today: "2026-12-15", horizon: "2026-12-22")
        XCTAssertEqual(board.overdue.map(\.title), ["Later", "Late"])
        XCTAssertEqual(board.dueSoon.map(\.title), ["Today", "Soon"])
        XCTAssertEqual(board.inProgress.map(\.title), ["Soon"])
        // Urgent first, then high; dated before undated; backlog and archived items stay out.
        XCTAssertEqual(board.upNext.map(\.title), ["Next month", "Plain", "Late", "Today"])
        XCTAssertEqual(board[.upNext], board.upNext)
        XCTAssertFalse(board.isEmpty)
        XCTAssertTrue(Dashboard(tasks: [], today: "2026-12-15", horizon: "2026-12-22").isEmpty)
    }
}
