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
                // One task in each state Home reports: in progress, overdue, due this week, up next, backlog.
                let day = { (offset: Int) in Day.string(daysFromToday: offset) }
                for (title, lane, priority, due) in [
                    ("Sketch the homepage", 2, Priority.high, day(2)),
                    ("Check mobile navigation", 1, .urgent, day(-2)),
                    ("Choose a typeface", 1, .medium, day(3)),
                    ("Write the About page", 1, .low, nil),
                    ("Publish a first draft", 0, .medium, nil),
                ] as [(String, Int, Priority, String?)] {
                    try store.saveTask(
                        nil, laneId: lanes[lane].id, title: title, notes: "Review **spacing** and colors.",
                        priority: priority, kind: .task, dueDate: due, moduleId: m.id, labelIds: [l.id])
                }
                let reading = try store.createProject(name: "Reading List")
                try store.saveTask(
                    nil, laneId: store.lanes(projectId: reading.id)[1].id, title: "Finish “Shape Up”", notes: "",
                    priority: .noPriority, kind: .task, dueDate: day(5), moduleId: nil, labelIds: [])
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
    /// Home's lists across every active project.
    var dashboard: Dashboard {
        Dashboard(tasks: tasks, today: Day.today, horizon: Day.string(daysFromToday: 7))
    }
    /// Opens the New Task form on `projectID`'s first To Do lane; without a project, on the project a
    /// task was last added to. With no projects at all it opens New Project instead.
    func newTask(in projectID: String? = nil) {
        let active = projects.filter { !$0.archived }
        let last = UserDefaults.standard.string(forKey: "lastTaskProject")
        guard let id = projectID ?? active.first(where: { $0.id == last })?.id ?? active.first?.id else {
            sheet = .project(nil)
            return
        }
        if let lane = newTaskLane(in: id) { sheet = .task(lane.id, nil) }
    }
    func newTaskLane(in projectID: String) -> Lane? {
        let projectLanes = lanes.filter { $0.projectId == projectID }
        return projectLanes.first { $0.status == .todo } ?? projectLanes.first
    }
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

/// Where Home's navigation stack can go: a project, or one of Home's lists across all projects.
enum Route: Hashable {
    case project(String)
    case bucket(Dashboard.Bucket)
}

/// The first screen: what needs attention across every project, then the projects themselves. The
/// tiles work like Reminders' smart lists; New Task sits in the bottom toolbar, where a thumb reaches it.
struct Home: View {
    @Environment(PhoneModel.self) var model
    @ViewState var path: [Route] = []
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
                    ForEach(matches.tasks, id: \.id) { ItemRow(task: $0, showsProject: true) }
                    if matches.tasks.isEmpty && matches.projects.isEmpty && matches.modules.isEmpty {
                        ContentUnavailableView.search(text: query)
                    }
                } else {
                    let active = model.projects.filter { !$0.archived }
                    if active.isEmpty {
                        ContentUnavailableView {
                            Label("No Projects", systemImage: "rectangle.3.group")
                        } description: {
                            Text("Create a project to start adding tasks, or turn on iCloud sync in Settings.")
                        } actions: {
                            Button("New Project") { model.sheet = .project(nil) }
                                .buttonStyle(.borderedProminent)
                        }
                    } else {
                        dashboard
                        Section("Projects") {
                            ForEach(active, id: \.id) { projectLink($0) }
                                .onMove { from, to in
                                    guard let i = from.first else { return }
                                    model.perform {
                                        _ = try model.store.moveProject(
                                            id: active[i].id, index: UInt32(to > i ? to - 1 : to))
                                    }
                                }
                            Button("New Project", systemImage: "plus") { model.sheet = .project(nil) }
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
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .project(let id): ProjectPage(id: id)
                case .bucket(let bucket): BucketList(bucket: bucket)
                }
            }
            .navigationTitle("Home")
            #if DEBUG && targetEnvironment(simulator)
                .task {
                    guard let screen = ProcessInfo.processInfo.environment["APP_SCREEN"],
                        let p = model.projects.first
                    else { return }
                    if screen == "Task", let item = model.tasks.first {
                        model.sheet = .task(item.laneId, item)
                    } else if screen == "NewTask" {
                        model.newTask()
                    } else if screen == "Settings" {
                        model.sheet = .settings
                    } else if screen == "Project" {
                        model.sheet = .project(p)
                    } else if screen == "Overdue" {
                        path = [.bucket(.overdue)]
                    } else if screen != "Home" {
                        path = [.project(p.id)]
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
            }
            .newTaskBar()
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

    /// The four tiles, then what is in progress and the next few things to pick up.
    @ViewBuilder var dashboard: some View {
        let board = model.dashboard
        Section {
            DashboardTiles(board: board) { path.append(.bucket($0)) }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        }
        if board.inProgress.isEmpty && board.upNext.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nothing planned").font(.headline)
                    Text("Add a task, or move one from a backlog to To Do, and it shows here.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical, 4)
            }
        }
        preview(.inProgress, board.inProgress, limit: 5)
        preview(.upNext, board.upNext, limit: 3)
    }

    @ViewBuilder func preview(_ bucket: Dashboard.Bucket, _ items: [TaskItem], limit: Int) -> some View {
        if !items.isEmpty {
            Section(bucket.title) {
                ForEach(items.prefix(limit), id: \.id) { ItemRow(task: $0, showsProject: true) }
                if items.count > limit {
                    Button("Show All \(items.count)") { path.append(.bucket(bucket)) }
                }
            }
        }
    }

    func projectLink(_ p: Project) -> some View {
        NavigationLink(value: Route.project(p.id)) {
            HStack {
                ProjectIcon(project: p)
                Text(p.name)
                Spacer()
                let open = model.tasks.filter {
                    $0.projectId == p.id && $0.archivedAt == nil && $0.status != .done
                }.count
                Text(String(open)).foregroundStyle(.secondary).monospacedDigit()
                    .accessibilityLabel("\(open) open")
            }
        }.contextMenu {
            Button("New Task", systemImage: "plus") { model.newTask(in: p.id) }
            Button("Project Settings", systemImage: "gearshape") { model.sheet = .project(p) }
        }
    }
}

