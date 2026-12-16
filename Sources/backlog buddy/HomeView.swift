import BacklogBuddyCore
import SwiftUI

/// Across all projects: what is overdue, due this week, in progress, and up next (the same lists as the
/// iPhone's Home, from `Dashboard`), then each project's progress. New Work Item is the page's main action.
struct HomeView: View {
    let model: AppModel
    /// Rows a card shows before it says how many more there are.
    private static let limit = 6

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }

    var body: some View {
        if model.projects.isEmpty {
            ContentUnavailableView {
                Label("No Projects Yet", systemImage: "square.stack.3d.up")
            } description: {
                Text("Create a project to start planning, or import data with File > Import.")
            } actions: {
                Button("New Project") { model.beginNewProject() }
                    .pushButton(prominent: true)
            }
        } else {
            let board = Dashboard(tasks: model.tasks, today: Day.today, horizon: Day.string(daysFromToday: 7))
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(greeting).font(.largeTitle.weight(.semibold))
                            Text(Date.now.formatted(date: .complete, time: .omitted))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        NewWorkItemButton(model: model)
                            .controlSize(.large)
                    }
                    Grid(horizontalSpacing: 16, verticalSpacing: 16) {
                        GridRow {
                            card(.overdue, board, symbol: "exclamationmark.circle", empty: "Nothing overdue.")
                            card(.dueSoon, board, symbol: "calendar", empty: "Nothing due this week.")
                        }
                        GridRow {
                            card(.inProgress, board, symbol: "circle.lefthalf.filled", empty: "Nothing in progress.")
                            card(.upNext, board, symbol: "circle",
                                 empty: "Nothing in To Do. Plan work from a backlog, or add a work item.")
                        }
                    }
                    Card(title: "Projects", symbol: "square.stack.3d.up") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], spacing: 12) {
                            ForEach(model.projects, id: \.id) { project in
                                ProjectProgressTile(model: model, project: project)
                            }
                        }
                    }
                }
                .padding(28)
                .frame(maxWidth: 1100, alignment: .leading)
            }
        }
    }

    private func card(_ bucket: Dashboard.Bucket, _ board: Dashboard, symbol: String, empty: String) -> some View {
        let tasks = board[bucket]
        return TaskListCard(model: model, title: bucket.title, symbol: symbol, tasks: Array(tasks.prefix(Self.limit)),
                            empty: empty, showsProject: true, count: tasks.count)
    }
}

private struct ProjectProgressTile: View {
    let model: AppModel
    let project: Project
    @ViewState private var isHovered = false

    var body: some View {
        let tasks = model.tasks.filter { $0.projectId == project.id }
        let progress = TaskProgress(tasks)
        Button {
            model.destination = .project(project.id)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    ProjectTile(icon: project.icon, size: 24)
                    Text(project.name).font(.callout.weight(.semibold)).lineLimit(1)
                    Spacer()
                    Text(project.key).font(.caption2.weight(.semibold).monospaced()).foregroundStyle(.tertiary)
                }
                ProgressBar(fraction: progress.fraction, tint: Palette.color(project.color))
                HStack {
                    Text("\(progress.total - progress.done) open")
                    Spacer()
                    Text(progress.percent)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(12)
            // Inside the Projects card: a tint, not a second card (or glass) inside the first.
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(isHovered ? 0.08 : 0.045))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
