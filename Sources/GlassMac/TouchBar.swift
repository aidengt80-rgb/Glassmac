import AppKit
import SwiftUI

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
    private var lightBar: NSTouchBar?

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

    // MARK: Control Strip button

    private func install() {
        guard !installed, isSupported else { return }
        let item = NSCustomTouchBarItem(identifier: trayID)
        let image: NSImage = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "GlassMac") ?? NSImage()
        item.view = NSButton(image: image, target: self, action: #selector(present))
        trayItem = item
        let cls: AnyObject = NSTouchBarItem.self
        _ = cls.perform(NSSelectorFromString("addSystemTrayItem:"), with: item)
        TouchBarController.presenceFunction()?(trayID.rawValue as CFString, true)
        installed = true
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
    }

    typealias PresenceFn = @convention(c) (CFString, Bool) -> Void

    private static func presenceFunction() -> PresenceFn? {
        let path = "/System/Library/PrivateFrameworks/DFRFoundation.framework/Versions/A/DFRFoundation"
        guard let handle = dlopen(path, RTLD_NOW),
              let sym = dlsym(handle, "DFRElementSetControlStripPresenceForIdentifier") else { return nil }
        return unsafeBitCast(sym, to: PresenceFn.self)
    }

    // MARK: The GlassMac Touch Bar

    @objc func present() {
        let tb = NSTouchBar()
        tb.delegate = self
        tb.defaultItemIdentifiers = [playID, titleID, volumeID, .fixedSpaceSmall, toolsID, .fixedSpaceSmall, windowsID]
        bar = tb
        let cls: AnyObject = NSTouchBar.self
        let modern = NSSelectorFromString("presentSystemModalTouchBar:systemTrayItemIdentifier:")
        let older = NSSelectorFromString("presentSystemModalFunctionBar:systemTrayItemIdentifier:")
        if cls.responds(to: modern) {
            _ = cls.perform(modern, with: tb, with: trayID.rawValue)
        } else if cls.responds(to: older) {
            _ = cls.perform(older, with: tb, with: trayID.rawValue)
        }
        titleTimer?.invalidate()
        titleTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.updateTitle() }
    }

    /// Vinyl Mode's light show: play/pause plus bars of light across the whole Touch Bar.
    func presentLightShow() {
        guard isSupported else { return }
        let tb = NSTouchBar()
        tb.delegate = self
        tb.defaultItemIdentifiers = [playID, lightID]
        lightBar = tb
        let cls: AnyObject = NSTouchBar.self
        let modern = NSSelectorFromString("presentSystemModalTouchBar:systemTrayItemIdentifier:")
        let older = NSSelectorFromString("presentSystemModalFunctionBar:systemTrayItemIdentifier:")
        if cls.responds(to: modern) {
            _ = cls.perform(modern, with: tb, with: trayID.rawValue)
        } else if cls.responds(to: older) {
            _ = cls.perform(older, with: tb, with: trayID.rawValue)
        }
    }

    func dismissLightShow() {
        guard let tb = lightBar else { return }
        lightBar = nil
        let cls: AnyObject = NSTouchBar.self
        let modern = NSSelectorFromString("dismissSystemModalTouchBar:")
        let older = NSSelectorFromString("dismissSystemModalFunctionBar:")
        if cls.responds(to: modern) {
            _ = cls.perform(modern, with: tb)
        } else if cls.responds(to: older) {
            _ = cls.perform(older, with: tb)
        }
    }

    private func dismiss() {
        guard let tb = bar else { return }
        let cls: AnyObject = NSTouchBar.self
        let modern = NSSelectorFromString("dismissSystemModalTouchBar:")
        let older = NSSelectorFromString("dismissSystemModalFunctionBar:")
        if cls.responds(to: modern) {
            _ = cls.perform(modern, with: tb)
        } else if cls.responds(to: older) {
            _ = cls.perform(older, with: tb)
        }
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
        case lightID:
            let item = NSCustomTouchBarItem(identifier: identifier)
            item.view = TouchBarLightView(frame: NSRect(x: 0, y: 0, width: 560, height: 30))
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
    @objc private func openApps() { dismiss(); onOpenApps?() }
    @objc private func clipboard() { dismiss(); onOpenClipboard?() }
    @objc private func snapLeft() { _ = WindowManager.shared.apply(.leftHalf) }
    @objc private func snapFull() { _ = WindowManager.shared.apply(.maximize) }
    @objc private func snapRight() { _ = WindowManager.shared.apply(.rightHalf) }

    var onOpenApps: (() -> Void)?
    var onOpenClipboard: (() -> Void)?
}
