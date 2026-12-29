import SwiftUI

/// A group of projects, such as an organisation or personal work. Each one is a folder whose subfolders are projects.
struct Entity: Identifiable, Equatable {
    let url: URL
    let projects: [URL]
    var name: String { url.lastPathComponent }
    var id: String { name }

    static let defaultFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("file_explorer_repos/entities", isDirectory: true)

    static func list(_ folder: URL, read: (URL) throws -> [Entry] = { try Entry.list($0, hidden: false) })
        -> (entities: [Entity], denied: [URL]) {
        var denied: [URL] = []
        func folders(_ url: URL) -> [URL] {
            do { return try read(url).filter(\.folder).map(\.url) }
            catch {
                if FileAccess.denied(error as NSError) { denied.append(url) }
                return []
            }
        }
        let entities = folders(folder).map { Entity(url: $0, projects: folders($0)) }
        return (entities, denied)
    }

    static func createFolder(_ name: String, in parent: URL) throws -> URL {
        guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else {
            throw CocoaError(.fileWriteInvalidFileName, userInfo: [
                NSLocalizedDescriptionKey: name.isEmpty ? "Enter a name." : "A name can’t contain “/” or start with a dot."])
        }
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let url = parent.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }
}

/// Heads an entity's tabs and lists its projects.
struct EntityMenu: View {
    @ObservedObject var space: Workspace
    let entity: Entity
    var body: some View {
        Menu {
            Section("Projects") {
                ForEach(entity.projects, id: \.self) { url in
                    Toggle(url.lastPathComponent,
                           isOn: Binding(get: { space.isOpen(url) }, set: { _ in space.openProject(url) }))
                }
            }
            Divider()
            Button("New Project…") { space.newProject(in: entity) }
        } label: {
            EntityLabel(name: entity.name, current: space.entity == entity.name, menu: true)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Projects in \(entity.name)").accessibilityLabel("\(entity.name) projects")
    }
}

struct EntityLabel: View {
    let name: String
    let current: Bool
    var menu = false
    var body: some View {
        HStack(spacing: 5) {
            Text(name).fontWeight(.semibold).lineLimit(1)
                .foregroundStyle(current ? Color.accentColor : .secondary)
            if menu {
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 9).frame(height: 26)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
    }
}

/// Every entity with its projects. Shown when no tab is selected.
struct Overview: View {
    @ObservedObject var space: Workspace
    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    ForEach(space.entities) { entity in section(entity).id(entity.id) }
                    Button("New Entity…", action: space.newEntity)
                }
                .padding(24).frame(maxWidth: .infinity, alignment: .leading)
            }
            .onAppear { reveal(reader) }
            .onChange(of: space.entity) { reveal(reader) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func reveal(_ reader: ScrollViewProxy) {
        if let entity = space.entity { reader.scrollTo(entity, anchor: .top) }
    }

    private func section(_ entity: Entity) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(entity.name).font(.title2.weight(.semibold))
                Text("\(entity.projects.count)").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button("New Project…") { space.newProject(in: entity) }
            }.padding(.bottom, 8)
            Divider()
            if entity.projects.isEmpty && !space.deniedFolders.contains(entity.url) {
                Text("No projects yet").foregroundStyle(.secondary).padding(.vertical, 10)
            }
            ForEach(entity.projects, id: \.self) { url in
                ProjectRow(name: url.lastPathComponent, open: space.isOpen(url)) { space.openProject(url) }
                    .help(url.path)
            }
        }
    }
}

private struct ProjectRow: View {
    let name: String
    let open: Bool
    let action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: open ? "folder.fill" : "folder").frame(width: 19).foregroundStyle(Color.accentColor)
                Text(name).lineLimit(1).truncationMode(.middle)
                Spacer()
                if open { Text("Open").font(.caption).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 8).frame(height: 30)
            .background(hovered ? Color.secondary.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovered = $0 }
    }
}
