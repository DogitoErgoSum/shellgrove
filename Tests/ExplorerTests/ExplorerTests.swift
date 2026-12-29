import AppKit
import Foundation
import Testing
@testable import Explorer

private func fixture() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Explorer tests \(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@Test @MainActor func projectNavigation() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let suite = UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    let space = Workspace(defaults: prefs, entitiesFolder: root.appendingPathComponent("entities"))
    space.openProject(root)
    let project = try #require(space.current)
    let parent = root.deletingLastPathComponent()
    project.visit(parent)
    project.query = "filter"
    space.openProject(parent)
    #expect(space.projects.count == 2)
    space.cycle(-1)
    #expect(space.current === project)
    #expect(project.directory == parent)
    #expect(project.root == root)
    project.visit(project.root)
    #expect(project.query.isEmpty)
    #expect(project.directory == root)
    project.goBack()
    #expect(project.directory == parent)
    project.goForward()
    #expect(project.directory == root)
    space.openProject(root)
    #expect(space.projects.count == 2)
    space.close(project)
    #expect(space.current?.root == parent)
}

@Test @MainActor func entities() throws {
    let base = try fixture()
    defer { try? FileManager.default.removeItem(at: base) }
    let suite = UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    let folder = base.appendingPathComponent("entities", isDirectory: true)
    let old = base.appendingPathComponent("old")
    prefs.set([old.path], forKey: "recentProjects")
    for path in ["client/a", "client/b", "studio/c"] {
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(path), withIntermediateDirectories: true)
    }
    try Data().write(to: folder.appendingPathComponent("client/loose.pdf"))
    try FileManager.default.createSymbolicLink(at: old, withDestinationURL: folder.appendingPathComponent("client/a"))

    let space = Workspace(defaults: prefs, entitiesFolder: folder)
    try #require(space.entities.map(\.name) == ["client", "studio"])
    #expect(space.entities[0].projects.map(\.lastPathComponent) == ["a", "b"])
    #expect(space.entity == "client")
    #expect(space.recent.map(\.lastPathComponent) == ["a"])

    // The old path and the new one are the same project.
    space.openProject(old)
    space.openProject(folder.appendingPathComponent("client/a"))
    #expect(space.projects.count == 1)
    let a = try #require(space.current)
    space.openProject(folder.appendingPathComponent("client/b"))
    space.openProject(folder.appendingPathComponent("studio/c"))
    #expect(space.entity == "studio")
    // Tabs of every entity stay visible, grouped in entity order.
    #expect(space.groups == ["client", "studio"])
    #expect(space.tabs.map(\.name) == ["a", "b", "c"])
    #expect(space.tabs(in: "client").map(\.name) == ["a", "b"])
    space.cycle(1)
    #expect(space.current === a)
    #expect(space.entity == "client")
    space.cycle(-1)
    #expect(space.current?.name == "c")
    space.openProject(folder.appendingPathComponent("client/b"))
    #expect(space.tabs.map(\.name) == ["a", "b", "c"])
    space.selectEntity("studio")

    // The overview leaves the tabs open.
    space.showOverview()
    #expect(space.current == nil)
    #expect(space.tabs.count == 3)
    #expect(space.isOpen(old))
    #expect(!space.isOpen(base))

    // Each entity remembers its tab.
    space.selectEntity("client")
    #expect(space.current?.name == "b")
    space.close(try #require(space.current))
    #expect(space.current === a)
    // Closing an entity's last tab moves to the nearest one elsewhere.
    space.close(a)
    #expect(space.current?.name == "c")
    #expect(space.entity == "studio")
    space.close(try #require(space.current))
    #expect(space.current == nil)
    #expect(space.entity == "studio")

    // Folders outside the entities get their own group while open.
    space.openProject(base)
    #expect(space.entity == nil)
    #expect(space.groups == ["client", "studio", nil])
    space.close(try #require(space.current))
    #expect(space.entity == "client")

    try space.createEntity("team")
    #expect(space.entity == "team")
    try space.createProject("site", in: try #require(space.currentEntity))
    #expect(space.current?.name == "site")
    #expect(space.currentEntity?.projects.map(\.lastPathComponent) == ["site"])
    for name in ["", "x/y", ".x", "team"] {
        #expect(throws: (any Error).self) { try space.createEntity(name) }
    }
    space.selectEntity("studio")
    #expect(Workspace(defaults: prefs, entitiesFolder: folder).entity == "studio")
}

@Test func fileList() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root.appendingPathComponent("Z"), withIntermediateDirectories: false)
    for name in [".env", "item10", "item2"] { try Data().write(to: root.appendingPathComponent(name)) }
    let visible = try Entry.list(root, hidden: false)
    #expect(visible.map(\.name) == ["Z", "item2", "item10"])
    #expect(try Entry.list(root, hidden: true).count == 4)
}

@Test func fileSorting() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root.appendingPathComponent("folder"), withIntermediateDirectories: false)
    for (name, size, time) in [("a.txt", 5, 300.0), ("b.png", 50, 100), ("c.txt", 5, 200)] {
        let url = root.appendingPathComponent(name)
        try Data(count: size).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: time)], ofItemAtPath: url.path)
    }
    func names(_ order: EntryOrder) throws -> [String] {
        try Entry.list(root, hidden: false, order: order).map(\.name)
    }
    #expect(try names(EntryOrder()) == ["folder", "a.txt", "b.png", "c.txt"])
    #expect(try names(EntryOrder(.name, .reverse)) == ["folder", "c.txt", "b.png", "a.txt"])
    #expect(try names(EntryOrder(.date)) == ["folder", "a.txt", "c.txt", "b.png"])
    #expect(try names(EntryOrder(.date, .forward)) == ["folder", "b.png", "c.txt", "a.txt"])
    #expect(try names(EntryOrder(.size)) == ["folder", "b.png", "a.txt", "c.txt"])
    #expect(try names(EntryOrder(.size, .forward)) == ["folder", "a.txt", "c.txt", "b.png"])
    let kinds = try Entry.list(root, hidden: false, order: EntryOrder(.kind)).dropFirst().map(\.kind)
    #expect(kinds.allSatisfy { !$0.isEmpty })
    #expect(kinds == kinds.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
}

