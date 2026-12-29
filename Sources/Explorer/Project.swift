import SwiftUI

struct Entry: Identifiable {
    let url: URL
    let folder: Bool
    let date: Date?
    let size: Int?
    let kind: String
    var id: URL { url }
    var name: String { url.lastPathComponent }

    static func list(_ folder: URL, hidden: Bool, order: EntryOrder = EntryOrder()) throws -> [Entry] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .contentModificationDateKey, .fileSizeKey,
                                         .isSymbolicLinkKey]
        let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
                                                               options: hidden ? [] : [.skipsHiddenFiles])
        return urls.map { url in
            let values = try? url.resourceValues(forKeys: keys)
            var directory = values?.isDirectory == true
            if values?.isSymbolicLink == true {
                var isDir: ObjCBool = false
                directory = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
            }
            // Launch Services can fail to supply a localized kind. Keep the filesystem
            // metadata independent so that folders remain navigable in that case.
            let kind = try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey]).localizedTypeDescription
            let fallback = directory ? "Folder" : url.pathExtension.isEmpty ? "File" : "\(url.pathExtension.uppercased()) file"
            return Entry(url: url, folder: directory && values?.isPackage != true,
                         date: values?.contentModificationDate, size: directory ? nil : values?.fileSize,
                         kind: kind ?? fallback)
        }.sorted(using: order)
    }
}

/// Folders always come first. Ties fall back to the name, A to Z.
struct EntryOrder: SortComparator, Hashable {
    enum Field: String, CaseIterable {
        case name = "Name", date = "Date Modified", size = "Size", kind = "Kind"
        /// Newest and largest first are the useful starting points.
        var initial: SortOrder { self == .date || self == .size ? .reverse : .forward }
    }
    var field: Field
    var order: SortOrder

    init(_ field: Field = .name, _ order: SortOrder? = nil) {
        self.field = field
        self.order = order ?? field.initial
    }

    func compare(_ a: Entry, _ b: Entry) -> ComparisonResult {
        if a.folder != b.folder { return a.folder ? .orderedAscending : .orderedDescending }
        let byName = a.name.localizedStandardCompare(b.name)
        let result: ComparisonResult = switch field {
        case .name: byName
        case .date: Self.compare(a.date ?? .distantPast, b.date ?? .distantPast)
        case .size: Self.compare(a.size ?? -1, b.size ?? -1)
        case .kind: a.kind.localizedStandardCompare(b.kind)
        }
        if result == .orderedSame { return byName }
        guard order == .reverse else { return result }
        return result == .orderedAscending ? .orderedDescending : .orderedAscending
    }

    private static func compare<T: Comparable>(_ a: T, _ b: T) -> ComparisonResult {
        a == b ? .orderedSame : a < b ? .orderedAscending : .orderedDescending
    }
}

final class Project: ObservableObject, Identifiable {
    let id = UUID()
    let root: URL
    @Published private(set) var directory: URL
    @Published private(set) var back: [URL] = []
    @Published private(set) var forward: [URL] = []
    @Published var entries: [Entry] = []
    @Published private(set) var problem: NSError?
    @Published var query = ""
    @Published var hidden = false { didSet { reload() } }
    @Published var order = EntryOrder() { didSet { if order != oldValue { reload() } } }
    @Published var selected: Set<URL> = []
    @Published private(set) var sessions: [Session] = []
    @Published var active: UUID?
    enum Panel { case split, collapsed, maximized }
    @Published private(set) var panel = Panel.split
    var maximized: Bool { panel == .maximized }
    var collapsed: Bool { panel == .collapsed }

    func toggleMaximize() {
        guard current != nil else { return }
        panel = maximized ? .split : .maximized
    }

    func togglePanel() {
        guard current != nil else { return }
        panel = collapsed ? .split : .collapsed
    }

    func selectSession(_ session: Session) {
        active = session.id
        if collapsed { panel = .split }
    }

    @Published var height: CGFloat = 298
    private var watch: DispatchSourceFileSystemObject?
    private var loadID = UUID()
    private var reveal: Set<String> = []
    @Published private(set) var copying = 0
    /// Copies still running in any tab, including closed ones. Main thread only.
    private(set) static var copiesInFlight = 0
    /// Serial, so two pastes never pick the same free name.
    private static let copyQueue = DispatchQueue(label: "copy", qos: .userInitiated)

