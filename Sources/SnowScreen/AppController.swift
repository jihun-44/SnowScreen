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
    private var characters: Characters!
    // one snow window for each desktop, so that macOS slides the snow along with that desktop's windows
    private var overlays: [NSWindow] = []
    private var overlayMadeAt = -Double.infinity
    private var cast: NSWindow!     // the cat and visitors: fixed over every desktop, never left behind on one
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
    private var wipedAt = -Double.infinity      // blanked on the way into a full-screen app
    private var slidAt = -Double.infinity       // when a desktop was last seen sliding
    private var slidingFullScreen = false
    private var isFullScreenPassing = false     // one is on its way in or still mostly there: no cat on it
    private var leftFullScreen: Bool?           // whether the slide under way started from a full screen
    private var coveredAt = -Double.infinity    // when this desktop last had nothing to show
    private var lastRead: [WindowSnapshot] = []
    private var polling = WindowPolling()
    private var dock: WindowSnapshot?
    private var dockCheckedAt = -Double.infinity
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
    private var showsCat = UserDefaults.standard.object(forKey: "cat") as? Bool ?? true
    private let catItem = NSMenuItem(title: "고양이", action: #selector(toggleCat), keyEquivalent: "")
    private var cat: Cat?
    private var isFullScreen = false
    private var isAway = false
    private let pileItem = NSMenuItem(title: "창에 눈 쌓기", action: #selector(togglePiling), keyEquivalent: "")

    /// The primary display: CoreGraphics window coordinates start at its top-left corner.
    private var screen: NSScreen? { NSScreen.screens.first }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let renderer = try? Renderer(device: device, pixelFormat: .bgra8Unorm),
              let art = Bundle.main.resourceURL?.appending(path: "art"),
              let characters = try? Characters(art: art)
        else {
            NSLog("SnowScreen: Metal is not available")
            NSApp.terminate(nil)
            return
        }
        (self.device, self.queue, self.renderer, self.characters) = (device, queue, renderer, characters)
        makeCast()
        makeMenu()
        observe()
        start()
        powerStateChanged()
        enableLaunchAtLoginOnce()
    }

    /// A clear window that lets every click through.
    private func makeWindow(level above: Int, behavior: NSWindow.CollectionBehavior) -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + above)
        window.collectionBehavior = behavior
        window.isReleasedWhenClosed = false
        if let screen { window.setFrame(screen.frame, display: false) }
        return window
    }

    private func makeCast() {
        cast = makeWindow(level: 2, behavior: [.canJoinAllSpaces, .stationary, .ignoresCycle])
        cast.contentView?.wantsLayer = true
        cast.contentView?.layer?.addSublayer(characters.layer)
    }

    /// The snow window of the desktop on screen. A full-screen app gets none.
    private func overlay(making: Bool) -> NSWindow? {
        let here = overlays.filter(\.isOnActiveSpace)
        // a desktop that was removed hands its window to another one
        for extra in here.dropFirst() {
            extra.orderOut(nil)
            overlays.removeAll { $0 === extra }
        }
        if let first = here.first { return first }
        let now = CACurrentMediaTime()
        // not mid-switch, and not again before the last one has shown up
        guard making, !isFullScreen, now - spaceChangedAt > 0.3, now - overlayMadeAt > 0.5 else { return nil }
        overlayMadeAt = now
        let window = makeWindow(level: 1, behavior: [.transient, .ignoresCycle])
        window.contentView = OverlayView(device: device)
        window.orderFrontRegardless()
        overlays.append(window)
        return window
    }

    private func closeOverlays() {
        for window in overlays { window.orderOut(nil) }
        overlays = []
        overlayMadeAt = -.infinity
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
        pileItem.target = self
        pileItem.state = pilesSnow ? .on : .off
        menu.addItem(pileItem)
        holidayItem.target = self
        holidayItem.state = showsHoliday ? .on : .off
        menu.addItem(holidayItem)
        catItem.target = self
        catItem.state = showsCat ? .on : .off
        menu.addItem(catItem)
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

    private func observe() {
        let workspace = NSWorkspace.shared.notificationCenter
        let events: [(NotificationCenter, Notification.Name, Selector)] = [
            (workspace, NSWorkspace.willSleepNotification, #selector(willSleep)),
            (workspace, NSWorkspace.didWakeNotification, #selector(didWake)),
            (workspace, NSWorkspace.screensDidSleepNotification, #selector(screensDidSleep)),
            (workspace, NSWorkspace.screensDidWakeNotification, #selector(screensDidWake)),
            (workspace, NSWorkspace.activeSpaceDidChangeNotification, #selector(didChangeSpace)),
            (workspace, NSWorkspace.didLaunchApplicationNotification, #selector(didChangeApps)),
            (workspace, NSWorkspace.didTerminateApplicationNotification, #selector(didChangeApps)),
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
        cast.orderFrontRegardless()
        let link = cast.contentView!.displayLink(target: self, selector: #selector(tick))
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
        closeOverlays()
        cast.orderOut(nil)
    }

    /// Fits the window to the screen and starts the snow over.
    private func makeWorld() -> Bool {
        guard let screen else { return false }
        cast.setFrame(screen.frame, display: false)
        closeOverlays()
        world = SnowWorld(width: Float(screen.frame.width), height: Float(screen.frame.height),
                          topInset: Float(screen.frame.maxY - screen.visibleFrame.maxY),
                          seed: UInt64.random(in: .min ... .max), amount: .normal)
        world?.pilesSnow = pilesSnow
        cat = Cat(width: Float(screen.frame.width), seed: UInt64.random(in: .min ... .max))
        lastTime = nil
        lastCursor = nil
        polling.force()
        return true
    }

    private func dockSurface(of screen: NSScreen) -> WindowSnapshot? {
        guard let settings = UserDefaults(suiteName: "com.apple.dock") else { return nil }
        func ids(_ key: String) -> [String] {
            (settings.array(forKey: key) as? [[String: Any]] ?? []).map {
                ($0["tile-data"] as? [String: Any])?["bundle-identifier"] as? String ?? ""
            }
        }
        let pinned = ids("persistent-apps"), others = ids("persistent-others")
        let recents = settings.object(forKey: "show-recents") as? Bool ?? true ? ids("recent-apps") : []
        let extra = NSWorkspace.shared.runningApplications.filter {
            guard $0.activationPolicy == .regular, let id = $0.bundleIdentifier else { return false }
            return id != "com.apple.finder" && !pinned.contains(id) && !recents.contains(id)
        }
        return Dock.surface(
            screen: SIMD2(Float(screen.frame.width), Float(screen.frame.height)),
            reserved: Float(screen.visibleFrame.minY - screen.frame.minY),
            tile: Float(settings.object(forKey: "tilesize") as? Double ?? 48),
            // Finder and the Trash are always there
            tiles: 2 + pinned.count + extra.count + recents.count + others.count,
            separators: recents.isEmpty ? 1 : 2)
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
            if !isAway {
                present(nil)
                characters.update(cat: nil, visitors: [], height: 0)
            }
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

        let mouseDown = NSEvent.pressedMouseButtons != 0
        let read = polling.read(at: link.timestamp, mouseDown: mouseDown,
                                all: { WindowList.current(excludingPID: getpid()) },
                                only: WindowList.frames(of:))
        if let windows = read {
            if !mouseDown, WindowList.isSliding(from: lastRead, to: windows, screenWidth: world.width) {
                if link.timestamp - slidAt > 0.6 {
                    slidingFullScreen = false
                    polling.force()        // the full-screen window coming in is not known yet
                }
                slidAt = link.timestamp
                polling.noteMovement(at: link.timestamp)
            }
            lastRead = windows
            // the cat stays put while desktops slide: it leaves as soon as a full-screen one comes in,
            // and is back once one going out is more than half gone
            let offset = mouseDown ? nil : WindowList.fullScreenOffset(
                windows, screen: Rect(x: 0, y: 0, w: world.width, h: world.height), topInset: world.topInset)
            if let offset, abs(offset) > 1 {
                let leaving = leftFullScreen ?? isFullScreen
                leftFullScreen = leaving
                isFullScreenPassing = !leaving || abs(offset) < world.width / 2
                if isFullScreenPassing {
                    characters.update(cat: nil, visitors: [], height: 0)
                } else if showsCat {
                    characters.update(cat: cat?.look, visitors: [], height: world.height)
                }
                polling.noteMovement(at: link.timestamp)
            } else {
                // gone altogether, coming out of one: the slide is still held, so bring the cat back here
                if offset == nil, leftFullScreen == true, showsCat {
                    characters.update(cat: cat?.look, visitors: [], height: world.height)
                }
                leftFullScreen = nil
                isFullScreenPassing = false
            }
            if link.timestamp - slidAt < 0.6, windows.contains(where: {
                $0.frame.w >= world.width - 1 && $0.frame.h >= world.height - world.topInset - 1
            }) { slidingFullScreen = true }
        }
        // mid-slide: hold the picture still and leave the snow alone until the desktop has landed.
        // Towards or from a full-screen app, show nothing.
        // shortcut: a swipe held still half-way for over 0.6 s is taken as over
        if link.timestamp - slidAt < 0.6, spaceChangedAt < slidAt {
            if slidingFullScreen, !isResting {
                // the snow stays: its window slides out with the desktop it belongs to
                characters.update(cat: nil, visitors: [], height: 0)
                isResting = true
            }
            world.settle()
            lastTime = nil
            return
        }

        if let windows = read {
            let bounds = Rect(x: 0, y: 0, w: world.width, h: world.height)
            // nothing to show: a full-screen window, or windows covering everything snow could be seen on
            isFullScreen = WindowList.hasFullScreen(windows, screen: bounds, topInset: world.topInset)
            let covered = isFullScreen
                || WindowList.hidesAllSnow(windows, usable: usableArea(of: screen), topInset: world.topInset)
            if covered || Pace.isSwitching(secondsSinceSpaceChange: link.timestamp - wipedAt) {
                // a desktop just arrived at may still show what it had when we left it
                if !isResting || covered && link.timestamp - spaceChangedAt < 1 { present(nil) }
                if covered { coveredAt = link.timestamp }
                isResting = true
            } else if !Pace.isStillCovered(secondsSinceCovered: link.timestamp - coveredAt) {
                // coming back from a rest is not a jolt
                if isResting { world.settle() }
                isResting = false
                if elapsed > 0.5 { world.settle() }   // nor is a gap: a hidden view, a stall
                // the window list may change a moment before or after the desktop-switch notice
                // the Dock stands in front of every window; it has no say in whether the snow rests
                if link.timestamp - dockCheckedAt > 30 {   // asking about every app is not cheap
                    dockCheckedAt = link.timestamp
                    dock = dockSurface(of: screen)
                }
                // the floor last, so the Dock does not wipe the snow lying under it
                let floor = Dock.floor(screen: SIMD2(world.width, world.height))
                if world.sync(windows + (dock.map { [$0] } ?? []) + [floor], spaceChanged: link.timestamp - spaceChangedAt < 1,
                              afterGap: polling.isStale) {
                    polling.noteMovement(at: link.timestamp)
                }
            }
        }
        let frameTime = Pace.step(elapsed: elapsed)
        let ground = world.height - 2            // the floor under the Dock
        let perch = dock?.frame
        if showsHoliday, !isFullScreen {
            holiday.step(dt: frameTime, width: world.width, height: world.height, ground: ground, perch: perch)
        }
        let mouse = NSEvent.mouseLocation
        let cursor = SIMD2(Float(mouse.x - screen.frame.minX), Float(screen.frame.maxY - mouse.y))
        var catLook: Cat.Look?
        if showsCat, !isFullScreen, var pet = cat {
            // real time, not the capped step: at 5 fps it would otherwise live in slow motion
            var none = Holiday(seed: 0)
            if showsHoliday {
                pet.step(dt: Float(min(elapsed, 0.25)), width: world.width, ground: ground, perch: perch,
                         cursor: cursor, holiday: &holiday, calm: isResting)
            } else {
                pet.step(dt: Float(min(elapsed, 0.25)), width: world.width, ground: ground, perch: perch,
                         cursor: cursor, holiday: &none, calm: isResting)
            }
            cat = pet
            catLook = pet.look
            // what it stirs up flies off the pile it stands in
            if !isResting, let kick = pet.kick { world.sweep(at: kick, dx: pet.look.facing * 3) }
        }
        let catMoves = catLook != nil && cat?.isMoving == true
        let visitors = showsHoliday ? holiday.visitors : []
        // resting with nobody passing by: wake only as often as the window list is read
        setFrameRate(isResting && visitors.isEmpty && !catMoves ? 5 : Pace.framesPerSecond(quick: polling.isQuick(at: link.timestamp)),
                     on: link)
        // nobody barges into a full-screen app; over a resting screen they still pass
        let switching = Pace.isSwitching(secondsSinceSpaceChange: link.timestamp - wipedAt)
        characters.update(cat: switching || isFullScreenPassing ? nil : catLook,
                          visitors: isFullScreen || switching || isFullScreenPassing ? [] : visitors,
                          height: world.height)
        if isResting { return }

        if NSEvent.modifierFlags.contains(.option), let last = lastCursor, last != cursor {
            world.sweep(at: cursor, dx: cursor.x - last.x)
        }
        lastCursor = cursor

        world.step(dt: frameTime)
        present(world)
    }

    /// Draws the snow; with no world, clears the screen.
    private func present(_ world: SnowWorld?) {
        guard let view = overlay(making: world != nil)?.contentView as? OverlayView else { return }
        view.fitDrawable()
        guard let drawable = view.metalLayer.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        renderer.draw(world, pass: pass, commandBuffer: buffer,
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
    }

    @objc private func toggleCat() {
        showsCat.toggle()
        UserDefaults.standard.set(showsCat, forKey: "cat")
        catItem.state = showsCat ? .on : .off
    }

    @objc private func togglePiling() {
        pilesSnow.toggle()
        pileItem.state = pilesSnow ? .on : .off
        world?.pilesSnow = pilesSnow
        UserDefaults.standard.set(pilesSnow, forKey: "pilesSnow")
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
        if pauses.isEmpty, world != nil {
            present(nil)
            characters.update(cat: nil, visitors: [], height: 0)
        }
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
        coveredAt = -.infinity      // another desktop: its own windows decide
        polling.force()
        // on the way into a full-screen app, wipe at once; the snow itself is kept. Between desktops nothing blinks.
        guard let world, pauses.isEmpty,
              WindowList.hasFullScreen(WindowList.current(excludingPID: getpid()),
                                       screen: Rect(x: 0, y: 0, w: world.width, h: world.height),
                                       topInset: world.topInset) else { return }
        wipedAt = spaceChangedAt
        present(nil)
        characters.update(cat: nil, visitors: [], height: 0)
        isResting = true
    }

    /// An app came or went, so the Dock may have changed its width.
    @objc private func didChangeApps() { dockCheckedAt = -.infinity }

    @objc private func didChangeScreen() {
        _ = world != nil && makeWorld()
    }
}