@Test @MainActor func createFolderSelectsIt() async throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let project = Project(root)
    project.query = "filter"
    try project.createFolder("New")
    #expect(project.query.isEmpty)
    for _ in 0..<100 where project.selected.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
    #expect(project.selected.map(\.lastPathComponent) == ["New"])
    #expect(project.entries.map(\.folder) == [true])
    for name in ["New", "", "a/b", ".."] {
        #expect(throws: (any Error).self) { try project.createFolder(name) }
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["New"])
    try project.createFolder(".config")
    #expect(project.hidden)
}

@Test @MainActor func trashReportsFailuresAndContinues() async throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let urls = ["a", "missing", "b"].map { root.appendingPathComponent($0) }
    for url in [urls[0], urls[2]] { try Data().write(to: url) }
    let project = Project(root)
    for _ in 0..<100 where project.entries.count != 2 { try await Task.sleep(for: .milliseconds(20)) }
    project.selected = Set(project.entries.map(\.url))
    // Delete instead of filling the real Trash.
    let failures = project.trash(urls) { try FileManager.default.removeItem(at: $0) }
    #expect(failures.map(\.url) == [urls[1]])
    for _ in 0..<100 where !project.entries.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
    #expect(project.entries.isEmpty)
    #expect(project.selected.isEmpty)
}

