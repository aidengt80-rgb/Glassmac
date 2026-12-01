import AppKit
import SwiftUI
import ObjectiveC

/// A GlassMac button in the Touch Bar's Control Strip (next to Siri). Tap it for a GlassMac
/// Touch Bar: music controls, volume, Clean Up, apps, Keep Awake and window snapping.
/// Uses the same macOS hooks as MTMR and Pock. If macOS doesn't offer them, nothing happens.
final class TouchBarController: NSObject, NSTouchBarDelegate {
    static let shared = TouchBarController()

    private let trayID = NSTouchBarItem.Identifier("com.glassmac.tray")
    private let playID = NSTouchBarItem.Identifier("com.glassmac.play")
    private let titleID = NSTouchBarItem.Identifier("com.glassmac.title")
    private let volumeID = NSTouchBarItem.Identifier("com.glassmac.volume")
    private let toolsID = NSTouchBarItem.Identifier("com.glassmac.tools")
    private let windowsID = NSTouchBarItem.Identifier("com.glassmac.windows")
    private let lightID = NSTouchBarItem.Identifier("com.glassmac.lights")
    private let lightPlayID = NSTouchBarItem.Identifier("com.glassmac.lightplay")
    private let lightMoreID = NSTouchBarItem.Identifier("com.glassmac.lightmore")
    private var lightBar: NSTouchBar?
    private var testTimer: Timer?

    private var trayItem: NSCustomTouchBarItem?
    private var bar: NSTouchBar?
    private var titleField: NSTextField?
    private var installed = false
    private var titleTimer: Timer?

    /// True on Macs with a Touch Bar and a macOS that offers the Control Strip hooks.
    var isSupported: Bool {
        let cls: AnyObject = NSTouchBarItem.self
        return cls.responds(to: NSSelectorFromString("addSystemTrayItem:")) && TouchBarController.presenceFunction() != nil
    }

    func setEnabled(_ on: Bool) {
        if on { install() } else { uninstall() }
    }

    // MARK: Log (~/Library/Logs/GlassMac-touchbar.log)

    static let logURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/GlassMac-touchbar.log")

