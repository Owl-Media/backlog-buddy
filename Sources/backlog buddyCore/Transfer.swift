import CoreData
import Foundation

struct BoardFile: Codable, Equatable {
    var format = "backlogbuddy"
    var version = 10
    var exportedAt = now()
    var projects: [Project] = []
    var lanes: [Lane] = []
    var labels: [TaskLabel] = []
    var cycles: [Cycle] = []
    var modules: [Module] = []
    var tasks: [TaskItem] = []
    var pins: [Pin] = []
    var history: [TaskChange] = []

    init() {}
    init(json: String) throws {
        guard var raw = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? Row,
            let format = raw["format"] as? String, ["backlogbuddy", "backlog buddy", "openboard", "openagile"].contains(format),
            let version = raw["version"] as? Int, (1...10).contains(version)
        else { throw CoreError.Import("Unsupported backlog buddy export.") }
        for k in ["labels", "lanes", "modules", "cycles", "history", "pins"] where raw[k] == nil {
            raw[k] = [Row]()
        }
        func defaults(_ key: String, _ values: Row) throws {
            guard let rows = raw[key] as? [Row] else { throw CoreError.Import("Invalid \(key).") }
            raw[key] = rows.map { values.merging($0) { _, new in new } }
        }
        try defaults(
            "projects",
            [
                "notes": "", "key": "", "icon": "folder", "color": "indigo", "theme_colors": [String](),
                "theme_mode": "auto", "theme_intensity": 50, "theme_grain": 0,
            ])
        try defaults("modules", ["description": ""])
        try defaults(
            "tasks",
            [
                "notes": "", "number": 0, "lane_id": "", "label_ids": [String](), "kind": "task",
                "agent": "", "agent_session": "",
            ])
        if var rows = raw["tasks"] as? [Row] {
            for i in rows.indices where rows[i]["priority"] as? String == "normal" {
                rows[i]["priority"] = "none"
            }
            raw["tasks"] = rows
        }
        raw["exported_at"] = raw["exported_at"] ?? 0
        self = try decode(Self.self, raw)
    }
}

