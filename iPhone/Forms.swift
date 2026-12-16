import BacklogBuddyCore
import SwiftUI

struct FormActions: ToolbarContent {
    @Environment(\.dismiss) var dismiss
    var confirm = "Save"
    var canSave = true
    let save: () -> Bool
    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
            Button(confirm) { if save() { dismiss() } }.disabled(!canSave)
        }
    }
}

struct ProjectForm: View {
    @Environment(PhoneModel.self) var model
    @Environment(\.dismiss) var dismiss
    let project: Project?
    @ViewState var name = ""
    @ViewState var key = ""
    @ViewState var icon = "folder"
    @ViewState var notes = ""
    @ViewState var mode = ThemeMode.auto
    @ViewState var color = "indigo"
    @ViewState var colors = ""
    @ViewState var intensity = 50.0
    @ViewState var grain = 0.0
    @ViewState var deleting = false
    @ViewState var backup: Backup?
    @ViewState var exporting = false
    var body: some View {
        Form {
            TextField("Project name", text: $name)
            TextField("Key (automatic)", text: $key).textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...12)
            Section("Appearance") {
                HStack {
                    Menu("Icon", systemImage: "square.grid.2x2") {
                        ForEach(
                            [
                                "folder", "globe", "hammer", "bolt", "star", "book", "house", "heart",
                                "laptopcomputer", "briefcase", "paintpalette", "leaf", "airplane",
                            ], id: \.self
                        ) { symbol in
                            Button(symbol, systemImage: symbol) { icon = symbol }
                        }
                        Button("Clear", role: .destructive) { icon = "" }
                    }.labelStyle(.iconOnly)
                    TextField("Emoji or symbol name", text: $icon).textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Picker("Color", selection: $color) { ForEach(palette, id: \.self) { Text($0.capitalized) } }
                Picker("Theme", selection: $mode) {
                    ForEach(ThemeMode.allCases, id: \.self) { Text($0.rawValue.capitalized) }
                }
                TextField("Theme colors (#123456, #654321)", text: $colors)
                LabeledContent("Intensity") { Slider(value: $intensity, in: 0...100) }
                LabeledContent("Grain") { Slider(value: $grain, in: 0...100) }
            }
            if let p = project {
                Button("Export project") {
                    do {
                        backup = try Backup(model.store.exportProjectJson(projectId: p.id))
                        exporting = true
                    } catch { model.error = error.localizedDescription }
                }
                Button("Archive project") {
                    if model.perform({ _ = try model.store.setProjectArchived(id: p.id, archived: true) }) {
                        dismiss()
                    }
                }
                Button("Delete project", role: .destructive) { deleting = true }.confirmationDialog(
                    "Permanently delete this project and its tasks?", isPresented: $deleting,
                    titleVisibility: .visible
                ) {
                    Button("Delete", role: .destructive) {
                        if model.perform({ try model.store.deleteProject(id: p.id) }) { dismiss() }
                    }
                }
            }
        }.fileExporter(
            isPresented: $exporting, document: backup, contentType: .json,
            defaultFilename: project?.key ?? "Project"
        ) { result in
            if case .failure(let error) = result { model.error = error.localizedDescription }
        }.navigationTitle(project == nil ? "New Project" : "Project Settings")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let p = project {
                    name = p.name
                    key = p.key
                    notes = p.notes
                    icon = p.icon
                    color = p.color
                    mode = p.themeMode
                    colors = p.themeColors.joined(separator: ", ")
                    intensity = Double(p.themeIntensity)
                    grain = Double(p.themeGrain)
                }
            }
            .toolbar {
                FormActions {
                    model.perform {
                        let theme = colors.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                        var p =
                            try project
                            ?? model.store.createProjectFrom(
                                draft: NewProject(
                                    name: name, key: key, icon: icon, color: color, themeColors: theme,
                                    themeMode: mode, themeIntensity: Int64(intensity), themeGrain: Int64(grain)))
                        p.name = name
                        p.notes = notes
                        p.icon = icon
                        p.color = color
                        p.themeMode = mode
                        p.themeColors = theme
                        p.themeIntensity = Int64(intensity)
                        p.themeGrain = Int64(grain)
                        if !key.isEmpty { p.key = key }
                        _ = try model.store.updateProject(project: p)
                    }
                }
            }
    }
}
let palette = ["indigo", "blue", "teal", "green", "orange", "pink", "purple", "red"]

