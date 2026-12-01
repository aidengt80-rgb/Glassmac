import SwiftUI
import Combine

/// Colour themes for the glass.
enum GlassTint: String, CaseIterable, Identifiable {
    case clear, ocean, lavender, rose, mint, sunset, graphite, walnut, wallpaper

    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    var colors: [Color] {
        switch self {
        case .clear:    return [Color.white.opacity(0.15), Color.white.opacity(0.05)]
        case .ocean:    return [Color(red: 0.20, green: 0.55, blue: 1.00), Color(red: 0.25, green: 0.88, blue: 0.95)]
        case .lavender: return [Color(red: 0.55, green: 0.40, blue: 1.00), Color(red: 0.90, green: 0.55, blue: 1.00)]
        case .rose:     return [Color(red: 1.00, green: 0.40, blue: 0.60), Color(red: 1.00, green: 0.70, blue: 0.55)]
        case .mint:     return [Color(red: 0.20, green: 0.85, blue: 0.65), Color(red: 0.55, green: 0.95, blue: 0.80)]
        case .sunset:   return [Color(red: 1.00, green: 0.50, blue: 0.20), Color(red: 0.95, green: 0.30, blue: 0.55)]
        case .graphite: return [Color(red: 0.25, green: 0.27, blue: 0.30), Color(red: 0.50, green: 0.52, blue: 0.56)]
        case .walnut:   return [Color(red: 0.55, green: 0.33, blue: 0.18), Color(red: 0.85, green: 0.66, blue: 0.35)]
        case .wallpaper: return [Color(red: 0.45, green: 0.55, blue: 0.75), Color(red: 0.70, green: 0.60, blue: 0.80)]  // replaced by real wallpaper colours
        }
    }

    var accent: Color { colors[0] }
}

/// All user settings. Saved automatically to UserDefaults.
final class Prefs: ObservableObject {
    static let shared = Prefs()
    private let d = UserDefaults.standard

    // Look
    @Published var tint: String { didSet { d.set(tint, forKey: "tint") } }
    @Published var glassClarity: Double { didSet { d.set(glassClarity, forKey: "glassClarity") } }
    @Published var glassStrength: Double { didSet { d.set(glassStrength, forKey: "glassStrength") } }
    @Published var cornerRadius: Double { didSet { d.set(cornerRadius, forKey: "cornerRadius") } }
    @Published var appearanceMode: String { didSet { d.set(appearanceMode, forKey: "appearanceMode") } } // auto, light, dark

    // Top bar
    @Published var showTopBar: Bool { didSet { d.set(showTopBar, forKey: "showTopBar") } }
    @Published var autoHideTopBar: Bool { didSet { d.set(autoHideTopBar, forKey: "autoHideTopBar") } }
    @Published var topBarStyle: String { didSet { d.set(topBarStyle, forKey: "topBarStyle") } } // island, full
    @Published var use24Hour: Bool { didSet { d.set(use24Hour, forKey: "use24Hour") } }
    @Published var showDate: Bool { didSet { d.set(showDate, forKey: "showDate") } }
    @Published var showCPU: Bool { didSet { d.set(showCPU, forKey: "showCPU") } }
    @Published var showBattery: Bool { didSet { d.set(showBattery, forKey: "showBattery") } }

    // Dock
    @Published var showDock: Bool { didSet { d.set(showDock, forKey: "showDock") } }
    @Published var autoHideDock: Bool { didSet { d.set(autoHideDock, forKey: "autoHideDock") } }
    @Published var dockIconSize: Double { didSet { d.set(dockIconSize, forKey: "dockIconSize") } }
    @Published var dockMagnify: Bool { didSet { d.set(dockMagnify, forKey: "dockMagnify") } }
    @Published var showRunningApps: Bool { didSet { d.set(showRunningApps, forKey: "showRunningApps") } }
    @Published var pinnedApps: [String] { didSet { d.set(pinnedApps, forKey: "pinnedApps") } }

