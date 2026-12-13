import Foundation

public enum TaskStatus: String, Codable, Sendable, CaseIterable {
    case backlog
    case todo
    case doing
    case done
}

public enum Priority: String, Codable, Sendable, CaseIterable {
    case noPriority = "none"
    case low
    case medium
    case high
    case urgent
}

public struct Project: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var notes: String
    public var archived: Bool
    public var sortOrder: Int64
    public var createdAt: Int64
    public var key: String
    public var icon: String
    public var color: String
    public var themeColors: [String]
    public var themeMode: ThemeMode
    public var themeIntensity: Int64
    public var themeGrain: Int64

    public init(
        id: String,
        name: String,
        notes: String,
        archived: Bool,
        sortOrder: Int64,
        createdAt: Int64,
        key: String,
        icon: String,
        color: String,
        themeColors: [String],
        themeMode: ThemeMode,
        themeIntensity: Int64,
        themeGrain: Int64
    ) {
        self.id = id
        self.name = name
        self.notes = notes
        self.archived = archived
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.key = key
        self.icon = icon
        self.color = color
        self.themeColors = themeColors
        self.themeMode = themeMode
        self.themeIntensity = themeIntensity
        self.themeGrain = themeGrain
    }
}

public enum ThemeMode: String, Codable, Sendable, CaseIterable {
    case auto
    case light
    case dark
}

public enum PinKind: String, Codable, Sendable, CaseIterable {
    case task
    case cycle
    case module
}

public struct Pin: Codable, Hashable, Sendable {
    public var id: String
    public var projectId: String
    public var kind: PinKind
    public var itemId: String
    public var sortOrder: Int64

    public init(
        id: String,
        projectId: String,
        kind: PinKind,
        itemId: String,
        sortOrder: Int64
    ) {
        self.id = id
        self.projectId = projectId
        self.kind = kind
        self.itemId = itemId
        self.sortOrder = sortOrder
    }
}

public enum TaskKind: String, Codable, Sendable, CaseIterable {
    case task
    case bug
    case feature
    case improvement
}

public enum AgentSession: String, Codable, Sendable, CaseIterable {
    case none = ""
    case working
    case blocked
    case idle
}

public struct Cycle: Codable, Hashable, Sendable {
    public var id: String
    public var projectId: String
    public var name: String
    public var startDate: String
    public var endDate: String
    public var sortOrder: Int64

    public init(
        id: String,
        projectId: String,
        name: String,
        startDate: String,
        endDate: String,
        sortOrder: Int64
    ) {
        self.id = id
        self.projectId = projectId
        self.name = name
        self.startDate = startDate
        self.endDate = endDate
        self.sortOrder = sortOrder
    }
}

public struct Module: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var projectId: String
    public var name: String
    public var description: String
    public var sortOrder: Int64

    public init(
        id: String,
        projectId: String,
        name: String,
        description: String,
        sortOrder: Int64
    ) {
        self.id = id
        self.projectId = projectId
        self.name = name
        self.description = description
        self.sortOrder = sortOrder
    }
}

public struct TaskLabel: Codable, Hashable, Sendable {
    public var id: String
    public var projectId: String
    public var name: String
    public var color: String
    public var sortOrder: Int64

    public init(
        id: String,
        projectId: String,
        name: String,
        color: String,
        sortOrder: Int64
    ) {
        self.id = id
        self.projectId = projectId
        self.name = name
        self.color = color
        self.sortOrder = sortOrder
    }
}

public struct Lane: Codable, Hashable, Sendable {
    public var id: String
    public var projectId: String
    public var name: String
    public var status: TaskStatus
    public var sortOrder: Int64

    public init(
        id: String,
        projectId: String,
        name: String,
        status: TaskStatus,
        sortOrder: Int64
    ) {
        self.id = id
        self.projectId = projectId
        self.name = name
        self.status = status
        self.sortOrder = sortOrder
    }
}

