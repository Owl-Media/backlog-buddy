import BacklogBuddyCore
import SwiftUI

/// The work item sheet: title, description, and a row of property pickers. It creates a new work item,
/// or edits one opened from the task panel (Save and Cancel instead of Create).
struct NewTaskSheet: View {
    let model: AppModel
    @ViewState private var draft: TaskDraft
    @ViewState private var createsMore = false
    @FocusState private var focused: Field?

    enum Field { case title }
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, draft: TaskDraft) {
        self.model = model
        _draft = State(initialValue: draft)
    }

    private var lanes: [Lane] { model.lanes(forProject: draft.projectID) }
    private var labels: [TaskLabel] { model.labels(forProject: draft.projectID) }
    private var modules: [Module] { model.modules(forProject: draft.projectID) }

    private var canCreate: Bool {
        !draft.title.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var isEditing: Bool { draft.editingTaskID != nil }

    private var heading: String {
        guard let id = draft.editingTaskID, let task = model.tasks.first(where: { $0.id == id }) else { return "New work item" }
        return model.identifier(of: task)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // A new work item can go to any project (it starts on the one on screen); an existing one
            // shows its project as the start of its breadcrumb.
            HStack(spacing: 6) {
                if let project = model.project(withID: draft.projectID) {
                    if isEditing {
                        ProjectTile(icon: project.icon, size: 18)
                        Text(project.name).foregroundStyle(.secondary)
                    } else {
                        PropertyMenu(symbol: project.icon.isEmpty || ProjectIcons.isEmoji(project.icon) ? "folder" : project.icon,
                                     title: project.name) {
                            Picker("Project", selection: projectSelection) {
                                ForEach(model.projects, id: \.id) { Text($0.name).tag($0.id) }
                            }
                            .pickerStyle(.inline)
                        }
                        .help("Project")
                        .accessibilityIdentifier("newWorkItem.project")
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                Text(heading)
            }
            .font(.headline)
            // Return in the title creates the work item; the description takes new lines.
            TextField("Title", text: $draft.title, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.title2.weight(.semibold))
                .focused($focused, equals: .title)
                .lineLimit(1...3)
                .onSubmit(finish)
            MarkdownEditor(text: $draft.notes, placeholder: "Add a description…", minHeight: 220, maxHeight: 460)

            FlowLayout(spacing: 6) {
                PropertyMenu(symbol: lanes.first { $0.id == draft.laneID }?.status.symbol ?? "circle",
                             title: lanes.first { $0.id == draft.laneID }?.name ?? "Status") {
                    Picker("Status", selection: $draft.laneID) {
                        ForEach(lanes, id: \.id) { Label($0.name, systemImage: $0.status.symbol).tag($0.id) }
                    }
                    .pickerStyle(.inline)
                }
                PropertyMenu(symbol: draft.kind.symbol, title: draft.kind.title) {
                    Picker("Type", selection: $draft.kind) {
                        ForEach(TaskKind.all, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                    .pickerStyle(.inline)
                }
                PropertyMenu(symbol: "cellularbars", title: draft.priority == .noPriority ? "Priority" : draft.priority.title) {
                    Picker("Priority", selection: $draft.priority) {
                        ForEach(Priority.all, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                }
                PropertyMenu(symbol: "tag", title: labelSummary) {
                    if labels.isEmpty {
                        Text("No labels in this project")
                    }
                    ForEach(labels, id: \.id) { label in
                        Toggle(label.name, isOn: Binding(
                            get: { draft.labelIDs.contains(label.id) },
                            set: { if $0 { draft.labelIDs.insert(label.id) } else { draft.labelIDs.remove(label.id) } }
                        ))
                    }
                }
                PropertyMenu(symbol: "calendar", title: draft.dueDate.map(Day.label(for:)) ?? "Due date") {
                    Button("Today") { draft.dueDate = Day.today }
                    Button("Tomorrow") { draft.dueDate = Day.string(daysFromToday: 1) }
                    Button("In a week") { draft.dueDate = Day.string(daysFromToday: 7) }
                    Button("In two weeks") { draft.dueDate = Day.string(daysFromToday: 14) }
                    if draft.dueDate != nil {
                        Divider()
                        Button("No due date") { draft.dueDate = nil }
                    }
                }
                if !modules.isEmpty {
                    PropertyMenu(symbol: "shippingbox", title: modules.first { $0.id == draft.moduleID }?.name ?? "Module") {
                        Picker("Module", selection: $draft.moduleID) {
                            Text("No module").tag(String?.none)
                            ForEach(modules, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                        }
                        .pickerStyle(.inline)
                    }
                }
            }

            TaskCommitFields(model: model, projectID: draft.projectID, commitID: $draft.commitID, commitDate: $draft.commitDate)

            Divider()
            HStack {
                if !isEditing {
                    Toggle("Create more", isOn: $createsMore)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .pushButton()
                Button(isEditing ? "Save" : "Create", action: finish)
                    .keyboardShortcut(.return, modifiers: .command)
                    .pushButton(prominent: true)
                    .disabled(!canCreate)
                    .help(isEditing ? "Save (⌘↩)" : "Create (⌘↩)")
            }
        }
        .padding(20)
        .frame(width: 820)
        .onAppear { focused = .title }
    }

    /// Moving a new work item to another project starts it on that project's To Do lane, without the
    /// labels and module of the old one.
    private var projectSelection: Binding<String> {
        Binding(
            get: { draft.projectID },
            set: { id in
                guard id != draft.projectID, let lane = model.newTaskLane(inProject: id) else { return }
                draft.projectID = id
                draft.laneID = lane.id
                draft.labelIDs = []
                draft.moduleID = nil
                draft.commitID = nil
                draft.commitDate = nil
            }
        )
    }

    private var labelSummary: String {
        let chosen = labels.filter { draft.labelIDs.contains($0.id) }
        switch chosen.count {
        case 0: return "Labels"
        case 1: return chosen[0].name
        default: return "\(chosen.count) labels"
        }
    }

    /// Return in the title and ⌘↩: create the new work item, or save the one being edited.
    private func finish() {
        guard canCreate else { return }
        if isEditing {
            if model.apply(draft) { dismiss() }
            return
        }
        guard model.create(draft) else { return }
        if createsMore {
            draft.title = ""
            draft.notes = ""
            draft.commitID = nil
            draft.commitDate = nil
            focused = .title
        } else {
            dismiss()
        }
    }
}

/// A push button that opens a menu of one property's values.
private struct PropertyMenu<Content: View>: View {
    let symbol: String
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        Menu {
            content
        } label: {
            Label(title, systemImage: symbol)
        }
        .pushMenu()
        .controlSize(.small)
    }
}
