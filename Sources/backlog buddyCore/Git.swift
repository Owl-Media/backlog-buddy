import CoreData
import Foundation

extension ProjectStore {
    public func projectRepository(projectId: String) throws -> String? {
        try transaction { try objects("repository", "id", projectId).first?.value(forKey: "v_path") as? String }
    }
    func saveRepository(_ id: String, _ path: String) throws {
        _ = try object("project", id)
        try save("repository", ["id": id, "path": path])
    }
    func git(_ path: String, _ arguments: [String]) throws -> String {
        #if os(macOS)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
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
            try require(process.terminationStatus == 0, "Check the repository and commit ID.")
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
        try transaction { try saveRepository(projectId, top) }
    }
    public func resolveCommit(projectId: String, id: String) throws -> GitCommit {
        try require(
            (4...64).contains(id.utf8.count) && id.allSatisfy(\.isHexDigit),
            "Enter a hexadecimal commit ID.")
        guard let path = try projectRepository(projectId: projectId) else {
            throw CoreError.InvalidInput("Link a Git repository in Project Settings first.")
        }
        let hash = try git(path, ["rev-parse", "--verify", "--end-of-options", id + "^{commit}"])
        return try GitCommit(
            id: hash,
            timestamp: git(path, ["show", "--no-patch", "--no-notes", "--format=%cI", hash, "--"]))
    }
    public func commitDetails(projectId: String, id: String) throws -> CommitDetails {
        let commit = try resolveCommit(projectId: projectId, id: id)
        guard let path = try projectRepository(projectId: projectId) else {
            throw CoreError.NotFound(projectId)
        }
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
