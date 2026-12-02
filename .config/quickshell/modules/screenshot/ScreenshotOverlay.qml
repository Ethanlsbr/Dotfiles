import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.modules.appearance
import qs.common
import qs.common.ui

// Screenshot toolbar docked to the right edge (`qs ipc call screenshot toggle`).
// Region capture is armed as soon as it opens: drag anywhere on the (frozen,
// dimmed) screen to grab that area. Capture / record / tools tiles with
// letter shortcuts and the capture options sit on the right. Arrows + Enter
// navigate, Esc or a plain click outside closes.
PanelWindow {
    id: overlay

    required property var theme
    readonly property real uiScale: AppearanceService.scaleFor(screen?.name ?? "")
    readonly property var svc: ScreenshotService

    readonly property bool _open: svc.toolbarOpen
    visible: pop.shown
    mask: _open ? null : noInput
    Region { id: noInput }
    WlrLayershell.keyboardFocus: _open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "quickshell:screenshot"
    // Cover the whole output (bar included) so the frozen frame lines up.
    WlrLayershell.layer: WlrLayer.Overlay
    exclusionMode: ExclusionMode.Ignore
    screen: Quickshell.screens.find(s => s.name === svc.targetOutput) ?? Quickshell.screens[0]

    anchors { top: true; left: true; right: true; bottom: true }
    exclusiveZone: 0
    color: "transparent"

    function ic(cp) { return String.fromCodePoint(cp) }

    // ── actions (tiles) ──
    readonly property bool multiScreen: Quickshell.screens.length > 1
    readonly property var sections: {
        const t = overlay.theme
        const capture = [
            { id: "region", name: "Region",     key: "R", icon: ic(0xf0a6d), accent: t.primary,   run: () => svc.shot("region") },
            { id: "window", name: "Window",     key: "W", icon: ic(0xf10ac), accent: t.primary,   run: () => svc.shot("window") },
            { id: "screen", name: "Fullscreen", key: "F", icon: ic(0xf0293), accent: t.primary,   run: () => svc.shot("screen") },
            { id: "active", name: "Active window", key: "C", icon: ic(0xf05af), accent: t.primary, run: () => svc.shot("active") }
        ]
        if (multiScreen)
            capture.push({ id: "all", name: "All screens", key: "A", icon: ic(0xf037a), accent: t.primary, wideIfLast: true, run: () => svc.shot("all") })

        const record = svc.recording
            ? [{ id: "stop", name: "Stop recording", key: "X", icon: ic(0xf0666), accent: t.error, wide: true,
                 run: () => svc.stopRecording() }]
            : [
                { id: "rec-region", name: "Record region", key: "V", icon: ic(0xf019f), accent: t.error, run: () => svc.record("region"), off: !svc.recorder },
                { id: "rec-window", name: "Record window", key: "E", icon: ic(0xf05af), accent: t.error, run: () => svc.record("window"), off: !svc.recorder },
                { id: "rec-screen", name: "Record screen", key: "G", icon: ic(0xf0bdc), accent: t.error, run: () => svc.record("screen"), off: !svc.recorder },
                { id: "rec-folder", name: "Recordings",    key: "M", icon: ic(0xf19fa), accent: t.txt2,  run: () => svc.openFolder("rec") }
              ]

        const tools = [
            { id: "pick",   name: "Color picker", key: "P", icon: ic(0xf020a), accent: t.secondary, run: () => svc.pickColor(), off: !svc.hasPicker },
            { id: "qr",     name: "Scan QR",      key: "Q", icon: ic(0xf0433), accent: t.secondary, run: () => svc.scanQr(),    off: !svc.hasQr },
            { id: "ocr",    name: "Copy text",    key: "T", icon: ic(0xf113d), accent: t.secondary, run: () => svc.grabText(),  off: !svc.hasOcr },
            { id: "folder", name: "Screenshots",  key: "O", icon: ic(0xf024f), accent: t.txt2,      run: () => svc.openFolder("shot") }
        ]
        return [
            { title: "Capture", items: capture },
            { title: svc.recording ? "Recording" : "Record", items: record },
            { title: "Tools",   items: tools }
        ]
    }
    readonly property var flat: sections.reduce((a, s) => a.concat(s.items), [])

    property int selIndex: 0
    // Unavailable (dimmed) actions still run: capture.sh explains what to install.
    function _act(item) { if (item) item.run() }
    function _actByKey(k) {
        const it = flat.find(i => i.key === k)
        if (!it) return false
        selIndex = flat.indexOf(it)
        _act(it)
        return true
    }
    function _move(d) { selIndex = Math.max(0, Math.min(flat.length - 1, selIndex + d)) }

    on_OpenChanged: if (_open) {
        selIndex = svc.recording ? flat.findIndex(i => i.id === "stop") : 0
        selArea.reset()
        Qt.callLater(() => keyScope.forceActiveFocus())
    }

    // ── region selection (default mode) ──
    // Frozen frame of this output, taken just before opening (freeze on).
    Image {
        id: frozen
        anchors.fill: parent
        source: svc.freezeFile ? "file://" + svc.freezeFile : ""
        cache: false
        smooth: false
        visible: status === Image.Ready
    }

    Item {
        id: shade
        anchors.fill: parent
        readonly property rect r: selArea.sel
        readonly property bool has: r.width > 0 && r.height > 0
        readonly property color dim: Qt.rgba(0, 0, 0, 0.45)

        // Dim everything outside the selection.
        Rectangle { color: shade.dim; x: 0; y: 0; width: parent.width; height: shade.has ? shade.r.y : parent.height }
        Rectangle {
            visible: shade.has; color: shade.dim
            x: 0; y: shade.r.y + shade.r.height; width: parent.width; height: parent.height - y
        }
        Rectangle { visible: shade.has; color: shade.dim; x: 0; y: shade.r.y; width: shade.r.x; height: shade.r.height }
        Rectangle {
            visible: shade.has; color: shade.dim
            x: shade.r.x + shade.r.width; y: shade.r.y; width: parent.width - x; height: shade.r.height
        }

        Rectangle {
            visible: shade.has
            x: shade.r.x - 1; y: shade.r.y - 1
            width: shade.r.width + 2; height: shade.r.height + 2
            color: "transparent"
            border.color: overlay.theme.primary; border.width: 2
        }
        // Size readout under (or inside, near the bottom edge) the selection.
        Rectangle {
            visible: shade.has && shade.r.width > 40
            x: shade.r.x
            y: shade.r.y + shade.r.height + 6 + height > parent.height ? shade.r.y + shade.r.height - height - 6
                                                                         : shade.r.y + shade.r.height + 6
            width: sizeTxt.implicitWidth + 12; height: sizeTxt.implicitHeight + 6; radius: 6
            color: overlay.theme.bg
            Text {
                id: sizeTxt
                anchors.centerIn: parent
                text: Math.round(shade.r.width * selArea.ratio) + " × " + Math.round(shade.r.height * selArea.ratio)
                color: overlay.theme.fg
                font.family: overlay.theme.ff; font.pixelSize: overlay.theme.fs - 3
            }
        }

        // Hint, top centre.
        Rectangle {
            visible: !selArea.dragging
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 24 * overlay.uiScale }
            scale: overlay.uiScale
            width: hintRow.implicitWidth + 28; height: 38; radius: 19
            color: overlay.theme.bg
            border.color: overlay.theme.sep; border.width: 1
            Row {
                id: hintRow
                anchors.centerIn: parent
                spacing: 10
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: overlay.ic(0xf0a6d); color: overlay.theme.primary
                    font.family: overlay.theme.ff; font.pixelSize: 18
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Drag to capture a region" + (svc.delay > 0 ? " (" + svc.delay + "s delay)" : "")
                          + "   ·   Esc to cancel"
                    color: overlay.theme.fg
                    font.family: overlay.theme.ff; font.pixelSize: overlay.theme.fs - 1
                }
            }
        }
    }

    MouseArea {
        id: selArea
        anchors.fill: parent
        cursorShape: Qt.CrossCursor
        property point p0
        property bool dragging: false
        property rect sel: Qt.rect(0, 0, 0, 0)
        // Physical pixels per logical pixel on this output.
        readonly property real ratio: frozen.status === Image.Ready && overlay.width > 0
                                      ? frozen.sourceSize.width / overlay.width
                                      : (overlay.screen?.devicePixelRatio ?? 1)
        function reset() { dragging = false; sel = Qt.rect(0, 0, 0, 0) }

        onPressed: m => { p0 = Qt.point(m.x, m.y); sel = Qt.rect(m.x, m.y, 0, 0); dragging = true }
        onPositionChanged: m => {
            if (!dragging) return
            const x = Math.max(0, Math.min(width,  m.x)), y = Math.max(0, Math.min(height, m.y))
            sel = Qt.rect(Math.min(p0.x, x), Math.min(p0.y, y), Math.abs(x - p0.x), Math.abs(y - p0.y))
        }
        onReleased: {
            dragging = false
            // A plain click (no drag) just closes, like before.
            if (sel.width < 4 || sel.height < 4) { reset(); svc.closeToolbar(); return }
            svc.shotRect(sel, overlay.screen, ratio)
        }
    }

    FocusScope {
        id: keyScope
        anchors.fill: parent
        focus: true

        Keys.onPressed: e => {
            e.accepted = true
            if      (e.key === Qt.Key_Escape) { selArea.reset(); svc.closeToolbar() }
            else if (e.key === Qt.Key_Right || e.key === Qt.Key_Tab) overlay._move(1)
            else if (e.key === Qt.Key_Left  || e.key === Qt.Key_Backtab) overlay._move(-1)
            else if (e.key === Qt.Key_Down)  overlay._move(2)
            else if (e.key === Qt.Key_Up)    overlay._move(-2)
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space)
                overlay._act(overlay.flat[overlay.selIndex])
            else if (e.key === Qt.Key_D) svc.cycleDelay()
            else if (e.text && overlay._actByKey(e.text.toUpperCase())) {}
            else e.accepted = false
        }

        Item {
            id: cardWrap
            anchors { right: parent.right; rightMargin: 16 * overlay.uiScale; verticalCenter: parent.verticalCenter }
            width: card.width * overlay.uiScale
            height: card.height * overlay.uiScale

            Rectangle {
                id: card
                // Scale from the right edge so it stays docked.
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                transformOrigin: Item.Right
                scale: overlay.uiScale
                opacity: 0
                transform: PopAnim { id: pop; item: card; open: overlay._open; origin.x: card.width; origin.y: card.height / 2 }
                width: 296
                height: col.implicitHeight + 32
                radius: 20
                color: overlay.theme.bg
                border.color: overlay.theme.sep
                border.width: 1

                MouseArea { anchors.fill: parent }

                Column {
                    id: col
                    x: 16; y: 16
                    width: card.width - 32
                    spacing: 12

                    // ── header ──
                    Item {
                        width: parent.width; height: 30
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 10
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: overlay.ic(0xf0d5d)
                                color: overlay.theme.primary
                                font.family: overlay.theme.ff; font.pixelSize: 20
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Screenshot"
                                color: overlay.theme.fg
                                font.family: overlay.theme.ff; font.bold: true; font.pixelSize: overlay.theme.fs + 2
                            }
                        }
                        Rectangle {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            width: 28; height: 28; radius: 8
                            color: closeHover.hovered ? overlay.theme.lift(overlay.theme.surface, 1.2) : "transparent"
                            HoverHandler { id: closeHover }
                            Text {
                                anchors.centerIn: parent
                                text: overlay.ic(0xea76)
                                color: overlay.theme.txt2
                                font.family: overlay.theme.ff; font.pixelSize: 16
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: svc.closeToolbar() }
                        }
                    }

                    // ── tile sections ──
                    Repeater {
                        model: overlay.sections
                        delegate: Column {
                            id: sec
                            required property var modelData
                            required property int index
                            readonly property int base: {
                                let n = 0
                                for (let i = 0; i < index; i++) n += overlay.sections[i].items.length
                                return n
                            }
                            width: col.width
                            spacing: 6

                            Text {
                                text: sec.modelData.title === "Recording" ? "RECORDING · " + svc.recClock : sec.modelData.title.toUpperCase()
                                color: sec.modelData.title === "Recording" ? overlay.theme.error : overlay.theme.txt2
                                font.family: overlay.theme.ff; font.bold: true
                                font.pixelSize: overlay.theme.fs - 4; font.letterSpacing: 1
                            }

                            Flow {
                                width: parent.width
                                spacing: 6
                                Repeater {
                                    model: sec.modelData.items
                                    delegate: Rectangle {
                                        id: tile
                                        required property var modelData
                                        required property int index
                                        readonly property int flatIndex: sec.base + index
                                        readonly property bool sel: flatIndex === overlay.selIndex
                                        readonly property bool off: !!modelData.off
                                        readonly property bool full: !!modelData.wide
                                            || (!!modelData.wideIfLast && index === sec.modelData.items.length - 1 && index % 2 === 0)
                                        width: full ? col.width : Math.floor((col.width - 6) / 2)
                                        height: modelData.wide ? 52 : 62
                                        radius: 12
                                        opacity: off ? 0.4 : 1
                                        color: modelData.wide
                                               ? Qt.rgba(overlay.theme.error.r, overlay.theme.error.g, overlay.theme.error.b, sel ? 0.28 : 0.16)
                                               : sel ? overlay.theme.lift(overlay.theme.surface, 1.18) : overlay.theme.surface
                                        border.color: sel ? tile.modelData.accent : overlay.theme.sep
                                        border.width: sel ? 2 : 1
                                        Behavior on color { ColorAnimation { duration: 120 } }

                                        HoverHandler { onHoveredChanged: if (hovered) overlay.selIndex = tile.flatIndex }

                                        // Wide (stop) tile: icon + label + timer in a row.
                                        Row {
                                            visible: !!tile.modelData.wide
                                            anchors.centerIn: parent
                                            spacing: 10
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: tile.modelData.icon; color: tile.modelData.accent
                                                font.family: overlay.theme.ff; font.pixelSize: 22
                                                SequentialAnimation on opacity {
                                                    running: svc.recording; loops: Animation.Infinite
                                                    NumberAnimation { to: 0.35; duration: 700 }
                                                    NumberAnimation { to: 1;    duration: 700 }
                                                }
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: tile.modelData.name + "  " + svc.recClock
                                                color: overlay.theme.fg
                                                font.family: overlay.theme.ff; font.bold: true; font.pixelSize: overlay.theme.fs
                                            }
                                        }

                                        // Regular tile: icon over label.
                                        Column {
                                            visible: !tile.modelData.wide
                                            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                                            spacing: 4
                                            Text {
                                                text: tile.modelData.icon; color: tile.modelData.accent
                                                font.family: overlay.theme.ff; font.pixelSize: 22
                                            }
                                            Text {
                                                text: tile.modelData.name
                                                color: overlay.theme.fg
                                                font.family: overlay.theme.ff; font.bold: true; font.pixelSize: overlay.theme.fs - 2
                                            }
                                        }

                                        // Key hint.
                                        Rectangle {
                                            anchors { top: parent.top; right: parent.right; margins: 7 }
                                            visible: !tile.modelData.wide
                                            width: 18; height: 18; radius: 5
                                            color: overlay.theme.chip
                                            border.color: overlay.theme.sep; border.width: 1
                                            Text {
                                                anchors.centerIn: parent
                                                text: tile.modelData.key
                                                color: overlay.theme.txt2
                                                font.family: overlay.theme.ff; font.bold: true; font.pixelSize: overlay.theme.fs - 5
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: overlay._act(overlay.flat[tile.flatIndex])
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── options ──
                    Text {
                        text: "OPTIONS"
                        color: overlay.theme.txt2
                        font.family: overlay.theme.ff; font.bold: true
                        font.pixelSize: overlay.theme.fs - 4; font.letterSpacing: 1
                    }

                    Rectangle {
                        width: col.width
                        height: optCol.implicitHeight + 16
                        radius: 12
                        color: overlay.theme.surface
                        border.color: overlay.theme.sep; border.width: 1

                        Column {
                            id: optCol
                            x: 12; y: 8
                            width: parent.width - 24
                            spacing: 2

                            OptSegment { t: overlay.theme;
                                label: "Delay"; hint: "D"
                                options: svc.delays.map(d => ({ value: d, text: d === 0 ? "Off" : d + "s" }))
                                current: svc.delay
                                onPicked: v => svc.setOpt("delay", v)
                            }
                            OptSwitch { t: overlay.theme; label: "Copy to clipboard"; key: "clipboard" }
                            OptSwitch { t: overlay.theme; label: "Save to file";      key: "save" }
                            OptSwitch { t: overlay.theme; label: "Freeze screen";     key: "freeze" }
                            OptSwitch { t: overlay.theme; label: "Show cursor";       key: "cursor" }
                            OptSwitch { t: overlay.theme;
                                label: svc.annotator ? "Edit after capture" : "Edit (install satty)"
                                key: "annotate"; enabled: svc.annotator !== ""
                            }
                            OptSegment { t: overlay.theme;
                                label: "Audio"
                                options: [{ value: "none", text: "Off" }, { value: "desktop", text: "Desktop" }, { value: "mic", text: "Mic" }]
                                current: svc.audio
                                onPicked: v => svc.setOpt("audio", v)
                            }
                            OptSegment { t: overlay.theme;
                                label: "Video"
                                options: [{ value: "mp4", text: "MP4" }, { value: "gif", text: "GIF" }]
                                current: svc.format
                                onPicked: v => svc.setOpt("format", v)
                            }
                        }
                    }

                    // Missing recorder notice.
                    Text {
                        visible: svc.recorder === "" && !svc.recording
                        width: col.width
                        wrapMode: Text.WordWrap
                        text: "Install wf-recorder to record:\nsudo pacman -S wf-recorder"
                        color: overlay.theme.warn
                        font.family: overlay.theme.ff; font.pixelSize: overlay.theme.fs - 4
                    }

                    // ── last capture ──
                    Rectangle {
                        visible: svc.lastShot !== ""
                        width: col.width; height: 64
                        radius: 12
                        color: lastHover.hovered ? overlay.theme.lift(overlay.theme.surface, 1.18) : overlay.theme.surface
                        border.color: overlay.theme.sep; border.width: 1
                        HoverHandler { id: lastHover }
                        Row {
                            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                            spacing: 10
                            Rectangle {
                                width: 84; height: 48; radius: 8; clip: true
                                color: overlay.theme.inset
                                Image {
                                    anchors.fill: parent
                                    source: svc.lastShot ? "file://" + svc.lastShot : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true; cache: false
                                    sourceSize.width: 168
                                }
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                Text {
                                    text: "Last capture"
                                    color: overlay.theme.fg
                                    font.family: overlay.theme.ff; font.bold: true; font.pixelSize: overlay.theme.fs - 2
                                }
                                Text {
                                    text: "Click to open"
                                    color: overlay.theme.txt2
                                    font.family: overlay.theme.ff; font.pixelSize: overlay.theme.fs - 4
                                }
                            }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: svc.openLast() }
                    }
                }
            }
        }
    }

    // ── option rows ──
    component OptSwitch: Item {
        id: os
        property var t
        property string label
        property string key
        width: parent ? parent.width : 0; height: 32
        opacity: enabled ? 1 : 0.45
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: os.label
            color: os.t.fg
            font.family: os.t.ff; font.pixelSize: os.t.fs - 2
        }
        UiSwitch {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            theme: os.t
            enabled: os.enabled
            checked: !!ScreenshotService[os.key] && os.enabled
            onToggled: v => ScreenshotService.setOpt(os.key, v)
        }
    }

    component OptSegment: Item {
        id: seg
        property var t
        property string label
        property string hint: ""
        property var options: []
        property var current
        signal picked(var value)
        width: parent ? parent.width : 0; height: 34
        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: seg.label
                color: seg.t.fg
                font.family: seg.t.ff; font.pixelSize: seg.t.fs - 2
            }
            Text {
                visible: seg.hint !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: seg.hint
                color: seg.t.outline
                font.family: seg.t.ff; font.bold: true; font.pixelSize: seg.t.fs - 5
            }
        }
        Rectangle {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: segRow.implicitWidth + 4; height: 26; radius: 8
            color: seg.t.inset
            Row {
                id: segRow
                x: 2; anchors.verticalCenter: parent.verticalCenter
                Repeater {
                    model: seg.options
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool on: modelData.value === seg.current
                        width: Math.max(30, lbl.implicitWidth + 14); height: 22; radius: 6
                        color: on ? seg.t.primary : "transparent"
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Text {
                            id: lbl
                            anchors.centerIn: parent
                            text: parent.modelData.text
                            color: parent.on ? seg.t.bg : seg.t.txt2
                            font.family: seg.t.ff; font.bold: parent.on; font.pixelSize: seg.t.fs - 4
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: seg.picked(parent.modelData.value)
                        }
                    }
                }
            }
        }
    }
}