public struct TaskItem: Codable, Hashable, Sendable {
    public var id: String
    public var projectId: String
    public var laneId: String
    public var number: Int64
    public var title: String
    public var notes: String
    public var status: TaskStatus
    public var priority: Priority
    public var dueDate: String?
    public var sortOrder: Int64
    public var createdAt: Int64
    public var completedAt: Int64?
    public var commitId: String?
    public var commitDate: String?
    public var labelIds: [String]
    public var kind: TaskKind
    public var cycleId: String?
    public var moduleId: String?
    public var archivedAt: Int64?
    public var agent: String
    public var agentSession: AgentSession

    public init(
        id: String,
        projectId: String,
        laneId: String,
        number: Int64,
        title: String,
        notes: String,
        status: TaskStatus,
        priority: Priority,
        dueDate: String?,
        sortOrder: Int64,
        createdAt: Int64,
        completedAt: Int64?,
        commitId: String?,
        commitDate: String?,
        labelIds: [String],
        kind: TaskKind,
        cycleId: String?,
        moduleId: String?,
        archivedAt: Int64?,
        agent: String,
        agentSession: AgentSession
    ) {
        self.id = id
        self.projectId = projectId
        self.laneId = laneId
        self.number = number
        self.title = title
        self.notes = notes
        self.status = status
        self.priority = priority
        self.dueDate = dueDate
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.commitId = commitId
        self.commitDate = commitDate
        self.labelIds = labelIds
        self.kind = kind
        self.cycleId = cycleId
        self.moduleId = moduleId
        self.archivedAt = archivedAt
        self.agent = agent
        self.agentSession = agentSession
    }
}

public struct TaskChange: Codable, Hashable, Sendable {
    public var taskId: String
    public var at: Int64
    public var field: String
    public var oldValue: String
    public var newValue: String

    public init(
        taskId: String,
        at: Int64,
        field: String,
        oldValue: String,
        newValue: String
    ) {
        self.taskId = taskId
        self.at = at
        self.field = field
        self.oldValue = oldValue
        self.newValue = newValue
    }
}

public struct NewProject: Codable, Hashable, Sendable {
    public var name: String
    public var key: String
    public var icon: String
    public var color: String
    public var themeColors: [String]
    public var themeMode: ThemeMode
    public var themeIntensity: Int64
    public var themeGrain: Int64

    public init(
        name: String,
        key: String,
        icon: String,
        color: String,
        themeColors: [String],
        themeMode: ThemeMode,
        themeIntensity: Int64,
        themeGrain: Int64
    ) {
        self.name = name
        self.key = key
        self.icon = icon
        self.color = color
        self.themeColors = themeColors
        self.themeMode = themeMode
        self.themeIntensity = themeIntensity
        self.themeGrain = themeGrain
    }
}

public struct GitCommit: Codable, Hashable, Sendable {
    public var id: String
    public var timestamp: String

    public init(
        id: String,
        timestamp: String
    ) {
        self.id = id
        self.timestamp = timestamp
    }
}

public struct CommitDetails: Codable, Hashable, Sendable {
    public var id: String
    public var repository: String
    public var text: String
    public var githubUrl: String?

    public init(
        id: String,
        repository: String,
        text: String,
        githubUrl: String?
    ) {
        self.id = id
        self.repository = repository
        self.text = text
        self.githubUrl = githubUrl
    }
}

public enum ImportMode: String, Codable, Sendable, CaseIterable {
    case replace
    case merge
}

public struct ImportSummary: Codable, Hashable, Sendable {
    public var projects: UInt32
    public var tasks: UInt32

    public init(
        projects: UInt32,
        tasks: UInt32
    ) {
        self.projects = projects
        self.tasks = tasks
    }
}

public struct SearchResults: Codable, Hashable, Sendable {
    public var projects: [Project]
    public var tasks: [TaskItem]
    public var modules: [Module]

    public init(
        projects: [Project],
        tasks: [TaskItem],
        modules: [Module]
    ) {
        self.projects = projects
        self.tasks = tasks
        self.modules = modules
    }
}
