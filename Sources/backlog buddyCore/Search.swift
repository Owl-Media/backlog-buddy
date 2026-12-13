import Foundation

extension ProjectStore {
    public func search(query: String, limit: UInt32) throws -> SearchResults {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        var result = SearchResults(projects: [], tasks: [], modules: [])
        guard !words.isEmpty else { return result }
        var hits: [(Int, TaskItem)] = []
        for p in try projects(includeArchived: false) {
            let project = (p.key + " " + p.name).lowercased()
            if result.projects.count < 8
                && words.allSatisfy({ project.contains($0) || p.notes.lowercased().contains($0) })
            {
                result.projects.append(p)
            }
            let groups = try modules(projectId: p.id)
            for m in groups where result.modules.count < 8 {
                let text = (m.name + " " + m.description).lowercased()
                if words.contains(where: text.contains)
                    && words.allSatisfy({ text.contains($0) || project.contains($0) })
                {
                    result.modules.append(m)
                }
            }
            let labels = try labels(projectId: p.id)
            let cycles: [Cycle] = try read("cycle", "project_id", p.id)
            taskLoop: for t in try tasks(projectId: p.id) {
                let key = p.key.lowercased() + "-" + String(t.number)
                let title = t.title.lowercased()
                let tags = labels.filter { t.labelIds.contains($0.id) }.map { $0.name.lowercased() }
                let module = groups.first { $0.id == t.moduleId }?.name.lowercased() ?? ""
                let cycle = cycles.first { $0.id == t.cycleId }?.name.lowercased() ?? ""
                var score = 0
                for word in words {
                    if key == word {
                        score += 100
                    } else if key.hasPrefix(word) && word.contains("-") {
                        score += 80
                    } else if title.hasPrefix(word) {
                        score += 40
                    } else if title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: {
                        $0.hasPrefix(word)
                    }) {
                        score += 30
                    } else if title.contains(word) {
                        score += 20
                    } else if tags.contains(where: { $0.contains(word) }) {
                        score += 12
                    } else if module.contains(word) || cycle.contains(word) {
                        score += 10
                    } else if t.notes.lowercased().contains(word) {
                        score += 6
                    } else if project.contains(word) {
                        score += 1
                    } else {
                        continue taskLoop
                    }
                }
                if score > words.count { hits.append((score + (t.status == .done ? 0 : 5), t)) }
            }
        }
        hits.sort { ($0.0, $0.1.createdAt, $0.1.number) > ($1.0, $1.1.createdAt, $1.1.number) }
        result.tasks = hits.prefix(Int(limit)).map(\.1)
        return result
    }
}
