import CoreData
import Foundation

extension ProjectStore {
    public func tasks(projectId: String) throws -> [TaskItem] {
        let items: [TaskItem] = try read("task", "project_id", projectId, order: ["sort_order", "created_at"])
        return items.filter { $0.archivedAt == nil }
    }
    public func archivedTasks(projectId: String) throws -> [TaskItem] {
        let items: [TaskItem] = try read("task", "project_id", projectId, order: ["archived_at"])
        return items.filter { $0.archivedAt != nil }.reversed()
    }
    public func taskHistory(taskId: String) throws -> [TaskChange] {
        let items: [TaskChange] = try read("task_change", "task_id", taskId, order: ["at", "seq"])
        return items.reversed()
    }
    func record(_ id: String, _ field: String, _ old: String = "", _ new: String = "") throws {
        let time = now()
        if ["title", "notes"].contains(field),
            let last = try objects("task_change", "task_id", id, order: ["at", "seq"]).last,
            last.value(forKey: "v_field") as? String == field,
            let at = last.value(forKey: "v_at") as? Int64, at > time - 60000
        {
            if last.value(forKey: "v_old_value") as? String == new {
                context.delete(last)
            } else {
                last.setValue(new, forKey: "v_new_value")
                last.setValue(time, forKey: "v_at")
            }
            return
        }
        try save(
            "task_change", TaskChange(taskId: id, at: time, field: field, oldValue: old, newValue: new))
    }
    public func createTask(laneId: String, title: String, atTop: Bool) throws -> TaskItem {
        try transaction {
            let lane: Lane = try one("lane", laneId)
            let project = try object("project", lane.projectId)
            let maxNumber =
                try objects("task", "project_id", lane.projectId).compactMap {
                    $0.value(forKey: "v_number") as? Int64
                }.max() ?? 0
            try require(maxNumber < Int64.max - 1, "Task number exhausted.")
            let number = max(maxNumber + 1, project.value(forKey: "v_next_number") as? Int64 ?? 1)
            try require(number < Int64.max, "Task number exhausted.")
            project.setValue(number + 1, forKey: "v_next_number")
            let orders = try objects("task", "lane_id", laneId).compactMap {
                $0.value(forKey: "v_sort_order") as? Int64
            }
            let order = atTop ? (orders.min() ?? 1) - 1 : (orders.max() ?? -1) + 1
            let item = try save(
                "task",
                TaskItem(
                    id: uuid(), projectId: lane.projectId, laneId: laneId, number: number,
                    title: nameOf(title), notes: "", status: lane.status, priority: .noPriority, dueDate: nil,
                    sortOrder: order, createdAt: now(), completedAt: lane.status == .done ? now() : nil,
                    commitId: nil, commitDate: nil, labelIds: [], kind: .task, cycleId: nil, moduleId: nil,
                    archivedAt: nil, agent: "", agentSession: .none))
            try record(item.id, "created", "", lane.name)
            return item
        }
    }
    func reference(_ table: String, _ id: String?, _ project: String) throws -> String {
        guard let id else { return "" }
        guard
            let item = try objects(table, "id", id).first,
            item.value(forKey: "v_project_id") as? String == project,
            let name = item.value(forKey: "v_name") as? String
        else { throw CoreError.InvalidInput("Choose a \(table) in this project.") }
        return name
    }
    func validateDate(_ date: String?) throws {
        if let date {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = .gmt
            formatter.dateFormat = "yyyy-MM-dd"
            try require(
                formatter.date(from: date).map { formatter.string(from: $0) } == date,
                "Invalid date. Use YYYY-MM-DD.")
        }
    }
    /// Apply only the fields touched by this editor to the latest stored task.
    public func updateTaskFrom(base: TaskItem, edited: TaskItem) throws -> TaskItem {
        try transaction {
            try require(base.id == edited.id, "The edited task must match the original.")
            var latest: TaskItem = try one("task", edited.id)
            if base.title != edited.title { latest.title = edited.title }
            if base.notes != edited.notes { latest.notes = edited.notes }
            if base.kind != edited.kind { latest.kind = edited.kind }
            if base.priority != edited.priority { latest.priority = edited.priority }
            if base.dueDate != edited.dueDate { latest.dueDate = edited.dueDate }
            if base.cycleId != edited.cycleId { latest.cycleId = edited.cycleId }
            if base.moduleId != edited.moduleId { latest.moduleId = edited.moduleId }
            if base.commitId != edited.commitId || base.commitDate != edited.commitDate {
                latest.commitId = edited.commitId
                latest.commitDate = edited.commitDate
            }
            return try updateTask(task: latest)
        }
    }

