import AppKit
import ServiceManagement
import SnowCore
import SnowRender
import Sparkle

/// Owns the overlay window and the menu bar item, and drives the snow once per frame.
@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    private var device: MTLDevice!
    private var queue: MTLCommandQueue!
    private var renderer: Renderer!
    private var window: NSWindow!
    private var view: OverlayView!
    private var statusItem: NSStatusItem!
    private let toggleItem = NSMenuItem(title: "눈 끄기", action: #selector(toggle), keyEquivalent: "")
    private let blowItem = NSMenuItem(title: "눈 날리기", action: #selector(blow), keyEquivalent: "")

    private var world: SnowWorld?          // nil while the snow is off
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval?
    private var lastCursor: SIMD2<Float>?
    private var pauses: Set<String> = []   // why nothing should run: sleep, screen, lock
    private var isResting = false
    private var spaceChangedAt = -Double.infinity
    private var polling = WindowPolling()
    private var amount = UserDefaults.standard.string(forKey: "amount").flatMap(SnowAmount.init) ?? .normal
    private var amountItems: [NSMenuItem] = []
    private var pilesSnow = UserDefaults.standard.object(forKey: "pilesSnow") as? Bool ?? true
    private let lowPowerItem = NSMenuItem(title: "저전력 모드라 쉬는 중", action: nil, keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "맥 켤 때 자동 실행", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    // a bare binary (swift run) has no feed address, so there is nothing to check
    private lazy var updater = SPUStandardUpdaterController(
        startingUpdater: Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil,
        updaterDelegate: nil, userDriverDelegate: self)
    private var showsHoliday = UserDefaults.standard.object(forKey: "holiday") as? Bool ?? true
    private let holidayItem = NSMenuItem(title: "크리스마스 장식", action: #selector(toggleHoliday), keyEquivalent: "")
    private var holiday = Holiday(seed: UInt64.random(in: .min ... .max))
    private var isFullScreen = false
    private var isAway = false
    private var showsVisitors = false      // visitors are on the resting screen and must be wiped after
    private let pileItem = NSMenuItem(title: "창에 눈 쌓기", action: #selector(togglePiling), keyEquivalent: "")

    /// The primary display: CoreGraphics window coordinates start at its top-left corner.
    private var screen: NSScreen? { NSScreen.screens.first }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let renderer = try? Renderer(device: device, pixelFormat: .bgra8Unorm)
        else {
            NSLog("SnowScreen: Metal is not available")
            NSApp.terminate(nil)
            return
        }
        (self.device, self.queue, self.renderer) = (device, queue, renderer)
        makeWindow()
        makeMenu()
        observe()
        start()
        powerStateChanged()
        enableLaunchAtLoginOnce()
    }

    private func makeWindow() {
        window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        view = OverlayView(device: device)
        window.contentView = view
    }

    private func makeMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "눈 오는 화면")
        let menu = NSMenu()
        menu.autoenablesItems = false
        lowPowerItem.isEnabled = false
        lowPowerItem.isHidden = true
        menu.addItem(lowPowerItem)
        for item in [toggleItem, blowItem] {
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(makeAmountItem())
        pileItem.target = self
        pileItem.state = pilesSnow ? .on : .off
        menu.addItem(pileItem)
        holidayItem.target = self
        holidayItem.state = showsHoliday ? .on : .off
        menu.addItem(holidayItem)
        loginItem.target = self
        menu.addItem(loginItem)
        menu.delegate = self
        let updateItem = NSMenuItem(title: "업데이트 확인…",
                                    action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        updateItem.target = updater
        menu.addItem(updateItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    private func makeAmountItem() -> NSMenuItem {
        let submenu = NSMenu()
        amountItems = zip(SnowAmount.allCases, ["적게", "보통", "많이"]).map { choice, title in
            let item = NSMenuItem(title: title, action: #selector(chooseAmount), keyEquivalent: "")
            item.target = self
            item.representedObject = choice.rawValue
            item.state = choice == amount ? .on : .off
            submenu.addItem(item)
            return item
        }
        let item = NSMenuItem(title: "눈 양", action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    private func observe() {
        let workspace = NSWorkspace.shared.notificationCenter
        let events: [(NotificationCenter, Notification.Name, Selector)] = [
            (workspace, NSWorkspace.willSleepNotification, #selector(willSleep)),
            (workspace, NSWorkspace.didWakeNotification, #selector(didWake)),
            (workspace, NSWorkspace.screensDidSleepNotification, #selector(screensDidSleep)),
            (workspace, NSWorkspace.screensDidWakeNotification, #selector(screensDidWake)),
            (workspace, NSWorkspace.activeSpaceDidChangeNotification, #selector(didChangeSpace)),
            (.default, NSApplication.didChangeScreenParametersNotification, #selector(didChangeScreen)),
        ]
        for (center, name, selector) in events {
            center.addObserver(self, selector: selector, name: name, object: nil)
        }
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(self, selector: #selector(didLock),
                                name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        distributed.addObserver(self, selector: #selector(didUnlock),
                                name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
        // posted on any thread, so hop to the main queue
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.powerStateChanged() }
        }
    }

    private func powerStateChanged() {
        let low = ProcessInfo.processInfo.isLowPowerModeEnabled
        lowPowerItem.isHidden = !low
        if low { pause("power") } else { resume("power") }
    }

    // MARK: running

    private func start() {
        guard makeWorld() else { return }
        window.orderFrontRegardless()
        view.fitDrawable()
        let link = view.displayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = frameRate(Pace.framesPerSecond(quick: false))
        link.isPaused = !pauses.isEmpty
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func frameRate(_ rate: Float) -> CAFrameRateRange {
        CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
    }

    private func setFrameRate(_ rate: Float, on link: CADisplayLink) {
        if link.preferredFrameRateRange.preferred != rate { link.preferredFrameRateRange = frameRate(rate) }
    }

    private func stop() {
        link?.invalidate()
        link = nil
        world = nil
        window.orderOut(nil)
    }

    /// Fits the window to the screen and starts the snow over.
    private func makeWorld() -> Bool {
        guard let screen else { return false }
        window.setFrame(screen.frame, display: false)
        world = SnowWorld(width: Float(screen.frame.width), height: Float(screen.frame.height),
                          topInset: Float(screen.frame.maxY - screen.visibleFrame.maxY),
                          seed: UInt64.random(in: .min ... .max), amount: amount)
        world?.pilesSnow = pilesSnow
        lastTime = nil
        lastCursor = nil
        polling.force()
        return true
    }

    /// The screen without the menu bar and the Dock, in the snow's top-left coordinates.
    private func usableArea(of screen: NSScreen) -> Rect {
        let visible = screen.visibleFrame
        return Rect(x: Float(visible.minX - screen.frame.minX), y: Float(screen.frame.maxY - visible.maxY),
                    w: Float(visible.width), h: Float(visible.height))
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard var world, let screen else { return }
        let anyInput = CGEventType(rawValue: ~0)!
        if Pace.isAway(secondsSinceInput: CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                                                 eventType: anyInput)) {
            if !isAway { present(nil) }
            isAway = true
            setFrameRate(5, on: link)     // just often enough to notice the return
            return
        }
        if isAway {
            isAway = false
            lastTime = nil
            world.settle()
            polling.force()
        }
        self.world = nil          // hand over, so the arrays are changed in place rather than copied
        defer { self.world = world }

        let elapsed = lastTime.map { link.timestamp - $0 } ?? 1 / 60
        lastTime = link.timestamp

        if let windows = polling.read(at: link.timestamp, mouseDown: NSEvent.pressedMouseButtons != 0,
                                      all: { WindowList.current(excludingPID: getpid()) },
                                      only: WindowList.frames(of:)) {
            let bounds = Rect(x: 0, y: 0, w: world.width, h: world.height)
            // nothing to show: a full-screen window, or windows covering everything snow could be seen on
            isFullScreen = WindowList.hasFullScreen(windows, screen: bounds, topInset: world.topInset)
            if isFullScreen
                || WindowList.hidesAllSnow(windows, usable: usableArea(of: screen), topInset: world.topInset) {
                if !isResting { present(nil) }
                isResting = true
            } else {
                // coming back from a rest is not a jolt
                if isResting { world.settle() }
                isResting = false
                if elapsed > 0.5 { world.settle() }   // nor is a gap: a hidden view, a stall
                // the window list may change a moment before or after the desktop-switch notice
                if world.sync(windows, spaceChanged: link.timestamp - spaceChangedAt < 1,
                              afterGap: polling.isStale) {
                    polling.noteMovement(at: link.timestamp)
                }
            }
        }
        let frameTime = Pace.step(elapsed: elapsed)
        let ground = usableArea(of: screen).y + usableArea(of: screen).h
        if showsHoliday, !isFullScreen {
            holiday.step(dt: frameTime, width: world.width, height: world.height, ground: ground)
        }
        let visitors = showsHoliday ? holiday.visitors : []
        // resting with nobody passing by: wake only as often as the window list is read
        setFrameRate(isResting && visitors.isEmpty ? 5 : Pace.framesPerSecond(quick: polling.isQuick(at: link.timestamp)),
                     on: link)
        if isResting {
            // the snow rests behind covering windows, but visitors pass in front of them
            if isFullScreen {
                if showsVisitors { present(nil) }      // nobody barges into a full-screen app
                showsVisitors = false
            } else if !visitors.isEmpty || showsVisitors {
                present(nil, visitors: visitors)
                showsVisitors = !visitors.isEmpty
            }
            return
        }

        let mouse = NSEvent.mouseLocation
        let cursor = SIMD2(Float(mouse.x - screen.frame.minX), Float(screen.frame.maxY - mouse.y))
        if NSEvent.modifierFlags.contains(.option), let last = lastCursor, last != cursor {
            world.sweep(at: cursor, dx: cursor.x - last.x)
        }
        lastCursor = cursor

        world.step(dt: frameTime)
        present(world, visitors: visitors)
    }

    /// Draws the world and any visitors; with neither, clears the screen.
    private func present(_ world: SnowWorld?, visitors: [Holiday.Visitor] = []) {
        view.fitDrawable()
        guard let drawable = view.metalLayer.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        renderer.draw(world, visitors: visitors, pass: pass, commandBuffer: buffer,
                      viewSize: SIMD2(Float(view.bounds.width), Float(view.bounds.height)))
        buffer.present(drawable)
        buffer.commit()
    }

    // MARK: menu

    @objc private func toggle() {
        if world == nil { start() } else { stop() }
        toggleItem.title = world == nil ? "눈 켜기" : "눈 끄기"
        blowItem.isEnabled = world != nil
    }

    @objc private func blow() { world?.blow() }

    @objc private func toggleHoliday() {
        showsHoliday.toggle()
        holidayItem.state = showsHoliday ? .on : .off
        UserDefaults.standard.set(showsHoliday, forKey: "holiday")
        if showsHoliday { holiday = Holiday(seed: UInt64.random(in: .min ... .max)) }
        if !showsHoliday, isResting { present(nil) }
    }

    @objc private func togglePiling() {
        pilesSnow.toggle()
        pileItem.state = pilesSnow ? .on : .off
        world?.pilesSnow = pilesSnow
        UserDefaults.standard.set(pilesSnow, forKey: "pilesSnow")
    }

    @objc private func chooseAmount(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let choice = SnowAmount(rawValue: raw) else { return }
        amount = choice
        world?.amount = choice
        UserDefaults.standard.set(raw, forKey: "amount")
        for item in amountItems { item.state = item === sender ? .on : .off }
    }

    // MARK: launch at login

    /// On by default; after the first success the user's own choice (here or in System Settings) stands.
    private func enableLaunchAtLoginOnce() {
        guard !UserDefaults.standard.bool(forKey: "setUpLaunchAtLogin") else { return }
        if setLaunchAtLogin(true) == nil { UserDefaults.standard.set(true, forKey: "setUpLaunchAtLogin") }
    }

    @discardableResult
    private func setLaunchAtLogin(_ on: Bool) -> Error? {
        var failure: Error?
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            failure = error
        }
        NSLog("SnowScreen: launch at login %d, status %ld, error %@", on ? 1 : 0,
              SMAppService.mainApp.status.rawValue, failure?.localizedDescription ?? "none")
        refreshLoginItem()
        return failure
    }

    /// A dash means macOS is waiting for the user to allow it in System Settings.
    private func refreshLoginItem() {
        switch SMAppService.mainApp.status {
        case .enabled: loginItem.state = .on
        case .requiresApproval: loginItem.state = .mixed
        default: loginItem.state = .off
        }
    }

    func menuWillOpen(_ menu: NSMenu) { refreshLoginItem() }

    @objc private func toggleLaunchAtLogin() {
        if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        } else if let error = setLaunchAtLogin(SMAppService.mainApp.status != .enabled) {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }

    // MARK: updates

    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// With no Dock icon the update window would open behind other apps.
    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                   state: SPUUserUpdateState) {
        NSApp.activate()
    }

    // MARK: system events

    private func pause(_ reason: String) {
        if pauses.isEmpty, world != nil { present(nil) }
        pauses.insert(reason)
        link?.isPaused = true
    }

    private func resume(_ reason: String) {
        guard pauses.remove(reason) != nil, pauses.isEmpty else { return }
        world?.settle()
        lastTime = nil
        polling.force()
        link?.isPaused = false
    }

    @objc private func willSleep() { pause("sleep") }
    @objc private func didWake() { resume("sleep") }
    @objc private func screensDidSleep() { pause("screen") }
    @objc private func screensDidWake() { resume("screen") }
    @objc private func didLock() { pause("lock") }
    @objc private func didUnlock() { resume("lock") }
    @objc private func didChangeSpace() {
        spaceChangedAt = CACurrentMediaTime()
        polling.force()
    }

    @objc private func didChangeScreen() {
        guard world != nil, makeWorld() else { return }
        view.fitDrawable()
    }
}