    // Widgets
    @Published var enabledWidgets: [String] { didSet { d.set(enabledWidgets, forKey: "enabledWidgets") } }
    @Published var wallpaperColors: [Double] { didSet { d.set(wallpaperColors, forKey: "wallpaperColors") } } // r,g,b,r,g,b
    @Published var showDockFolders: Bool { didSet { d.set(showDockFolders, forKey: "showDockFolders") } }
    @Published var showDockHandle: Bool { didSet { d.set(showDockHandle, forKey: "showDockHandle") } }
    // 3.0
    @Published var mediaEnabled: Bool { didSet { d.set(mediaEnabled, forKey: "mediaEnabled") } }
    @Published var showTopBarMedia: Bool { didSet { d.set(showTopBarMedia, forKey: "showTopBarMedia") } }
    @Published var showWindowButtons: Bool { didSet { d.set(showWindowButtons, forKey: "showWindowButtons") } }
    @Published var windowSnapping: Bool { didSet { d.set(windowSnapping, forKey: "windowSnapping") } }
    @Published var windowShortcuts: Bool { didSet { d.set(windowShortcuts, forKey: "windowShortcuts") } }
    @Published var windowGap: Double { didSet { d.set(windowGap, forKey: "windowGap") } }
    @Published var siriGlow: Bool { didSet { d.set(siriGlow, forKey: "siriGlow") } }
    @Published var autoUpdate: Bool { didSet { d.set(autoUpdate, forKey: "autoUpdate") } }
    @Published var noteText: String { didSet { d.set(noteText, forKey: "noteText") } }
    // 4.0
    @Published var dynamicIsland: Bool { didSet { d.set(dynamicIsland, forKey: "dynamicIsland") } }
    @Published var islandStyle: String { didSet { d.set(islandStyle, forKey: "islandStyle") } } // black, glass
    @Published var clipboardHistory: Bool { didSet { d.set(clipboardHistory, forKey: "clipboardHistory") } }
    @Published var weatherCity: String { didSet { d.set(weatherCity, forKey: "weatherCity") } }
    @Published var useCelsius: Bool { didSet { d.set(useCelsius, forKey: "useCelsius") } }
    @Published var showTopBarWeather: Bool { didSet { d.set(showTopBarWeather, forKey: "showTopBarWeather") } }
    @Published var showNetSpeed: Bool { didSet { d.set(showNetSpeed, forKey: "showNetSpeed") } }
    @Published var showKeepAwake: Bool { didSet { d.set(showKeepAwake, forKey: "showKeepAwake") } }
    @Published var menuBarHider: Bool { didSet { d.set(menuBarHider, forKey: "menuBarHider") } }
    @Published var dockLauncherButton: Bool { didSet { d.set(dockLauncherButton, forKey: "dockLauncherButton") } }
    // 4.1
    @Published var showCleanUpButton: Bool { didSet { d.set(showCleanUpButton, forKey: "showCleanUpButton") } }
    @Published var cleanUpMode: String { didSet { d.set(cleanUpMode, forKey: "cleanUpMode") } }
    @Published var cleanUpFinder: Bool { didSet { d.set(cleanUpFinder, forKey: "cleanUpFinder") } }
    @Published var islandAlwaysOn: Bool { didSet { d.set(islandAlwaysOn, forKey: "islandAlwaysOn") } }
    @Published var islandSeconds: Double { didSet { d.set(islandSeconds, forKey: "islandSeconds") } }
    @Published var islandSize: String { didSet { d.set(islandSize, forKey: "islandSize") } }
    @Published var islandMusic: Bool { didSet { d.set(islandMusic, forKey: "islandMusic") } }
    @Published var islandCharging: Bool { didSet { d.set(islandCharging, forKey: "islandCharging") } }
    @Published var islandUpdates: Bool { didSet { d.set(islandUpdates, forKey: "islandUpdates") } }
    @Published var islandKeepAwake: Bool { didSet { d.set(islandKeepAwake, forKey: "islandKeepAwake") } }
    @Published var islandCleanUp: Bool { didSet { d.set(islandCleanUp, forKey: "islandCleanUp") } }
    @Published var islandClipboard: Bool { didSet { d.set(islandClipboard, forKey: "islandClipboard") } }
    @Published var siriPalette: String { didSet { d.set(siriPalette, forKey: "siriPalette") } }
    @Published var siriThickness: Double { didSet { d.set(siriThickness, forKey: "siriThickness") } }
    @Published var siriSpeed: Double { didSet { d.set(siriSpeed, forKey: "siriSpeed") } }
    @Published var siriBrightness: Double { didSet { d.set(siriBrightness, forKey: "siriBrightness") } }
    @Published var cleanUpKeep: [String] { didSet { d.set(cleanUpKeep, forKey: "cleanUpKeep") } }
    @Published var siriLearnedOwners: [String] { didSet { d.set(siriLearnedOwners, forKey: "siriLearnedOwners") } }
    // 4.2
    @Published var widgetSize: String { didSet { d.set(widgetSize, forKey: "widgetSize") } }
    @Published var widgetStyle: String { didSet { d.set(widgetStyle, forKey: "widgetStyle") } }
    @Published var newsSource: String { didSet { d.set(newsSource, forKey: "newsSource") } }
    @Published var countdownTitle: String { didSet { d.set(countdownTitle, forKey: "countdownTitle") } }
    @Published var countdownDate: Double { didSet { d.set(countdownDate, forKey: "countdownDate") } }
    @Published var focusMinutes: Int { didSet { d.set(focusMinutes, forKey: "focusMinutes") } }
    @Published var focusBreakMinutes: Int { didSet { d.set(focusBreakMinutes, forKey: "focusBreakMinutes") } }
    @Published var touchBarButton: Bool { didSet { d.set(touchBarButton, forKey: "touchBarButton") } }
    @Published var worldClocks: [String] { didSet { d.set(worldClocks, forKey: "worldClocks") } }
    // 4.3 Vinyl Mode
    @Published var vinylCrackle: Bool { didSet { d.set(vinylCrackle, forKey: "vinylCrackle") } }
    @Published var vinylCrackleVolume: Double { didSet { d.set(vinylCrackleVolume, forKey: "vinylCrackleVolume") } }
    @Published var vinylRoomGlow: Bool { didSet { d.set(vinylRoomGlow, forKey: "vinylRoomGlow") } }
    @Published var vinylWalnutTheme: Bool { didSet { d.set(vinylWalnutTheme, forKey: "vinylWalnutTheme") } }
    @Published var vinylIdleMinutes: Double { didSet { d.set(vinylIdleMinutes, forKey: "vinylIdleMinutes") } }
    @Published var vinylIdleScreen: Bool { didSet { d.set(vinylIdleScreen, forKey: "vinylIdleScreen") } }
    @Published var vinylWidgetControls: Bool { didSet { d.set(vinylWidgetControls, forKey: "vinylWidgetControls") } }
    // 4.5 Siri colour detection
    @Published var siriBoxRight: Double { didSet { d.set(siriBoxRight, forKey: "siriBoxRight") } }
    @Published var siriBoxTop: Double { didSet { d.set(siriBoxTop, forKey: "siriBoxTop") } }
    @Published var siriBoxSize: Double { didSet { d.set(siriBoxSize, forKey: "siriBoxSize") } }
    @Published var siriColorLearned: Bool { didSet { d.set(siriColorLearned, forKey: "siriColorLearned") } }
    @Published var siriColorThreshold: Double { didSet { d.set(siriColorThreshold, forKey: "siriColorThreshold") } }
    @Published var siriColorProfile: [Double] { didSet { d.set(siriColorProfile, forKey: "siriColorProfile") } }
    // 4.6 Vinyl atmosphere
    @Published var vinylAtmosphere: Bool { didSet { d.set(vinylAtmosphere, forKey: "vinylAtmosphere") } }
    @Published var vinylLevelSource: String { didSet { d.set(vinylLevelSource, forKey: "vinylLevelSource") } }
    @Published var vinylMeters: Bool { didSet { d.set(vinylMeters, forKey: "vinylMeters") } }
    @Published var vinylTouchBar: Bool { didSet { d.set(vinylTouchBar, forKey: "vinylTouchBar") } }
    // 4.8
    @Published var vinylStyle: String { didSet { d.set(vinylStyle, forKey: "vinylStyle") } }   // room, turntable
    @Published var vinylLyrics: Bool { didSet { d.set(vinylLyrics, forKey: "vinylLyrics") } }
    @Published var desktopLyrics: Bool { didSet { d.set(desktopLyrics, forKey: "desktopLyrics") } }
    @Published var lyricsSize: Double { didSet { d.set(lyricsSize, forKey: "lyricsSize") } }
    @Published var albumWallpaper: Bool { didSet { d.set(albumWallpaper, forKey: "albumWallpaper") } }
    @Published var widgetGrid: Bool { didSet { d.set(widgetGrid, forKey: "widgetGrid") } }
    @Published var widgetGridSize: Double { didSet { d.set(widgetGridSize, forKey: "widgetGridSize") } }
    // 5.0: the mood engine
    @Published var moodEnabled: Bool { didSet { d.set(moodEnabled, forKey: "moodEnabled") } }
    @Published var moodSource: String { didSet { d.set(moodSource, forKey: "moodSource") } }   // auto, album, time, weather, wallpaper, fixed
    @Published var moodPreset: String { didSet { d.set(moodPreset, forKey: "moodPreset") } }
    @Published var moodGlass: Bool { didSet { d.set(moodGlass, forKey: "moodGlass") } }
    @Published var moodIsland: Bool { didSet { d.set(moodIsland, forKey: "moodIsland") } }
    @Published var moodTouchBar: Bool { didSet { d.set(moodTouchBar, forKey: "moodTouchBar") } }
    @Published var moodWallpaper: Bool { didSet { d.set(moodWallpaper, forKey: "moodWallpaper") } }
    /// The mood's two glass colours right now (r,g,b,r,g,b). Set by the mood engine, not saved.
    @Published var moodColors: [Double] = []

