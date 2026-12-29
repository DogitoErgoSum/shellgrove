import SwiftUI

struct SessionBar: View {
    @ObservedObject var project: Project
    var body: some View {
        HStack(spacing: 10) {
            if project.sessions.isEmpty {
                Label("Sessions", systemImage: "rectangle.bottomthird.inset.filled")
                    .fontWeight(.semibold).foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollViewReader { reader in
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) {
                            ForEach(project.sessions) { session in
                                SessionTab(session: session, selected: project.active == session.id) {
                                    project.selectSession(session)
                                    if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount == 2 {
                                        project.toggleMaximize()
                                    }
                                } close: { project.close(session) }
                                .id(session.id)
                            }
                        }
                    }.scrollIndicators(.hidden)
                        .onChange(of: project.active) { _, value in
                            if let value { reader.scrollTo(value) }
                        }
                        .onAppear { if let value = project.active { reader.scrollTo(value) } }
                }
            }
            ForEach([Agent.codex, .claude], id: \.self) { agent in
                Button { project.launch(agent) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: agent.icon).foregroundStyle(agent.tint)
                        Text(agent.rawValue).fontWeight(.medium)
                    }.padding(.horizontal, 8).frame(height: 27)
                        .background(.quaternary.opacity(0.7), in: RoundedRectangle(cornerRadius: 6))
                }.help("New \(agent.rawValue) in \(project.root.path)")
            }
            Menu {
                Section("Project · \(project.name)") {
                    sessionButtons(project.root)
                }
                if project.directory.path != project.root.path {
                    Section("Current folder · \(project.directory.lastPathComponent)") {
                        sessionButtons(project.directory)
                    }
                }
            } label: {
                Image(systemName: "plus").frame(width: 20)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("New session")
            if !project.sessions.isEmpty {
                Divider().frame(height: 18)
                Button(action: project.toggleMaximize) {
                    Label(project.maximized ? "Restore" : "Maximize",
                          systemImage: project.maximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.callout.weight(.medium)).padding(.horizontal, 9).frame(height: 29)
                        .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 6))
                }.help("Maximize or restore session (⇧⌘Return)")
                Button(action: project.togglePanel) {
                    Image(systemName: project.collapsed ? "chevron.up" : "chevron.down").frame(width: 18)
                }.help("Toggle session panel")
            }
        }
        .buttonStyle(.plain).padding(.horizontal, 12).frame(height: 42)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    func sessionButtons(_ url: URL) -> some View {
        ForEach(Agent.allCases, id: \.self) { agent in
            Button("New \(agent.rawValue)") { project.launch(agent, in: url) }
        }
    }
}

struct SessionTab: View {
    @ObservedObject var session: Session
    let selected: Bool
    var select: () -> Void
    var close: () -> Void
    var body: some View {
        HStack(spacing: 5) {
            Button(action: select) {
                HStack(spacing: 6) {
                    Image(systemName: session.ended ? "stop.circle" : session.agent.icon)
                        .foregroundStyle(session.ended ? Color.secondary : session.agent.tint)
                    Text(session.label).fontWeight(selected ? .medium : .regular)
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: 175)
                }.contentShape(Rectangle())
            }.help(session.folder.path + "\nDouble-click to maximize or restore")
            CloseButton(close: close)
        }
        .padding(.leading, 9).padding(.trailing, 5).frame(height: 30)
        .background(selected ? Color(nsColor: .controlBackgroundColor) : .clear, in: RoundedRectangle(cornerRadius: 7))
    }
}
