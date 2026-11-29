// Keeps the macOS Dock out of sight while the live dock (LiveDock.swift) replaces it: Dock auto-hide with a
// delay so long it never pops up. The owner's own `autohide` / `autohide-delay` are saved first (and kept
// if a crash left them saved, so a second hide never saves the hidden values) and put back by restore():
// on turning the live dock off, on a normal quit, on a launch with the live dock off after a crash, and by
// `DockWings --restore-dock`.
import Foundation

enum RealDock {
    private static let savedKey = "savedDock"
    private static let dock = "com.apple.dock"

    static var hidden: Bool { UserDefaults.standard.dictionary(forKey: savedKey) != nil }

    static func hide() {
        let d = UserDefaults.standard
        if d.dictionary(forKey: savedKey) == nil {
            var original: [String: Any] = ["autohide": read("autohide") ?? "0"]
            if let delay = read("autohide-delay") { original["delay"] = delay }
            d.set(original, forKey: savedKey)
        }
        // Already hidden (a relaunch): don't restart the Dock again.
        if read("autohide") == "1", read("autohide-delay") == "1000" { return }
        run("/usr/bin/defaults", "write", dock, "autohide", "-bool", "true")
        run("/usr/bin/defaults", "write", dock, "autohide-delay", "-float", "1000")
        run("/usr/bin/killall", "Dock")
    }

    /// Puts back what hide() saved. With nothing saved, `force` (the CLI escape hatch) still shows the Dock.
    static func restore(force: Bool = false) {
        let d = UserDefaults.standard
        let original = d.dictionary(forKey: savedKey)
        guard original != nil || force else { return }
        let autohide = (original?["autohide"] as? String) == "1" ? "true" : "false"
        run("/usr/bin/defaults", "write", dock, "autohide", "-bool", autohide)
        if let delay = original?["delay"] as? String {
            run("/usr/bin/defaults", "write", dock, "autohide-delay", "-float", delay)
        } else {
            run("/usr/bin/defaults", "delete", dock, "autohide-delay")
        }
        run("/usr/bin/killall", "Dock")
        d.removeObject(forKey: savedKey)
    }

    private static func read(_ key: String) -> String? {
        let out = run("/usr/bin/defaults", "read", dock, key)
        return out.status == 0 ? out.text.trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }

    @discardableResult
    private static func run(_ args: String...) -> (status: Int32, text: String) {
        let p = Process()
        let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: args[0])
        p.arguments = Array(args.dropFirst())
        p.standardOutput = pipe
        p.standardError = Pipe()
        guard (try? p.run()) != nil else { return (-1, "") }
        p.waitUntilExit()
        let text = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (p.terminationStatus, text)
    }
}