    var hasLaunchedBefore: Bool {
        get { d.bool(forKey: "hasLaunchedBefore") }
        set { d.set(newValue, forKey: "hasLaunchedBefore") }
    }

    var glassTint: GlassTint { GlassTint(rawValue: tint) ?? .clear }

    /// The two colours of the current tint (uses the sampled wallpaper colours for the Wallpaper tint).
    var tintColors: [Color] {
        // GlassMac 5: the glass follows the mood.
        if moodEnabled && moodGlass && moodColors.count == 6 {
            let c = moodColors
            return [Color(red: c[0], green: c[1], blue: c[2]), Color(red: c[3], green: c[4], blue: c[5])]
        }
        if glassTint == .wallpaper, wallpaperColors.count == 6 {
            let c = wallpaperColors
            return [Color(red: c[0], green: c[1], blue: c[2]), Color(red: c[3], green: c[4], blue: c[5])]
        }
        return glassTint.colors
    }

    var tintAccent: Color { tintColors[0] }

    static let defaultPinned = [
        "com.apple.finder", "com.apple.Safari", "com.apple.mail", "com.apple.Music",
        "com.apple.Photos", "com.apple.Notes", "com.apple.AppStore", "com.apple.systempreferences"
    ]

    init() {
        // Local copy: stored properties can't be read before they are all set.
        let d = UserDefaults.standard
        d.register(defaults: [
            "tint": "clear",
            "glassClarity": 0.6,
            "glassStrength": 0.5,
            "cornerRadius": 28.0,
            "appearanceMode": "auto",
            "showTopBar": true,
            "topBarStyle": "island",
            "autoHideTopBar": true,
            "autoHideDock": true,
            "use24Hour": false,
            "showDate": true,
            "showCPU": true,
            "showBattery": true,
            "showDock": true,
            "dockIconSize": 48.0,
            "dockMagnify": true,
            "showRunningApps": true,
            "pinnedApps": Prefs.defaultPinned,
            "enabledWidgets": ["greeting", "nowPlaying", "clock", "calendar"],
            "wallpaperColors": [Double](),
            "showDockFolders": true,
            "autoUpdate": true,
            "mediaEnabled": true,
            "showTopBarMedia": true,
            "showWindowButtons": true,
            "windowSnapping": true,
            "windowShortcuts": true,
            "windowGap": 8.0,
            "siriGlow": true,
            "showDockHandle": true,
            "noteText": "Click here to type a note ✏️",
            "dynamicIsland": true,
            "islandStyle": "black",
            "clipboardHistory": true,
            "weatherCity": "",
            "useCelsius": Locale.current.usesMetricSystem,
            "showTopBarWeather": true,
            "showNetSpeed": false,
            "showKeepAwake": true,
            "menuBarHider": false,
            "dockLauncherButton": true,
            "showCleanUpButton": true,
            "cleanUpMode": "quit",
            "cleanUpFinder": true,
            "islandAlwaysOn": false,
            "islandSeconds": 3.5,
            "islandSize": "regular",
            "islandMusic": true,
            "islandCharging": true,
            "islandUpdates": true,
            "islandKeepAwake": true,
            "islandCleanUp": true,
            "islandClipboard": true,
            "siriPalette": "apple",
            "siriThickness": 1.0,
            "siriSpeed": 1.0,
            "siriBrightness": 1.0,
            "cleanUpKeep": [String](),
            "siriLearnedOwners": [String](),
            "widgetSize": "regular",
            "widgetStyle": "glass",
            "newsSource": "bbc",
            "countdownTitle": "Summer holidays",
            "countdownDate": Date().addingTimeInterval(30 * 86400).timeIntervalSince1970,
            "focusMinutes": 25,
            "focusBreakMinutes": 5,
            "touchBarButton": true,
            "worldClocks": ["America/New_York", "Europe/London", "Asia/Tokyo"],
            "vinylCrackle": true,
            "vinylCrackleVolume": 0.35,
            "vinylRoomGlow": true,
            "vinylWalnutTheme": true,
            "vinylIdleMinutes": 3.0,
            "vinylIdleScreen": true,
            "vinylWidgetControls": true,
            "siriBoxRight": 28.0,
            "siriBoxTop": 28.0,
            "siriBoxSize": 66.0,
            "siriColorLearned": false,
            "siriColorThreshold": 0.2,
            "siriColorProfile": [Double](),
            "vinylAtmosphere": true,
            "vinylLevelSource": "beat",
            "vinylMeters": true,
            "vinylTouchBar": true,
            "vinylStyle": "room",
            "vinylLyrics": true,
            "desktopLyrics": false,
            "lyricsSize": 1.0,
            "albumWallpaper": false,
            "widgetGrid": true,
            "widgetGridSize": 24.0,
            "moodEnabled": true,
            "moodSource": "auto",
            "moodPreset": "lofi",
            "moodGlass": true,
            "moodIsland": true,
            "moodTouchBar": true,
            "moodWallpaper": false
        ])
        tint = d.string(forKey: "tint") ?? "clear"
        glassClarity = d.double(forKey: "glassClarity")
        glassStrength = d.double(forKey: "glassStrength")
        cornerRadius = d.double(forKey: "cornerRadius")
        appearanceMode = d.string(forKey: "appearanceMode") ?? "auto"
        showTopBar = d.bool(forKey: "showTopBar")
        topBarStyle = d.string(forKey: "topBarStyle") ?? "island"
        autoHideTopBar = d.bool(forKey: "autoHideTopBar")
        autoHideDock = d.bool(forKey: "autoHideDock")
        use24Hour = d.bool(forKey: "use24Hour")
        showDate = d.bool(forKey: "showDate")
        showCPU = d.bool(forKey: "showCPU")
        showBattery = d.bool(forKey: "showBattery")
        showDock = d.bool(forKey: "showDock")
        dockIconSize = d.double(forKey: "dockIconSize")
        dockMagnify = d.bool(forKey: "dockMagnify")
        showRunningApps = d.bool(forKey: "showRunningApps")
        pinnedApps = d.stringArray(forKey: "pinnedApps") ?? Prefs.defaultPinned
        enabledWidgets = d.stringArray(forKey: "enabledWidgets") ?? []
        wallpaperColors = (d.array(forKey: "wallpaperColors") as? [Double]) ?? []
        showDockFolders = d.bool(forKey: "showDockFolders")
        autoUpdate = d.bool(forKey: "autoUpdate")
        mediaEnabled = d.bool(forKey: "mediaEnabled")
        showTopBarMedia = d.bool(forKey: "showTopBarMedia")
        showWindowButtons = d.bool(forKey: "showWindowButtons")
        windowSnapping = d.bool(forKey: "windowSnapping")
        windowShortcuts = d.bool(forKey: "windowShortcuts")
        windowGap = d.double(forKey: "windowGap")
        siriGlow = d.bool(forKey: "siriGlow")

        showDockHandle = d.bool(forKey: "showDockHandle")
        noteText = d.string(forKey: "noteText") ?? ""
        dynamicIsland = d.bool(forKey: "dynamicIsland")
        islandStyle = d.string(forKey: "islandStyle") ?? "black"
        clipboardHistory = d.bool(forKey: "clipboardHistory")
        weatherCity = d.string(forKey: "weatherCity") ?? ""
        useCelsius = d.bool(forKey: "useCelsius")
        showTopBarWeather = d.bool(forKey: "showTopBarWeather")
        showNetSpeed = d.bool(forKey: "showNetSpeed")
        showKeepAwake = d.bool(forKey: "showKeepAwake")
        menuBarHider = d.bool(forKey: "menuBarHider")
        dockLauncherButton = d.bool(forKey: "dockLauncherButton")
        showCleanUpButton = d.bool(forKey: "showCleanUpButton")
        cleanUpMode = d.string(forKey: "cleanUpMode") ?? "quit"
        cleanUpFinder = d.bool(forKey: "cleanUpFinder")
        islandAlwaysOn = d.bool(forKey: "islandAlwaysOn")
        islandSeconds = d.double(forKey: "islandSeconds")
        islandSize = d.string(forKey: "islandSize") ?? "regular"
        islandMusic = d.bool(forKey: "islandMusic")
        islandCharging = d.bool(forKey: "islandCharging")
        islandUpdates = d.bool(forKey: "islandUpdates")
        islandKeepAwake = d.bool(forKey: "islandKeepAwake")
        islandCleanUp = d.bool(forKey: "islandCleanUp")
        islandClipboard = d.bool(forKey: "islandClipboard")
        siriPalette = d.string(forKey: "siriPalette") ?? "apple"
        siriThickness = d.double(forKey: "siriThickness")
        siriSpeed = d.double(forKey: "siriSpeed")
        siriBrightness = d.double(forKey: "siriBrightness")
        cleanUpKeep = d.stringArray(forKey: "cleanUpKeep") ?? []
        siriLearnedOwners = d.stringArray(forKey: "siriLearnedOwners") ?? []
        widgetSize = d.string(forKey: "widgetSize") ?? "regular"
        widgetStyle = d.string(forKey: "widgetStyle") ?? "glass"
        newsSource = d.string(forKey: "newsSource") ?? "bbc"
        countdownTitle = d.string(forKey: "countdownTitle") ?? "Summer holidays"
        countdownDate = d.double(forKey: "countdownDate")
        focusMinutes = d.integer(forKey: "focusMinutes")
        focusBreakMinutes = d.integer(forKey: "focusBreakMinutes")
        touchBarButton = d.bool(forKey: "touchBarButton")
        worldClocks = d.stringArray(forKey: "worldClocks") ?? []
        vinylCrackle = d.bool(forKey: "vinylCrackle")
        vinylCrackleVolume = d.double(forKey: "vinylCrackleVolume")
        vinylRoomGlow = d.bool(forKey: "vinylRoomGlow")
        vinylWalnutTheme = d.bool(forKey: "vinylWalnutTheme")
        vinylIdleMinutes = d.double(forKey: "vinylIdleMinutes")
        vinylIdleScreen = d.bool(forKey: "vinylIdleScreen")
        vinylWidgetControls = d.bool(forKey: "vinylWidgetControls")
        siriBoxRight = d.double(forKey: "siriBoxRight")
        siriBoxTop = d.double(forKey: "siriBoxTop")
        siriBoxSize = d.double(forKey: "siriBoxSize")
        siriColorLearned = d.bool(forKey: "siriColorLearned")
        siriColorThreshold = d.double(forKey: "siriColorThreshold")
        siriColorProfile = (d.array(forKey: "siriColorProfile") as? [Double]) ?? []
        vinylAtmosphere = d.bool(forKey: "vinylAtmosphere")
        vinylLevelSource = d.string(forKey: "vinylLevelSource") ?? "beat"
        vinylMeters = d.bool(forKey: "vinylMeters")
        vinylTouchBar = d.bool(forKey: "vinylTouchBar")
        vinylStyle = d.string(forKey: "vinylStyle") ?? "room"
        vinylLyrics = d.bool(forKey: "vinylLyrics")
        desktopLyrics = d.bool(forKey: "desktopLyrics")
        lyricsSize = d.double(forKey: "lyricsSize")
        albumWallpaper = d.bool(forKey: "albumWallpaper")
        widgetGrid = d.bool(forKey: "widgetGrid")
        widgetGridSize = d.double(forKey: "widgetGridSize")
        moodEnabled = d.bool(forKey: "moodEnabled")
        moodSource = d.string(forKey: "moodSource") ?? "auto"
        moodPreset = d.string(forKey: "moodPreset") ?? "lofi"
        moodGlass = d.bool(forKey: "moodGlass")
        moodIsland = d.bool(forKey: "moodIsland")
        moodTouchBar = d.bool(forKey: "moodTouchBar")
        moodWallpaper = d.bool(forKey: "moodWallpaper")

        // First launch of 3.0: put the new Now Playing widget on the desktop once.
        if !d.bool(forKey: "migratedTo3") {
            d.set(true, forKey: "migratedTo3")
            if !enabledWidgets.contains("nowPlaying") {
                enabledWidgets.append("nowPlaying")
                d.set(enabledWidgets, forKey: "enabledWidgets")
            }
        }

        // First launch of 4.0: add the Weather widget once.
        if !d.bool(forKey: "migratedTo4") {
            d.set(true, forKey: "migratedTo4")
            if !enabledWidgets.contains("weather") {
                enabledWidgets.append("weather")
                d.set(enabledWidgets, forKey: "enabledWidgets")
            }
        }
    }

    func isWidgetOn(_ kind: WidgetKind) -> Bool { enabledWidgets.contains(kind.rawValue) }

    func setWidget(_ kind: WidgetKind, on: Bool) {
        if on {
            if !enabledWidgets.contains(kind.rawValue) { enabledWidgets.append(kind.rawValue) }
        } else {
            enabledWidgets.removeAll { $0 == kind.rawValue }
        }
    }
}
