import Darwin
import Foundation

enum Interfaces {
    // Read 64-bit counters. getifaddrs exposes only 32-bit byte counters on Darwin.
    static func counters() -> [String: Counter]? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var size = 0
        guard sysctl(&mib, 6, nil, &size, nil, 0) == 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size + 4096)
        size = buffer.count
        guard sysctl(&mib, 6, &buffer, &size, nil, 0) == 0 else { return nil }

        var result = [String: Counter]()
        buffer.withUnsafeBytes { bytes in
            var offset = 0
            let headerSize = MemoryLayout<if_msghdr2>.size
            let nameOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data)!
            let lengthOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_nlen)!
            while offset + 4 <= size {
                let length = Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard length >= 4, offset + length <= size else { break }
                defer { offset += length }
                guard bytes[offset + 3] == RTM_IFINFO2, length >= headerSize + nameOffset else { continue }
                let header = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                guard header.ifm_flags & IFF_UP != 0, header.ifm_flags & IFF_RUNNING != 0,
                      header.ifm_flags & IFF_LOOPBACK == 0 else { continue }

                let start = offset + headerSize + nameOffset
                let end = start + Int(bytes[offset + headerSize + lengthOffset])
                guard end <= offset + length else { continue }
                let name = String(decoding: bytes[start..<end], as: UTF8.self)
                // Wi-Fi, Ethernet, USB tethering. Exclude VPN copies, AirDrop and local bridges.
                guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }
                result[name] = Counter(sent: header.ifm_data.ifi_obytes, received: header.ifm_data.ifi_ibytes)
            }
        }
        return result
    }
}

final class InterfaceMonitor {
    private var timer: Timer?
    private var sampler = RateSampler()
    var onChange: ((Rate) -> Void)?

    func start() {
        stop()
        sampler = RateSampler()
        sample()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.sample() }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func sample() {
        guard let counters = Interfaces.counters() else { return }
        let rate = sampler.sample(counters, at: ProcessInfo.processInfo.systemUptime)
        onChange?(rate)
    }
}
