import AppKit
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private enum Anchor { case meter, status }
    private enum Key {
        static let floating = "showFloatingMeter"
        static let status = "showStatusItem"
        static let frame = "floatingFrame"
        static let edge = "dockedEdge"
    }

    private let defaults = UserDefaults.standard
    private let interfaces = InterfaceMonitor()
    private let processes = ProcessMonitor()
    private let model = RankingModel()
    private var catalog = AppCatalog()
    private let meter = MeterView(frame: CGRect(origin: .zero, size: Placement.pillSize))
    private let backing = GlassView(size: Placement.pillSize, radius: Placement.pillSize.height / 2)
    private let floating = OverlayPanel(size: Placement.pillSize, name: "Speed Lite 网速")
    private var details: OverlayPanel?
    private var item: NSStatusItem?
    private var anchor: Anchor?
    private var outsideClick: Any?
    private var dragOrigin: Placement?
    private var placement = Placement(frame: .zero)
    private var showFloating: Bool { defaults.bool(forKey: Key.floating) }
    private var showStatus: Bool { defaults.bool(forKey: Key.status) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: [Key.floating: true, Key.status: true])
        if !showFloating && !showStatus { defaults.set(true, forKey: Key.floating) }
        floating.contentView = backing
        backing.fill(with: meter)
        meter.setAccessibilityElement(true)
        meter.setAccessibilityRole(.button)
        meter.setAccessibilityHelp("点按查看应用排行，拖到屏幕边缘吸附，右键打开显示设置")
        meter.onClick = { [weak self] in self?.toggleDetails(from: .meter) }
        meter.onDrag = { [weak self] from, to in self?.drag(from: from, to: to) }
        meter.onDragEnd = { [weak self] in
            self?.dragOrigin = nil
            self?.savePosition()
        }
        meter.onContextMenu = { [weak self] event in
            guard let self else { return }
            self.dismiss()
            NSMenu.popUpContextMenu(self.makeMenu(), with: event, for: self.meter)
        }
        interfaces.onChange = { [weak self] rate in
            guard let self else { return }
            self.model.record(rate)
            self.meter.rate = rate
            self.updateStatus(rate)
        }
        processes.onSample = { [weak self] rows in
            guard let self, self.anchor != nil else { return }
            let apps = self.catalog.group(rows)
            self.model.rows = apps
            self.model.state = .ready
            if self.model.adjustHeight(for: apps.count) { self.placeDetails() }
        }
        processes.onFailure = { [weak self] in
            self?.model.rows = []
            self?.model.state = .failed
        }
        restorePosition()
        applyVisibility()
        interfaces.start()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(dismiss), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // An item can be obscured by the camera housing or by a crowded menu bar.
        if !showFloating && anchor == nil {
            toggleDetails(from: .status)
        } else if showFloating {
            floating.orderFrontRegardless()
        }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        dismiss()
        interfaces.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        dismiss()
        restorePosition()
    }

    @objc private func sleep() {
        dismiss()
        interfaces.stop()
    }

    @objc private func wake() {
        model.history = []
        interfaces.start()
        restorePosition()
    }

    private func applyVisibility() {
        if showFloating { floating.orderFrontRegardless() }
        else { floating.orderOut(nil) }
        if showStatus {
            if item == nil {
                let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                status.button?.target = self
                status.button?.action = #selector(statusPressed(_:))
                status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
                status.button?.imagePosition = .imageOnly
                status.button?.imageScaling = .scaleNone
                item = status
            }
            updateStatus(meter.rate)
        } else if let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    private func updateStatus(_ rate: Rate) {
        guard let button = item?.button else { return }
        let image = MeterView.statusImage(for: rate)
        button.image = image
        button.setAccessibilityLabel(image.accessibilityDescription)
    }

    @objc private func statusPressed(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            dismiss()
            makeMenu().popUp(positioning: nil, at: CGPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
        } else {
            toggleDetails(from: .status)
        }
    }

    private func restorePosition() {
        guard let main = NSScreen.main else { return }
        if let saved = defaults.string(forKey: Key.frame) {
            let rect = NSRectFromString(saved)
            if !rect.isEmpty, let screen = NSScreen.screens.first(where: { $0.frame.intersects(rect) }) {
                let edge = defaults.string(forKey: Key.edge).flatMap(Edge.init(rawValue:))
                move(to: .make(center: CGPoint(x: rect.midX, y: rect.midY), edge: edge, in: screen.visibleFrame))
                return
            }
        }
        move(to: .initial(in: main.visibleFrame))
    }

    private func drag(from start: CGPoint, to point: CGPoint) {
        if dragOrigin == nil { dismiss(); dragOrigin = placement }
        guard let dragOrigin, let screen = NSScreen.screens.first(where: { $0.frame.contains(point) })
                ?? floating.screen ?? NSScreen.main else { return }
        move(to: dragOrigin.dragged(from: start, to: point, in: screen.visibleFrame))
    }

    private func savePosition() {
        defaults.set(NSStringFromRect(placement.frame), forKey: Key.frame)
        defaults.set(placement.edge?.rawValue, forKey: Key.edge)
    }

    private func move(to next: Placement) {
        placement = next
        if next.edge != meter.edge {
            meter.edge = next.edge
            backing.layer?.cornerRadius = next.edge == nil ? Placement.pillSize.height / 2 : 6
        }
        floating.setFrame(next.frame, display: true)
        floating.invalidateShadow()
    }

    private func toggleDetails(from source: Anchor) {
        let wasOpen = anchor == source
        dismiss()
        guard !wasOpen else { return }
        anchor = source
        model.reset()
        let panel = OverlayPanel(size: model.size, name: "Speed Lite 应用排行")
        let glass = GlassView(size: model.size, radius: 20)
        let root = RankingView(model: model) { [weak self] in self?.showSettings() }
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        panel.contentView = glass
        glass.fill(with: host)
        details = panel
        placeDetails()
        panel.onCancel = { [weak self] in self?.dismiss() }
        panel.makeKeyAndOrderFront(nil)
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) {
            [weak self] _ in self?.dismiss()
        }
        processes.start()
    }

    private func placeDetails() {
        guard let anchor, let details else { return }
        let window = anchor == .meter ? floating : item?.button?.window
        guard let screen = window?.screen ?? NSScreen.main else { return }
        let fallback = CGRect(x: screen.visibleFrame.maxX - 186, y: screen.visibleFrame.maxY, width: 1, height: 1)
        let rect = Placement.details(size: model.size, near: window?.frame ?? fallback,
                                     edge: anchor == .meter ? placement.edge : .top, in: screen.visibleFrame)
        details.setFrame(rect, display: true)
        details.invalidateShadow()
    }

    @objc private func dismiss() {
        guard anchor != nil else { return }
        anchor = nil
        if let outsideClick { NSEvent.removeMonitor(outsideClick); self.outsideClick = nil }
        processes.stop()
        details?.orderOut(nil)
        details = nil
        model.reset()
        catalog = AppCatalog()
    }

    private func showSettings() {
        guard let view = details?.contentView else { return }
        makeMenu().popUp(positioning: nil, at: CGPoint(x: view.bounds.width - 42, y: view.bounds.height - 42), in: view)
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, checked: Bool = false, key: String = "") {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            entry.target = self
            entry.state = checked ? .on : .off
        }
        add("显示悬浮窗", #selector(toggleFloating), checked: showFloating)
        add("显示菜单栏网速", #selector(toggleStatus), checked: showStatus)
        let loginStatus = SMAppService.mainApp.status
        add(loginStatus == .requiresApproval ? "登录时打开（需批准）…" : "登录时打开",
            #selector(toggleLoginItem(_:)), checked: loginStatus == .enabled)
        menu.addItem(.separator())
        add("重置悬浮窗位置", #selector(resetPosition))
        menu.addItem(.separator())
        add("退出 Speed Lite", #selector(quit), key: "q")
        return menu
    }

    @objc private func toggleFloating() {
        dismiss()
        defaults.set(!showFloating, forKey: Key.floating)
        if !showFloating { defaults.set(true, forKey: Key.status) }
        applyVisibility()
    }

    @objc private func toggleStatus() {
        dismiss()
        defaults.set(!showStatus, forKey: Key.status)
        if !showStatus { defaults.set(true, forKey: Key.floating) }
        applyVisibility()
    }

    @objc private func toggleLoginItem(_ sender: NSMenuItem) {
        dismiss()
        let enable = sender.state != .on
        do {
            let status = try SMAppService.mainApp.setLoginEnabled(enable)
            if status == .requiresApproval {
                showLoginAlert("需要在系统设置中批准", "请在“登录项”中允许 Speed Lite 在登录时打开。")
            } else if (status == .enabled) != enable {
                showLoginAlert("登录项未更新", "请在系统设置中检查 Speed Lite 的登录项状态。")
            }
        } catch {
            let message = enable ? "无法开启登录时打开" : "无法关闭登录时打开"
            showLoginAlert(message, error.localizedDescription)
        }
    }

    private func showLoginAlert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "取消")
        if #available(macOS 14, *) { NSApp.activate() }
        else { NSApp.activate(ignoringOtherApps: true) }
        if alert.runModal() == .alertFirstButtonReturn {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    @objc private func resetPosition() {
        dismiss()
        guard let screen = NSScreen.main else { return }
        defaults.set(true, forKey: Key.floating)
        move(to: .initial(in: screen.visibleFrame))
        savePosition()
        applyVisibility()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
