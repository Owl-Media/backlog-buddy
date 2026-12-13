import BacklogBuddyCore
import SwiftUI

typealias ViewState<Value> = SwiftUI.State<Value>

@main struct BacklogBuddyPhone: App {
    @ViewState private var launch: Result<PhoneModel, Error>? = {
        #if DEBUG
        if CloudKitSchemaView.requested {return nil}
        #endif
        return Result {try PhoneModel()}
    }()
    var body: some Scene {
        WindowGroup {
            switch launch {
            case nil:
                #if DEBUG
                CloudKitSchemaView()
                #else
                EmptyView()
                #endif
            case .success(let model): Home().environment(model)
            case .failure(let error):
                ContentUnavailableView(
                    "Can’t open backlog buddy", systemImage: "externaldrive.badge.exclamationmark",
                    description: Text(error.localizedDescription))
            }
        }
    }
}

@Observable final class PhoneModel {
    let store: ProjectStore
    let cloud = CloudSync()
    var projects: [Project] = []
    var tasks: [TaskItem] = []
    var lanes: [Lane] = []
    var labels: [TaskLabel] = []
    var modules: [BacklogBuddyCore.Module] = []
    var pins: [Pin] = []
    var error: String?
    var sheet: Editor?
    init() throws {
        #if DEBUG
            let path =
                ProcessInfo.processInfo.environment["APP_SCREEN"] == nil ? defaultStorePath() : ":memory:"
        #else
            let path = defaultStorePath()
        #endif
        store = try ProjectStore.open(path: path, cloudSync: UserDefaults.standard.bool(forKey:"cloudSync"))
        #if DEBUG && targetEnvironment(simulator)
            if path == ":memory:" {
                let p = try store.createProject(name: "Personal Website")
                let lanes = try store.lanes(projectId: p.id)
                let l = try store.createLabel(projectId: p.id, name: "Design", color: "blue")
                let m = try store.createModule(
                    projectId: p.id, name: "Launch", description: "Publish the new site")
                if ProcessInfo.processInfo.environment["APP_SCREEN"] == "Archive" {
                    let item = try store.createTask(
                        laneId: lanes[0].id, title: "Review the old homepage", atTop: false)
                    _ = try store.archiveTask(id: item.id)
                }
                for (i, title) in [
                    "Sketch the homepage", "Choose a typeface", "Check mobile navigation",
                    "Publish a first draft",
                ].enumerated() {
                    try store.saveTask(
                        nil, laneId: lanes[i / 2].id, title: title, notes: "Review **spacing** and colors.",
                        priority: .medium, kind: .task, dueDate: "2026-12-18", moduleId: m.id, labelIds: [l.id])
                }
            }
        #endif
        try load()
        cloud.observe(store) { [weak self] in self?.perform() }
    }
    private var backupFolder: URL {
        URL(fileURLWithPath: defaultStorePath()).deletingLastPathComponent().appending(path: "Backups")
    }
    var backups: [URL] {
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: backupFolder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted {
            $0.lastPathComponent > $1.lastPathComponent
        }
    }
    func backUp(force: Bool = false) {
        guard ProcessInfo.processInfo.environment["APP_SCREEN"] == nil else { return }
        if !force {
            guard UserDefaults.standard.object(forKey: "dailyBackups") as? Bool ?? true else { return }
            if let last = backups.first,
                let date = try? last.resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate, Date.now.timeIntervalSince(date) < 86400
            {
                return
            }
        }
        do {
            try FileManager.default.createDirectory(at: backupFolder, withIntermediateDirectories: true)
            let stamp = Date.now.ISO8601Format().replacingOccurrences(of: ":", with: "-")
            try store.exportJson().write(
                to: backupFolder.appending(path: "backlog buddy " + stamp + ".json"), atomically: true,
                encoding: .utf8)
            for url in backups.dropFirst(14) { try FileManager.default.removeItem(at: url) }
        } catch { self.error = error.localizedDescription }
    }
    func load() throws {
        projects = try store.projects(includeArchived: true)
        let active = projects.filter { !$0.archived }
        lanes = try active.flatMap { try store.lanes(projectId: $0.id) }
        labels = try active.flatMap { try store.labels(projectId: $0.id) }
        modules = try active.flatMap { try store.modules(projectId: $0.id) }
        pins = try active.flatMap { try store.pins(projectId: $0.id) }
        tasks = try active.flatMap {
            try store.tasks(projectId: $0.id) + store.archivedTasks(projectId: $0.id)
        }
    }
    @discardableResult func perform(_ action: () throws -> Void = {}) -> Bool {
        do {
            try action()
            try load()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
    func project(_ id: String) -> Project? { projects.first { $0.id == id } }
    func togglePin(_ kind: PinKind, _ id: String) {
        perform {
            if pins.contains(where: { $0.itemId == id }) {
                try store.unpinItem(kind: kind, itemId: id)
            } else {
                _ = try store.pinItem(kind: kind, itemId: id)
            }
        }
    }
}

enum Editor: Identifiable {
    case project(Project?)
    case task(String, TaskItem?)
    case lane(String, Lane?)
    case label(String, TaskLabel?)
    case module(String, BacklogBuddyCore.Module?)
    case settings
    var id: String { String(describing: self) }
}

struct ErrorAlert: ViewModifier {
    @Environment(PhoneModel.self) var model
    func body(content: Content) -> some View {
        content.alert(
            "backlog buddy",
            isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })
        ) {
            Button("OK") { model.error = nil }
        } message: {
            Text(model.error ?? "")
        }
    }
}

