import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.common.ui
import qs.modules.account
import qs.modules.appearance
import qs.modules.apps
import qs.modules.audio
import qs.modules.battery
import qs.modules.bluetooth
import qs.modules.monitors
import qs.modules.network
import qs.modules.system
import qs.modules.wallpaper
import qs.modules.weather

// Movable settings window (FloatingWindow) hosting the nav rail + panes.
// Shown/hidden imperatively from SettingsService.settingsOpen: the WM close
// button writes `visible`, which would break a binding and block reopens.
FloatingWindow {
    id: window

    required property var theme
    // Shell-size scale of this window's monitor (unset monitors = 100%).
    readonly property real uiScale: AppearanceService.scaleFor(screen?.name ?? "")

    // Driven by SettingsService (nav clicks write the service, never this
    // property, so `qs ipc call settings open <pane>` keeps working).
    readonly property string activePane: SettingsService.settingsPane

    signal closeRequested()

    title: "Quickshell settings"
    color: theme.bg

    minimumSize: Qt.size(706 * uiScale, 540 * uiScale)
    implicitWidth:  826 * uiScale
    implicitHeight: 580 * uiScale

    visible: false

    function show() { searchField.text = ""; visible = true }
    function hide() { visible = false }

    // ── Search ───────────────────────────────────────────────────────────
    readonly property bool searching: searchField.text.trim() !== ""
    readonly property var  searchResults: SettingsService.search(searchField.text)
    property int searchIndex: 0
    function viewLabel(r) {
        return { theme: "Theme", size: "Shell size", bar: "Bar", dashboard: "Dashboard",
                 defaults: "Default apps", installed: "Installed apps" }[r.view] || r.view
    }
    function openResult(r) {
        if (!r) return
        searchField.text = ""
        SettingsService.openSettings(r.pane, r.view || "")
        content.forceActiveFocus()
    }
    // Keys inside the field: ↑/↓ pick a result, Enter opens it, Esc clears
    // (a second Esc leaves the field; the window only closes from outside it).
    function _searchKey(e) {
        const n = searchResults.length
        if (e.key === Qt.Key_Down) {
            if (n) searchIndex = (searchIndex + 1) % n
            e.accepted = true
        } else if (e.key === Qt.Key_Up) {
            if (n) searchIndex = (searchIndex - 1 + n) % n
            e.accepted = true
        } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
            openResult(searchResults[searchIndex])
            e.accepted = true
        } else if (e.key === Qt.Key_Escape) {
            if (searchField.text) searchField.text = ""
            else                  content.forceActiveFocus()
            e.accepted = true
        }
    }

    // WM close → tell the shell, don't just vanish (keeps state in sync)
    onVisibleChanged: if (!visible) window.closeRequested()
    onCloseRequested: SettingsService.settingsOpen = false

    Connections {
        target: SettingsService
        function onSettingsOpenChanged() {
            if (SettingsService.settingsOpen) { window.show(); focusDelay.restart() }
            else                                window.hide()
        }
    }

    // Opened from the launcher (its layer closes the same frame), so the
    // keyboard often stays on the old app — focus by title once mapped.
    Timer {
        id: focusDelay
        interval: 140; repeat: false
        onTriggered: { focusProc.running = false; focusProc.running = true }
    }
    Process {
        id: focusProc
        command: ["hyprctl", "dispatch", "hl.dsp.focus({window = \"title:Quickshell settings\"})"]
    }

    Item {
        id: content
        // 100% layout rendered at uiScale; the window dims above match.
        x: 0; y: 0
        width:  parent.width  / window.uiScale
        height: parent.height / window.uiScale
        scale: window.uiScale
        transformOrigin: Item.TopLeft
        focus: true
        Keys.onEscapePressed: window.closeRequested()
        // Ctrl+F (or /) jumps to the settings search from anywhere in the window.
        Keys.onPressed: e => {
            if ((e.key === Qt.Key_F && (e.modifiers & Qt.ControlModifier))
                    || (e.key === Qt.Key_Slash && !searchField.textInput.activeFocus)) {
                searchField.textInput.forceActiveFocus()
                searchField.textInput.selectAll()
                e.accepted = true
            }
        }

        // ── Top bar (right of the nav rail): pane title (titleRow, below),
        // then the settings search filling the rest, then close ──────────
        Item {
            id: topBar
            anchors { left: navRail.right; right: parent.right; top: parent.top }
            height: 70

            UiTextField {
                id: searchField
                theme: window.theme
                // Starts right after the title (titleRow is centred in this bar).
                anchors { left: parent.left; leftMargin: titleRow.x + titleRow.width + 20 - topBar.x
                          right: closeBtn.left; rightMargin: 12
                          verticalCenter: parent.verticalCenter }
                height: 40
                icon: ""
                placeholder: "Find a setting  (Ctrl+F)"
                onTextChanged: window.searchIndex = 0
                Component.onCompleted: textInput.Keys.pressed.connect(e => window._searchKey(e))
            }

            Rectangle {
                id: closeBtn
                anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                width: 30; height: 30
                radius: 15
                color: closeHover.hovered ? window.theme.error : window.theme.chip
                border.color: window.theme.sep
                border.width: 1

                HoverHandler { id: closeHover }

                Text {
                    anchors.centerIn: parent
                    text: "✕"
                    color: window.theme.fg
                    font.family: window.theme.ff
                    font.bold: true
                    font.pixelSize: window.theme.fs
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: window.closeRequested()
                }
            }
        }

        // ── Nav rail ──────────────────────────────────────────────────────
        Rectangle {
            id: navRail
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
            width: 236
            color: window.theme.inset

            // Entry for the active pane; the highlight below slides to it.
            property Item currentNav: null

            // Selection highlight + accent pill, shared by every entry so
            // changing pane slides it (Windows 11 style). Jumps while the
            // window is hidden, so opening on a pane doesn't animate.
            Rectangle {
                id: navHighlight
                visible: navRail.currentNav !== null
                x: 8
                width: navRail.width - 16
                y: navCol.y + (navRail.currentNav ? navRail.currentNav.y : 0)
                height: navRail.currentNav ? navRail.currentNav.height : 40
                radius: navRail.currentNav ? navRail.currentNav.radius : 10
                color: Qt.rgba(window.theme.fg.r, window.theme.fg.g, window.theme.fg.b, 0.08)
                Behavior on y      { enabled: window.visible; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                Behavior on height { enabled: window.visible; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

                Rectangle {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    width: 3; height: 18; radius: 2
                    color: window.theme.primary
                }
            }

            Column {
                id: navCol
                anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 16 }
                spacing: 4

                // ── Account header (like Windows 11 Settings) ────────────
                // Avatar + name; opens the Profile pane.
                Rectangle {
                    id: account
                    x: 8
                    width: navRail.width - 16
                    height: 76
                    radius: 12
                    readonly property bool current: window.activePane === "profile"
                    onCurrentChanged: if (current) navRail.currentNav = account
                    Component.onCompleted: if (current) navRail.currentNav = account
                    color: !current && accountHover.hovered
                           ? Qt.rgba(window.theme.fg.r, window.theme.fg.g, window.theme.fg.b, 0.04)
                           : "transparent"
                    Behavior on color { ColorAnimation { duration: 120 } }

                    HoverHandler { id: accountHover }

                    Row {
                        anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                        spacing: 12

                        ClippingRectangle {
                            id: avatar
                            anchors.verticalCenter: parent.verticalCenter
                            width: 56; height: 56
                            radius: width / 2
                            color: window.theme.surface2

                            Text {
                                anchors.centerIn: parent
                                text: "\uf007"
                                color: window.theme.outline
                                font.family: window.theme.ff; font.pixelSize: 30
                                visible: avatarImg.status !== Image.Ready
                            }
                            AvatarImage {
                                id: avatarImg
                                anchors.fill: parent
                                cache: false
                                sourceSize: Qt.size(112, 112)
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: account.width - avatar.width - 12 - 20
                            spacing: 2
                            Text {
                                width: parent.width
                                text: AccountService.displayName
                                color: window.theme.fg
                                font.family: window.theme.ff; font.bold: true
                                font.pixelSize: window.theme.fs + 1
                                elide: Text.ElideRight
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: SettingsService.settingsPane = "profile"
                    }
                }

                Rectangle {
                    x: 16
                    width: navRail.width - 32
                    height: 1
                    color: window.theme.sep
                    opacity: 0.6
                }
                Item { width: 1; height: 4 }

                Repeater {
                    model: [
                        { id: "wifi",      icon: "", label: "Wi-Fi"     },
                        { id: "bluetooth", icon: "", label: "Bluetooth" },
                        { id: "monitor",   icon: "", label: "Monitors"  },
                        { id: "audio",     icon: "", label: "Sound"     },
                        { id: "apps",      icon: "󰀻", label: "Applications" },
                        { id: "battery",   icon: "󰁹", label: "Battery"   },
                        { id: "weather",   icon: "", label: "Weather"   },
                        { id: "wallpaper", icon: "", label: "Wallpaper" },
                        { id: "appearance", icon: "󰍜", label: "Appearance" },
                        { id: "system",    icon: "", label: "About"     }
                    ]
                    delegate: Rectangle {
                        id: navItem
                        required property var modelData
                        readonly property bool current: window.activePane === modelData.id
                        width: navRail.width - 16
                        x: 8
                        height: 40
                        radius: 10
                        onCurrentChanged: if (current) navRail.currentNav = navItem
                        Component.onCompleted: if (current) navRail.currentNav = navItem
                        color: !current && navHover.hovered
                               ? Qt.rgba(window.theme.fg.r, window.theme.fg.g, window.theme.fg.b, 0.04)
                               : "transparent"
                        Behavior on color { ColorAnimation { duration: 120 } }

                        HoverHandler { id: navHover }

                        Row {
                            anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                            spacing: 12

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 22
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData.icon
                                color: navItem.current ? window.theme.primary : window.theme.fg
                                Behavior on color { ColorAnimation { duration: 200 } }
                                font.family: window.theme.ff
                                font.pixelSize: window.theme.fs + 2
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.label
                                color: window.theme.fg
                                font.family: window.theme.ff
                                font.pixelSize: window.theme.fs
                                font.bold: true
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: SettingsService.settingsPane = modelData.id
                        }
                    }
                }
            }
        }

        // ── Pane title ────────────────────────────────────────────────────
        // Panes with sub-pages expose `canGoBack` + `goBack()`; the arrow
        // beside the title returns to the pane's main page.
        Row {
            id: titleRow
            anchors { left: navRail.right; leftMargin: 28; verticalCenter: topBar.verticalCenter }
            spacing: 12

            Rectangle {
                id: backBtn
                visible: !!paneLoader.item && paneLoader.item.canGoBack === true
                anchors.verticalCenter: parent.verticalCenter
                width: 32; height: 32
                radius: 16
                color: backHover.hovered ? window.theme.surface2 : window.theme.chip
                border.color: window.theme.sep
                border.width: 1

                HoverHandler { id: backHover }

                Text {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: -1
                    text: ""
                    color: window.theme.fg
                    font.family: window.theme.ff
                    font.pixelSize: window.theme.fs - 1
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: paneLoader.item.goBack()
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: window.activePane === "profile"   ? "Your profile"
                    : window.activePane === "wifi"      ? "Wi-Fi"
                    : window.activePane === "bluetooth" ? "Bluetooth"
                    : window.activePane === "audio"     ? "Sound"
                    : window.activePane === "weather"   ? "Weather"
                    : window.activePane === "wallpaper" ? "Wallpaper"
                    : window.activePane === "appearance" ? "Appearance"
                    : window.activePane === "monitor"   ? "Monitors"
                    : window.activePane === "apps"      ? "Applications"
                    : window.activePane === "system"    ? "About"
                    : "Battery & power"
                color: window.theme.fg
                font.family: window.theme.ff
                font.bold: true
                font.pixelSize: window.theme.fs + 12
                // Leave the search field its room on narrow windows.
                width: Math.min(implicitWidth,
                                // keep ≥ 200px for the search + 30 close + gaps
                                topBar.width - 28 - (backBtn.visible ? backBtn.width + titleRow.spacing : 0)
                                - 20 - 200 - 12 - 30 - 14)
                elide: Text.ElideRight
            }
        }

        // ── Active pane content ──────────────────────────────────────────
        // Loaded only while the window is shown: a hidden pane kept its
        // bindings, lists and scans live in the background.
        Loader {
            id: paneLoader
            active: window.visible
            anchors {
                left: navRail.right;  leftMargin: 28
                right: parent.right;  rightMargin: 22
                top: topBar.bottom
                bottom: parent.bottom; bottomMargin: 20
            }
            sourceComponent: window.activePane === "profile"   ? profileComp
                           : window.activePane === "wifi"      ? wifiComp
                           : window.activePane === "bluetooth" ? bluetoothComp
                           : window.activePane === "audio"     ? audioComp
                           : window.activePane === "weather"   ? weatherComp
                           : window.activePane === "wallpaper" ? wallpaperComp
                           : window.activePane === "appearance" ? appearanceComp
                           : window.activePane === "monitor"   ? monitorComp
                           : window.activePane === "apps"      ? appsComp
                           : window.activePane === "system"    ? systemComp
                           : batteryComp
        }

        Component { id: profileComp;   AccountSettings   { theme: window.theme } }
        Component { id: wifiComp;      WifiSettings      { theme: window.theme } }
        Component { id: audioComp;     AudioSettings     { theme: window.theme } }
        Component { id: bluetoothComp; BluetoothSettings { theme: window.theme } }
        Component { id: batteryComp;   BatterySettings   { theme: window.theme } }
        Component { id: weatherComp;   WeatherSettings   { theme: window.theme } }
        Component { id: wallpaperComp; WallpaperSettings { theme: window.theme } }
        Component { id: appearanceComp; AppearanceSettings { theme: window.theme } }
        Component { id: monitorComp;   MonitorSettings   { theme: window.theme } }
        Component { id: appsComp;      AppSettings       { theme: window.theme } }
        Component { id: systemComp;    SystemSettings    { theme: window.theme } }

        // ── Search results ───────────────────────────────────────────────
        // Clicking anywhere outside the field and the list closes the
        // results; the click still goes through to what's underneath.
        MouseArea {
            anchors.fill: parent
            z: 90
            visible: window.searching
            onPressed: mouse => {
                const p = mapToItem(searchField, mouse.x, mouse.y)
                if (p.x < 0 || p.y < 0 || p.x > searchField.width || p.y > searchField.height)
                    searchField.text = ""
                mouse.accepted = false
            }
        }
        Rectangle {
            id: results
            z: 100
            visible: window.searching
            // Left-aligned under the (now full-width) field, readable width.
            // (x/y, not anchors: the field sits inside topBar, not a sibling.)
            x: topBar.x + searchField.x
            y: topBar.y + searchField.y + searchField.height + 6
            width: Math.min(searchField.width, 520)
            height: resultsCol.implicitHeight + 12
            radius: 12
            color: window.theme.light ? window.theme.paper : window.theme.surface
            border.color: window.theme.sep
            border.width: 1

            // Swallow clicks between rows.
            MouseArea { anchors.fill: parent }

            Column {
                id: resultsCol
                x: 6; y: 6
                width: parent.width - 12
                spacing: 2

                Repeater {
                    model: window.searchResults
                    delegate: Rectangle {
                        id: hit
                        required property var modelData
                        required property int index
                        readonly property bool selected: index === window.searchIndex
                        readonly property var info: SettingsService.paneInfo[modelData.pane] || {}
                        width: resultsCol.width
                        height: 48
                        radius: 9
                        color: selected ? Qt.rgba(window.theme.primary.r, window.theme.primary.g, window.theme.primary.b, 0.14)
                                        : "transparent"

                        HoverHandler {
                            onHoveredChanged: if (hovered) window.searchIndex = hit.index
                        }

                        Rectangle {
                            id: hitIcon
                            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                            width: 32; height: 32; radius: 8
                            color: Qt.rgba(window.theme.primary.r, window.theme.primary.g, window.theme.primary.b, 0.15)
                            Text {
                                anchors.centerIn: parent
                                text: hit.info.icon || ""
                                color: window.theme.primary
                                font.family: window.theme.ff; font.pixelSize: window.theme.fs
                            }
                        }
                        Column {
                            anchors { left: hitIcon.right; leftMargin: 12; right: parent.right; rightMargin: 10
                                      verticalCenter: parent.verticalCenter }
                            spacing: 2
                            Text {
                                width: parent.width
                                text: hit.modelData.title
                                color: window.theme.fg
                                font.family: window.theme.ff; font.bold: true
                                font.pixelSize: window.theme.fs - 1
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                // Where it lives: "Appearance  ›  Theme".
                                text: (hit.info.label || hit.modelData.pane)
                                      + (hit.modelData.view ? "  ›  " + window.viewLabel(hit.modelData) : "")
                                color: window.theme.txt2
                                font.family: window.theme.ff
                                font.pixelSize: window.theme.fs - 3
                                elide: Text.ElideRight
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: window.openResult(hit.modelData)
                        }
                    }
                }

                Text {
                    visible: window.searchResults.length === 0
                    width: resultsCol.width
                    height: 44
                    leftPadding: 10
                    verticalAlignment: Text.AlignVCenter
                    text: "No settings match “" + searchField.text.trim() + "”"
                    color: window.theme.txt2
                    font.family: window.theme.ff; font.pixelSize: window.theme.fs - 2
                    elide: Text.ElideRight
                }
            }
        }
    }
}
