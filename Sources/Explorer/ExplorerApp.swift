import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let workspace = Workspace()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async { FileAccess.introduceAccess(present: FileAccess.reviewAccess) }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.isFileURL && url.hasDirectoryPath { workspace.openProject(url) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Project.copiesInFlight > 0 {
            let alert = NSAlert()
            alert.messageText = "Quit while files are still copying?"
            alert.informativeText = "Unfinished copies will be incomplete."
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Quit")
            guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        }
        let projects = workspace.projects
        guard confirmStop(projects.reduce(0) { $0 + $1.running }) else { return .terminateCancel }
        projects.flatMap(\.sessions).forEach { $0.close() }
        return .terminateNow
    }
}

@main
struct EntryPoint {
    static func main() {
        if CommandLine.arguments.dropFirst().first == "--claude-status" {
            try? Reading.recordClaude(FileHandle.standardInput.readDataToEndOfFile())
            return
        }
        ExplorerApp.main()
    }
}

struct ExplorerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        Window("Shellgrove", id: "explorer") {
            RootView(space: delegate.workspace)
                .frame(minWidth: 880, minHeight: 610)
        }
        .defaultSize(width: 1160, height: 780)
        .windowStyle(.hiddenTitleBar)
        .commands { ExplorerCommands(space: delegate.workspace) }
    }
}