    init(_ url: URL) {
        root = url.standardizedFileURL
        directory = root
        reload()
    }

    var name: String { root.lastPathComponent }
    var current: Session? { sessions.first { $0.id == active } }
    var running: Int { sessions.filter { !$0.ended }.count }

    func visit(_ url: URL) {
        let target = url.standardizedFileURL
        guard target.path != directory.path else { return }
        back.append(directory)
        forward.removeAll()
        display(target)
    }

    func goBack() {
        guard let url = back.popLast() else { return }
        forward.append(directory)
        display(url)
    }

    func goForward() {
        guard let url = forward.popLast() else { return }
        back.append(directory)
        display(url)
    }

    private func display(_ url: URL) {
        directory = url
        query = ""
        entries = []
        selected = []
        reveal = []
        problem = nil
        watch?.cancel()
        watch = nil
        reload()
    }

    private func observe() {
        guard watch == nil else { return }
        let fd = open(directory.path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib], queue: .main)
        source.setEventHandler { [weak self] in self?.reload() }
        source.setCancelHandler { Darwin.close(fd) }
        watch = source
        source.resume()
    }

    deinit { watch?.cancel() }

    func reload() {
        let token = UUID()
        loadID = token
        DispatchQueue.global(qos: .userInitiated).async { [directory, hidden, order, weak self] in
            let result = Result { try Entry.list(directory, hidden: hidden, order: order) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.loadID == token else { return }
                switch result {
                case let .success(items):
                    self.entries = items
                    self.selected.formIntersection(items.map(\.url))
                    let found = items.filter { self.reveal.contains($0.name) }
                    if !found.isEmpty {
                        self.selected = Set(found.map(\.url))
                        self.reveal = []
                    }
                    self.problem = nil
                    self.observe()
                case let .failure(error):
                    self.watch?.cancel()
                    self.watch = nil
                    self.entries = []
                    self.problem = error as NSError
                }
            }
        }
    }

    /// Creates a folder in the current directory, then reveals and selects it.
    func createFolder(_ name: String) throws {
        guard !name.isEmpty, !name.contains("/") else {
            throw CocoaError(.fileWriteInvalidFileName, userInfo: [
                NSLocalizedDescriptionKey: name.isEmpty ? "Enter a folder name." : "A folder name can’t contain “/”."])
        }
        try FileManager.default.createDirectory(at: directory.appendingPathComponent(name, isDirectory: true),
                                                withIntermediateDirectories: false)
        query = ""
        reveal = [name]
        if name.hasPrefix("."), !hidden { hidden = true } else { reload() }
    }

    /// Continues past failures and returns them, so one locked file doesn't block the rest.
    func trash(_ urls: [URL], using move: (URL) throws -> Void = {
        try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
    }) -> [(url: URL, error: Error)] {
        var failures: [(url: URL, error: Error)] = []
        for url in urls {
            do { try move(url) } catch { failures.append((url, error)) }
        }
        reload()
        return failures
    }

    /// Copies files into a folder (the current one by default) in the background, then selects the copies.
    func paste(_ urls: [URL], into folder: URL? = nil, done: @escaping ([FileCopy.Failure]) -> Void = { _ in }) {
        let folder = folder ?? directory
        copying += 1
        Self.copiesInFlight += 1
        Self.copyQueue.async {
            let result = FileCopy.copy(urls, into: folder)
            DispatchQueue.main.async {
                self.copying -= 1
                Self.copiesInFlight -= 1
                if folder.path == self.directory.path, !result.copied.isEmpty {
                    self.query = ""
                    self.reveal = Set(result.copied.map(\.lastPathComponent))
                }
                self.reload()
                done(result.failures)
            }
        }
    }

    func launch(_ agent: Agent, in url: URL? = nil) {
        let folder = url ?? root
        let base = agent.rawValue + " · " + folder.lastPathComponent
        var title = base
        var number = 1
        while sessions.contains(where: { $0.label == title }) {
            number += 1
            title = base + " \(number)"
        }
        let session = Session(agent: agent, folder: folder, label: title)
        sessions.append(session)
        selectSession(session)
    }

    func close(_ session: Session) {
        guard let i = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        guard session.ended || confirmStop(1) else { return }
        session.close()
        sessions.remove(at: i)
        if sessions.isEmpty { panel = .split }
        if active == session.id {
            active = sessions.isEmpty ? nil : sessions[min(i, sessions.count - 1)].id
        }
    }
}

