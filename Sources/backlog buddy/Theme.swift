import BacklogBuddyCore
import SwiftUI

/// Color tokens stored with projects and labels. Unknown tokens fall back to gray.
enum Palette {
    static let tokens = ["indigo", "blue", "teal", "green", "yellow", "orange", "red", "pink", "purple", "gray"]

    static func color(_ token: String) -> Color {
        switch token {
        case "indigo": .indigo
        case "blue": .blue
        case "teal": .teal
        case "green": .green
        case "yellow": .yellow
        case "orange": .orange
        case "red": .red
        case "pink": .pink
        case "purple": .purple
        default: .gray
        }
    }
}

enum ProjectIcons {
    /// Filled symbols for the Icon tab of `IconPicker`. Older projects may use outline names; any SF
    /// Symbol name still shows.
    static let all = [
        "star.fill", "bookmark.fill", "heart.fill", "flag.fill", "bolt.fill", "triangle.fill", "asterisk", "bell.fill",
        "lightbulb.fill", "square.on.circle.fill", "square.grid.2x2.fill", "circle.grid.3x3.fill",
        "square.stack.3d.up.fill", "cylinder.split.1x2.fill", "tray.fill", "square.on.square.fill",
        "folder.fill", "tray.full.fill", "calendar", "envelope.fill", "checkmark.square.fill", "doc.fill", "book.fill",
        "ellipsis.bubble.fill", "person.2.fill", "apple.terminal.fill", "wrench.and.screwdriver.fill", "square.fill",
        "oval.fill", "circle.fill", "moon.fill", "sun.max.fill", "globe.americas.fill", "leaf.fill", "cloud.fill",
        "pawprint.fill", "basket.fill", "gift.fill", "bed.double.fill", "fork.knife", "dumbbell.fill", "airplane",
        "music.note", "paintpalette.fill", "video.fill", "bandage.fill", "chevron.left.forwardslash.chevron.right",
        "baseball.fill", "house.fill", "briefcase.fill", "cart.fill", "camera.fill", "gamecontroller.fill",
        "graduationcap.fill", "sparkles", "chart.bar.fill", "paintbrush.fill", "building.2.fill", "car.fill",
        "figure.run", "brain.head.profile", "flame.fill", "tag.fill", "key.fill", "lock.fill", "mappin",
        "cup.and.saucer.fill", "scissors", "wand.and.stars", "puzzlepiece.fill", "trophy.fill", "target", "hammer.fill",
        "globe", "laptopcomputer", "iphone", "headphones", "film.fill", "photo.fill", "newspaper.fill",
        "cross.case.fill", "stethoscope", "pills.fill", "dollarsign.circle.fill", "creditcard.fill", "banknote.fill",
        "chart.pie.fill", "link", "server.rack", "cpu.fill", "antenna.radiowaves.left.and.right", "network",
        "shield.fill", "eye.fill", "hand.raised.fill", "atom", "flask.fill", "tree.fill", "mountain.2.fill", "snowflake",
        "drop.fill", "bicycle", "sailboat.fill", "tram.fill", "shippingbox.fill", "list.bullet.clipboard.fill",
        "pencil", "note.text", "bubble.left.and.bubble.right.fill", "phone.fill", "face.smiling.inverse",
    ]

    /// A project icon is an SF Symbol name or a single emoji.
    static func isEmoji(_ icon: String) -> Bool {
        guard let first = icon.unicodeScalars.first else { return false }
        return first.properties.isEmojiPresentation || (first.properties.isEmoji && first.value > 0x7F)
    }
}

/// A project icon on its own: the SF Symbol, or the emoji.
struct ProjectGlyph: View {
    let icon: String
    var size: CGFloat = 12

    var body: some View {
        if icon.isEmpty {
            // No icon (removed with the picker's trash): a dot, like Arc's spaces without one.
            Circle().frame(width: size * 0.6, height: size * 0.6)
        } else if ProjectIcons.isEmoji(icon) {
            Text(icon).font(.system(size: size * 1.15))
        } else {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
        }
    }
}