struct ExplorerCommands: Commands {
    @ObservedObject var space: Workspace
    var body: some Commands {
        CommandGroup(after: .appSettings) {
            Button("Files and Folders…") { FileAccess.openFolderSettings() }
            Button("Full Disk Access…") { FileAccess.reviewAccess() }
        }
        CommandGroup(replacing: .newItem) {
            Button("Open Project…", action: space.choose).keyboardShortcut("o")
            Button("New Project Tab…", action: space.choose).keyboardShortcut("t")
            Button("New Project…", action: space.newProject).disabled(space.currentEntity == nil)
            Button("New Entity…", action: space.newEntity)
            Button("New Folder…", action: space.newFolder)
                .keyboardShortcut("n", modifiers: [.command, .shift]).disabled(space.current == nil)
            Button("Close Project Tab") {
                if let p = space.current { space.close(p) }
            }.keyboardShortcut("w", modifiers: [.command, .shift]).disabled(space.current == nil)
        }
        CommandMenu("Navigate") {
            Button("Back") { space.current?.goBack() }.keyboardShortcut("[")
            Button("Forward") { space.current?.goForward() }.keyboardShortcut("]")
            Button("Enclosing Folder") {
                if let p = space.current { p.visit(p.directory.deletingLastPathComponent()) }
            }.keyboardShortcut(.upArrow)
            Button("Return to Project") {
                if let p = space.current { p.visit(p.root) }
            }.keyboardShortcut("h", modifiers: [.command, .shift])
            Button("Go to Folder…", action: space.goToFolder).keyboardShortcut("g", modifiers: [.command, .shift])
            Button("Show or Hide Hidden Files") { space.current?.hidden.toggle() }
                .keyboardShortcut(".", modifiers: [.command, .shift])
            Button("Refresh") { space.current?.reload() }.keyboardShortcut("r")
            Divider()
            Button("Next Project") { space.cycle(1) }.keyboardShortcut(.tab, modifiers: .control)
            Button("Previous Project") { space.cycle(-1) }.keyboardShortcut(.tab, modifiers: [.control, .shift])
        }
        CommandMenu("Entity") {
            Button("All Projects", action: space.showOverview).keyboardShortcut("0")
            Divider()
            ForEach(Array(space.entities.prefix(9).enumerated()), id: \.element.id) { index, item in
                Button(item.name) { space.selectEntity(item.name) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
        }
        CommandMenu("Session") {
            ForEach(Agent.allCases, id: \.self) { agent in
                Button("New \(agent.rawValue) at Project Root") { space.current?.launch(agent) }
                    .disabled(space.current == nil)
            }
            Divider()
            Button("Maximize or Restore Session") { space.current?.toggleMaximize() }
                .keyboardShortcut(.return, modifiers: [.command, .shift])
            Button("Toggle Session Panel") { space.current?.togglePanel() }.keyboardShortcut("`")
        }
    }
}

struct RootView: View {
    @ObservedObject var space: Workspace
    var body: some View {
        VStack(spacing: 0) {
            projectBar
            Divider()
            HStack(spacing: 0) {
                if let p = space.current {
                    ProjectSidebar(project: p)
                    Browser(project: p, space: space).id(p.id)
                } else {
                    VStack(spacing: 0) {
                        Recent(space: space)
                        Spacer(minLength: 8)
                        UsagePanel()
                    }.frame(width: 210).background(.regularMaterial)
                    Divider()
                    VStack(spacing: 0) {
                        if let blocked = space.deniedFolders.first {
                            HStack {
                                Label("Can’t list “\(blocked.lastPathComponent)”", systemImage: "lock")
                                    .lineLimit(1).help(blocked.path)
                                Spacer()
                                Button("Retry", action: space.refreshEntities)
                                Button("Files and Folders…") { FileAccess.openFolderSettings() }
                                Button("Full Disk Access…") { FileAccess.reviewAccess() }
                            }.padding()
                        }
                        if space.entities.isEmpty { welcome } else { Overview(space: space) }
                    }
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea(.container, edges: .top)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            space.refreshEntities()
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.hasDirectoryPath else { return }
                    DispatchQueue.main.async { space.openProject(url) }
                }
            }
            return true
        }
    }

    var projectBar: some View {
        HStack(spacing: 10) {
            Button(action: space.showOverview) {
                Image(systemName: "list.bullet").frame(width: 30, height: 30)
                    .background(space.selected == nil ? Color(nsColor: .controlBackgroundColor) : .clear,
                                in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
            }.help("All projects (⌘0)").accessibilityLabel("All projects")
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(Array(space.groups.enumerated()), id: \.element) { index, name in
                            if index > 0 { Divider().frame(height: 20).padding(.horizontal, 5) }
                            if let entity = space.entities.first(where: { $0.name == name }) {
                                EntityMenu(space: space, entity: entity)
                            } else {
                                EntityLabel(name: name ?? "Other folders", current: space.entity == name)
                            }
                            ForEach(space.tabs(in: name)) { tab($0) }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .onChange(of: space.selected) { _, value in
                    if let value { reader.scrollTo(value) }
                }
            }
            Button(action: space.choose) {
                Label("Open Project", systemImage: "folder.badge.plus")
                    .fontWeight(.medium).padding(.horizontal, 10).frame(height: 29)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
            }.help("Open project (⌘O)")
            WindowSizeButton()
        }.buttonStyle(.plain).padding(.leading, 87).padding(.trailing, 14).frame(height: 48)
    }

    func tab(_ project: Project) -> some View {
        let selected = space.selected == project.id
        return HStack(spacing: 8) {
            Button { space.select(project) } label: {
                HStack {
                    Image(systemName: selected ? "folder.fill" : "folder")
                        .foregroundStyle(selected ? Color.accentColor : .secondary)
                    Text(project.name).fontWeight(selected ? .semibold : .regular)
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: 165)
                }.contentShape(Rectangle())
            }.help(project.root.path)
            CloseButton { space.close(project) }
        }
        .padding(.leading, 12).padding(.trailing, 7).frame(height: 32)
        .background(selected ? Color(nsColor: .controlBackgroundColor) : .clear,
                    in: RoundedRectangle(cornerRadius: 8))
        .id(project.id)
    }

    var welcome: some View {
        VStack(spacing: 16) {
            Image(systemName: "folder.fill.badge.plus")
                .font(.system(size: 66)).symbolRenderingMode(.hierarchical).foregroundStyle(Color.accentColor)
            Text("Open a project folder").font(.system(size: 26, weight: .semibold))
            Text("Each project gets its own files and session tabs.")
                .font(.title3).foregroundStyle(.secondary)
            Button("Choose Folder…", action: space.choose)
                .buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 6)
            Text("Or drop a folder here").foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(nsColor: .textBackgroundColor))
    }
}

struct CloseButton: View {
    var close: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: close) {
            Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary).frame(width: 18, height: 18)
                .background(hovered ? Color.secondary.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 4))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovered = $0 }.accessibilityLabel("Close tab")
    }
}

struct Recent: View {
    @ObservedObject var space: Workspace
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recent projects").font(.headline).foregroundStyle(.secondary)
            if space.recent.isEmpty { Text("No recent folders").foregroundStyle(.tertiary) }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(space.recent, id: \.self) { url in
                        Button { space.openProject(url) } label: {
                            Label(url.lastPathComponent, systemImage: "folder").lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(url.path)
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
    }
}
