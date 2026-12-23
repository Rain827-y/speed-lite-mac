import Darwin
import Foundation

/// Owned by the ranking panel. All state and callbacks are serialized on the main queue.
final class ProcessMonitor {
    var onSample: (([ProcessRate]) -> Void)?
    var onFailure: (() -> Void)?

    private var process: Process?
    private var source: DispatchSourceRead?
    private var publish: DispatchWorkItem?
    private var stream = ProcessStream()

    func start() {
        stop()
        stream = ProcessStream()
        // nettop block-buffers stdout on a pipe, sometimes for many seconds.
        // A PTY makes each CSV row available as soon as it has been written.
        var master: Int32 = -1
        var slave: Int32 = -1
        guard openpty(&master, &slave, nil, nil, nil) == 0 else { onFailure?(); return }
        let output = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        defer { try? output.close() }

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        // Bound the lifetime of the child even if the app is force-quit.
        task.arguments = ["-n", "-P", "-L", "16", "-x", "-d", "-s", "1",
                          "-t", "external", "-J", "bytes_in,bytes_out"]
        // An EOF on stdin causes nettop to spin on a dispatch read source.
        task.standardInput = output
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        task.terminationHandler = { [weak self] task in
            // Drain the last burst before starting the next bounded session.
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(80)) { [weak self] in
                guard let self, self.process === task else { return }
                if task.terminationStatus == 0 && self.stream.hasSample {
                    self.start()
                } else {
                    self.fail()
                }
            }
        }

        do {
            try task.run()
        } catch {
            close(master)
            onFailure?()
            return
        }
        process = task
        let descriptor = master
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .main)
        source.setCancelHandler { close(descriptor) }
        source.setEventHandler { [weak self, weak task] in
            guard let self, let task, self.process === task else { return }
            self.read(from: descriptor)
        }
        self.source = source
        source.resume()
    }

    private func read(from descriptor: Int32) {
        var buffer = [UInt8](repeating: 0, count: 16384)
        let count = Darwin.read(descriptor, &buffer, buffer.count)
        if count < 0 && (errno == EAGAIN || errno == EINTR) { return }
        guard count > 0 else {
            // The PTY closes at the end of each session. Its termination handler
            // decides whether the sampler should restart.
            source?.cancel()
            source = nil
            return
        }
        stream.consume(Data(buffer.prefix(count)), at: ProcessInfo.processInfo.systemUptime)
        guard stream.hasSample else { return }
        // Coalesce a burst of PTY reads into one UI update, including idle samples.
        publish?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let sample = self.stream.sample else { return }
            self.onSample?(sample)
        }
        publish = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(45), execute: work)
    }

    private func fail() {
        stop()
        onFailure?()
    }

    func stop() {
        publish?.cancel()
        publish = nil
        source?.cancel()
        source = nil
        let task = process
        process = nil
        if let task, task.isRunning { task.terminate() }
    }

    deinit { stop() }
}