    static func log(_ text: String) {
        let stamp: String = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let line: String = "[" + stamp + "] " + text + "\n"
        guard let data = line.data(using: .utf8) else { return }
        let url: URL = TouchBarController.logURL
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(data)
            h.closeFile()
        } else {
            try? data.write(to: url)
        }
    }

    /// Writes what this Mac offers, so a log shows straight away why something might not work.
    func logCapabilities() {
        let tbItem: AnyObject = NSTouchBarItem.self
        let tb: AnyObject = NSTouchBar.self
        let names: [String] = ["presentSystemModalTouchBar:placement:systemTrayItemIdentifier:",
                               "presentSystemModalTouchBar:systemTrayItemIdentifier:",
                               "presentSystemModalFunctionBar:systemTrayItemIdentifier:",
                               "dismissSystemModalTouchBar:",
                               "minimizeSystemModalTouchBar:"]
        var lines: [String] = []
        lines.append("macOS " + ProcessInfo.processInfo.operatingSystemVersionString)
        lines.append("addSystemTrayItem: " + (tbItem.responds(to: NSSelectorFromString("addSystemTrayItem:")) ? "yes" : "NO"))
        lines.append("DFRElementSetControlStripPresenceForIdentifier: " + (TouchBarController.presenceFunction() != nil ? "yes" : "NO"))
        for n in names {
            lines.append(n + " " + (tb.responds(to: NSSelectorFromString(n)) ? "yes" : "NO"))
        }
        TouchBarController.log("Capabilities: " + lines.joined(separator: " | "))
    }

    // MARK: Control Strip button

    private func install() {
        guard !installed else { return }
        guard isSupported else {
            TouchBarController.log("install: not supported on this Mac")
            logCapabilities()
            return
        }
        let item = NSCustomTouchBarItem(identifier: trayID)
        let image: NSImage = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "GlassMac") ?? NSImage()
        item.view = NSButton(image: image, target: self, action: #selector(present))
        trayItem = item
        let cls: AnyObject = NSTouchBarItem.self
        _ = cls.perform(NSSelectorFromString("addSystemTrayItem:"), with: item)
        TouchBarController.presenceFunction()?(trayID.rawValue as CFString, true)
        TouchBarController.closeBoxFunction()?(true)
        installed = true
        TouchBarController.log("install: ✨ button added to the Control Strip")
        logCapabilities()
    }

    private func uninstall() {
        guard installed else { return }
        TouchBarController.presenceFunction()?(trayID.rawValue as CFString, false)
        let cls: AnyObject = NSTouchBarItem.self
        if let item = trayItem, cls.responds(to: NSSelectorFromString("removeSystemTrayItem:")) {
            _ = cls.perform(NSSelectorFromString("removeSystemTrayItem:"), with: item)
        }
        trayItem = nil
        installed = false
        TouchBarController.log("uninstall: ✨ button removed")
    }

    typealias PresenceFn = @convention(c) (CFString, Bool) -> Void

    typealias CloseBoxFn = @convention(c) (Bool) -> Void
    typealias Present3Fn = @convention(c) (AnyObject, Selector, NSTouchBar, Int64, NSString) -> Void

    private static func dfrSymbol(_ name: String) -> UnsafeMutableRawPointer? {
        let path = "/System/Library/PrivateFrameworks/DFRFoundation.framework/Versions/A/DFRFoundation"
        guard let handle = dlopen(path, RTLD_NOW) else { return nil }
        return dlsym(handle, name)
    }

    private static func presenceFunction() -> PresenceFn? {
        guard let sym = dfrSymbol("DFRElementSetControlStripPresenceForIdentifier") else { return nil }
        return unsafeBitCast(sym, to: PresenceFn.self)
    }

    private static func closeBoxFunction() -> CloseBoxFn? {
        guard let sym = dfrSymbol("DFRSystemModalShowsCloseBoxWhenFrontMost") else { return nil }
        return unsafeBitCast(sym, to: CloseBoxFn.self)
    }

    /// Shows a bar over the whole Touch Bar. Tries the call MTMR and Pock use first, then older ones.
    @discardableResult
    private func presentModal(_ tb: NSTouchBar, what: String, closeBox: Bool = true) -> Bool {
        if !installed { install() }
        // The ✕ on the left: shown for the controls, hidden so the light show runs edge to edge.
        TouchBarController.closeBoxFunction()?(closeBox)
        let cls: AnyObject = NSTouchBar.self
        let three = NSSelectorFromString("presentSystemModalTouchBar:placement:systemTrayItemIdentifier:")
        let modern = NSSelectorFromString("presentSystemModalTouchBar:systemTrayItemIdentifier:")
        let older = NSSelectorFromString("presentSystemModalFunctionBar:systemTrayItemIdentifier:")
        let tray: NSString = trayID.rawValue as NSString
        if let m = class_getClassMethod(NSTouchBar.self, three) {
            let fn = unsafeBitCast(method_getImplementation(m), to: Present3Fn.self)
            fn(NSTouchBar.self, three, tb, 1, tray)
            TouchBarController.log(what + ": shown with placement call")
            return true
        }
        if cls.responds(to: modern) {
            _ = cls.perform(modern, with: tb, with: tray)
            TouchBarController.log(what + ": shown with presentSystemModalTouchBar")
            return true
        }
        if cls.responds(to: older) {
            _ = cls.perform(older, with: tb, with: tray)
            TouchBarController.log(what + ": shown with presentSystemModalFunctionBar")
            return true
        }
        TouchBarController.log(what + ": FAILED, macOS offers no way to show a bar")
        return false
    }

    private func dismissModal(_ tb: NSTouchBar) {
        let cls: AnyObject = NSTouchBar.self
        let modern = NSSelectorFromString("dismissSystemModalTouchBar:")
        let older = NSSelectorFromString("dismissSystemModalFunctionBar:")
        if cls.responds(to: modern) {
            _ = cls.perform(modern, with: tb)
        } else if cls.responds(to: older) {
            _ = cls.perform(older, with: tb)
        }
    }

    // MARK: The GlassMac Touch Bar

    @objc func present() {
        let note: String = VinylMode.shared.isOn ? " (Vinyl Mode is on, showing the light show)" : ""
        TouchBarController.log("✨ tapped\(note)")
        if VinylMode.shared.isOn && Prefs.shared.vinylTouchBar {
            presentLightShow()
            return
        }
        showFullBar()
    }

    private func showFullBar() {
        let tb = NSTouchBar()
        tb.delegate = self
        tb.defaultItemIdentifiers = [playID, titleID, volumeID, .fixedSpaceSmall, toolsID, .fixedSpaceSmall, windowsID]
        bar = tb
        presentModal(tb, what: "Full bar", closeBox: true)
        titleTimer?.invalidate()
        titleTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.updateTitle() }
    }

    /// Vinyl Mode's light show: a diffused glow across the whole Touch Bar.
    func presentLightShow() {
        let sup: String = isSupported ? "yes" : "NO"
        let inst: String = installed ? "yes" : "no"
        TouchBarController.log("Light show requested. Supported: \(sup), button installed: \(inst)")
        guard isSupported else { logCapabilities(); return }
        if let old = lightBar { dismissModal(old) }
        let tb = NSTouchBar()
        tb.delegate = self
        // Only the glow, so it runs edge to edge. Tap = play/pause, swipe = skip, hold = controls.
        tb.defaultItemIdentifiers = [lightID]
        lightBar = tb
        presentModal(tb, what: "Light show", closeBox: false)
    }

    func dismissLightShow() {
        testTimer?.invalidate()
        guard let tb = lightBar else { return }
        lightBar = nil
        dismissModal(tb)
        TouchBarController.log("Light show closed")
    }

    /// From Settings: shows the light show for 8 seconds, even without Vinyl Mode.
    func testLightShow() {
        TouchBarController.log("---- Test button pressed ----")
        logCapabilities()
        MusicLevel.shared.setRunning(true)
        presentLightShow()
        testTimer?.invalidate()
        testTimer = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in
            guard !VinylMode.shared.isOn else { return }
            self?.dismissLightShow()
            MusicLevel.shared.setRunning(false)
        }
    }

    private func dismiss() {
        guard let tb = bar else { return }
        dismissModal(tb)
        titleTimer?.invalidate()
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        switch identifier {
        case playID:
            return group(identifier, [
                button("backward.fill", #selector(prev)),
                button("playpause.fill", #selector(playPause)),
                button("forward.fill", #selector(next))
            ])
        case lightPlayID:
            let item = NSCustomTouchBarItem(identifier: identifier)
            let b = button("playpause.fill", #selector(playPause))
            b.widthAnchor.constraint(equalToConstant: 44).isActive = true
            item.view = b
            return item
        case lightMoreID:
            let item = NSCustomTouchBarItem(identifier: identifier)
            let b = button("slider.horizontal.3", #selector(showControlsFromLights))
            b.widthAnchor.constraint(equalToConstant: 44).isActive = true
            item.view = b
            return item
        case lightID:
            // Stretches as wide as the Touch Bar allows (it asks for far more than fits, gently).
            let item = NSCustomTouchBarItem(identifier: identifier)
            let view = TouchBarLightView(frame: NSRect(x: 0, y: 0, width: 1000, height: 30))
            view.onHold = { [weak self] in self?.showControlsFromLights() }
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(greaterThanOrEqualToConstant: 300).isActive = true
            let want = view.widthAnchor.constraint(equalToConstant: 1100)
            want.priority = NSLayoutConstraint.Priority(500)
            want.isActive = true
            view.heightAnchor.constraint(equalToConstant: 30).isActive = true
            item.view = view
            item.visibilityPriority = .high
            TouchBarController.log("Light view made")
            return item
        case titleID:
            let item = NSCustomTouchBarItem(identifier: identifier)
            let field = NSTextField(labelWithString: "")
            field.font = NSFont.systemFont(ofSize: 13, weight: .medium)
            field.lineBreakMode = .byTruncatingTail
            field.widthAnchor.constraint(lessThanOrEqualToConstant: 170).isActive = true
            titleField = field
            updateTitle()
            item.view = field
            return item
        case volumeID:
            let item = NSSliderTouchBarItem(identifier: identifier)
            item.slider.minValue = 0
            item.slider.maxValue = 100
            item.slider.doubleValue = AudioMixer.shared.output
            item.slider.widthAnchor.constraint(equalToConstant: 130).isActive = true
            item.minimumValueAccessory = NSSliderAccessory(image: NSImage(systemSymbolName: "speaker.fill", accessibilityDescription: nil) ?? NSImage())
            item.maximumValueAccessory = NSSliderAccessory(image: NSImage(systemSymbolName: "speaker.wave.3.fill", accessibilityDescription: nil) ?? NSImage())
            item.target = self
            item.action = #selector(volumeChanged(_:))
            return item
        case toolsID:
            return group(identifier, [
                button("opticaldisc", #selector(vinyl)),
                button("wind", #selector(cleanUp)),
                button("square.grid.3x3.fill", #selector(openApps)),
                button("eye", #selector(keepAwake)),
                button("doc.on.clipboard", #selector(clipboard))
            ])
        case windowsID:
            return group(identifier, [
                button("arrow.left.to.line", #selector(snapLeft)),
                button("arrow.up.left.and.arrow.down.right", #selector(snapFull)),
                button("arrow.right.to.line", #selector(snapRight))
            ])
        default:
            return nil
        }
    }

    private func button(_ symbol: String, _ action: Selector) -> NSButton {
        let image: NSImage = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage()
        let b = NSButton(image: image, target: self, action: action)
        b.bezelColor = NSColor.white.withAlphaComponent(0.12)
        return b
    }

    private func group(_ id: NSTouchBarItem.Identifier, _ views: [NSView]) -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: id)
        let stack = NSStackView(views: views)
        stack.spacing = 6
        item.view = stack
        return item
    }

    private func updateTitle() {
        let m = MediaController.shared
        titleField?.stringValue = m.hasTrack ? (m.title + " · " + m.artist) : "GlassMac ✨"
    }

    // MARK: Actions

    @objc private func prev() { MediaController.shared.previous() }
    @objc private func playPause() { MediaController.shared.playPause() }
    @objc private func next() { MediaController.shared.next() }
    @objc private func volumeChanged(_ sender: NSSliderTouchBarItem) { AudioMixer.shared.setOutput(sender.slider.doubleValue) }
    @objc private func cleanUp() { CleanUp.run() }
    @objc private func vinyl() { VinylMode.shared.toggle() }
    @objc private func keepAwake() { KeepAwake.shared.toggle() }
    @objc func showControlsFromLights() {
        if let tb = lightBar { dismissModal(tb) }
        lightBar = nil
        showFullBar()
    }
    @objc private func openApps() { dismiss(); onOpenApps?() }
    @objc private func clipboard() { dismiss(); onOpenClipboard?() }
    @objc private func snapLeft() { _ = WindowManager.shared.apply(.leftHalf) }
    @objc private func snapFull() { _ = WindowManager.shared.apply(.maximize) }
    @objc private func snapRight() { _ = WindowManager.shared.apply(.rightHalf) }

    var onOpenApps: (() -> Void)?
    var onOpenClipboard: (() -> Void)?
}
