import CoreGraphics
import XCTest
@testable import SpeedLiteCore

final class TrafficTests: XCTestCase {
    func testElapsedTimeAndInterfaces() {
        var sampler = RateSampler()
        let base = Counter(sent: 4_600_000_000, received: 9_000_000_000)
        XCTAssertEqual(sampler.sample(["en0": base, "en1": base], at: 0), Rate())
        let a = Counter(sent: base.sent + 2000, received: base.received + 5000)
        let b = Counter(sent: base.sent + 1000, received: base.received + 4000)
        let result = sampler.sample(["en0": a, "en1": b, "en5": base], at: 1.5)
        XCTAssertEqual(result.up, 2000, accuracy: 0.001)
        XCTAssertEqual(result.down, 6000, accuracy: 0.001)
    }

    func testResetDisconnectAndSleep() {
        var sampler = RateSampler()
        let old = Counter(sent: 500, received: 50)
        _ = sampler.sample(["en0": old], at: 10)
        XCTAssertEqual(sampler.sample(["en0": Counter(sent: 0, received: 100)], at: 11), Rate(down: 50))
        XCTAssertEqual(sampler.sample([:], at: 12), Rate())
        XCTAssertEqual(sampler.sample(["en0": old], at: 13), Rate())
        XCTAssertEqual(sampler.sample(["en0": Counter(sent: 90000, received: 99000)], at: 30), Rate())
    }

    func testDisplayPrecision() {
        XCTAssertEqual(SpeedText(0).full, "0 B/s")
        XCTAssertEqual(SpeedText(999).full, "999 B/s")
        XCTAssertEqual(SpeedText(999.9).full, "1.00 KB/s")
        XCTAssertEqual(SpeedText(99_800).full, "99.8 KB/s")
        XCTAssertEqual(SpeedText(999_900).full, "1.00 MB/s")
        XCTAssertEqual(SpeedText(4_500_000_000).full, "4.50 GB/s")
        XCTAssertEqual(SpeedText(.infinity).full, "0 B/s")
    }

    func testMeterLevelsAtTypicalRates() {
        var meter = MeterScale()
        let speeds: [Double] = [0, 1, 8_000, 100_000, 400_000, 500_000, 1e6, 3e6,
                                10e6, 20e6, 30e6, 40e6, 60e6, 80e6, 100e6, 1e9]
        XCTAssertEqual(speeds.map { meter.update($0); return meter.litCells },
                       [0, 1, 1, 1, 1, 2, 2, 3, 4, 5, 6, 7, 8, 9, 10, 10])
        meter.update(0)
        XCTAssertEqual(meter.litCells, 0)
    }

    func testEachAdditionalCellNeedsMoreBandwidth() {
        var meter = MeterScale()
        var steps: [Int] = []
        for speed in stride(from: 1, through: 101_000_000, by: 10_000) {
            meter.update(Double(speed))
            if meter.litCells > steps.count { steps.append(speed) }
            XCTAssertEqual(meter.litCells, steps.count)
        }
        XCTAssertEqual(steps.count, MeterScale.count)
        let gaps = zip(steps.dropFirst(), steps).map(-)
        XCTAssertTrue(zip(gaps, gaps.dropFirst()).allSatisfy(<))
    }

    func testFastLinkAdaptsOnlyAfterSustainedTrafficAndRecovers() {
        var meter = MeterScale()
        meter.update(400e6)
        meter.update(60e6)
        XCTAssertEqual(meter.litCells, 8)
        meter.update(400e6)
        meter.update(400e6)
        XCTAssertEqual(meter.litCells, 10)
        meter.update(60e6)
        XCTAssertLessThan(meter.litCells, 8)
        for _ in 0..<80 { meter.update(60e6) }
        XCTAssertEqual(meter.litCells, 8)
        meter.update(5_000)
        XCTAssertEqual(meter.litCells, 1)
    }

    func testSmallFluctuationsDoNotToggleACell() {
        var meter = MeterScale()
        meter.update(75e6)
        XCTAssertEqual(meter.litCells, 9)
        meter.update(73e6)
        XCTAssertEqual(meter.litCells, 9)
        meter.update(70e6)
        XCTAssertEqual(meter.litCells, 8)
        meter.update(73e6)
        XCTAssertEqual(meter.litCells, 8)
    }
}

final class ProcessStreamTests: XCTestCase {
    private let header = ",bytes_in,bytes_out,\r\n"

    func testFirstBlockIsNotASpeed() {
        var stream = ProcessStream()
        stream.consume(Data((header + "Browser.85,3294208,5009223,\r\n").utf8), at: 1)
        XCTAssertNil(stream.sample)
        stream.consume(Data((header + "Browser.85,80,24,\r\n").utf8), at: 3)
        XCTAssertEqual(stream.sample, [ProcessRate(pid: 85, name: "Browser", rate: Rate(up: 12, down: 40))])
    }

    func testFragmentedMultibyteRowsAndDottedName() {
        var stream = ProcessStream()
        stream.consume(Data(header.utf8), at: 0)
        let message = header + "应用, Inc.Helper.120,1024,143,\r\nidle.5,0,0,\r\nbad,-99,1,\n"
        for byte in message.utf8 { stream.consume(Data([byte]), at: 1) }
        XCTAssertEqual(stream.sample, [ProcessRate(pid: 120, name: "应用, Inc.Helper", rate: Rate(up: 143, down: 1024))])
        stream.consume(Data(header.utf8), at: 2)
        XCTAssertEqual(stream.sample, [])
    }