struct GroupForm: View {
    @Environment(PhoneModel.self) var model
    @Environment(\.dismiss) var dismiss
    let editor: Editor
    @ViewState var name = ""
    @ViewState var color = "blue"
    @ViewState var details = ""
    @ViewState var status = TaskStatus.doing
    @ViewState var target = ""
    @ViewState var confirm = false
    @ViewState var position = 0
    var body: some View {
        Form {
            TextField("Name", text: $name)
            switch editor {
            case .lane(let project, let lane):
                if lane?.status != .backlog {
                    Picker("Status", selection: $status) {
                        ForEach([TaskStatus.todo, .doing, .done], id: \.self) { Text($0.title) }
                    }
                    if let lane {
                        let lanes = model.lanes.filter { $0.projectId == project }
                        Stepper("Position \(position+1)", value: $position, in: 0...max(0, lanes.count - 2))
                        Picker("Move tasks on deletion", selection: $target) {
                            ForEach(lanes.filter { $0.id != lane.id }, id: \.id) { Text($0.name).tag($0.id) }
                        }
                        remove
                    }
                }
            case .label(_, let l):
                Picker("Color", selection: $color) { ForEach(palette, id: \.self) { Text($0.capitalized) } }
                if l != nil { remove }
            case .module(_, let m):
                TextField("Description", text: $details, axis: .vertical)
                if m != nil { remove }
            default: EmptyView()
            }
        }.navigationTitle("Project Item").navigationBarTitleDisplayMode(.inline)
            .onAppear {
                switch editor {
                case .lane(let p, let l):
                    let lanes = model.lanes.filter { $0.projectId == p }
                    target = lanes.first?.id ?? ""
                    name = l?.name ?? ""
                    status = l?.status ?? .doing
                    position = lanes.filter { $0.status != .backlog }.firstIndex { $0.id == l?.id } ?? 0
                case .label(_, let l):
                    name = l?.name ?? ""
                    color = l?.color ?? "blue"
                case .module(_, let m):
                    name = m?.name ?? ""
                    details = m?.description ?? ""
                default: break
                }
            }.toolbar { FormActions { model.perform { try save() } } }
    }
    var remove: some View {
        Button("Delete", role: .destructive) { confirm = true }.confirmationDialog(
            "Delete this item?", isPresented: $confirm
        ) {
            Button("Delete", role: .destructive) {
                if model.perform({
                    switch editor {
                    case .lane(_, let l?): try model.store.deleteLane(id: l.id, moveTasksTo: target)
                    case .label(_, let l?): try model.store.deleteLabel(id: l.id)
                    case .module(_, let m?): try model.store.deleteModule(id: m.id)
                    default: break
                    }
                }) {
                    dismiss()
                }
            }
        }
    }
    func save() throws {
        let db = model.store
        switch editor {
        case .lane(let p, let lane):
            if let lane {
                _ = try db.renameLane(id: lane.id, name: name)
                if lane.status != status { _ = try db.setLaneStatus(id: lane.id, status: status) }
                if status != .backlog { _ = try db.moveLane(id: lane.id, index: UInt32(position)) }
            } else {
                _ = try db.createLane(projectId: p, name: name, status: status)
            }
        case .label(let p, let label):
            if var l = label {
                l.name = name
                l.color = color
                _ = try db.updateLabel(label: l)
            } else {
                _ = try db.createLabel(projectId: p, name: name, color: color)
            }
        case .module(let p, let module):
            if var m = module {
                m.name = name
                m.description = details
                _ = try db.updateModule(module: m)
            } else {
                _ = try db.createModule(projectId: p, name: name, description: details)
            }
        default: break
        }
    }
}
extension TaskStatus {
    var title: String {
        switch self {
        case .todo: "To Do"
        case .doing: "In Progress"
        case .done: "Done"
        case .backlog: "Backlog"
        }
    }
}

