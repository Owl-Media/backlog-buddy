import CoreData
import Foundation

func suggestedKey(_ name: String, taken: (String) throws -> Bool) throws -> String {
    let words = name.split { !$0.isASCII || !($0.isLetter || $0.isNumber) }
    let raw =
        words.count == 1 ? String(words[0].prefix(3)) : String(words.compactMap(\.first).prefix(5))
    let base = raw.first?.isLetter == true ? raw.uppercased() : "PRJ"
    var key = base
    var n = 2
    while try taken(key) {
        let suffix = String(n)
        try require(suffix.count < 5, "Choose a different project key.")
        key = String(base.prefix(5 - suffix.count)) + suffix
        n += 1
    }
    return key
}
extension ProjectStore {
    func next(_ table: String, _ project: String? = nil) throws -> Int64 {
        let order =
            try objects(table, project == nil ? nil : "project_id", project).compactMap {
                $0.value(forKey: "v_sort_order") as? Int64
            }.max() ?? 0
        return order + 1
    }
    func reorder(_ table: String, _ ids: [String], _ id: String, _ index: UInt32) throws {
        var order = ids.filter { $0 != id }
        order.insert(id, at: min(order.count, Int(index)))
        for (i, key) in order.enumerated() {
            try object(table, key).setValue(i + 1, forKey: "v_sort_order")
        }
    }
    public func projects(includeArchived: Bool) throws -> [Project] {
        let items: [Project] = try read("project", order: ["sort_order", "created_at"])
        return items.filter { includeArchived || !$0.archived }
    }
    public func suggestProjectKey(name: String) throws -> String {
        let keys = Set(try projects(includeArchived: true).map(\.key))
        return try suggestedKey(name, taken: keys.contains)
    }
    func writeProject(_ value: Project) throws -> Project {
        var p = value
        p.name = try nameOf(p.name)
        p.themeColors = p.themeColors.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
        p.key = try nameOf(p.key).uppercased()
        try require(
            p.key.range(of: "^[A-Z][A-Z0-9]{0,4}$", options: .regularExpression) != nil,
            "A project key starts with a letter and has up to five letters or digits.")
        try require(
            try objects("project", "key", p.key).allSatisfy { $0.value(forKey: "v_id") as? String == p.id },
            "Another project uses this key.")
        try require(
            p.themeColors.count <= 3
                && p.themeColors.allSatisfy {
                    $0.range(of: "^#[a-fA-F0-9]{6}$", options: .regularExpression) != nil
                }, "Choose up to three valid colors.")
        p.themeIntensity = min(100, max(0, p.themeIntensity))
        p.themeGrain = min(100, max(0, p.themeGrain))
        return try save("project", p)
    }
    public func createProject(name: String) throws -> Project {
        try createProjectFrom(
            draft: NewProject(
                name: name, key: "", icon: "folder", color: "", themeColors: [], themeMode: .auto,
                themeIntensity: 50, themeGrain: 0))
    }
    public func createProjectFrom(draft: NewProject) throws -> Project {
        try transaction {
            let colors = ["indigo", "blue", "teal", "green", "orange", "pink", "purple", "red"]
            let p = try writeProject(
                Project(
                    id: uuid(), name: draft.name, notes: "", archived: false, sortOrder: next("project"),
                    createdAt: now(),
                    key: draft.key.isEmpty ? suggestProjectKey(name: draft.name) : draft.key,
                    icon: draft.icon,
                    color: draft.color.isEmpty
                        ? colors[objects("project").count % colors.count] : draft.color,
                    themeColors: draft.themeColors, themeMode: draft.themeMode,
                    themeIntensity: draft.themeIntensity, themeGrain: draft.themeGrain))
            try defaultLanes(p.id)
            return p
        }
    }
    func defaultLanes(_ id: String) throws {
        for (i, status) in TaskStatus.allCases.enumerated() {
            try save(
                "lane",
                Lane(
                    id: uuid(), projectId: id, name: ["Backlog", "To Do", "In Progress", "Done"][i],
                    status: status, sortOrder: Int64(i)))
        }
    }
    public func saveProjectSettings(
        project: Project, labels: [TaskLabel], newLabelName: String, newLabelColor: String, repository: String?,
        reauthorizeRepository: Bool = false
    ) throws -> Project {
        try transaction {
            let saved = try updateProject(project: project)
            for label in labels {
                let stored: TaskLabel = try one("label", label.id)
                try require(stored.projectId == saved.id, "A label can only be saved with its own project.")
                _ = try updateLabel(label: label)
            }
            if !newLabelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                _ = try createLabel(projectId: saved.id, name: newLabelName, color: newLabelColor)
            }
            let existing = try projectRepository(projectId: saved.id)
            if reauthorizeRepository || existing != repository {
                try setProjectRepository(projectId: saved.id, path: repository)
            }
            return saved
        }
    }

    public func updateProject(project: Project) throws -> Project {
        try transaction {
            let old: Project = try one("project", project.id)
            var p = project
            p.archived = old.archived
            p.sortOrder = old.sortOrder
            p.createdAt = old.createdAt
            return try writeProject(p)
        }
    }
    public func renameProject(id: String, name: String) throws -> Project {
        try transaction {
            var p: Project = try one("project", id)
            p.name = name
            return try writeProject(p)
        }
    }
    public func setProjectArchived(id: String, archived: Bool) throws -> Project {
        try transaction {
            try object("project", id).setValue(archived, forKey: "v_archived")
            return try one("project", id)
        }
    }
    public func moveProject(id: String, index: UInt32) throws -> [Project] {
        try transaction {
            let ids = try projects(includeArchived: false).map(\.id)
            try require(ids.contains(id), "Choose an active project.")
            try reorder("project", ids, id, index)
            return try projects(includeArchived: false)
        }
    }
    public func deleteProject(id: String) throws {
        try transaction {
            for task in try objects("task", "project_id", id) {
                if let key = task.value(forKey: "v_id") as? String { try remove("task_change", "task_id", key) }
            }
            for table in ["lane", "task", "cycle", "module", "label", "pin"] {
                try remove(table, "project_id", id)
            }
            try remove("project", "id", id)
            try remove("repository", "id", id)
        }
    }
    public func lanes(projectId: String) throws -> [Lane] {
        let items: [Lane] = try read("lane", "project_id", projectId)
        return items.sorted { $0.status == .backlog && $1.status != .backlog }
    }
    public func createLane(projectId: String, name: String, status: TaskStatus) throws -> Lane {
        try transaction {
            _ = try object("project", projectId)
            try require(status != .backlog, "Each project has one backlog.")
            return try save(
                "lane",
                Lane(
                    id: uuid(), projectId: projectId, name: nameOf(name), status: status,
                    sortOrder: next("lane", projectId)))
        }
    }
    public func renameLane(id: String, name: String) throws -> Lane {
        try transaction {
            var lane: Lane = try one("lane", id)
            lane.name = try nameOf(name)
            return try save("lane", lane)
        }
    }
    public func setLaneStatus(id: String, status: TaskStatus) throws -> Lane {
        try transaction {
            var lane: Lane = try one("lane", id)
            try require(
                lane.status != .backlog && status != .backlog, "The backlog cannot change status.")
            lane.status = status
            try save("lane", lane)
            let tasks: [TaskItem] = try read("task", "lane_id", id)
            for var task in tasks {
                task.status = status
                task.completedAt = status == .done ? (task.completedAt ?? now()) : nil
                try save("task", task)
                if status == .done { try endClaim(task) }
            }
            return lane
        }
    }
    public func moveLane(id: String, index: UInt32) throws -> [Lane] {
        try transaction {
            let lane: Lane = try one("lane", id)
            try require(lane.status != .backlog, "The backlog stays first.")
            try reorder(
                "lane", lanes(projectId: lane.projectId).filter { $0.status != .backlog }.map(\.id), id,
                index)
            return try lanes(projectId: lane.projectId)
        }
    }
    public func deleteLane(id: String, moveTasksTo: String) throws {
        try transaction {
            let lane: Lane = try one("lane", id)
            let target: Lane = try one("lane", moveTasksTo)
            try require(
                lane.status != .backlog && id != target.id && lane.projectId == target.projectId,
                "Choose another lane in this project. The backlog cannot be removed.")
            let items: [TaskItem] = try read("task", "lane_id", id)
            for item in items { _ = try moveTask(id: item.id, laneId: target.id, index: .max) }
            try remove("lane", "id", id)
        }
    }
    public func labels(projectId: String) throws -> [TaskLabel] {
        try read("label", "project_id", projectId)
    }
    public func createLabel(projectId: String, name: String, color: String) throws -> TaskLabel {
        try transaction {
            _ = try object("project", projectId)
            return try save(
                "label",
                TaskLabel(
                    id: uuid(), projectId: projectId, name: nameOf(name), color: color,
                    sortOrder: next("label", projectId)))
        }
    }
    public func updateLabel(label: TaskLabel) throws -> TaskLabel {
        try transaction {
            var l: TaskLabel = try one("label", label.id)
            l.name = try nameOf(label.name)
            l.color = label.color
            return try save("label", l)
        }
    }
    public func deleteLabel(id: String) throws {
        try transaction {
            let label: TaskLabel = try one("label", id)
            let items: [TaskItem] = try read("task", "project_id", label.projectId)
            for var t in items where t.labelIds.contains(id) {
                t.labelIds.removeAll { $0 == id }
                try save("task", t)
            }
            try remove("label", "id", id)
        }
    }
    public func modules(projectId: String) throws -> [Module] {
        try read("module", "project_id", projectId)
    }
    public func createModule(projectId: String, name: String, description: String) throws -> Module {
        try transaction {
            _ = try object("project", projectId)
            return try save(
                "module",
                Module(
                    id: uuid(), projectId: projectId, name: nameOf(name), description: description,
                    sortOrder: next("module", projectId)))
        }
    }
    public func updateModule(module: Module) throws -> Module {
        try transaction {
            var m: Module = try one("module", module.id)
            m.name = try nameOf(module.name)
            m.description = module.description
            return try save("module", m)
        }
    }
    public func deleteModule(id: String) throws {
        try transaction {
            for task in try objects("task", "module_id", id) { task.setValue(nil, forKey: "v_module_id") }
            try unpinItem(kind: .module, itemId: id)
            try remove("module", "id", id)
        }
    }
    public func pins(projectId: String) throws -> [Pin] {
        try read("pin", "project_id", projectId)
    }
    public func pinItem(kind: PinKind, itemId: String) throws -> Pin {
        try transaction {
            guard
                let project = try object(kind.rawValue, itemId).value(forKey: "v_project_id") as? String
            else { throw CoreError.NotFound(itemId) }
            if let pin = try pins(projectId: project).first(where: { $0.itemId == itemId }) { return pin }
            return try save(
                "pin",
                Pin(
                    id: uuid(), projectId: project, kind: kind, itemId: itemId,
                    sortOrder: next("pin", project)))
        }
    }
    public func unpinItem(kind: PinKind, itemId: String) throws {
        try transaction {
            for pin in try objects("pin", "item_id", itemId)
            where pin.value(forKey: "v_kind") as? String == kind.rawValue { context.delete(pin) }
        }
    }
    public func movePin(id: String, index: UInt32) throws -> [Pin] {
        try transaction {
            let pin: Pin = try one("pin", id)
            try reorder("pin", pins(projectId: pin.projectId).map(\.id), id, index)
            return try pins(projectId: pin.projectId)
        }
    }
}