func confirmStop(_ count: Int) -> Bool {
    guard count > 0 else { return true }
    let alert = NSAlert()
    alert.messageText = count == 1 ? "Stop the running session?" : "Stop \(count) running sessions?"
    alert.informativeText = "Closing will interrupt any work in progress."
    alert.addButton(withTitle: "Cancel")
    alert.addButton(withTitle: "Stop and Close")
    return alert.runModal() == .alertSecondButtonReturn
}

final class Workspace: ObservableObject {
    @Published var projects: [Project] = []
    @Published private(set) var selected: UUID?
    @Published var recent: [URL]
    @Published private(set) var entities: [Entity] = []
    @Published private(set) var deniedFolders: [URL] = []
    /// Name of the entity last worked in. Nil stands for projects opened from outside the entities folder.
    @Published private(set) var entity: String?
    /// The tab to return to in each entity.
    private var last: [String?: UUID] = [:]
    private let defaults: UserDefaults
    let entitiesFolder: URL
    var current: Project? { projects.first { $0.id == selected } }
    var currentEntity: Entity? { entities.first { $0.name == entity } }
    /// Every open tab, in the order the tab bar shows them.
    var tabs: [Project] { groups.flatMap { tabs(in: $0) } }
    /// Entities in the tab bar, including those without open tabs. Nil comes last and holds outside folders.
    var groups: [String?] {
        var names: [String?] = entities.map(\.name)
        var outside = false
        for project in projects {
            // An entity folder that was removed or renamed keeps its open tabs reachable.
            if let name = entityName(of: project.root) {
                if !names.contains(name) { names.append(name) }
            } else { outside = true }
        }
        return outside ? names + [nil] : names
    }
    func isOpen(_ url: URL) -> Bool {
        let path = Self.resolve(url).path
        return projects.contains { $0.root.path == path }
    }
    func tabs(in entity: String?) -> [Project] { projects.filter { entityName(of: $0.root) == entity } }

    init(defaults: UserDefaults = .standard, entitiesFolder: URL = Entity.defaultFolder) {
        self.defaults = defaults
        self.entitiesFolder = Self.resolve(entitiesFolder)
        recent = []
        // Folders that moved and left a symlink behind resolve to their new home.
        for path in defaults.stringArray(forKey: "recentProjects") ?? [] {
            let url = Self.resolve(URL(fileURLWithPath: path, isDirectory: true))
            if !recent.contains(where: { $0.path == url.path }) { recent.append(url) }
        }
        refreshEntities()
        let saved = defaults.string(forKey: "entity")
        entity = entities.first { $0.name == saved }?.name ?? entities.first?.name
    }

    private static func resolve(_ url: URL) -> URL { url.resolvingSymlinksInPath().standardizedFileURL }

    func refreshEntities() {
        let found = Entity.list(entitiesFolder)
        if found.entities != entities { entities = found.entities }
        if found.denied != deniedFolders { deniedFolders = found.denied }
    }

    func entityName(of url: URL) -> String? {
        let base = entitiesFolder.pathComponents
        let parts = url.pathComponents
        return parts.count > base.count && parts.starts(with: base) ? parts[base.count] : nil
    }

    func selectEntity(_ name: String?) {
        refreshEntities()
        entity = name
        if let name { defaults.set(name, forKey: "entity") }
        let open = tabs(in: name)
        selected = (open.first { $0.id == last[name] } ?? open.first)?.id
    }

    /// Shows the list of all projects. Tabs and sessions stay open.
    func showOverview() {
        refreshEntities()
        selected = nil
    }

    func select(_ project: Project) {
        last[entityName(of: project.root)] = project.id
        selectEntity(entityName(of: project.root))
    }

    @discardableResult func createEntity(_ name: String) throws -> URL {
        let url = try Entity.createFolder(name, in: entitiesFolder)
        selectEntity(name)
        return url
    }

    func createProject(_ name: String, in entity: Entity) throws {
        openProject(try Entity.createFolder(name, in: entity.url))
    }

