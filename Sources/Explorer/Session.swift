import SwiftUI
import WebKit
import Console

enum Agent: String, CaseIterable {
    case codex = "Codex", claude = "Claude", terminal = "Terminal"

    var icon: String {
        switch self {
        case .codex: return "chevron.left.forwardslash.chevron.right"
        case .claude: return "sun.max.fill"
        case .terminal: return "terminal"
        }
    }

    var tint: Color {
        switch self {
        case .codex: return .blue
        case .claude: return .orange
        case .terminal: return .secondary
        }
    }

    static var searchPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin",
                ProcessInfo.processInfo.environment["PATH"] ?? "", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
            .filter { !$0.isEmpty }.joined(separator: ":")
    }

    var executable: String? {
        if self == .terminal { return ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh" }
        return Self.searchPath.split(separator: ":").filter { $0.hasPrefix("/") }
            .map { "\($0)/\(rawValue.lowercased())" }.first(where: FileManager.default.isExecutableFile)
    }

    var arguments: [String] {
        switch self {
        case .codex: return []
        case .terminal: return ["-l"]
        case .claude:
            let path = Bundle.main.executableURL!.path.replacingOccurrences(of: "'", with: "'\\''")
            let settings = ["statusLine": ["type": "command", "command": "'\(path)' --claude-status"]]
            guard let data = try? JSONEncoder().encode(settings) else { return [] }
            return ["--settings", String(decoding: data, as: UTF8.self)]
        }
    }
}

final class ConsoleProcess {
    private let input = DispatchQueue(label: "console.input")
    private var reader: DispatchSourceRead?
    private var child: pid_t = -1
    private var master: Int32 = -1

    func launch(path: String, args: [String], cwd: URL, cols: Int32, rows: Int32,
                receive: @escaping (Data) -> Void, exited: @escaping () -> Void) throws {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = Agent.searchPath
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["PWD"] = cwd.path
        if env["LANG"] == nil { env["LANG"] = "en_US.UTF-8" }
        let argv = ([path] + args).map { strdup($0) } + [nil]
        let envp = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (argv + envp).forEach { free($0) } }
        let fd = start_console(path, cwd.path, argv, envp, cols, rows, &child)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        master = fd
        let pid = child
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in
            guard let self, self.master == fd else { return }
            var buf = [UInt8](repeating: 0, count: 32768)
            let n = Darwin.read(fd, &buf, buf.count)
            if n > 0 {
                receive(Data(buf.prefix(n)))
            } else if n == 0 || (errno != EINTR && errno != EAGAIN) {
                self.finish()
                exited()
            }
        }
        source.setCancelHandler { Darwin.close(fd) }
        reader = source
        source.resume()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            while waitpid(pid, nil, 0) < 0 && errno == EINTR {}
            DispatchQueue.main.async { [weak self] in
                guard let self, self.child == pid else { return }
                self.child = -1
                // The PTY may stay open in a background descendant.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self, self.master == fd else { return }
                    self.finish()
                    exited()
                }
            }
        }
    }

    func resize(_ cols: Int32, _ rows: Int32) {
        if master >= 0 { resize_console(master, cols, rows) }
    }

    func write(_ data: Data) {
        guard master >= 0 else { return }
        let fd = fcntl(master, F_DUPFD_CLOEXEC, 0)
        guard fd >= 0 else { return }
        input.async {
            defer { Darwin.close(fd) }
            data.withUnsafeBytes { bytes in
                guard let address = bytes.baseAddress else { return }
                var offset = 0
                while offset < bytes.count {
                    let n = Darwin.write(fd, address.advanced(by: offset), bytes.count - offset)
                    if n < 0 && errno == EINTR { continue }
                    guard n > 0 else { break }
                    offset += n
                }
            }
        }
    }

    func finish() {
        reader?.cancel()
        reader = nil
        master = -1
        if child > 0 { kill(-child, SIGHUP) }
        child = -1
    }

    deinit { finish() }
}

private final class TerminalWebView: WKWebView {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            switch event.charactersIgnoringModifiers {
            case "c": evaluateJavaScript("copyTerminal()"); return true
            case "v":
                if let text = NSPasteboard.general.string(forType: .string) {
                    callAsyncJavaScript("pasteTerminal(text)", arguments: ["text": text], in: nil, in: .page) { _ in }
                }
                return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

private final class Bridge: NSObject, WKScriptMessageHandler {
    weak var session: Session?
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let value = message.body as? [String:Any] else { return }
        session?.handle(value)
    }
}

final class Session: ObservableObject, Identifiable {
    let id = UUID()
    let agent: Agent
    let folder: URL
    let label: String
    private(set) lazy var web = makeWebView()
    @Published private(set) var ended = false
    private let process = ConsoleProcess()
    private var started = false

    init(agent: Agent, folder: URL, label: String) {
        self.agent = agent
        self.folder = folder
        self.label = label
    }

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        let bridge = Bridge()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(bridge, name: "consoleBridge")
        let web = TerminalWebView(frame: .zero, configuration: configuration)
        web.underPageBackgroundColor = NSColor(red: 0.08, green: 0.1, blue: 0.13, alpha: 1)
        bridge.session = self
        let base = Bundle.main.resourceURL!.appendingPathComponent("Terminal")
        web.loadFileURL(base.appendingPathComponent("index.html"), allowingReadAccessTo: base)
        return web
    }

    func close() {
        ended = true
        process.finish()
        if started { web.stopLoading() }
    }

    private func render(_ data: Data) {
        web.evaluateJavaScript("renderBytes('\(data.base64EncodedString())')")
    }

    private func done(_ message: String) {
        ended = true
        render(Data("\r\n\u{1B}[90m\(message)\u{1B}[0m\r\n".utf8))
    }

    fileprivate func handle(_ value: [String:Any]) {
        if let text = value["copy"] as? String, !text.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        guard !ended else { return }
        if let text = value["input"] as? String { process.write(Data(text.utf8)) }
        if let encoded = value["bytes"] as? String, let data = Data(base64Encoded: encoded) { process.write(data) }
        guard let cols = value["cols"] as? Int32, let rows = value["rows"] as? Int32,
              (2...4096).contains(cols), (1...4096).contains(rows) else { return }
        if started { process.resize(cols, rows); return }
        started = true
        guard let path = agent.executable else {
            done("\(agent.rawValue) was not found. Check ~/.local/bin, Homebrew or PATH.")
            return
        }
        do {
            try process.launch(path: path, args: agent.arguments, cwd: folder, cols: cols, rows: rows,
                               receive: { [weak self] in self?.render($0) },
                               exited: { [weak self] in self?.done("Session ended") })
        } catch { done(error.localizedDescription) }
    }
}

struct TerminalPane: NSViewRepresentable {
    let session: Session
    func makeNSView(context: Context) -> WKWebView {
        let web = session.web
        DispatchQueue.main.async {
            web.window?.makeFirstResponder(web)
            web.evaluateJavaScript("window.focusTerminal?.()")
        }
        return web
    }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