struct TaskForm: View {
    @Environment(PhoneModel.self) var model
    @Environment(\.dismiss) var dismiss
    let lane: String
    let task: TaskItem?
    @ViewState var title = ""
    @ViewState var notes = ""
    @ViewState var laneID = ""
    @ViewState var priority = Priority.noPriority
    @ViewState var kind = TaskKind.task
    @ViewState var module: String?
    @ViewState var labels = Set<String>()
    @ViewState var dated = false
    @ViewState var due = Date()
    @ViewState var history: [TaskChange] = []
    @ViewState var preview = false
    @ViewState var saved: TaskItem?
    @ViewState var ready = false
    @ViewState var projectID = ""
    @FocusState var titleFocused: Bool
    var draft: TaskItem? {
        guard var t = saved else { return nil }
        t.title = title
        t.notes = notes
        t.laneId = laneID
        t.priority = priority
        t.kind = kind
        t.moduleId = module
        t.labelIds = labels.sorted()
        t.dueDate = dated ? day.string(from: due) : nil
        return t
    }
    func save() -> Bool {
        model.perform {
            if saved == nil { UserDefaults.standard.set(projectID, forKey: "lastTaskProject") }
            saved = try model.store.saveTask(
                saved, laneId: laneID, title: title, notes: notes, priority: priority, kind: kind,
                dueDate: dated ? day.string(from: due) : nil, moduleId: module, labelIds: Array(labels),
                atTop: atTop)
            if let saved { history = try model.store.taskHistory(taskId: saved.id) }
        }
    }
    @ViewState var confirm = false
    @AppStorage("atTop") var atTop = false
    var project: String { projectID }
    var hasTitle: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var day: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }
    var body: some View {
        Form {
            Section {
                TextField("Title", text: $title, axis: .vertical).font(.headline).focused($titleFocused)
                if preview {
                    NotesPreview(text: $notes)
                } else {
                    TextEditor(text: $notes).frame(minHeight: 110)
                }
            } header: {
                HStack {
                    Text("Work item")
                    Spacer()
                    Button(preview ? "Edit notes" : "Preview Markdown") { preview.toggle() }
                }
            }
            Section {
                if task == nil {
                    // From Home a new task can go to any project; it starts on that project's To Do lane.
                    Picker("Project", selection: $projectID) {
                        ForEach(model.projects.filter { !$0.archived }, id: \.id) { Text($0.name).tag($0.id) }
                    }
                    .onChange(of: projectID) {
                        guard ready, model.lanes.first(where: { $0.id == laneID })?.projectId != projectID else { return }
                        laneID = model.newTaskLane(in: projectID)?.id ?? ""
                        module = nil
                        labels = []
                    }
                }
                Picker("Lane", selection: $laneID) {
                    ForEach(model.lanes.filter { $0.projectId == project }, id: \.id) {
                        Text($0.name).tag($0.id)
                    }
                }
                Picker("Priority", selection: $priority) {
                    ForEach(Priority.allCases, id: \.self) { Text($0.rawValue.capitalized) }
                }
                Picker("Type", selection: $kind) {
                    ForEach(TaskKind.allCases, id: \.self) { Text($0.rawValue.capitalized) }
                }
                Picker("Module", selection: $module) {
                    Text("None").tag(String?.none)
                    ForEach(model.modules.filter { $0.projectId == project }, id: \.id) {
                        Text($0.name).tag(Optional($0.id))
                    }
                }
                Toggle("Due date", isOn: $dated)
                if dated { DatePicker("Due", selection: $due, displayedComponents: .date) }
            }
            let projectLabels = model.labels.filter { $0.projectId == project }
            if !projectLabels.isEmpty {
                Section("Labels") {
                    ForEach(projectLabels, id: \.id) { l in
                        Toggle(
                            l.name,
                            isOn: Binding(
                                get: { labels.contains(l.id) },
                                set: { if $0 { labels.insert(l.id) } else { labels.remove(l.id) } }))
                    }
                }
            }
            if let t = task {
                if let hash = t.commitId {
                    Section("Git commit") {
                        Text(hash).font(.caption.monospaced()).textSelection(.enabled)
                        Text(t.commitDate ?? "")
                    }
                }
                DisclosureGroup("History") {
                    ForEach(history.indices, id: \.self) { i in
                        let h = history[i]
                        VStack(alignment: .leading) {
                            Text(h.field.capitalized).bold()
                            Text([h.oldValue, h.newValue].filter { !$0.isEmpty }.joined(separator: " → "))
                            Text(Date(timeIntervalSince1970: Double(h.at) / 1000).formatted()).font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Button(t.archivedAt == nil ? "Archive" : "Restore") {
                    guard draft == saved || save() else { return }
                    if model.perform({
                        _ =
                            try t.archivedAt == nil
                            ? model.store.archiveTask(id: t.id) : model.store.restoreTask(id: t.id)
                    }) {
                        dismiss()
                    }
                }
                Button("Delete permanently", role: .destructive) { confirm = true }.confirmationDialog(
                    "Delete this work item?", isPresented: $confirm
                ) {
                    Button("Delete", role: .destructive) {
                        if model.perform({ try model.store.deleteTask(id: t.id) }) { dismiss() }
                    }
                }
            }
        }.navigationTitle(
            task.map { (model.project(project)?.key ?? "") + "-" + String($0.number) } ?? "New Task"
        ).navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard !ready else { return }
                laneID = lane
                projectID = model.lanes.first { $0.id == lane }?.projectId ?? ""
                ready = true
                if task == nil { titleFocused = true }
                saved = task
                if let t = task {
                    title = t.title
                    notes = t.notes
                    priority = t.priority
                    kind = t.kind
                    module = t.moduleId
                    labels = Set(t.labelIds)
                    dated = t.dueDate != nil
                    due = t.dueDate.flatMap(day.date(from:)) ?? Date()
                    history = (try? model.store.taskHistory(taskId: t.id)) ?? []
                }
            }
            .interactiveDismissDisabled(task == nil || saved != draft)
            .task(id: draft) {
                guard ready, let draft, draft != saved,
                    !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else { return }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                if !Task.isCancelled { _ = save() }
            }
            .toolbar {
                if task == nil {
                    FormActions(confirm: "Add", canSave: hasTitle) { save() }
                } else {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { if draft == saved || save() { dismiss() } }
                    }
                    if draft != saved {
                        ToolbarItem(placement: .cancellationAction) { Button("Discard") { dismiss() } }
                    }
                }
            }
    }
}