struct ProjectTile: View {
    let icon: String
    var size: CGFloat = 20

    /// The project's symbol or emoji on its own, no colored tile behind it.
    var body: some View {
        Group {
            if ProjectIcons.isEmoji(icon) {
                Text(icon)
                    .font(.system(size: size * 0.7))
            } else {
                // No icon shows a folder here; the bottom bar shows a dot instead (`ProjectGlyph`).
                Image(systemName: icon.isEmpty ? "folder.fill" : icon)
                    .font(.system(size: size * 0.62, weight: .medium))
                    .foregroundStyle(.primary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension TaskKind {
    static let all: [TaskKind] = [.task, .feature, .improvement, .bug]

    var title: String {
        switch self {
        case .task: "Task"
        case .feature: "Feature"
        case .improvement: "Improvement"
        case .bug: "Bug"
        }
    }

    var symbol: String {
        switch self {
        case .task: "checkmark.square"
        case .feature: "sparkles"
        case .improvement: "arrow.up.forward.square"
        case .bug: "ant"
        }
    }

    var color: Color {
        switch self {
        case .task: .blue
        case .feature: .indigo
        case .improvement: .green
        case .bug: .red
        }
    }
}

/// The small tinted tile in front of a task id that shows the work item type.
struct KindIcon: View {
    let kind: TaskKind
    var size: CGFloat = 16

    var body: some View {
        Image(systemName: kind.symbol)
            .font(.system(size: size * 0.62, weight: .semibold))
            .foregroundStyle(kind.color)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous).fill(kind.color.opacity(0.14)))
            .help(kind.title)
            .accessibilityLabel(kind.title)
    }
}

extension AgentSession {
    /// Working and blocked hold a task: no other agent can claim it.
    var holds: Bool { self == .working || self == .blocked }

    var title: String {
        switch self {
        case .none: "None"
        case .working: "Working"
        case .blocked: "Blocked"
        case .idle: "Idle"
        }
    }

    var symbol: String {
        switch self {
        case .blocked: "hand.raised"
        default: "sparkles"
        }
    }
}

/// Who holds a task: the agent's name on a chip, orange while it's blocked.
struct AgentChip: View {
    let task: TaskItem

    var body: some View {
        Chip {
            Image(systemName: task.agentSession.symbol)
                .foregroundStyle(task.agentSession == .blocked ? Color.orange : Color.secondary)
            Text(task.agent).lineLimit(1).foregroundStyle(.secondary)
        }
        .help("\(task.agent) · \(task.agentSession.title)")
        .accessibilityLabel("Agent \(task.agent), \(task.agentSession.title)")
    }
}

extension Priority {
    static let all: [Priority] = [.urgent, .high, .medium, .low, .noPriority]

    var title: String {
        switch self {
        case .urgent: "Urgent"
        case .high: "High"
        case .medium: "Medium"
        case .low: "Low"
        case .noPriority: "No priority"
        }
    }
}

struct PriorityIcon: View {
    let priority: Priority

    var body: some View {
        Group {
            switch priority {
            case .urgent:
                Image(systemName: "exclamationmark.square.fill").foregroundStyle(.red)
            case .high:
                Image(systemName: "cellularbars", variableValue: 1).foregroundStyle(.orange)
            case .medium:
                Image(systemName: "cellularbars", variableValue: 0.67).foregroundStyle(.yellow)
            case .low:
                Image(systemName: "cellularbars", variableValue: 0.34).foregroundStyle(.blue)
            case .noPriority:
                Image(systemName: "minus").foregroundStyle(.tertiary)
            }
        }
        .help(priority.title)
        .accessibilityLabel(priority.title)
    }
}

/// A small bordered pill, the building block of card properties.
struct Chip<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 4) { content }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 6)
            .frame(height: 20)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.background.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.separator))
    }
}

