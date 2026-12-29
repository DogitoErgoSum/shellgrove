import SwiftUI

struct Places: View {
    @ObservedObject var project: Project
    private let home = FileManager.default.homeDirectoryForCurrentUser
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 3) {
                Text("Project").font(.headline).foregroundStyle(.secondary).padding(.leading, 8)
                place(project.name, "folder.fill", project.root)
                Text("Locations").font(.headline).foregroundStyle(.secondary).padding(.leading, 8).padding(.top, 16)
                place("Home", "house", home)
                place("Desktop", "desktopcomputer", home.appendingPathComponent("Desktop"))
                place("Documents", "doc", home.appendingPathComponent("Documents"))
                place("Downloads", "arrow.down.circle", home.appendingPathComponent("Downloads"))
                if FileManager.default.fileExists(atPath: home.appendingPathComponent("repos").path) {
                    place("Repositories", "chevron.left.forwardslash.chevron.right", home.appendingPathComponent("repos"))
                }
                place("Computer", "internaldrive", URL(fileURLWithPath: "/"))
                place("Volumes", "externaldrive", URL(fileURLWithPath: "/Volumes"))
            }.padding(.horizontal, 10).padding(.top, 15)
        }
    }

    func place(_ name: String, _ symbol: String, _ url: URL) -> some View {
        let here = project.directory.path == url.path
        return Button { project.visit(url) } label: {
            HStack(spacing: 9) {
                Image(systemName: symbol).frame(width: 19).foregroundStyle(Color.accentColor)
                Text(name).lineLimit(1).truncationMode(.middle).fontWeight(here ? .medium : .regular)
                Spacer()
            }.padding(.horizontal, 8).frame(height: 30)
                .background(here ? Color.accentColor.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(url.path)
    }
}

final class UsageStore: ObservableObject {
    @Published var codex: Reading?
    @Published var claude: Reading?
    @Published var now = Date()
    private let queue = DispatchQueue(label: "usage", qos: .utility)
    private let source = CodexUsage()

    func refresh() {
        queue.async { [weak self] in
            let codex = self?.source.load()
            let claude = Reading.loadClaude()
            DispatchQueue.main.async {
                self?.now = Date()
                self?.codex = codex
                self?.claude = claude
            }
        }
    }
}

struct UsagePanel: View {
    @StateObject private var store = UsageStore()
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Account usage").font(.headline)
                Spacer()
                Button(action: store.refresh) { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Reload local usage readings")
            }
            meter(.codex, store.codex, "Waiting for a Codex usage reading")
            Divider()
            meter(.claude, store.claude, "Waiting for a Claude response with plan limits")
        }
        .padding(14).background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
        .padding(10)
        .task {
            while !Task.isCancelled {
                store.refresh()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    @ViewBuilder func meter(_ agent: Agent, _ reading: Reading?, _ waiting: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: agent.icon).foregroundStyle(agent.tint)
                Text(agent.rawValue).fontWeight(.medium)
                Spacer()
                if let time = reading?.time {
                    Text("\(Text(time, style: .relative)) ago").font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(1).help("Recorded \(time.formatted())")
                }
            }
            if let reading {
                ForEach(reading.windows) { item in
                    let expired = item.reset.map { $0 <= store.now } ?? false
                    VStack(spacing: 3) {
                        HStack(spacing: 4) {
                            Text(item.title)
                            Spacer()
                            Text(expired ? "Awaiting update" : "\(item.percent.formatted(.number.precision(.fractionLength(0...1))))% used")
                                .monospacedDigit()
                        }.font(.caption)
                        if !expired {
                            ProgressView(value: min(item.percent, 100), total: 100)
                                .tint(item.percent >= 90 ? .red : agent.tint)
                        }
                        if let reset = item.reset, !expired {
                            Text("Resets \(reset.formatted(.dateTime.weekday().hour().minute()))")
                                .font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            } else {
                Text(waiting).foregroundStyle(.secondary).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct ProjectSidebar: View {
    @ObservedObject var project: Project
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Places(project: project)
                Spacer(minLength: 8)
                UsagePanel()
            }.frame(width: 210).background(.regularMaterial)
            Divider()
        }
        .frame(width: project.maximized ? 0 : nil)
        .clipped().allowsHitTesting(!project.maximized).accessibilityHidden(project.maximized)
    }
}
