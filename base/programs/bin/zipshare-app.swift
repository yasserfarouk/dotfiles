// ZipShare.app: drag & drop GUI for `zipshare` (built by `zipshare install` into ~/Applications/ZipShare.app;
// the zipshare script is copied into the app's Resources, so the app does not need ~/bin).
// Drop files/folders on the window or the app icon, or Browse…; every CLI option is here.
import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class Model: ObservableObject {
    static let shared = Model()
    @Published var paths: [String] = []
    @Published var selection = Set<String>()
    @Published var encrypt = true
    @Published var customPassword = ""
    @Published var zipcrypto = false
    @Published var everything = false
    @Published var excludes = ""
    @Published var limitMB = UserDefaults.standard.string(forKey: "limitMB") ?? "20" {  // remembered
        didSet { UserDefaults.standard.set(limitMB, forKey: "limitMB") }
    }
    @Published var name = ""
    @Published var outputDir = ""
    @Published var emails = ""
    @Published var subject = ""
    @Published var message = ""
    @Published var log = ""
    @Published var password = ""
    @Published var output = ""
    @Published var busy = false
    @Published var targeted = false

    func add(_ new: [String]) {
        for p in new where !paths.contains(p) { paths.append(p) }
    }

    var script: String {
        Bundle.main.path(forResource: "zipshare", ofType: nil)
            ?? (NSHomeDirectory() + "/bin/zipshare")
    }

    func args(dryRun: Bool) -> [String] {
        var a = ["--json", "--yes", "--limit", (limitMB.isEmpty ? "20" : limitMB) + "M"]
        if dryRun { a.append("--dry-run") }
        if encrypt {
            if customPassword.isEmpty { a.append("--password") } else { a += ["--set-password", customPassword] }
            if zipcrypto { a.append("--zipcrypto") }
        }
        if everything { a.append("--all") }
        for x in excludes.split(whereSeparator: { $0 == "," || $0 == " " }) { a += ["--exclude", String(x)] }
        let n = name.trimmingCharacters(in: .whitespaces)
        if !outputDir.isEmpty {
            let base = n.isEmpty ? defaultName() : n
            a += ["--output", (outputDir as NSString).appendingPathComponent(base + ".zip")]
        } else if !n.isEmpty { a += ["--name", n] }
        if !dryRun {
            let e = emails.trimmingCharacters(in: .whitespacesAndNewlines)
            if !e.isEmpty { a += ["--email", e] }
            if !subject.isEmpty { a += ["--subject", subject] }
            if !message.isEmpty { a += ["--message", message] }
        }
        return a + ["--"] + paths
    }

    func defaultName() -> String {
        if paths.count == 1 {
            let u = URL(fileURLWithPath: paths[0])
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: paths[0], isDirectory: &isDir)
            return isDir.boolValue ? u.lastPathComponent : u.deletingPathExtension().lastPathComponent
        }
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmm"
        return "zip-" + f.string(from: Date())
    }

    /// run the bundled CLI; returns (last JSON line parsed, stderr text)
    func run(_ args: [String]) -> ([String: Any]?, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["python3", script] + args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out; p.standardError = err
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (nil, "cannot run zipshare: \(error)") }
        let o = out.fileHandleForReading.readDataToEndOfFile()
        let e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let lines = (String(data: o, encoding: .utf8) ?? "").split(separator: "\n")
        let json = lines.last.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        return (json, String(data: e, encoding: .utf8) ?? "")
    }

    func go() {
        guard !paths.isEmpty, !busy else { return }
        busy = true; log = ""; password = ""; output = ""
        DispatchQueue.global().async {
            let (dry, derr) = self.run(self.args(dryRun: true))
            guard let d = dry, d["ok"] as? Bool == true else {
                DispatchQueue.main.async { self.finish(error: (dry?["error"] as? String) ?? derr) }
                return
            }
            let size = (d["size"] as? NSNumber)?.int64Value ?? 0, limit = (d["limit"] as? NSNumber)?.int64Value ?? 0
            let nfiles = (d["files"] as? [Any])?.count ?? 0
            DispatchQueue.main.async {
                if size > limit && !self.confirmLarge(size: size, limit: limit, files: nfiles) {
                    self.finish(error: "stopped (too large)"); return
                }
                DispatchQueue.global().async {
                    let (res, err) = self.run(self.args(dryRun: false))
                    DispatchQueue.main.async {
                        guard let r = res, r["ok"] as? Bool == true else {
                            self.finish(error: (res?["error"] as? String) ?? err); return
                        }
                        self.output = r["output"] as? String ?? ""
                        self.password = r["password"] as? String ?? ""
                        if !self.password.isEmpty { self.copyPassword() }
                        self.finish(error: nil, text: err)
                    }
                }
            }
        }
    }

    func finish(error: String?, text: String = "") {
        busy = false
        log = (text + (error.map { "ERROR: \($0)" } ?? "")).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// warn about the size; going on by itself after 60 s without an answer
    func confirmLarge(size: Int64, limit: Int64, files: Int) -> Bool {
        let fmt = ByteCountFormatter()
        let alert = NSAlert()
        alert.messageText = "Large archive"
        alert.informativeText = "\(files) files, \(fmt.string(fromByteCount: size)): above the \(fmt.string(fromByteCount: limit)) limit. Going on in 60 s unless you stop it."
        alert.addButton(withTitle: "Go on")
        alert.addButton(withTitle: "Stop")
        var left = 60
        let timer = Timer(timeInterval: 1, repeats: true) { t in
            left -= 1
            alert.informativeText = "\(files) files, \(fmt.string(fromByteCount: size)): above the \(fmt.string(fromByteCount: limit)) limit. Going on in \(left) s unless you stop it."
            if left <= 0 { t.invalidate(); NSApp.stopModal(withCode: .alertFirstButtonReturn) }
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        let r = alert.runModal()
        timer.invalidate()
        return r == .alertFirstButtonReturn
    }

    func copyPassword() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(password, forType: .string)
    }

    func browse() {
        let p = NSOpenPanel()
        p.canChooseFiles = true; p.canChooseDirectories = true; p.allowsMultipleSelection = true
        p.showsHiddenFiles = true
        if p.runModal() == .OK { add(p.urls.map(\.path)) }
    }

    func chooseOutputDir() {
        let p = NSOpenPanel()
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true
        if p.runModal() == .OK, let u = p.url { outputDir = u.path }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        Model.shared.add(urls.map(\.path))
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct ContentView: View {
    @ObservedObject var m = Model.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // files
            ZStack {
                List(m.paths, id: \.self, selection: $m.selection) { p in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: p)).resizable().frame(width: 16, height: 16)
                        Text((p as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                    }
                }
                .onDeleteCommand { remove() }
                if m.paths.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "tray.and.arrow.down").font(.system(size: 34))
                        Text("Drop files and folders here").font(.headline)
                        Text("or use Browse…").foregroundColor(.secondary)
                    }
                    .foregroundColor(.secondary).allowsHitTesting(false)
                }
            }
            .frame(minHeight: 120, idealHeight: 150, maxHeight: 220)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(m.targeted ? Color.accentColor : Color.gray.opacity(0.3),
                                                               lineWidth: m.targeted ? 3 : 1))
            .onDrop(of: [UTType.fileURL], isTargeted: $m.targeted) { providers in
                for pr in providers {
                    _ = pr.loadObject(ofClass: URL.self) { url, _ in
                        if let u = url { DispatchQueue.main.async { m.add([u.path]) } }
                    }
                }
                return true
            }
            HStack {
                Button("Browse…") { m.browse() }
                Button("Remove") { remove() }.disabled(m.selection.isEmpty)
                Button("Clear") { m.paths = []; m.selection = [] }.disabled(m.paths.isEmpty)
                Spacer()
                Text("\(m.paths.count) item(s)").foregroundColor(.secondary)
            }

            Form {
                Section("Protection") {
                    Toggle("Encrypt with a password", isOn: $m.encrypt)
                    if m.encrypt {
                            TextField("Password", text: $m.customPassword, prompt: Text("empty = generate one"))
                        Toggle("Legacy ZipCrypto", isOn: $m.zipcrypto)
                            .help("Opens with a double-click in Windows Explorer, but weak. Default: AES-256 (needs 7-Zip etc. on Windows)")
                    }
                    Toggle("Include everything", isOn: $m.everything)
                        .help("Also dotfiles (.*), __pycache__, *.pyc, *~, *.swp, *.tmp, ~$ lock files, Thumbs.db inside folders")
                    TextField("Also exclude", text: $m.excludes, prompt: Text("globs, comma separated"))
                    TextField("Warn above (MB)", text: $m.limitMB)
                }
                Section("Output") {
                    TextField("Zip name", text: $m.name, prompt: Text("default: from the files"))
                    HStack {
                        Text(m.outputDir.isEmpty ? "Saved next to the first item"
                             : (m.outputDir as NSString).abbreviatingWithTildeInPath)
                            .foregroundColor(.secondary).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Folder…") { m.chooseOutputDir() }
                        if !m.outputDir.isEmpty { Button("Reset") { m.outputDir = "" } }
                    }
                }
                Section("Email (Outlook drafts: the zip, then the password)") {
                    TextField("To", text: $m.emails, prompt: Text(verbatim: "addresses separated by , ; : or space (empty = no email)"))
                    TextField("Subject", text: $m.subject, prompt: Text("default: Files: NAME.zip"))
                    TextField("Message", text: $m.message, prompt: Text("optional"), axis: .vertical).lineLimit(1...4)
                }
            }
            .formStyle(.grouped)

            HStack {
                if m.busy { ProgressView().controlSize(.small) }
                Spacer()
                Button(m.emails.trimmingCharacters(in: .whitespaces).isEmpty ? "Create Zip" : "Create Zip & Draft Emails") {
                    m.go()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(m.paths.isEmpty || m.busy)
            }

            if !m.output.isEmpty || !m.log.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if !m.output.isEmpty {
                        HStack {
                            Text((m.output as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: m.output)]) }
                        }
                    }
                    if !m.password.isEmpty {
                        HStack {
                            Text("Password:")
                            Text(m.password).font(.system(.title3, design: .monospaced)).textSelection(.enabled)
                            Text("(copied)").foregroundColor(.secondary)
                            Spacer()
                            Button("Copy") { m.copyPassword() }
                        }
                    }
                    if !m.log.isEmpty {
                        Text(m.log).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            .foregroundColor(m.log.contains("ERROR") ? .red : .secondary)
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.gray.opacity(0.12)))
            }
        }
        .padding(16)
        .frame(minWidth: 420, minHeight: 560)
    }

    func remove() {
        m.paths.removeAll { m.selection.contains($0) }
        m.selection = []
    }
}

@main
struct ZipShareApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        Window("ZipShare", id: "main") { ContentView() }
            .commands { CommandGroup(replacing: .newItem) {} }
    }
}