/// Overdue, Due This Week, In Progress, and Up Next, each with its count, two to a row.
struct DashboardTiles: View {
    let board: Dashboard
    let open: (Dashboard.Bucket) -> Void
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(Dashboard.Bucket.allCases, id: \.self) { bucket in
                Button { open(bucket) } label: { tile(bucket) }.buttonStyle(.plain)
            }
        }
    }
    func tile(_ bucket: Dashboard.Bucket) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Image(systemName: bucket.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(bucket.color, in: Circle())
                Spacer()
                Text(String(board[bucket].count)).font(.title.bold()).monospacedDigit()
            }
            Text(bucket.title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// One of Home's lists, across every project, most pressing first.
struct BucketList: View {
    @Environment(PhoneModel.self) var model
    let bucket: Dashboard.Bucket
    var body: some View {
        let items = model.dashboard[bucket]
        List {
            if items.isEmpty {
                ContentUnavailableView(bucket.emptyTitle, systemImage: bucket.symbol)
            } else {
                ForEach(items, id: \.id) { ItemRow(task: $0, showsProject: true) }
            }
        }
        .navigationTitle(bucket.title)
        .newTaskBar(search: false)
    }
}

/// The primary action on every main screen: a new task in `projectID`, or in the project used last.
struct NewTaskButton: View {
    @Environment(PhoneModel.self) var model
    var projectID: String?
    var body: some View {
        // Title and icon, like Reminders' New Reminder: a bare plus would read as New Project.
        Button { model.newTask(in: projectID) } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill")
                Text("New Task")
            }.fontWeight(.semibold)
        }
        .accessibilityLabel("New Task")
    }
}

extension View {
    /// The bottom toolbar: New Task on the left and, with `search`, the search field on the right.
    @ViewBuilder func newTaskBar(projectID: String? = nil, search: Bool = true) -> some View {
        if #available(iOS 26, *) {
            toolbar {
                ToolbarItem(placement: .bottomBar) { NewTaskButton(projectID: projectID) }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                if search { DefaultToolbarItem(kind: .search, placement: .bottomBar) }
            }
        } else {
            toolbar {
                ToolbarItem(placement: .bottomBar) { NewTaskButton(projectID: projectID) }
            }
        }
    }
}

extension Dashboard.Bucket {
    var symbol: String {
        switch self {
        case .overdue: "exclamationmark"
        case .dueSoon: "calendar"
        case .inProgress: "circle.lefthalf.filled"
        case .upNext: "list.bullet"
        }
    }
    var color: Color {
        switch self {
        case .overdue: .red
        case .dueSoon: .blue
        case .inProgress: .orange
        case .upNext: .gray
        }
    }
    var emptyTitle: String {
        switch self {
        case .overdue: "Nothing Overdue"
        case .dueSoon: "Nothing Due This Week"
        case .inProgress: "Nothing in Progress"
        case .upNext: "Nothing Up Next"
        }
    }
}