struct LabelChip: View {
    let label: TaskLabel

    var body: some View {
        Chip {
            Circle()
                .fill(Palette.color(label.color))
                .frame(width: 7, height: 7)
            Text(label.name)
                .lineLimit(1)
                .foregroundStyle(.secondary)
        }
    }
}

extension View {
    /// Liquid Glass on macOS 26 and later (the regular material on macOS 15). Only for what floats above
    /// content: the ⌘K panel, and board cards set to Liquid Glass (Settings > Board > Cards).
    @ViewBuilder
    func liquidGlass(in shape: some InsettableShape, interactive: Bool = false, tint: Color? = nil) -> some View {
        if #available(macOS 26, *) {
            glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }

    /// A standard macOS push button (bordered), the way Apple's own apps draw buttons in content, icon-only
    /// ones included. Prominent, for a view's one main action, is the accent-filled default style.
    @ViewBuilder
    func pushButton(prominent: Bool = false) -> some View {
        if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
    }

    /// A menu shown as a push button, like `pushButton()`.
    func pushMenu(prominent: Bool = false) -> some View {
        menuStyle(.button)
            .pushButton(prominent: prominent)
            .menuIndicator(.hidden)
            .fixedSize()
    }
}

extension View {
    /// The surface of content: the cards on Home, Overview, Modules, and Labels, and the task panel's
    /// groups. Apple keeps Liquid Glass for the controls and navigation that float above content, and
    /// glass on content (or glass inside glass) reads as a heavy bevel, so content sits on a flat fill
    /// with a hairline rim, the same in either interface style.
    func contentSurface(in shape: some InsettableShape) -> some View {
        background(shape.inset(by: 1).fill(Color.contentSurface))
            .background(shape.fill(.separator))
    }

    /// A row's highlight in the sidebar or inside a card: selected, hovered, or neither. A flat tint
    /// of the text color, so it suits any project theme, like Finder's and Mail's sidebar selection.
    func rowHighlight(in shape: some Shape, isSelected: Bool, isHovered: Bool = false) -> some View {
        background(shape.fill(Color.primary.opacity(isSelected ? 0.1 : isHovered ? 0.06 : 0)))
    }
}

extension Color {
    /// A content card's fill: the control background in light mode (white on the page), a faint
    /// lift in dark mode, where the control background is as dark as the page.
    static let contentSurface = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.05)
            : .controlBackgroundColor
    })
}

/// A row of choices, the system segmented control: the task panel's Details and History, the icon
/// picker's Emoji and Icon.
struct SegmentedTabs<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, title: String)]

    var body: some View {
        Picker("", selection: $selection) {
            ForEach(options, id: \.value) { option in
                Text(option.title).tag(option.value)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: .infinity)
    }
}

/// A date on a push button; a click opens a calendar beside it, with Today and No Due Date.
struct DueDatePicker: View {
    @Binding var day: String?
    @ViewState private var isPicking = false

    var body: some View {
        Button {
            isPicking = true
        } label: {
            HStack(spacing: 5) {
                Text(day.map(Day.label(for:)) ?? "None")
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
            }
        }
        .pushButton()
        .controlSize(.small)
        .accessibilityLabel("Due date")
        // To the left: the date sits at the panel's right edge, so below would run off the window.
        .appKitPopover(isPresented: $isPicking, arrowEdge: .leading) {
            VStack(spacing: 10) {
                DatePicker("Due date", selection: date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                HStack {
                    Button("Today") { pick(Day.today) }
                    Spacer()
                    if day != nil {
                        Button("No Due Date") { pick(nil) }
                    }
                }
                .pushButton()
                .controlSize(.small)
            }
            .padding(12)
            .frame(width: 250)
        }
    }

    private var date: Binding<Date> {
        Binding(get: { Day.date(from: day) ?? .now }, set: { day = Day.string(from: $0) })
    }

    private func pick(_ newDay: String?) {
        day = newDay
        isPicking = false
    }
}
