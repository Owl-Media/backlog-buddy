import Foundation

/// The work across every project that Home shows on Mac and iPhone, in four short lists. Each open
/// work item (not done, not archived) lands in every list it fits: a task in progress that is due
/// tomorrow is both in progress and due this week. Backlog items wait out of sight until they are
/// planned (moved to a To Do lane) or given a due date.
public struct Dashboard: Equatable, Sendable {
    public enum Bucket: String, CaseIterable, Hashable, Sendable {
        case overdue, dueSoon, inProgress, upNext

        public var title: String {
            switch self {
            case .overdue: "Overdue"
            case .dueSoon: "Due This Week"
            case .inProgress: "In Progress"
            case .upNext: "Up Next"
            }
        }
    }

    /// Due before today, oldest first.
    public var overdue: [TaskItem]
    /// Due from today through `horizon`, soonest first.
    public var dueSoon: [TaskItem]
    /// In a lane whose status is In Progress, most urgent first.
    public var inProgress: [TaskItem]
    /// In a To Do lane, most urgent first: the next things to pick up.
    public var upNext: [TaskItem]

    /// `today` and `horizon` are `yyyy-MM-dd` days in the user's time zone, the format due dates use.
    public init(tasks: [TaskItem], today: String, horizon: String) {
        let open = tasks.filter { $0.archivedAt == nil && $0.status != .done }
        overdue = open.filter { ($0.dueDate ?? today) < today }.sorted(by: Self.byDueDate)
        dueSoon = open.filter { $0.dueDate.map { $0 >= today && $0 <= horizon } ?? false }
            .sorted(by: Self.byDueDate)
        inProgress = open.filter { $0.status == .doing }.sorted(by: Self.byUrgency)
        upNext = open.filter { $0.status == .todo }.sorted(by: Self.byUrgency)
    }

    public subscript(bucket: Bucket) -> [TaskItem] {
        switch bucket {
        case .overdue: overdue
        case .dueSoon: dueSoon
        case .inProgress: inProgress
        case .upNext: upNext
        }
    }

    public var isEmpty: Bool {
        Bucket.allCases.allSatisfy { self[$0].isEmpty }
    }

    /// Earlier due date first; ties keep board order.
    static func byDueDate(_ a: TaskItem, _ b: TaskItem) -> Bool {
        if a.dueDate != b.dueDate { return (a.dueDate ?? "") < (b.dueDate ?? "") }
        return byBoardOrder(a, b)
    }

    /// Higher priority first, then the earlier due date (undated last), then board order.
    static func byUrgency(_ a: TaskItem, _ b: TaskItem) -> Bool {
        if a.priority.rank != b.priority.rank { return a.priority.rank > b.priority.rank }
        switch (a.dueDate, b.dueDate) {
        case (let x?, let y?) where x != y: return x < y
        case (.some, nil): return true
        case (nil, .some): return false
        default: return byBoardOrder(a, b)
        }
    }

    static func byBoardOrder(_ a: TaskItem, _ b: TaskItem) -> Bool {
        if a.projectId != b.projectId { return a.projectId < b.projectId }
        return a.sortOrder < b.sortOrder
    }
}

extension Priority {
    /// Urgent is 4, no priority 0.
    public var rank: Int {
        switch self {
        case .urgent: 4
        case .high: 3
        case .medium: 2
        case .low: 1
        case .noPriority: 0
        }
    }
}
