import AppKit

enum FileAccess {
    static func denied(_ error: NSError) -> Bool {
        if error.domain == NSPOSIXErrorDomain {
            return error.code == Int(EPERM) || error.code == Int(EACCES)
        }
        if error.domain == NSCocoaErrorDomain,
           error.code == NSFileReadNoPermissionError || error.code == NSFileWriteNoPermissionError {
            return true
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            return denied(underlying)
        }
        return false
    }

    // Remember the explanation, never infer a macOS permission from a button click.
    @MainActor static func introduceAccess(defaults: UserDefaults = .standard, present: () -> Void) {
        guard !defaults.bool(forKey: "hasSeenFolderAccess") else { return }
        defaults.set(true, forKey: "hasSeenFolderAccess")
        present()
    }

    @MainActor static func reviewAccess() {
        if askAboutAccess() { openFullDiskAccess() }
    }

    @MainActor private static func askAboutAccess() -> Bool {
        let alert = NSAlert()
        alert.messageText = "How should Shellgrove access your folders?"
        alert.informativeText = """
        You can start with normal access. macOS may ask for permission when you open a protected folder.

        Optional Full Disk Access can expose sensitive files, including Mail and Messages, to Shellgrove and the commands and agents you run. It won’t override file ownership or every system restriction.

        To enable it, drag the app from Finder into Full Disk Access in System Settings, turn it on, then quit and reopen the app after saving your work.
        """
        alert.addButton(withTitle: "Continue with Current Access")
        alert.addButton(withTitle: "Open Full Disk Access…")
        return alert.runModal() == .alertSecondButtonReturn
    }

    @MainActor static func openFolderSettings() {
        openPrivacyPane("Privacy_FilesAndFolders", name: "Files and Folders")
    }

    // macOS grants access. Reveal the exact app to drag to the list.
    @MainActor private static func openFullDiskAccess() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        openPrivacyPane("Privacy_AllFiles", name: "Full Disk Access")
    }

    @MainActor private static func openPrivacyPane(_ pane: String, name: String) {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!
        if !NSWorkspace.shared.open(url) {
            let alert = NSAlert()
            alert.messageText = "Open \(name) in System Settings"
            alert.informativeText = "Choose Privacy & Security, then \(name)."
            alert.runModal()
        }
    }

    @MainActor static func showError(_ title: String, error: Error, offerSettings: Bool = false) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "OK")
        if offerSettings || denied(error as NSError) {
            alert.informativeText += "\n\nCheck folder permissions and ownership. You can review protected locations in System Settings."
            alert.addButton(withTitle: "Files and Folders…")
            alert.addButton(withTitle: "Full Disk Access…")
        }
        switch alert.runModal() {
        case .alertSecondButtonReturn: openFolderSettings()
        case .alertThirdButtonReturn: reviewAccess()
        default: break
        }
    }
}