    func testResetAndMalformedRows() {
        var stream = ProcessStream()
        stream.consume(Data(header.utf8), at: 0)
        let message = header + "missing,2,5,\nunknown.pid,77,9,\nnegative.92,-2,4,\ntrailing.12,10,5\n"
        stream.consume(Data(message.utf8), at: 1)
        XCTAssertEqual(stream.sample, [ProcessRate(pid: 12, name: "trailing", rate: Rate(up: 5, down: 10))])
    }
}

final class PlacementTests: XCTestCase {
    // A secondary display can have negative coordinates and a Dock on any side.
    let screen = CGRect(x: -1440, y: -80, width: 1392, height: 880)
    private var middle: CGPoint { CGPoint(x: screen.midX, y: screen.midY) }

    func testStripGroupsGrowUpOrRightWithOneEmptySlotBetweenThem() {
        for vertical in [true, false] {
            let size = StripLayout.size
            let bounds = CGRect(origin: .zero, size: vertical ? CGSize(width: size.height, height: size.width) : size)
            var cells = [CGRect]()
            for upload in [true, false] {
                let group = (0..<MeterScale.count).map { StripLayout.cell($0, upload: upload, vertical: vertical) }
                XCTAssertTrue(group.allSatisfy { bounds.contains($0) })
                for (first, second) in zip(group, group.dropFirst()) {
                    if vertical { XCTAssertEqual(first.minY - second.maxY, 1) }
                    else { XCTAssertEqual(second.minX - first.maxX, 1) }
                }
                cells += group
            }
            let gap = StripLayout.separator(vertical: vertical)
            XCTAssertEqual(cells.count, 2 * MeterScale.count)
            XCTAssertTrue(cells.allSatisfy { !$0.intersects(gap) })
            if vertical {
                XCTAssertEqual(gap.midY, bounds.midY)
                XCTAssertEqual(gap.height, cells[0].height + 2)
                XCTAssertEqual(cells.first!.maxY, gap.minY)
                XCTAssertEqual(cells.last!.minY, gap.maxY)
            } else {
                XCTAssertEqual(gap.midX, bounds.midX)
                XCTAssertEqual(gap.width, cells[0].width + 2)
                XCTAssertEqual(cells[MeterScale.count - 1].maxX, gap.minX)
                XCTAssertEqual(cells[MeterScale.count].minX, gap.maxX)
            }
        }
    }

    func testEveryEdgeSnapsAndDetaches() {
        let start = Placement.make(center: middle, edge: nil, in: screen)
        let targets: [(Edge, CGPoint)] = [
            (.left, CGPoint(x: screen.minX + 1, y: screen.midY)),
            (.right, CGPoint(x: screen.maxX - 1, y: screen.midY)),
            (.top, CGPoint(x: screen.midX, y: screen.maxY)),
            (.bottom, CGPoint(x: screen.midX, y: screen.minY))
        ]
        for (edge, point) in targets {
            let strip = start.dragged(from: middle, to: point, in: screen)
            XCTAssertEqual(strip.edge, edge)
            XCTAssertEqual(edge.gap(from: strip.frame, to: screen), 0)
            XCTAssertTrue(screen.contains(strip.frame))
            XCTAssertEqual(strip.frame.height > strip.frame.width, edge.vertical)
            let restored = strip.dragged(from: point, to: middle, in: screen)
            XCTAssertEqual(restored, start)
        }
    }

    func testSideStripCanDetachByLessThanHalfAPillWidth() {
        let strip = Placement.make(center: middle, edge: .left, in: screen)
        let origin = CGPoint(x: screen.minX + 9, y: screen.midY)
        let small = strip.dragged(from: origin, to: CGPoint(x: screen.minX + 25, y: screen.midY), in: screen)
        XCTAssertEqual(small.edge, .left)
        let large = strip.dragged(from: origin, to: CGPoint(x: screen.minX + 46, y: screen.midY), in: screen)
        XCTAssertNil(large.edge)
        XCTAssertTrue(screen.contains(large.frame))
    }

    func testCenteredRankingDoesNotCoverTheMeterOnShortScreens() {
        let pill = Placement.make(center: middle, edge: nil, in: screen)
        let panel = Placement.details(size: CGSize(width: 372, height: 470), near: pill.frame, edge: nil, in: screen)
        XCTAssertTrue(screen.contains(panel))
        XCTAssertFalse(panel.intersects(pill.frame))
    }

    func testRankingStaysOnScreenForAllEdges() {
        for edge in Edge.allCases {
            for point in [middle, screen.origin, CGPoint(x: screen.maxX, y: screen.maxY)] {
                let dock = Placement.make(center: point, edge: edge, in: screen)
                let details = Placement.details(size: CGSize(width: 372, height: 470), near: dock.frame,
                                                edge: edge, in: screen)
                XCTAssertTrue(screen.contains(details))
                XCTAssertFalse(dock.frame.intersects(details))
            }
        }
    }
}
