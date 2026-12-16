import BacklogBuddyCore
import SwiftUI

struct ItemRow: View {
    @Environment(PhoneModel.self) var model
    @AppStorage("showLabels") var showLabels = true
    @AppStorage("showDue") var showDue = true
    @AppStorage("showModule") var showModule = true
    let task: TaskItem
    /// On Home and in search, where rows from every project mix.
    var showsProject = false
    var body: some View {
        Button {
            model.sheet = .task(task.laneId, task)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(
                        systemName: task.status == .done
                            ? "checkmark.circle.fill"
                            : task.status == .doing ? "circle.lefthalf.filled" : "circle")
                    Text((model.project(task.projectId)?.key ?? "") + "-" + String(task.number)).monospaced()
                    if showsProject, let project = model.project(task.projectId) {
                        Text(project.name).lineLimit(1)
                    }
                    if model.pins.contains(where: { $0.itemId == task.id }) { Image(systemName: "pin.fill") }
                    Spacer()
                    if task.priority != .noPriority {
                        Text(task.priority.rawValue.capitalized).foregroundStyle(
                            task.priority == .urgent ? .red : .secondary)
                    }
                }.font(.caption).foregroundStyle(.secondary)
                Text(task.title).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                let tags = model.labels.filter { task.labelIds.contains($0.id) }.map(\.name)
                let info =
                    (showLabels ? tags : [])
                    + [showModule ? model.modules.first { $0.id == task.moduleId }?.name : nil].compactMap { $0 }
                let due = showDue ? task.dueDate : nil
                if due != nil || !info.isEmpty {
                    HStack(spacing: 8) {
                        if let due {
                            let late = task.status != .done && due < Day.today
                            HStack(spacing: 3) {
                                Image(systemName: "calendar")
                                Text(Day.label(for: due))
                            }
                                .foregroundStyle(late ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                                .accessibilityLabel((late ? "Overdue, due " : "Due ") + Day.label(for: due))
                        }
                        if !info.isEmpty { Text(info.joined(separator: " · ")).lineLimit(1) }
                    }.font(.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .contextMenu {
                if task.archivedAt == nil {
                    ForEach(model.lanes.filter { $0.projectId == task.projectId }, id: \.id) { l in
                        Button("Move to " + l.name) {
                            model.perform { _ = try model.store.moveTask(id: task.id, laneId: l.id, index: 0) }
                        }
                    }
                    Button(model.pins.contains { $0.itemId == task.id } ? "Unpin" : "Pin") {
                        model.togglePin(.task, task.id)
                    }
                    Button("Archive") { model.perform { _ = try model.store.archiveTask(id: task.id) } }
                } else {
                    Button("Restore") { model.perform { _ = try model.store.restoreTask(id: task.id) } }
                }
            }
    }
}

struct ProjectPage: View {
    @Environment(PhoneModel.self) var model
    let id: String
    @ViewState var group: String?
    @ViewState var page = "Board"
    @ViewState var query = ""
    @ViewState var priority: Priority?
    @ViewState var hideDone = false
    @ViewState var kind: TaskKind?
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var appearance
    @AppStorage("showBacklog") var showBacklog = true

    var lanes: [Lane] { model.lanes.filter { $0.projectId == id } }
    var active: [TaskItem] { model.tasks.filter { $0.projectId == id && $0.archivedAt == nil } }
    var filtered: [TaskItem] {
        active.filter { t in
            (query.isEmpty || (t.title + " " + t.notes).localizedCaseInsensitiveContains(query))
                && (kind == nil || kind == t.kind) && (priority == nil || priority == t.priority)
                && (!hideDone || t.status != .done)
                && (group == nil || group == t.moduleId || t.labelIds.contains(group ?? ""))
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            if let group {
                Button(
                    "Clear filter · "
                        + (model.labels.first { $0.id == group }?.name ?? model.modules.first {
                            $0.id == group
                        }?.name ?? "")
                ) { self.group = nil }.padding(8)
            }
            switch page {
            case "Overview": overview
            case "Board":
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(lanes.filter { showBacklog || $0.status != .backlog }, id: \.id) { lane in
                            column(lane).containerRelativeFrame(.horizontal) { width, _ in min(350, width - 48) }
                        }
                    }.scrollTargetLayout()
                }.contentMargins(.horizontal, 16, for: .scrollContent).scrollTargetBehavior(.viewAligned)
                    .background(ProjectBackdrop(project: model.project(id)))
            case "List":
                List {
                    ForEach(lanes, id: \.id) { lane in
                        Section(lane.name) {
                            ForEach(filtered.filter { $0.laneId == lane.id }, id: \.id) { ItemRow(task: $0) }
                        }
                    }
                }
            case "Archive":
                List(model.tasks.filter { $0.projectId == id && $0.archivedAt != nil }, id: \.id) {
                    ItemRow(task: $0)
                }
            default: groups
            }
        }
        #if DEBUG && targetEnvironment(simulator)
            .onAppear {
                if let screen = ProcessInfo.processInfo.environment["APP_SCREEN"] { page = screen }
            }
        #endif
        .environment(
            \.colorScheme,
            model.project(id)?.themeMode == .dark
                ? .dark : model.project(id)?.themeMode == .light ? .light : appearance
        )
        .onChange(of: model.project(id)) { if model.project(id)?.archived != false { dismiss() } }
        .navigationTitle(model.project(id)?.name ?? "Project").navigationBarTitleDisplayMode(.inline)
        .newTaskBar(projectID: id)
        .searchable(text: $query, prompt: "Search this board")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Menu {
                    Picker("View", selection: $page) {
                        ForEach(["Overview", "Board", "List", "Modules", "Labels", "Archive"], id: \.self) {
                            Text($0)
                        }
                    }
                } label: {
                    HStack {
                        VStack(spacing: 0) {
                            Text(model.project(id)?.name ?? "").font(.caption).foregroundStyle(.secondary)
                                .lineLimit(1)
                            Text(page).bold()
                        }
                        Image(systemName: "chevron.down").font(.caption)
                    }
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Button("Project Settings") { model.sheet = .project(model.project(id)) }
                    Button("New Lane") { model.sheet = .lane(id, nil) }
                    Button("New Module") { model.sheet = .module(id, nil) }
                    Button("New Label") { model.sheet = .label(id, nil) }
                    Toggle("Hide completed", isOn: $hideDone)
                    Picker("Type", selection: $kind) {
                        Text("All types").tag(TaskKind?.none)
                        ForEach(TaskKind.allCases, id: \.self) {
                            Text($0.rawValue.capitalized).tag(Optional($0))
                        }
                    }
                    Picker("Priority", selection: $priority) {
                        Text("All priorities").tag(Priority?.none)
                        ForEach(Priority.allCases, id: \.self) {
                            Text($0.rawValue.capitalized).tag(Optional($0))
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
    }
    func column(_ lane: Lane) -> some View {
        let items = filtered.filter { $0.laneId == lane.id }
        return VStack {
            HStack {
                Button(lane.name) { model.sheet = .lane(id, lane) }.font(.headline).foregroundStyle(
                    .primary)
                Text(String(items.count)).foregroundStyle(.secondary)
                Spacer()
                Button("Add task", systemImage: "plus") { model.sheet = .task(lane.id, nil) }.labelStyle(
                    .iconOnly)
            }.padding(.vertical, 10)
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(items, id: \.id) { item in
                        ItemRow(task: item).padding(14).background(
                            .background, in: RoundedRectangle(cornerRadius: 16)
                        )
                        .draggable(item.id)
                        .dropDestination(for: String.self) { values, _ in
                            guard let key = values.first,
                                let index = active.filter({ $0.laneId == lane.id && $0.id != key }).firstIndex(
                                    where: { $0.id == item.id })
                            else { return false }
                            return model.perform {
                                _ = try model.store.moveTask(id: key, laneId: lane.id, index: UInt32(index))
                            }
                        }
                    }
                    Button("Add task", systemImage: "plus") { model.sheet = .task(lane.id, nil) }.frame(
                        maxWidth: .infinity
                    ).padding()
                }
            }
        }.contentShape(Rectangle()).dropDestination(for: String.self) { values, _ in
            guard let key = values.first else { return false }
            return model.perform { _ = try model.store.moveTask(id: key, laneId: lane.id, index: .max) }
        }
    }
    var overview: some View {
        List {
            Section(model.project(id)?.name ?? "") {
                let done = active.filter { $0.status == .done }.count
                Text("\(done) of \(active.count) completed")
                ProgressView(value: Double(done), total: Double(max(1, active.count)))
                if let notes = model.project(id)?.notes, !notes.isEmpty { Text(.init(notes)) }
            }
            if model.pins.contains(where: { $0.projectId == id }) {
                Section("Pinned") {
                    ForEach(model.pins.filter { $0.projectId == id }, id: \.id) { pin in
                        if let task = active.first(where: { $0.id == pin.itemId }) { ItemRow(task: task) }
                        if let m = model.modules.first(where: { $0.id == pin.itemId }) {
                            Button(m.name) {
                                group = m.id
                                page = "List"
                            }
                        }
                    }
                }
            }
            ForEach(lanes, id: \.id) { l in
                LabeledContent(l.name, value: String(active.filter { $0.laneId == l.id }.count))
            }
        }
    }
    var groups: some View {
        List {
            if page == "Modules" {
                ForEach(model.modules.filter { $0.projectId == id }, id: \.id) { m in
                    Button(m.name) {
                        group = m.id
                        page = "List"
                    }.contextMenu {
                        Button("Edit") { model.sheet = .module(id, m) }
                        Button(model.pins.contains { $0.itemId == m.id } ? "Unpin" : "Pin") {
                            model.togglePin(.module, m.id)
                        }
                    }
                }
                Button("New Module") { model.sheet = .module(id, nil) }
            } else {
                ForEach(model.labels.filter { $0.projectId == id }, id: \.id) { l in
                    Button(l.name) {
                        group = l.id
                        page = "List"
                    }.contextMenu { Button("Edit") { model.sheet = .label(id, l) } }
                }
                Button("New Label") { model.sheet = .label(id, nil) }
            }
        }
    }
}

extension Color {
    static func projectColor(_ value: String) -> Color {
        if value.hasPrefix("#"), let hex = UInt64(value.dropFirst(), radix: 16) {
            return Color(
                red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                blue: Double(hex & 255) / 255)
        }
        switch value {
        case "red": return .red
        case "blue": return .blue
        case "green": return .green
        case "teal": return .teal
        case "orange": return .orange
        case "pink": return .pink
        case "purple": return .purple
        default: return .indigo
        }
    }
}
/// A project's emoji or symbol in its color; a folder when it has none.
struct ProjectIcon: View {
    let project: Project
    var body: some View {
        if project.icon.first?.isASCII == false {
            Text(project.icon)
        } else {
            Image(systemName: project.icon.isEmpty ? "folder" : project.icon)
                .foregroundStyle(Color.projectColor(project.color))
        }
    }
}

/// Due dates are stored as `yyyy-MM-dd` in the user's time zone.
enum Day {
    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static var today: String { formatter.string(from: .now) }
    static func string(daysFromToday offset: Int) -> String {
        formatter.string(from: Calendar.current.date(byAdding: .day, value: offset, to: .now) ?? .now)
    }
    /// Today, Tomorrow, Yesterday, or a short date such as 18 Dec.
    static func label(for day: String) -> String {
        switch day {
        case today: return "Today"
        case string(daysFromToday: 1): return "Tomorrow"
        case string(daysFromToday: -1): return "Yesterday"
        default:
            guard let date = formatter.date(from: day) else { return day }
            return Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
                ? date.formatted(.dateTime.month(.abbreviated).day())
                : date.formatted(.dateTime.month(.abbreviated).day().year())
        }
    }
}

struct ProjectBackdrop: View {
    let project: Project?
    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
            if let project {
                let stops = project.themeColors.isEmpty ? [project.color] : project.themeColors
                LinearGradient(
                    colors: stops.map(Color.projectColor), startPoint: .topLeading, endPoint: .bottomTrailing
                ).opacity(Double(project.themeIntensity) / 260)
            }
        }.ignoresSafeArea()
    }
}