struct NotesPreview: View {
    @Binding var text: String
    var body: some View {
        let rows = text.components(separatedBy: "\n")
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows.indices, id: \.self) { index in
                let row = rows[index]
                if row.hasPrefix("```") {
                    EmptyView()
                } else if rows.prefix(index).filter({ $0.hasPrefix("```") }).count % 2 == 1 {
                    Text(verbatim: row).font(.body.monospaced()).textSelection(.enabled)
                } else if row.hasPrefix("- [ ] ") || row.hasPrefix("- [x] ") {
                    let checked = row.hasPrefix("- [x] ")
                    Button {
                        var edited = rows
                        edited[index] = (checked ? "- [ ] " : "- [x] ") + String(row.dropFirst(6))
                        text = edited.joined(separator: "\n")
                    } label: {
                        Label(String(row.dropFirst(6)), systemImage: checked ? "checkmark.square" : "square")
                    }.buttonStyle(.plain)
                } else if row.hasPrefix("#") {
                    Text(String(row.drop(while: { $0 == "#" || $0 == " " }))).font(.headline)
                } else if row.hasPrefix("> ") {
                    Text(String(row.dropFirst(2))).italic().foregroundStyle(.secondary)
                } else if row.hasPrefix("- ") {
                    Text("• " + String(row.dropFirst(2)))
                } else if !row.hasPrefix("```") {
                    Text(.init(row)).textSelection(.enabled)
                }
            }
        }
    }
}