    public func updateTask(task: TaskItem) throws -> TaskItem {
        try transaction {
            let old: TaskItem = try one("task", task.id)
            var t = old
            t.title = try nameOf(task.title)
            t.notes = task.notes
            t.kind = task.kind
            t.priority = task.priority
            t.dueDate = task.dueDate
            try validateDate(t.dueDate)
            t.moduleId = task.moduleId
            t.cycleId = task.cycleId
            if task.commitId != old.commitId {
                if let id = task.commitId, !id.isEmpty {
                    let c = try resolveCommit(projectId: t.projectId, id: id)
                    t.commitId = c.id
                    t.commitDate = c.timestamp
                } else {
                    t.commitId = nil
                    t.commitDate = nil
                }
            } else {
                try require(task.commitDate == old.commitDate, "Commit timestamps are read-only.")
            }
            let changes: [(String, String, String)] = try [
                ("title", old.title, t.title), ("notes", old.notes, t.notes),
                ("type", old.kind.rawValue.capitalized, t.kind.rawValue.capitalized),
                ("priority", old.priority.rawValue.capitalized, t.priority.rawValue.capitalized),
                ("due date", old.dueDate ?? "", t.dueDate ?? ""),
                ("commit ID", old.commitId ?? "", t.commitId ?? ""),
                ("commit date", old.commitDate ?? "", t.commitDate ?? ""),
                (
                    "module", reference("module", old.moduleId, t.projectId),
                    reference("module", t.moduleId, t.projectId)
                ),
                (
                    "cycle", reference("cycle", old.cycleId, t.projectId),
                    reference("cycle", t.cycleId, t.projectId)
                ),
            ]
            for (field, before, after) in changes where before != after {
                try record(t.id, field, before, after)
            }
            return try save("task", t)
        }
    }
    func replaceLabels(_ t: TaskItem, _ ids: [String]) throws {
        var item = t
        item.labelIds = Set(ids).sorted()
        for id in item.labelIds { _ = try reference("label", id, t.projectId) }
        try save("task", item)
    }
    public func setTaskLabels(taskId: String, labelIds: [String]) throws -> TaskItem {
        try transaction {
            let t: TaskItem = try one("task", taskId)
            func names(_ ids: [String]) throws -> String {
                try ids.map { try reference("label", $0, t.projectId) }.sorted().joined(separator: ", ")
            }
            if Set(t.labelIds) != Set(labelIds) {
                try replaceLabels(t, labelIds)
                try record(taskId, "labels", names(t.labelIds), names(Array(Set(labelIds))))
            }
            return try one("task", taskId)
        }
    }
    public func moveTask(id: String, laneId: String, index: UInt32) throws -> TaskItem {
        try transaction {
            var t: TaskItem = try one("task", id)
            let lane: Lane = try one("lane", laneId)
            try require(t.projectId == lane.projectId, "Choose a lane in this project.")
            let ids = try tasks(projectId: lane.projectId).filter { $0.laneId == laneId }.map(\.id)
            if t.laneId != laneId {
                try record(id, "status", reference("lane", t.laneId, t.projectId), lane.name)
                t.laneId = laneId
                t.status = lane.status
                t.completedAt = lane.status == .done ? (t.completedAt ?? now()) : nil
                try save("task", t)
                if lane.status == .done { try endClaim(t) }
            }
            try reorder("task", ids, id, index)
            return try one("task", id)
        }
    }
    public func setTaskStatus(id: String, status: TaskStatus) throws -> TaskItem {
        try transaction {
            let t: TaskItem = try one("task", id)
            if t.status == status { return t }
            guard let lane = try lanes(projectId: t.projectId).first(where: { $0.status == status })
            else { throw CoreError.InvalidInput("No lane has this status.") }
            return try moveTask(id: id, laneId: lane.id, index: 0)
        }
    }
    func endClaim(_ item: TaskItem) throws {
        if [.working, .blocked].contains(item.agentSession) {
            try object("task", item.id).setValue("idle", forKey: "v_agent_session")
            try record(
                item.id, "agent", item.agent + " " + item.agentSession.rawValue, item.agent + " idle")
        }
    }
    public func releaseTask(id: String, agent: String, claim: String?) throws -> TaskItem {
        try transaction {
            let t: TaskItem = try one("task", id)
            try require(agent == t.agent, "This task changed owners.")
            try endClaim(t)
            return try one("task", id)
        }
    }
    public func archiveTask(id: String) throws -> TaskItem {
        try transaction {
            let t: TaskItem = try one("task", id)
            if t.archivedAt != nil { return t }
            try object("task", id).setValue(now(), forKey: "v_archived_at")
            try endClaim(t)
            try unpinItem(kind: .task, itemId: id)
            try record(id, "archived")
            return try one("task", id)
        }
    }
    public func restoreTask(id: String) throws -> TaskItem {
        try transaction {
            let t: TaskItem = try one("task", id)
            if t.archivedAt == nil { return t }
            try object("task", id).setValue(nil, forKey: "v_archived_at")
            try record(id, "restored")
            return try one("task", id)
        }
    }
    public func deleteTask(id: String) throws {
        try transaction {
            try remove("task_change", "task_id", id)
            try unpinItem(kind: .task, itemId: id)
            try remove("task", "id", id)
        }
    }
}

extension ProjectStore {
    // A sheet can change several related rows. Commit them together or leave the board untouched.
    @discardableResult public func saveTask(
        _ original: TaskItem?, laneId: String, title: String, notes: String, priority: Priority,
        kind: TaskKind, dueDate: String?, moduleId: String?, labelIds: [String], atTop: Bool = false
    ) throws -> TaskItem {
        try transaction {
            var t: TaskItem
            if let original {
                t = try one("task", original.id)
                try require(t == original, "This task changed. Reopen it to see the latest edits.")
            } else {
                t = try createTask(laneId: laneId, title: title, atTop: atTop)
            }
            t.title = title
            t.notes = notes
            t.priority = priority
            t.kind = kind
            t.dueDate = dueDate
            t.moduleId = moduleId
            _ = try updateTask(task: t)
            if t.laneId != laneId { _ = try moveTask(id: t.id, laneId: laneId, index: .max) }
            return try setTaskLabels(taskId: t.id, labelIds: labelIds)
        }
    }
}
