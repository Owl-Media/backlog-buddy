import CoreData
import Foundation

// Device-only repository rows originally held an absolute path. Keep them readable
// and store the sandbox grant alongside the path so unlink and rollback cover both.
private struct RepositoryLink: Codable {
    var path: String
    var bookmark: Data?
}

extension ProjectStore {
    private func repositoryLink(_ id: String) throws -> RepositoryLink? {
        try transaction {
            guard let raw = try objects("repository", "id", id).first?.value(forKey: "v_path") as? String
            else { return nil }
            if raw.hasPrefix("{") {
                return try JSONDecoder().decode(RepositoryLink.self, from: Data(raw.utf8))
            }
            return RepositoryLink(path: raw)
        }
    }

    public func projectRepository(projectId: String) throws -> String? {
        try repositoryLink(projectId)?.path
    }
    func saveRepository(_ id: String, _ path: String) throws {
        _ = try object("project", id)
        try save("repository", ["id": id, "path": path])
    }
    func git(_ path: String, _ arguments: [String]) throws -> String {
        #if os(macOS)
            let process = Process()
            // /usr/bin/git invokes xcrun, which refuses to run in App Sandbox.
            var tools = [
                "/Library/Developer/CommandLineTools/usr/bin/git",
                "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
            ]
            #if !CLOUDKIT_ENABLED
                tools.append("/usr/bin/git")
            #endif
            guard let tool = tools.first(where: FileManager.default.isExecutableFile(atPath:)) else {
                throw CoreError.InvalidInput("Install Xcode or Apple Command Line Tools to look up commits.")
            }
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments =
                ["--no-pager", "--no-replace-objects", "-c", "log.showSignature=false", "-C", path]
                + arguments
            process.environment = ["PATH": "/usr/bin:/bin", "GIT_TERMINAL_PROMPT": "0"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            try process.run()
            let output = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            try require(process.terminationStatus == 0, arguments.contains("--show-toplevel")
                ? "Choose the root folder of a local Git checkout using Choose Folder."
                : "Check the commit ID and repository access. Choose the folder again in Project Settings if needed.")
            return String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        #else
            throw CoreError.InvalidInput("Link commits on a Mac.")
        #endif
    }
    public func setProjectRepository(projectId: String, path: String?) throws {
        guard let path, !path.isEmpty else {
            try transaction { try remove("repository", "id", projectId) }
            return
        }
        try require(path.hasPrefix("/"), "Choose a local Git working tree.")
        let top = try git(path, ["rev-parse", "--show-toplevel"])
        #if os(macOS) && CLOUDKIT_ENABLED
            let folder = URL(fileURLWithPath: top, isDirectory: true)
            let bookmark = try folder.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                                   includingResourceValuesForKeys: nil, relativeTo: nil)
            let data = try JSONEncoder().encode(RepositoryLink(path: top, bookmark: bookmark))
            let value = String(decoding: data, as: UTF8.self)
        #else
            let value = top
        #endif
        try transaction { try saveRepository(projectId, value) }
    }

    private func withRepository<T>(_ id: String, _ operation: (String) throws -> T) throws -> T {
        guard let link = try repositoryLink(id) else {
            throw CoreError.InvalidInput("Link a Git repository in Project Settings first.")
        }
        #if os(macOS)
            if let bookmark = link.bookmark {
                var stale = false
                guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                                         relativeTo: nil, bookmarkDataIsStale: &stale),
                      url.startAccessingSecurityScopedResource() else {
                    throw CoreError.InvalidInput("Choose the Git folder again in Project Settings to restore access.")
                }
                defer { url.stopAccessingSecurityScopedResource() }
                if stale, let refreshed = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                                              includingResourceValuesForKeys: nil, relativeTo: nil) {
                    let data = try JSONEncoder().encode(RepositoryLink(path: url.path, bookmark: refreshed))
                    try transaction {
                        if try repositoryLink(id)?.bookmark == bookmark {
                            try saveRepository(id, String(decoding: data, as: UTF8.self))
                        }
                    }
                }
                return try operation(url.path)
            }
        #endif
        return try operation(link.path)
    }
    public func resolveCommit(projectId: String, id: String) throws -> GitCommit {
        return try withRepository(projectId) { try resolveCommit(in: $0, id: id) }
    }

    private func resolveCommit(in path: String, id: String) throws -> GitCommit {
        try require(
            (4...64).contains(id.utf8.count) && id.allSatisfy(\.isHexDigit),
            "Enter a hexadecimal commit ID.")
        let hash = try git(path, ["rev-parse", "--verify", "--end-of-options", id + "^{commit}"])
        return try GitCommit(
            id: hash,
            timestamp: git(path, ["show", "--no-patch", "--no-notes", "--format=%cI", hash, "--"]))
    }
    public func commitDetails(projectId: String, id: String) throws -> CommitDetails {
        try withRepository(projectId) { path in
            try details(in: path, commit: resolveCommit(in: path, id: id))
        }
    }

    private func details(in path: String, commit: GitCommit) throws -> CommitDetails {
        let text = try git(
            path,
            [
                "show", "--no-patch", "--no-notes",
                "--format=commit %h%nAuthor: %an <%ae>%nDate: %cI%n%n%B", commit.id, "--",
            ])
        var link: String?
        if let remote = try? git(path, ["remote", "get-url", "origin"]) {
            for prefix in ["git@github.com:", "https://github.com/", "ssh://git@github.com/"]
            where remote.hasPrefix(prefix) {
                let repo = String(remote.dropFirst(prefix.count).dropLast(remote.hasSuffix(".git") ? 4 : 0))
                if repo.range(
                    of: "^[a-zA-Z0-9_-]+/[a-zA-Z0-9_-][a-zA-Z0-9._-]*$", options: .regularExpression) != nil
                {
                    link = "https://github.com/" + repo + "/commit/" + commit.id
                }
            }
        }
        return CommitDetails(id: commit.id, repository: path, text: text, githubUrl: link)
    }
}
