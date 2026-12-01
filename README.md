# GlassMac ✨

A customization app for your Mac that adds a "Liquid Glass" look to older macOS versions:

- **Glass top bar**: a floating glass "island" (or a full-width bar in place of the menu bar) showing the current app, CPU, battery, date and time.
- **Glass dock**: your pinned apps plus open apps, with magnify-on-hover, running dots, and right-click to keep, remove or quit.
- **Desktop widgets**: Clock, Calendar, Battery, System and a Sticky Note. They sit behind your windows, and you drag them by their glass.
- **iOS-style Liquid Glass**: clear lens-like glass with twin rim highlights, an inner glow and soft shadows. Adjust clarity (frosted ↔ crystal clear), 7 tint colours, tint strength, corner roundness, light or dark.
- **Version tag**: move the mouse to the bottom-left corner of the screen to see which version you're running.

Works on macOS 11 Big Sur and newer, on Intel Macs (like a 2019 MacBook Pro) and Apple Silicon.
It never touches system files and does **not** need SIP turned off. Everything is undoable.

## Install (about 5 minutes, one time)

1. Copy this `GlassMac` folder onto your Mac (for example to your Desktop).
2. Open **Terminal** (press ⌘ Space, type `Terminal`, press Enter).
3. Type `cd ` (with a space after it), drag the `GlassMac` folder into the Terminal window, and press **Enter**.
4. Type `bash build.sh` and press **Enter**.
   - If a window asks to install "command line developer tools", click **Install**, wait for it to finish, then run `bash build.sh` again.
5. GlassMac opens and shows its settings. Look for the ✨ sparkles in your menu bar any time.

## Getting the full look

1. **Dock** tab → **Hide Mac's own Dock**.
2. **Top Bar** tab → choose **Full width**, then **Auto-hide Mac's menu bar** (macOS asks permission once; click OK). Your app menus still appear when you move the mouse to the very top of the screen.
3. **Look** tab → pick a colour.

To start GlassMac automatically: System Settings → General → Login Items → **+** → choose GlassMac.

## Hiding the bars

The glass top bar and dock **auto-hide** by default: they tuck away off the screen and slide back when you push the mouse to the top or bottom edge. You can switch this off, or hide either bar completely, from the ✨ menu (**Show Top Bar**, **Auto-hide Top Bar**, **Show Dock**, **Auto-hide Dock**) or in Settings.

## Undo everything

Menu bar ✨ → **Quit and restore Mac's Dock & menu bar**.

## What it can't do (and why)

Apple locks the real menu bar and Dock, so no app can restyle them directly without turning off System Integrity Protection, which makes your Mac less safe. GlassMac instead draws its own glass bar, dock and widgets on top and hides Apple's ones out of the way. The glass is built from macOS's real blur, plus a colour tint, a shiny highlight and a bright rim, so it looks close to Apple's Liquid Glass. It doesn't restyle other apps' windows or buttons.

Tip: the 16-inch 2019 MacBook Pro can install macOS 26 Tahoe, which has Apple's real Liquid Glass. The 13-inch and 15-inch 2019 models can't.

## Developers

Plain Swift package (SwiftUI + AppKit, no dependencies). `swift build`, or `open Package.swift` in Xcode.
