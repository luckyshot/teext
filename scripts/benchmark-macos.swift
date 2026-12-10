// Compare how fast Teext and TextEdit open files, measured the same way for both.
//
//   swift scripts/benchmark-macos.swift [path/to/Teext.app]
//
// For each app and file it launches the app with `open`, starts a timer just before,
// and stops it when the app's first document window is on screen (polled every 2 ms
// through the window server). It then reads the app's memory footprint, quits it and waits
// a moment. Each case runs several times and the median is reported.
// Close both apps before running. Nothing is saved: the apps are force-quit.
import AppKit

let teext = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/Teext.app").standardizedFileURL.path
let apps = [("Teext", teext), ("TextEdit", "/System/Applications/TextEdit.app")]
let runs = 7

let dir = FileManager.default.temporaryDirectory.appendingPathComponent("teext-bench")
try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
func makeFile(_ name: String, megabytes: Int) -> String {
    let path = dir.appendingPathComponent(name).path
    if !FileManager.default.fileExists(atPath: path) {
        let line = "The quick brown fox jumps over the lazy dog, again and again and again.\n"
        let count = max(1, megabytes * 1_000_000 / line.utf8.count)
        try! String(repeating: line, count: count).write(toFile: path, atomically: true, encoding: .utf8)
    }
    return path
}
let files = [("1 KB file", makeFile("small.txt", megabytes: 0)),
             ("5 MB file", makeFile("medium.txt", megabytes: 5)),
             ("50 MB file", makeFile("large.txt", megabytes: 50))]

func shell(_ args: String...) -> String {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: args[0])
    p.arguments = Array(args.dropFirst())
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    try! p.run(); p.waitUntilExit()
    return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
}

func bundleID(_ app: String) -> String { Bundle(url: URL(fileURLWithPath: app))!.bundleIdentifier! }

func hasWindow(_ pid: pid_t) -> Bool {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.contains {
        ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 &&
        (($0[kCGWindowBounds as String] as? [String: CGFloat])?["Height"] ?? 0) > 150
    }
}

func quitAll(_ id: String) {
    for a in NSRunningApplication.runningApplications(withBundleIdentifier: id) { a.forceTerminate() }
    while !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty { usleep(20_000) }
}

func measure(app: String, file: String) -> (ms: Double, mb: Double)? {
    let id = bundleID(app)
    quitAll(id)
    usleep(1_000_000)
    let start = Date()
    _ = shell("/usr/bin/open", "-F", "-a", app, file)  // -F: don't restore old windows
    while Date().timeIntervalSince(start) < 30 {
        if let pid = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.processIdentifier,
           hasWindow(pid) {
            let ms = Date().timeIntervalSince(start) * 1000
            usleep(1_000_000)  // let it settle before reading memory
            // footprint = memory the app itself is charged for (what Activity Monitor shows),
            // unlike ps RSS, which also counts shared system libraries.
            let fp = shell("/usr/bin/footprint", "\(pid)")
            let mb = fp.range(of: #"Footprint: ([0-9.]+) (KB|MB|GB)"#, options: .regularExpression).map { r -> Double in
                let parts = fp[r].split(separator: " ")
                let v = Double(parts[1]) ?? 0
                return parts[2] == "KB" ? v / 1024 : parts[2] == "GB" ? v * 1024 : v
            } ?? 0
            quitAll(id)
            return (ms, mb)
        }
        usleep(2_000)
    }
    quitAll(id)
    return nil
}

func median(_ xs: [Double]) -> Double { let s = xs.sorted(); return s[s.count / 2] }

print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \(shell("/usr/sbin/sysctl", "-n", "machdep.cpu.brand_string").trimmingCharacters(in: .whitespacesAndNewlines))")
print("| | " + apps.map { $0.0 }.joined(separator: " | ") + " |")
print("|---|" + apps.map { _ in "---:" }.joined(separator: "|") + "|")
var memory: [String: [Double]] = [:]
for (label, file) in files {
    var cells: [String] = []
    for (name, app) in apps {
        var times: [Double] = []
        for _ in 0..<runs {
            guard let r = measure(app: app, file: file) else { continue }
            times.append(r.ms)
            memory["\(name) \(label)", default: []].append(r.mb)
        }
        cells.append(times.isEmpty ? "timed out" : String(format: "%.0f ms", median(times)))
    }
    print("| Open a \(label) | " + cells.joined(separator: " | ") + " |")
}
for (label, _) in files {
    let cells = apps.map { a in memory["\(a.0) \(label)"].map { String(format: "%.0f MB", median($0)) } ?? "-" }
    print("| Memory with a \(label) open | " + cells.joined(separator: " | ") + " |")
}
let sizes = apps.map { shell("/usr/bin/du", "-sk", $0.1).split(separator: "\t").first.map { "\($0) KB" } ?? "-" }
print("| App size on disk | " + sizes.joined(separator: " | ") + " |")