    @MainActor func newEntity() {
        askName("New Entity", "Projects are grouped by entity. Each entity is a folder in “\(entitiesFolder.path)”.", "") {
            try createEntity($0)
        }
    }

    @MainActor func newProject() {
        if let entity = currentEntity { newProject(in: entity) }
    }

    @MainActor func newProject(in entity: Entity) {
        askName("New Project", "Create a project folder in “\(entity.name)”.", "") { try createProject($0, in: entity) }
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Open Project"
        panel.directoryURL = currentEntity?.url ?? current?.directory ?? FileManager.default.homeDirectoryForCurrentUser
        if panel.runModal() == .OK { panel.urls.forEach(openProject) }
    }

    func openProject(_ url: URL) {
        let root = Self.resolve(url)
        if let match = projects.first(where: { $0.root.path == root.path }) {
            select(match)
        } else {
            let item = Project(root)
            projects.append(item)
            select(item)
        }
        recent.removeAll { $0.path == root.path }
        recent.insert(root, at: 0)
        recent = Array(recent.prefix(8))
        defaults.set(recent.map(\.path), forKey: "recentProjects")
    }

    func close(_ project: Project) {
        let group = entityName(of: project.root)
        let position = tabs.firstIndex { $0.id == project.id } ?? 0
        guard let i = tabs(in: group).firstIndex(where: { $0.id == project.id }), confirmStop(project.running) else { return }
        project.sessions.forEach { $0.close() }
        projects.removeAll { $0.id == project.id }
        guard selected == project.id else { return }
        let rest = tabs(in: group)
        if !rest.isEmpty {
            select(rest[min(i, rest.count - 1)])
        } else if !tabs.isEmpty {
            select(tabs[min(position, tabs.count - 1)])
        } else {
            // The group for outside folders disappears with its last tab.
            selectEntity(group ?? entities.first?.name)
        }
    }

    func cycle(_ offset: Int) {
        let open = tabs
        guard let index = open.firstIndex(where: { $0.id == selected }) else {
            if let first = open.first { select(first) }
            return
        }
        select(open[(index + offset + open.count) % open.count])
    }

    @MainActor func newFolder() {
        guard let project = current else { return }
        var name = "untitled folder"
        var number = 1
        while FileManager.default.fileExists(atPath: project.directory.appendingPathComponent(name).path) {
            number += 1
            name = "untitled folder \(number)"
        }
        askName("New Folder", "Create a folder in “\(project.directory.lastPathComponent)”.", name) {
            try project.createFolder($0)
        }
    }

    /// Asks again with the reason when the name can't be used.
    @MainActor private func askName(_ title: String, _ detail: String, _ suggestion: String, create: (String) throws -> Void) {
        var name = suggestion
        var message = detail
        while true {
            let prompt = NSAlert()
            prompt.messageText = title
            prompt.informativeText = message
            let field = NSTextField(string: name)
            field.frame.size = NSSize(width: 280, height: 24)
            prompt.accessoryView = field
            prompt.window.initialFirstResponder = field
            prompt.addButton(withTitle: "Create")
            prompt.addButton(withTitle: "Cancel")
            guard prompt.runModal() == .alertFirstButtonReturn else { return }
            name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            do { return try create(name) } catch {
                if FileAccess.denied(error as NSError) {
                    FileAccess.showError("Couldn’t create “\(name)”", error: error)
                    return
                }
                message = error.localizedDescription
            }
        }
    }

    @MainActor func goToFolder() {
        guard let project = current else { return }
        let prompt = NSAlert()
        prompt.messageText = "Go to Folder"
        let field = NSTextField(string: project.directory.path)
        field.frame.size = NSSize(width: 420, height: 24)
        prompt.accessoryView = field
        prompt.window.initialFirstResponder = field
        prompt.addButton(withTitle: "Go")
        prompt.addButton(withTitle: "Cancel")
        guard prompt.runModal() == .alertFirstButtonReturn else { return }
        let path = (field.stringValue as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: path, isDirectory: true, relativeTo: project.directory).absoluteURL
        do {
            guard try url.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
                return NSSound.beep()
            }
            project.visit(url)
        } catch { FileAccess.showError("Couldn’t open folder", error: error) }
    }
}