extension ProjectStore {
    func snapshot(_ project: String? = nil) throws -> BoardFile {
        try transaction {
            var file = BoardFile()
            file.projects = try projects(includeArchived: true).filter {
                project == nil || $0.id == project
            }
            if let project, file.projects.isEmpty { throw CoreError.NotFound(project) }
            for p in file.projects {
                file.lanes += try lanes(projectId: p.id)
                file.labels += try labels(projectId: p.id)
                file.cycles += try read("cycle", "project_id", p.id)
                file.modules += try modules(projectId: p.id)
                file.tasks += try tasks(projectId: p.id) + archivedTasks(projectId: p.id)
                file.pins += try pins(projectId: p.id)
            }
            let ids = Set(file.tasks.map(\.id))
            let history: [TaskChange] = try read("task_change", order: ["at", "seq"])
            file.history = history.filter { ids.contains($0.taskId) }
            return file
        }
    }
    public func exportJson() throws -> String {
        try String(decoding: encode(snapshot()), as: UTF8.self)
    }
    public func exportProjectJson(projectId: String) throws -> String {
        try String(decoding: encode(snapshot(projectId)), as: UTF8.self)
    }
    public func importJson(json: String, mode: ImportMode) throws -> ImportSummary {
        try apply(BoardFile(json: json), mode: mode)
    }
    @discardableResult func apply(_ file: BoardFile, mode: ImportMode) throws -> ImportSummary {
        try transaction {
            let projectIDs = Set(file.projects.map(\.id))
            let taskIDs = Set(file.tasks.map(\.id))
            try require(
                projectIDs.count == file.projects.count && taskIDs.count == file.tasks.count,
                "Duplicate IDs.")
            func validateChildren<T>(
                _ items: [T], _ id: KeyPath<T, String>, _ project: KeyPath<T, String>,
                _ name: KeyPath<T, String>
            ) throws {
                var ids = Set<String>()
                for item in items {
                    try require(
                        ids.insert(item[keyPath: id]).inserted && projectIDs.contains(item[keyPath: project]),
                        "Invalid or duplicate project item.")
                    _ = try nameOf(item[keyPath: name])
                }
            }
            try validateChildren(file.labels, \.id, \.projectId, \.name)
            try validateChildren(file.modules, \.id, \.projectId, \.name)
            try validateChildren(file.cycles, \.id, \.projectId, \.name)
            try validateChildren(file.lanes, \.id, \.projectId, \.name)
            if mode == .replace {
                for table in BoardModel.sharedEntities + ["repository"] {
                    for item in try objects(table) { context.delete(item) }
                }
            }
            for var p in file.projects {
                if p.key.isEmpty { p.key = try suggestProjectKey(name: p.name) }
                _ = try writeProject(p)
                let lanes = file.lanes.filter { $0.projectId == p.id }
                if lanes.isEmpty && file.version < 2 {
                    try defaultLanes(p.id)
                } else {
                    try require(
                        lanes.filter { $0.status == .backlog }.count == 1, "A project needs one backlog.")
                }
            }
            for lane in file.lanes { try save("lane", lane) }
            for label in file.labels { try save("label", label) }
            for module in file.modules { try save("module", module) }
            for cycle in file.cycles {
                try validateDate(cycle.startDate)
                try validateDate(cycle.endDate)
                try require(cycle.startDate <= cycle.endDate, "Invalid cycle dates.")
                try save("cycle", cycle)
            }
            for var t in file.tasks {
                try require(projectIDs.contains(t.projectId), "Missing project.")
                t.title = try nameOf(t.title)
                try validateDate(t.dueDate)
                if t.commitId != nil || t.commitDate != nil {
                    guard let hash = t.commitId, let date = t.commitDate, [40, 64].contains(hash.utf8.count),
                        hash.allSatisfy(\.isHexDigit),
                        date.range(
                            of:
                                "^[0-9]{4}-[0-9]{2}-[0-9]{2}T([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9][+-]([01][0-9]|2[0-3]):[0-5][0-9]$",
                            options: .regularExpression) != nil
                    else { throw CoreError.Import("Invalid Git commit metadata.") }
                    try validateDate(String(date.prefix(10)))
                }
                if t.laneId.isEmpty {
                    t.laneId = try lanes(projectId: t.projectId).first { $0.status == t.status }?.id ?? ""
                }
                let l: Lane = try one("lane", t.laneId)
                try require(l.projectId == t.projectId && l.status == t.status, "Invalid task lane.")
                _ = try reference("module", t.moduleId, t.projectId)
                _ = try reference("cycle", t.cycleId, t.projectId)
                if t.number <= 0 {
                    let maximum =
                        try objects("task", "project_id", t.projectId).compactMap {
                            $0.value(forKey: "v_number") as? Int64
                        }.max() ?? 0
                    try require(maximum < Int64.max - 1, "Task number exhausted.")
                    t.number = maximum + 1
                }
                if [.working, .blocked].contains(t.agentSession) { t.agentSession = .idle }
                try save("task", t)
                try replaceLabels(t, t.labelIds)
            }
            for pin in file.pins {
                try require(
                    try object(pin.kind.rawValue, pin.itemId).value(forKey: "v_project_id") as? String
                        == pin.projectId, "Invalid pin.")
                try save("pin", pin)
            }
            var existing = Set(try read("task_change", order: []) as [TaskChange])
            for change in file.history where existing.insert(change).inserted {
                try require(taskIDs.contains(change.taskId), "History references a missing task.")
                try save("task_change", change)
            }
            for p in try projects(includeArchived: true) {
                let lanes = try lanes(projectId: p.id)
                try require(lanes.filter { $0.status == .backlog }.count == 1, "Invalid backlog.")
                let items: [TaskItem] = try read("task", "project_id", p.id)
                try require(Set(items.map(\.number)).count == items.count, "Duplicate task numbers.")
                for t in items {
                    try require(
                        lanes.contains { $0.id == t.laneId && $0.status == t.status }, "Invalid task lane.")
                }
            }
            try syncNumbers()
            return ImportSummary(projects: UInt32(file.projects.count), tasks: UInt32(file.tasks.count))
        }
    }
}
