# Shellgrove — macOS file manager with a built-in terminal

Keep your files, **Codex**, **Claude Code**, and shell sessions together in one tab per project. Start a test run in one repository, switch to another, then come back to the same working directory and terminal output.

![Illustration of the Atlas project tab with a file browser above Terminal and Codex sessions, alongside a second project named Beacon](docs/images/project-tabs.png)

*Illustration with sample projects and usage readings.*

## Build and run on macOS

You need macOS 14 or later and Swift 6.1 or later with the Xcode Command Line Tools. From the project directory, run

```sh
./scripts/build
open dist/Shellgrove.app
```

Choose **Open Project** (⌘O) or drop a folder onto the window. To open the current repository directly, run `open -a "$PWD/dist/Shellgrove.app" "$PWD"`.

**Try it without an AI account.** Click **+** in the session bar, choose **New Terminal**, and run `pwd`. Browse into another folder and run `pwd` again. The terminal stays where you started it.

For coding agents, install and sign in to the `codex` or `claude` CLI separately. Shellgrove looks in `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`, the app’s PATH, and standard system directories. The build downloads no dependencies.

## Start a session in the right folder

![Clicking Codex starts a session at the Atlas project root. Right-clicking Tests and choosing New Claude Here starts Claude Code inside Atlas/Tests.](docs/images/session-folders.png)

- **At the project root**, click **Codex** or **Claude** in the session bar.
- **In a subfolder**, right-click it and choose **New Codex Here**, **New Claude Here**, or **New Terminal Here**. The **+** menu also offers the current directory.
- **For more room**, drag the divider or double-click a session tab to maximize it. Double-click again to restore the split.

Sessions keep running when you switch projects or hide the panel. Closing an active session asks for confirmation. Quitting ends running processes. Shellgrove remembers recent folders between launches.

## Organize and browse projects

Open any folder as a project. To group related projects, choose **Entity → All Projects** (⌘0), then **New Entity**. An entity is a folder under `~/file_explorer_repos/entities`. For example, `Studio/Atlas` and `Studio/Beacon` appear together under **Studio**. Folders opened elsewhere appear under **Other folders**.

Double-click a file to open it in its default app. Filter by name, sort by column, or click **Project** to return to the root. Copy and paste works with Finder. If a name is taken, Shellgrove gives the copy a new name. **Move to Trash** uses the macOS Trash.

## Folder access and privacy

On first launch, choose **Continue with Current Access** to start with your existing permissions. macOS may ask about protected locations as you use them. If a folder is blocked, review **Shellgrove → Files and Folders…**, check ownership, and try again.

**Full Disk Access is optional.** It can expose private data such as Mail and Messages to the app and to commands or agents you launch. For broader access, choose **Shellgrove → Full Disk Access…** and review the warning. Drag the selected app from Finder into **System Settings → Privacy & Security → Full Disk Access**, then enable it. Save your work before quitting and reopening. Revoke access in the same pane. File ownership, system protections, and agent approval rules still apply. [Apple’s guide to file access](https://support.apple.com/guide/security/secddd1d86a6/web) explains the controls.

Shellgrove reads local usage data automatically. The sidebar shares the latest readings across projects. Commands and AI tools may send data to their own services. Only run tools and projects you trust.

<details>
<summary>How the usage meters work</summary>

The sidebar refreshes every 15 seconds or when you click refresh. Reset times use your Mac’s time zone. Expired readings wait for new data. With multiple sign-ins, the latest reading for each provider wins.

- **Codex** reads up to 1 MiB from the end of each changed file among the 12 most recently modified JSONL files under `$CODEX_HOME/sessions` or `~/.codex/sessions`. Logs can include conversation text. The meter looks for rate limits and depends on the CLI log format.
- **Claude Code** uses a [status line command](https://code.claude.com/docs/en/statusline) that overrides any custom status line for sessions launched here. Compatible plans report limits after a response. Only percentages, window labels, reset times, and a timestamp are saved to `~/Library/Application Support/ProjectExplorer/claude-usage.json`.

</details>

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| ⌘O or ⌘T | Open a project |
| ⌘0 | List all projects |
| ⌘1 to ⌘9 | Switch entity |
| ⌃Tab or ⇧⌃Tab | Next or previous project |
| ⇧⌘W | Close project |
| ⇧⌘N | New folder |
| ⌘C or ⌘V | Copy or paste files |
| ⌘⌫ | Move selected files to the Trash |
| ⌘[ or ⌘] | Back or forward |
| ⌘↑ | Enclosing folder |
| ⇧⌘H | Return to project root |
| ⇧⌘G | Go to a path |
| ⌘F | Filter the current folder |
| ⇧⌘. | Toggle hidden files |
| ⇧⌘Return | Maximize or restore session |
| ⌥⌘Return | Maximize or restore window |

## Development

```sh
./scripts/swiftpm test
./scripts/build debug
```

The test suite includes a live pseudoterminal test. The clipboard round trip requires a macOS pasteboard service and skips when one is unavailable. In an already sandboxed build environment that blocks SwiftPM’s nested sandbox, use `./scripts/swiftpm test --disable-sandbox` for this trusted source tree.

SwiftUI and AppKit handle navigation. The C target creates a pseudoterminal and starts each executable in the selected directory. A WKWebView hosts the terminal using bundled resources. Use the build script to include those resources and the app icon.

Local builds use an ad hoc signature by default. macOS may ask about permissions again after a rebuild. Set `CODE_SIGN_IDENTITY` to an installed Apple Development or Developer ID Application certificate name to reuse a signing identity. The build remembers the name in `.build/signing-identity`. Shellgrove keeps the original Project Explorer bundle identifier and data paths for compatibility.

## License

Shellgrove is available under the [MIT License](LICENSE).

The vendored xterm.js and FitAddon code and styles in `Resources/Terminal` come from the trace viewer bundle in playwright-core 1.62.1. The module wrapper was adapted for local WebKit use. See the [xterm.js license](Resources/Terminal/LICENSE).
