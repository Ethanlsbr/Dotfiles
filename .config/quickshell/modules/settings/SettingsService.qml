pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Settings window open state + active pane, and the settings search index.
// External control: `qs ipc call settings open appearance`
Singleton {
    id: root

    property string settingsPane: "wifi"
    property bool   settingsOpen: false

    // `view` (optional) opens a pane's sub-page ("theme", "installed", …):
    // the pane picks it up on creation, or via viewRequestTick if it's
    // already showing.
    function openSettings(pane, view) {
        requestedPane = view ? pane : ""
        requestedView = view || ""
        settingsPane = pane
        settingsOpen = true
        if (view) viewRequestTick++
    }
    property string requestedPane: ""
    property string requestedView: ""
    property int    viewRequestTick: 0
    // For panes with sub-pages: the requested view for `pane` (consumed), or null.
    function takeView(pane) {
        if (requestedPane !== pane) return null
        requestedPane = ""
        return requestedView
    }

    IpcHandler {
        target: "settings"
        function open(pane: string) { root.openSettings(pane || "wifi") }
        function close() { root.settingsOpen = false }
    }

    // ── Search ───────────────────────────────────────────────────────────
    // Pane titles + icons (same as the nav rail).
    readonly property var paneInfo: ({
        profile:    { label: "Your profile",    icon: "\uf007" },
        wifi:       { label: "Wi-Fi",           icon: "\uf1eb" },
        bluetooth:  { label: "Bluetooth",       icon: "\uf294" },
        monitor:    { label: "Monitors",        icon: "\uf108" },
        audio:      { label: "Sound",           icon: "\uf028" },
        apps:       { label: "Applications",    icon: "\udb80\udc3b" },
        battery:    { label: "Battery & power", icon: "\udb80\udc79" },
        weather:    { label: "Weather",         icon: "\uf0c2" },
        wallpaper:  { label: "Wallpaper",       icon: "\uf03e" },
        appearance: { label: "Appearance",      icon: "\udb80\udf5c" },
        system:     { label: "About",           icon: "\uf109" }
    })

    // Searchable entries: where each setting lives + words people may type.
    readonly property var searchIndex: [
        { pane: "profile",    title: "Your profile",           keys: "account user name login" },
        { pane: "profile",    title: "Profile picture",        keys: "avatar photo image change remove" },
        { pane: "profile",    title: "Groups and user ID",     keys: "uid gid group shell home session" },

        { pane: "wifi",       title: "Wi-Fi",                  keys: "wireless network internet radio on off" },
        { pane: "wifi",       title: "Saved networks",         keys: "known forget wifi profile" },
        { pane: "wifi",       title: "Available networks",     keys: "scan connect nearby wifi password nmtui" },
        { pane: "wifi",       title: "Enterprise Wi-Fi",       keys: "eduroam 802.1x eap peap ttls identity" },

        { pane: "bluetooth",  title: "Bluetooth",              keys: "on off adapter wireless" },
        { pane: "bluetooth",  title: "Pair a device",          keys: "bluetooth connect headphones mouse keyboard scan nearby blueman" },
        { pane: "bluetooth",  title: "Discoverable",           keys: "bluetooth visible find this computer" },
        { pane: "bluetooth",  title: "Trust or forget devices", keys: "bluetooth paired auto reconnect remove" },

        { pane: "monitor",    title: "Monitors",               keys: "display screen external" },
        { pane: "monitor",    title: "Arrangement",            keys: "display position layout drag primary monitor" },
        { pane: "monitor",    title: "Resolution and refresh rate", keys: "display mode hz monitor" },
        { pane: "monitor",    title: "Display scale",          keys: "monitor hidpi zoom hyprland" },
        { pane: "monitor",    title: "Orientation",            keys: "rotate rotation portrait landscape display" },
        { pane: "monitor",    title: "Identify displays",      keys: "number monitor which screen" },
        { pane: "monitor",    title: "Turn a display on or off", keys: "disable enable monitor use this display" },

        { pane: "audio",      title: "Output volume",          keys: "sound speakers mute loud" },
        { pane: "audio",      title: "Output device",          keys: "sound speakers headphones hdmi sink" },
        { pane: "audio",      title: "Output profile",         keys: "sound card stereo hdmi headset" },
        { pane: "audio",      title: "Input volume",           keys: "microphone mic sound mute" },
        { pane: "audio",      title: "Input device",           keys: "microphone mic source sound" },
        { pane: "audio",      title: "Pavucontrol",            keys: "sound mixer advanced" },

        { pane: "apps", view: "defaults",  title: "Default apps",       keys: "browser email open with file type mime" },
        { pane: "apps", view: "defaults",  title: "Defaults by file type", keys: "extension mime open with png pdf video" },
        { pane: "apps", view: "installed", title: "Installed apps",     keys: "uninstall remove packages programs yay" },

        { pane: "battery",    title: "Battery status",         keys: "charge percentage time remaining power" },
        { pane: "battery",    title: "Show battery percentage", keys: "bar status percent" },
        { pane: "battery",    title: "Power mode",             keys: "power saver balanced performance profile" },

        { pane: "weather",    title: "Weather location",       keys: "city place forecast auto detect" },

        { pane: "wallpaper",  title: "Wallpaper",              keys: "background image desktop" },
        { pane: "wallpaper",  title: "Audio visualiser",       keys: "cava equaliser equalizer desktop widget wallpaper" },
        { pane: "wallpaper",  title: "Desktop clock",          keys: "clock date widget wallpaper" },

        { pane: "appearance", view: "theme",     title: "Theme",        keys: "colour color dark light catppuccin nord gruvbox tokyonight rose pine everforest one dark" },
        { pane: "appearance", view: "size",      title: "Shell size",   keys: "scale zoom ui bigger smaller text size" },
        { pane: "appearance", view: "bar",       title: "Bar elements", keys: "bar modules clock workspaces launcher volume network battery notifications" },
        { pane: "appearance", view: "bar",       title: "Show the bar on a monitor", keys: "bar hide monitor display" },
        { pane: "appearance", view: "dashboard", title: "Dashboard",    keys: "tabs media performance weather hover" },

        { pane: "system",     title: "About",                  keys: "system info specifications device" },
        { pane: "system",     title: "Device specifications",  keys: "cpu processor gpu graphics memory ram storage disk cores" },
        { pane: "system",     title: "Operating system",       keys: "kernel distribution arch architecture uptime window manager shell" }
    ]

    // Entries matching every word of `q`, best first: title prefix, then
    // title word, then anywhere in the title, then keywords / pane name.
    function search(q) {
        const words = (q || "").toLowerCase().trim().split(/\s+/).filter(w => w)
        if (!words.length) return []
        const out = []
        for (const e of searchIndex) {
            const title = e.title.toLowerCase()
            const pane  = (paneInfo[e.pane]?.label || "").toLowerCase()
            const hay   = title + " " + e.keys + " " + pane
            if (!words.every(w => hay.indexOf(w) >= 0)) continue
            const first = words[0]
            const score = title.startsWith(first) ? 0
                        : (" " + title).indexOf(" " + first) >= 0 ? 1
                        : title.indexOf(first) >= 0 ? 2 : 3
            out.push({ e: e, score: score })
        }
        out.sort((a, b) => a.score - b.score)
        return out.slice(0, 8).map(o => o.e)
    }
}
