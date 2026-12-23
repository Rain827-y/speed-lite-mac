import Foundation

struct Rate: Equatable {
    var up: Double = 0
    var down: Double = 0
    var total: Double { up + down }

    static func + (lhs: Rate, rhs: Rate) -> Rate {
        Rate(up: lhs.up + rhs.up, down: lhs.down + rhs.down)
    }
}

struct Counter: Equatable {
    let sent: UInt64
    let received: UInt64
}

struct RateSampler {
    private var last: (time: TimeInterval, counters: [String: Counter])?

    mutating func sample(_ counters: [String: Counter], at time: TimeInterval) -> Rate {
        defer { last = (time, counters) }
        guard let last else { return Rate() }
        let elapsed = time - last.time
        guard elapsed > 0, elapsed < 5 else { return Rate() }
        var result = Rate()
        for (name, current) in counters {
            guard let old = last.counters[name] else { continue }
            // An interface can disappear or reset its counters after reconnecting.
            if current.sent >= old.sent {
                result.up += Double(current.sent - old.sent) / elapsed
            }
            if current.received >= old.received {
                result.down += Double(current.received - old.received) / elapsed
            }
        }
        return result
    }
}

struct SpeedText: Equatable {
    let value: String
    let unit: String
    var full: String { value + " " + unit }

    init(_ bytesPerSecond: Double) {
        let units = ["B/s", "KB/s", "MB/s", "GB/s", "TB/s"]
        var speed = bytesPerSecond.isFinite ? max(0, bytesPerSecond) : 0
        var index = 0
        while speed >= 999.5 && index < units.count - 1 {
            speed /= 1000
            index += 1
        }
        let decimals = index == 0 || speed >= 99.95 ? 0 : (speed >= 9.995 ? 1 : 2)
        value = String(format: "%.*f", decimals, speed)
        unit = units[index]
    }
}

struct MeterScale {
    static let count = 10
    private static let nominalPeak = 100_000_000.0
    // The first cell signals activity. Each subsequent step costs more bandwidth.
    private static let thresholds = (1..<count).map {
        pow(Double($0) / Double(count - 1), 2.5)
    }

    private var peak = nominalPeak
    private var previous = 0.0
    private(set) var litCells = 0

    // Called once per one-second sample, never from the drawing loop.
    mutating func update(_ bytesPerSecond: Double) {
        let speed = bytesPerSecond.isFinite ? max(0, bytesPerSecond) : 0
        // A sustained transfer can extend the scale beyond 100 MB/s. Reject a
        // single spike, then let the peak fall by 2% per sample back to nominal.
        peak = max(Self.nominalPeak, peak * 0.98, min(previous, speed))
        previous = speed
        guard speed > 0 else { litCells = 0; return }

        var next = 1
        for threshold in Self.thresholds {
            // A 5% release margin prevents flicker around a cell boundary.
            let boundary = threshold * peak * (next < litCells ? 0.95 : 1)
            guard speed >= boundary else { break }
            next += 1
        }
        litCells = next
    }
}
