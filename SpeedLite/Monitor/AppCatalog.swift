import AppKit

struct AppUsage: Identifiable {
    let id: String
    let name: String
    let icon: NSImage?
    var rate = Rate()
}

final class AppCatalog {
    private var cache = [Int32: (String, AppUsage)]()

    func group(_ rows: [ProcessRate]) -> [AppUsage] {
        var groups = [String: AppUsage]()
        for row in rows {
            let app: AppUsage
            if let cached = cache[row.pid], cached.0 == row.name {
                app = cached.1
            } else {
                app = Self.resolve(row)
                cache[row.pid] = (row.name, app)
            }
            groups[app.id, default: app].rate = groups[app.id, default: app].rate + row.rate
        }
        if cache.count > 256 {
            let pids = Set(rows.map(\.pid))
            cache = cache.filter { pids.contains($0.key) }
        }
        return Array(groups.values)
    }

    private static func resolve(_ row: ProcessRate) -> AppUsage {
        let running = NSRunningApplication(processIdentifier: row.pid)
        var buffer = [CChar](repeating: 0, count: 4096)
        let count = proc_pidpath(row.pid, &buffer, UInt32(buffer.count))
        let path = count > 0 ? String(cString: buffer) : running?.executableURL?.path ?? ""
        // Resolve embedded helpers (e.g. Chrome Helper.app) to the outer application.
        if let match = path.range(of: ".app/", options: .caseInsensitive) {
            let url = URL(fileURLWithPath: String(path[..<match.upperBound]), isDirectory: true)
            let bundle = Bundle(url: url)
            let name = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
            return AppUsage(id: bundle?.bundleIdentifier ?? url.path, name: name,
                            icon: NSWorkspace.shared.icon(forFile: url.path))
        }
        let fallback = path.isEmpty ? row.name : URL(fileURLWithPath: path).lastPathComponent
        return AppUsage(id: running?.bundleIdentifier ?? (path.isEmpty ? row.name : path),
                        name: running?.localizedName ?? fallback, icon: running?.icon)
    }
}