@Test func copyNeverOverwrites() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let files = FileManager.default
    let source = root.appendingPathComponent("v1.0", isDirectory: true)
    try files.createDirectory(at: source, withIntermediateDirectories: false)
    let note = source.appendingPathComponent("note.txt")
    try Data("original".utf8).write(to: note)
    let env = root.appendingPathComponent(".env")
    try Data().write(to: env)
    for _ in 0..<2 { #expect(FileCopy.copy([note], into: source).failures.isEmpty) }
    #expect(try files.contentsOfDirectory(atPath: source.path).sorted() == ["note copy 2.txt", "note copy.txt", "note.txt"])
    #expect(try String(contentsOf: note, encoding: .utf8) == "original")
    let result = FileCopy.copy([source, env, root.appendingPathComponent("missing"), env], into: root)
    #expect(result.copied.map(\.lastPathComponent) == ["v1.0 copy", ".env copy", ".env copy 2"])
    #expect(result.failures.map(\.url.lastPathComponent) == ["missing"])
    #expect(try files.contentsOfDirectory(atPath: root.appendingPathComponent("v1.0 copy").path).count == 3)
}

@Test func copyRefusesFolderIntoItself() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let files = FileManager.default
    let folder = root.appendingPathComponent("folder", isDirectory: true)
    let inner = folder.appendingPathComponent("inner", isDirectory: true)
    try files.createDirectory(at: inner, withIntermediateDirectories: true)
    let link = root.appendingPathComponent("link")
    try files.createSymbolicLink(at: link, withDestinationURL: inner)
    for target in [folder, inner, link] {
        #expect(FileCopy.copy([folder], into: target).failures.count == 1)
    }
    #expect(try files.contentsOfDirectory(atPath: inner.path).isEmpty)
    // A link to an enclosing folder copies as a link, so it can't recurse.
    #expect(FileCopy.copy([link], into: inner).failures.isEmpty)
}

@Test @MainActor func pasteSelectsCopies() async throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("a.txt")
    try Data().write(to: file)
    let project = Project(root)
    project.query = "filter"
    project.paste([file])
    #expect(project.copying == 1)
    for _ in 0..<100 where project.selected.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
    #expect(project.copying == 0)
    #expect(project.query.isEmpty)
    #expect(project.selected.map(\.lastPathComponent) == ["a copy.txt"])
}

@Test func codexWindows() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let log = root.appendingPathComponent("session.jsonl")
    let entry = #"{"timestamp":"2026-12-26T10:00:00.012Z","payload":{"rate_limits":{"limit_id":"codex","primary":{"window_minutes":300,"used_percent":20,"resets_at":1798291380},"secondary":{"window_minutes":10080,"used_percent":2}}}}"#
    let text = entry + "\n" + entry.replacingOccurrences(of: "10:00", with: "10:55").replacingOccurrences(of: ":20,", with: ":21,") + "\n{"
    try Data(text.utf8).write(to: log)
    let store = CodexUsage(sessions: root)
    let reading = try #require(store.load())
    #expect(reading.windows.map(\.title) == ["5h", "7d"])
    #expect(reading.windows.map(\.percent) == [21, 2])
    #expect(reading.windows.first?.reset == Date(timeIntervalSince1970: 1798291380))
    #expect(store.load() == reading)
}

@Test func claudeStatus() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appendingPathComponent("usage.json")
    let data = Data(#"{"session_id":"private","rate_limits":{"five_hour":{"used_percentage":13.6,"resets_at":1000000000},"seven_day":{"used_percentage":0}}}"#.utf8)
    try Reading.recordClaude(data, at: url)
    try Reading.recordClaude(Data("{}".utf8), at: url)
    let saved = try Data(contentsOf: url)
    let reading = try JSONDecoder().decode(Reading.self, from: saved)
    #expect(reading.windows.map(\.percent) == [13.6, 0])
    #expect(!String(decoding: saved, as: UTF8.self).contains("private"))
}

@Test @MainActor func realConsole() async throws {
    let folder = try fixture()
    defer { try? FileManager.default.removeItem(at: folder) }
    let console = ConsoleProcess()
    var output = ""
    var ended = false
    try console.launch(path: "/bin/sh", args: ["-c", "read value; pwd; stty size; echo reply-$value"],
                       cwd: folder, cols: 81, rows: 24,
                       receive: { output += String(decoding: $0, as: UTF8.self) }, exited: { ended = true })
    console.resize(98, 36)
    console.write(Data("works\n".utf8))
    for _ in 0..<100 where !ended { try await Task.sleep(for: .milliseconds(30)) }
    #expect(ended)
    #expect(output.contains(folder.lastPathComponent))
    #expect(output.contains("36 98"))
    #expect(output.contains("reply-works"))
}

