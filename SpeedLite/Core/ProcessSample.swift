import Foundation

struct ProcessRate: Equatable {
    let pid: Int32
    let name: String
    let rate: Rate
}

// nettop -P -d -L emits one CSV header per sample. The first block is cumulative.
struct ProcessStream {
    private var pending = Data()
    private var previousHeader: TimeInterval?
    private var interval: TimeInterval?
    private var rows = [ProcessRate]()
    private(set) var hasSample = false

    mutating func consume(_ data: Data, at time: TimeInterval) {
        pending.append(data)
        while let end = pending.firstIndex(of: 10) {
            let line = String(decoding: pending[..<end], as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            pending.removeSubrange(...end)
            if line.hasPrefix(",bytes_in,bytes_out") {
                interval = previousHeader.map { time - $0 }
                previousHeader = time
                rows.removeAll(keepingCapacity: true)
                hasSample = interval != nil
            } else if let interval, interval > 0, let row = Self.parse(line, interval: interval) {
                rows.append(row)
            }
        }
    }

    var sample: [ProcessRate]? { hasSample ? rows : nil }

    private static func parse(_ line: String, interval: TimeInterval) -> ProcessRate? {
        // Parse from the right so periods and commas in executable names survive.
        let fields = line.drop(while: { $0 == " " }).split(separator: ",", omittingEmptySubsequences: false)
        let end = fields.last == "" ? fields.count - 1 : fields.count
        guard end >= 3, let received = UInt64(fields[end - 2]), let sent = UInt64(fields[end - 1]),
              received > 0 || sent > 0 else { return nil }
        let process = fields[..<(end - 2)].joined(separator: ",")
        guard let dot = process.lastIndex(of: "."),
              let pid = Int32(process[process.index(after: dot)...]), pid > 0 else { return nil }
        return ProcessRate(pid: pid, name: String(process[..<dot]),
                           rate: Rate(up: Double(sent) / interval, down: Double(received) / interval))
    }
}
