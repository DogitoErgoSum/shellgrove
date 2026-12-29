import SwiftUI

struct Browser: View {
    @ObservedObject var project: Project
    let space: Workspace
    @State private var dragging: CGFloat?
    @FocusState private var searching: Bool

    var filtered: [Entry] {
        project.query.isEmpty ? project.entries : project.entries.filter { $0.name.localizedCaseInsensitiveContains(project.query) }
    }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                if !project.maximized {
                    toolbar
                    Divider()
                    files
                    HStack {
                        let count = filtered.count { project.selected.contains($0.url) }
                        Text(count > 0 ? "\(count) of \(filtered.count) selected" : "\(filtered.count) items").monospacedDigit()
                        Spacer()
                        if project.copying > 0 {
                            ProgressView().controlSize(.mini)
                            Text("Copying…")
                        }
                        if project.hidden { Text("Hidden files visible") }
                        Button("Show in Finder") { NSWorkspace.shared.open(project.directory) }
                            .buttonStyle(.link)
                    }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14).frame(height: 26)
                    separator(maximum: geo.size.height - 230)
                }
                SessionBar(project: project)
                if !project.collapsed, let session = project.current {
                    TerminalPane(session: session).id(session.id)
                        .frame(height: project.maximized ? geo.size.height - 42 : min(project.height, geo.size.height - 230))
                }
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    func separator(maximum: CGFloat) -> some View {
        ZStack {
            Rectangle().fill(.quaternary).frame(height: 1)
            if project.current != nil && !project.collapsed {
                Capsule().fill(.tertiary).frame(width: 40, height: 3)
            }
        }
        .frame(height: 7).contentShape(Rectangle())
        .onHover { inside in
            if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
        }
        .gesture(DragGesture(coordinateSpace: .global).onChanged { event in
            if dragging == nil { dragging = min(project.height, maximum) }
            project.height = min(maximum, max(110, (dragging ?? 0) - event.translation.height))
        }.onEnded { _ in dragging = nil })
    }

    var toolbar: some View {
        HStack(spacing: 10) {
            Button(action: project.goBack) { Image(systemName: "chevron.left") }
                .disabled(project.back.isEmpty).help("Back (⌘[)")
            Button(action: project.goForward) { Image(systemName: "chevron.right") }
                .disabled(project.forward.isEmpty).help("Forward (⌘])")
            Button { project.visit(project.directory.deletingLastPathComponent()) } label: { Image(systemName: "arrow.up") }
                .disabled(project.directory.path == "/").help("Enclosing folder (⌘↑)")
            Divider().frame(height: 20)
            Button { project.visit(project.root) } label: {
                Label("Project", systemImage: "arrow.uturn.backward")
                    .font(.callout.weight(.medium)).padding(.horizontal, 8).frame(height: 25)
                    .background(Color.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 6))
            }.foregroundStyle(Color.accentColor).help("Return to \(project.root.path) (⇧⌘H)")
            breadcrumbs
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Filter files", text: $project.query).textFieldStyle(.plain).focused($searching)
                if !project.query.isEmpty {
                    Button { project.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                }
            }.frame(width: 128, height: 26).padding(.horizontal, 8)
                .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 7))
            Button(action: space.newFolder) { Image(systemName: "folder.badge.plus") }
                .help("New folder (⇧⌘N)").accessibilityLabel("New folder")
            Button { trash(chosen) } label: { Image(systemName: "trash") }
                .disabled(chosen.isEmpty).help("Move to Trash (⌘⌫)").accessibilityLabel("Move to Trash")
            Menu {
                Picker("Sort By", selection: Binding(get: { project.order.field },
                                                     set: { project.order = EntryOrder($0) })) {
                    ForEach(EntryOrder.Field.allCases, id: \.self) { Text($0.rawValue) }
                }.pickerStyle(.inline)
                Picker("Order", selection: $project.order.order) {
                    Text("Ascending").tag(SortOrder.forward)
                    Text("Descending").tag(SortOrder.reverse)
                }.pickerStyle(.inline)
            } label: { Image(systemName: "arrow.up.arrow.down") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Sort files")
            Menu {
                Button("Go to Folder…", action: space.goToFolder)
                Button("Paste") { paste() }
                Button("Copy Folder Path") { copyPaths([project.directory]) }
                Button("Open as Project") { space.openProject(project.directory) }
                Divider()
                Toggle("Show Hidden Files", isOn: $project.hidden)
                Button("Refresh", action: project.reload)
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Folder options")
        }.buttonStyle(.plain).padding(.horizontal, 14).frame(height: 48)
    }

    var breadcrumbs: some View {
        let parts = project.directory.pathComponents
        return ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(parts.indices, id: \.self) { i in
                    let path = NSString.path(withComponents: Array(parts.prefix(i + 1)))
                    if i > 0 { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary) }
                    Button { project.visit(URL(fileURLWithPath: path, isDirectory: true)) } label: {
                        if i == 0 { Image(systemName: "internaldrive") }
                        else { Text(parts[i]).fontWeight(i == parts.count - 1 ? .semibold : .regular) }
                    }.help(path)
                }
            }
        }.scrollIndicators(.hidden).defaultScrollAnchor(.trailing).id(project.directory)
    }

    var files: some View {
        let items = filtered
        return Table(items, selection: $project.selected, sortOrder: Binding(
            get: { [project.order] }, set: { if let order = $0.first { project.order = order } })) {
            TableColumn("Name", sortUsing: EntryOrder(.name)) { item in
                HStack(spacing: 8) {
                    if item.folder {
                        Image(systemName: "folder.fill").font(.system(size: 17)).foregroundStyle(.cyan)
                            .frame(width: 22)
                    } else {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                            .resizable().frame(width: 20, height: 20).frame(width: 22)
                    }
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                }.frame(height: 28).help(item.url.path)
            }.width(min: 140, ideal: 400)
            TableColumn("Modified", sortUsing: EntryOrder(.date)) { item in
                Text(item.date?.formatted(date: .abbreviated, time: .shortened) ?? "—")
                    .foregroundStyle(.secondary).lineLimit(1)
            }.width(min: 125, ideal: 175, max: 215)
            TableColumn("Size", sortUsing: EntryOrder(.size)) { item in
                Text(item.size.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? "—")
                    .foregroundStyle(.secondary).lineLimit(1)
            }.width(90)
            TableColumn("Kind", sortUsing: EntryOrder(.kind)) { item in
                Text(item.kind).foregroundStyle(.secondary).lineLimit(1)
            }.width(min: 70, ideal: 120, max: 200)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .onKeyPress(.return) {
            guard !chosen.isEmpty else { return .ignored }
            open(chosen)
            return .handled
        }
        // Edit menu Copy and Paste (⌘C, ⌘V), only while the table has focus.
        .onCopyCommand { chosen.map { NSItemProvider(object: $0.url as NSURL) } }
        .onPasteCommand(of: [.fileURL]) { _ in paste() }
        // Handled by the table, not a menu shortcut, so ⌘⌫ in a terminal never trashes files.
        // The ⌫ key sends U+007F. SwiftUI's `.delete` is U+0008 and never matches it.
        .onKeyPress(keys: ["\u{7F}"]) { press in
            guard press.modifiers.contains(.command), !chosen.isEmpty else { return .ignored }
            trash(chosen)
            return .handled
        }
        .contextMenu(forSelectionType: URL.self) { ids in
            let picked = items.filter { ids.contains($0.url) }
            let url = picked.first?.url ?? project.directory
            if picked.isEmpty {
                Button("New Folder…", action: space.newFolder)
                Button("Paste") { paste() }
                Divider()
            } else {
                Button("Open") { open(picked) }
                Button("Copy") { FileCopy.write(picked.map(\.url)) }
                if picked.count == 1 && picked[0].folder {
                    Button("Paste Into Folder") { paste(into: url) }
                }
            }
            if picked.isEmpty || (picked.count == 1 && picked[0].folder) {
                Button("Open as Project Tab") { space.openProject(url) }
                Divider()
                ForEach(Agent.allCases, id: \.self) { agent in
                    Button { project.launch(agent, in: url) } label: {
                        Label("New \(agent.rawValue) Here", systemImage: agent.icon)
                    }
                }
                Divider()
            }
            let urls = picked.isEmpty ? [url] : picked.map(\.url)
            Button(urls.count == 1 ? "Copy Path" : "Copy Paths") { copyPaths(urls) }
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting(urls) }
            if !picked.isEmpty {
                Divider()
                Button("Move to Trash", role: .destructive) { trash(picked) }
            }
        } primaryAction: { ids in
            open(items.filter { ids.contains($0.url) })
        }
        .overlay {
            if let error = project.problem {
                VStack(spacing: 10) {
                    Text(error.localizedDescription).font(.headline).multilineTextAlignment(.center)
                    if FileAccess.denied(error) {
                        Text("Check folder permissions and ownership, or review access in System Settings.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    HStack {
                        Button("Try Again", action: project.reload)
                        if FileAccess.denied(error) {
                            Button("Files and Folders…") { FileAccess.openFolderSettings() }
                            Button("Full Disk Access…") { FileAccess.reviewAccess() }
                        }
                    }
                }.frame(maxWidth: 470).padding()
            } else if items.isEmpty {
                ContentUnavailableView(project.query.isEmpty ? "Empty folder" : "No matching files",
                                       systemImage: "folder").allowsHitTesting(false)
            }
        }
        .background(Button("Filter") { searching = true }.keyboardShortcut("f").hidden())
    }

    /// The selected rows that the filter still shows. Actions never touch hidden rows.
    var chosen: [Entry] { filtered.filter { project.selected.contains($0.url) } }

    func open(_ items: [Entry]) {
        if items.count == 1, items[0].folder { project.visit(items[0].url) }
        else { items.filter { !$0.folder }.forEach { NSWorkspace.shared.open($0.url) } }
    }

    func trash(_ items: [Entry]) {
        report(project.trash(items.map(\.url)), "move", " to the Trash")
    }

    func report(_ failures: [(url: URL, error: Error)], _ verb: String, _ destination: String) {
        guard let first = failures.first else { return }
        let subject = failures.count == 1 ? "“\(first.url.lastPathComponent)”" : "\(failures.count) items"
        FileAccess.showError("Couldn’t \(verb) \(subject)\(destination)", error: first.error,
                             offerSettings: failures.contains { FileAccess.denied($0.error as NSError) })
    }

    func paste(into folder: URL? = nil) {
        let urls = FileCopy.read()
        guard !urls.isEmpty else { return NSSound.beep() }
        project.paste(urls, into: folder) { report($0, "copy", "") }
    }

    func copyPaths(_ urls: [URL]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
    }
}