@Test @MainActor func sessionsStayWithProject() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let other = root.deletingLastPathComponent()
    let a = Project(root)
    let b = Project(other)
    a.launch(.codex)
    let first = try #require(a.current)
    a.visit(other)
    a.launch(.claude, in: other)
    let second = try #require(a.current)
    a.launch(.codex)
    #expect(a.current?.folder == root)
    #expect(first.label != a.current?.label)
    #expect(second.folder == other)
    #expect(b.sessions.isEmpty)
    b.launch(.claude)
    a.visit(a.root)
    #expect(a.sessions.count == 3)
    #expect(b.sessions.count == 1)
    #expect(a.sessions[0] === first)
    a.active = second.id
    second.close()
    a.close(second)
    #expect(a.sessions.count == 2)
    #expect(a.current === a.sessions.last)
    #expect(b.current?.folder == other)
}

@Test @MainActor func maximizeRestoresSplitAndKeepsSession() throws {
    let project = Project(FileManager.default.temporaryDirectory)
    project.toggleMaximize()
    #expect(!project.maximized)
    project.launch(.codex)
    let session = try #require(project.current)
    project.height = 231
    project.toggleMaximize()
    #expect(project.maximized)
    project.launch(.claude)
    #expect(project.maximized)
    project.selectSession(session)
    project.toggleMaximize()
    #expect(project.panel == .split)
    #expect(project.height == 231)
    #expect(project.current === session)
    project.togglePanel()
    project.toggleMaximize()
    #expect(project.maximized)
    project.sessions.forEach { $0.close(); project.close($0) }
    #expect(project.panel == .split)
}

@Test func folderPermissionErrors() {
    let blocked = NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))
    #expect(FileAccess.denied(blocked))
    #expect(FileAccess.denied(NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))))
    #expect(FileAccess.denied(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)))
    #expect(!FileAccess.denied(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteFileExistsError)))
    #expect(FileAccess.denied(NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError)))
    #expect(FileAccess.denied(NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError,
                                     userInfo: [NSUnderlyingErrorKey: blocked])))
    #expect(!FileAccess.denied(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT))))
    #expect(!FileAccess.denied(NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError)))
}

private func hasPasteboardService() -> Bool {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.clearContents()
    return board.setString("test", forType: .string) && board.string(forType: .string) == "test"
}

@Test(.enabled(if: hasPasteboardService(), "Requires a macOS pasteboard service"))
@MainActor func clipboardRoundTrip() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("a.txt")
    try Data().write(to: file)
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    FileCopy.write([file], to: board)
    #expect(FileCopy.read(from: board).map(\.path) == [file.path])
}

@Test @MainActor func accessIntroductionAppearsOnlyOnce() {
    let suite = UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    var shown = 0
    FileAccess.introduceAccess(defaults: prefs) { shown += 1 }
    FileAccess.introduceAccess(defaults: UserDefaults(suiteName: suite)!) { shown += 1 }
    #expect(shown == 1)
}

@Test func blockedProjectGroupKeepsOtherGroupsVisible() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let blocked = try Entity.createFolder("Blocked", in: root)
    let other = try Entity.createFolder("Other", in: root)
    _ = try Entity.createFolder("Atlas", in: other)
    let result = Entity.list(root) { url in
        if url.resolvingSymlinksInPath().path == blocked.resolvingSymlinksInPath().path { throw CocoaError(.fileReadNoPermission) }
        return try Entry.list(url, hidden: false)
    }
    #expect(result.denied.map { $0.resolvingSymlinksInPath().path } == [blocked.resolvingSymlinksInPath().path])
    #expect(result.entities.flatMap(\.projects).map(\.lastPathComponent) == ["Atlas"])
    #expect(Entity.list(root.appendingPathComponent("missing")).denied.isEmpty)
}