struct Home: View {
    @Environment(PhoneModel.self) var model
    @ViewState var path: [String] = []
    @ViewState var query = ""
    @ViewState var matches: SearchResults?
    @Environment(\.scenePhase) var phase
    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $path) {
            List {
                if let matches {
                    ForEach(matches.projects, id: \.id) { projectLink($0) }
                    ForEach(matches.modules, id: \.id) { m in
                        NavigationLink(m.name) { ProjectPage(id: m.projectId, group: m.id) }
                    }
                    ForEach(matches.tasks, id: \.id) { ItemRow(task: $0) }
                    if matches.tasks.isEmpty && matches.projects.isEmpty && matches.modules.isEmpty {
                        ContentUnavailableView.search(text: query)
                    }
                } else {
                    let active = model.projects.filter { !$0.archived }
                    if active.isEmpty {
                        ContentUnavailableView {
                            Label("No projects", systemImage: "rectangle.3.group")
                        } description: {
                            Text("Create a project or enable iCloud sync in Settings.")
                        } actions: {
                            Button("New Project") { model.sheet = .project(nil) }
                        }
                    } else {
                        Section("Projects") {
                            ForEach(active, id: \.id) { projectLink($0) }
                                .onMove { from, to in
                                    guard let i = from.first else { return }
                                    model.perform {
                                        _ = try model.store.moveProject(
                                            id: active[i].id, index: UInt32(to > i ? to - 1 : to))
                                    }
                                }
                        }
                        let current = model.tasks.filter { $0.archivedAt == nil && $0.status != .done }
                        let due = current.filter { $0.dueDate != nil }.sorted {
                            ($0.dueDate ?? "") < ($1.dueDate ?? "")
                        }
                        if !due.isEmpty {
                            Section("Due dates") { ForEach(due.prefix(8), id: \.id) { ItemRow(task: $0) } }
                        }
                        Section("Recent work") {
                            ForEach(current.sorted { $0.createdAt > $1.createdAt }.prefix(10), id: \.id) {
                                ItemRow(task: $0)
                            }
                        }
                    }
                    let archived = model.projects.filter(\.archived)
                    if !archived.isEmpty {
                        Section("Archived projects") {
                            ForEach(archived, id: \.id) { p in
                                Button("Restore " + p.name) {
                                    model.perform {
                                        _ = try model.store.setProjectArchived(id: p.id, archived: false)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationDestination(for: String.self) { ProjectPage(id: $0) }
            .navigationTitle("backlog buddy")
            #if DEBUG && targetEnvironment(simulator)
                .task {
                    guard let screen = ProcessInfo.processInfo.environment["APP_SCREEN"],
                        let p = model.projects.first
                    else { return }
                    if screen == "Task", let item = model.tasks.first {
                        model.sheet = .task(item.laneId, item)
                    } else if screen == "Settings" {
                        model.sheet = .settings
                    } else if screen == "Project" {
                        model.sheet = .project(p)
                    } else if screen != "Home" {
                        path = [p.id]
                    }
                }
            #endif
            .searchable(text: $query, prompt: "Projects, tasks and modules")
            .onChange(of: query) {
                matches = query.isEmpty ? nil : try? model.store.search(query: query, limit: 80)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { model.sheet = .settings }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    EditButton()
                    Button("New project", systemImage: "plus") { model.sheet = .project(nil) }
                }
            }
        }
        .sheet(item: $model.sheet) { editor in
            NavigationStack {
                Group {
                    switch editor {
                    case .project(let p): ProjectForm(project: p)
                    case .task(let lane, let t): TaskForm(lane: lane, task: t)
                    case .settings: PhoneSettings()
                    default: GroupForm(editor: editor)
                    }
                }.modifier(ErrorAlert())
            }
        }
        .modifier(ErrorAlert())
        .onAppear {
            if model.store.cloudEnabled {UIApplication.shared.registerForRemoteNotifications()}
        }
        .onChange(of: phase, initial: true) {
            if phase == .active {
                model.backUp()
                model.cloud.refresh()
            }
        }
    }
    func projectLink(_ p: Project) -> some View {
        NavigationLink(value: p.id) {
            HStack {
                if p.icon.first?.isASCII == false {
                    Text(p.icon)
                } else {
                    Image(systemName: p.icon.isEmpty ? "folder" : p.icon).foregroundStyle(
                        Color.projectColor(p.color))
                }
                Text(p.name)
                Spacer()
                Text(p.key).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }.contextMenu { Button("Project Settings") { model.sheet = .project(p) } }
    }
}
