pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.common

// Screenshot / screen-recording toolbar (right edge of the screen).
// The actual capturing is done by capture.sh (grim + slurp, wf-recorder).
//   qs ipc call screenshot toggle|open|close
//   qs ipc call screenshot shot region|window|screen|all
//   qs ipc call screenshot record region|window|screen   (again = stop)
//   qs ipc call screenshot stop
Singleton {
    id: root

    readonly property string script: Paths.local(Qt.resolvedUrl("capture.sh"))

    // ── toolbar ──
    // Opening arms region selection right away. With "Freeze screen" on (and
    // no delay) the focused output is grabbed first and shown frozen under
    // the selection, so the toolbar never ends up in the capture.
    property bool   toolbarOpen:  false
    property string targetOutput: ""     // output the toolbar opens on
    property string freezeFile:   ""     // frozen frame shown while open
    property bool   _freezeHandedOff: false
    readonly property string runDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"

    function openToolbar() {
        if (toolbarOpen || freezeProc.running) return
        refreshTools()
        targetOutput = Hyprland.focusedMonitor?.name ?? ""
        _dropFreeze()
        if (freeze && delay === 0 && targetOutput !== "") {
            freezeProc.file = runDir + "/qs-screenshot-freeze-" + Date.now() + ".ppm"
            freezeProc.running = true
        } else {
            toolbarOpen = true
        }
    }
    function closeToolbar() { toolbarOpen = false }

    Process {
        id: freezeProc
        property string file: ""
        // PPM: no compression, so the grab doesn't delay the toolbar.
        command: ["grim", "-t", "ppm"].concat(root.cursor ? ["-c"] : [])
                 .concat(["-o", root.targetOutput, file])
        onExited: code => {
            root.freezeFile = code === 0 ? file : ""
            root._freezeHandedOff = false
            root.toolbarOpen = true
        }
    }
    // Delete the frozen frame (unless capture.sh took it over).
    function _dropFreeze() {
        if (freezeFile && !_freezeHandedOff)
            Quickshell.execDetached(["rm", "-f", freezeFile])
        freezeFile = ""
    }
    // Once the closed toolbar has unmapped, the frame is no longer shown.
    onToolbarOpenChanged: if (!toolbarOpen) freezeCleanup.restart()
    Timer { id: freezeCleanup; interval: 1000; onTriggered: if (!root.toolbarOpen) root._dropFreeze() }

    // ── persisted options ──
    property int    delay:     0        // seconds before capturing
    property bool   clipboard: true     // copy the image to the clipboard
    property bool   save:      true     // keep a file in the screenshots dir
    property bool   cursor:    false    // include the mouse pointer
    property bool   freeze:    true     // freeze the screen while selecting
    property bool   annotate:  false    // open satty/swappy after capture
    property string audio:     "none"   // recordings: none | desktop | mic
    property string format:    "mp4"    // recordings: mp4 | gif
    readonly property var delays: [0, 3, 5, 10]

    function setOpt(key, value) {
        root[key] = value
        // At least one destination, or the capture goes nowhere.
        if (!root.clipboard && !root.save) root[key === "clipboard" ? "save" : "clipboard"] = true
        _persist()
    }
    function cycleDelay() {
        const i = delays.indexOf(delay)
        setOpt("delay", delays[(i + 1) % delays.length])
    }

    StateFile {
        id: optsFile
        name: "screenshot"
        onLoaded: lines => {
            try {
                const o = JSON.parse(lines.join("\n"))
                for (const k of ["delay", "clipboard", "save", "cursor", "freeze", "annotate", "audio", "format"])
                    if (o[k] !== undefined) root[k] = o[k]
            } catch (e) {}
        }
    }
    function _persist() {
        optsFile.save(JSON.stringify({
            delay: delay, clipboard: clipboard, save: save, cursor: cursor,
            freeze: freeze, annotate: annotate, audio: audio, format: format
        }))
    }

    // ── installed tools (capture.sh tools) ──
    property string recorder:  ""
    property string annotator: ""
    property bool   hasOcr:    false
    property bool   hasQr:     false
    property bool   hasPicker: false
    property string shotDir:   ""
    property string recDir:    ""
    property string lastShot:  ""

    function refreshTools() { toolsProc.running = false; toolsProc.running = true }
    Process {
        id: toolsProc
        running: true
        command: ["bash", root.script, "tools"]
        stdout: SplitParser {
            onRead: line => {
                const i = line.indexOf("=")
                const k = line.slice(0, i), v = line.slice(i + 1)
                if      (k === "recorder")  root.recorder  = v
                else if (k === "annotator") root.annotator = v
                else if (k === "ocr")       root.hasOcr    = v === "1"
                else if (k === "qr")        root.hasQr     = v === "1"
                else if (k === "picker")    root.hasPicker = v === "1"
                else if (k === "shotdir")   root.shotDir   = v
                else if (k === "recdir")    root.recDir    = v
            }
        }
    }

    // ── recording state (capture.sh reports back over IPC) ──
    property bool recording: false
    property int  recStart:  0          // epoch seconds
    property int  recElapsed: 0
    readonly property string recClock: {
        const s = recElapsed
        const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, ss = s % 60
        return (h > 0 ? h + ":" + String(m).padStart(2, "0") : String(m)) + ":" + String(ss).padStart(2, "0")
    }
    Timer {
        running: root.recording; repeat: true; interval: 1000; triggeredOnStart: true
        onTriggered: root.recElapsed = Math.max(0, Math.floor(Date.now() / 1000) - root.recStart)
    }
    // Pick up a recording that outlived a shell reload.
    Process {
        running: true
        command: ["bash", root.script, "status"]
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split(" ")
                if (p.length === 2) { root.recStart = parseInt(p[1]); root.recording = true }
            }
        }
    }

    // ── actions ──
    function _optArgs() {
        const a = ["--delay", String(delay), "--audio", audio, "--format", format]
        if (!clipboard) a.push("--no-clip")
        if (!save)      a.push("--no-save")
        if (cursor)     a.push("--cursor")
        if (!freeze)    a.push("--no-freeze")
        if (annotate && annotator !== "") a.push("--annotate")
        return a
    }

    // Close the toolbar first; run once it's unmapped so it isn't captured.
    property var _pending: null
    function _run(args) {
        _pending = args
        if (toolbarOpen) { toolbarOpen = false; launchDelay.restart() }
        else launchDelay.triggered()
    }
    Timer {
        id: launchDelay
        interval: 320
        onTriggered: {
            if (!root._pending) return
            Quickshell.execDetached(["bash", root.script].concat(root._pending))
            root._pending = null
        }
    }

    function shot(mode)   { _run(["shot", mode].concat(_optArgs())) }
    // Region dragged on the toolbar overlay: `r` in the output's logical
    // coordinates, `ratio` = physical / logical pixels.
    function shotRect(r, scr, ratio) {
        const x = Math.round(r.x), y = Math.round(r.y)
        const w = Math.max(1, Math.round(r.width)), h = Math.max(1, Math.round(r.height))
        const args = ["shot", "geom", "--geom", (scr.x + x) + "," + (scr.y + y) + " " + w + "x" + h]
        if (freezeFile && delay === 0) {
            const px = v => Math.round(v * ratio)
            args.push("--frozen", freezeFile, "--crop", px(r.width) + "x" + px(r.height) + "+" + px(r.x) + "+" + px(r.y))
            _freezeHandedOff = true
        }
        _run(args.concat(_optArgs()))
    }
    function record(mode) {
        if (recording) { stopRecording(); return }
        _run(["record", mode].concat(_optArgs()))
    }
    function stopRecording() {
        toolbarOpen = false
        Quickshell.execDetached(["bash", root.script, "stop"])
    }
    function pickColor() { _run(["pick"]) }
    function scanQr()    { _run(["qr"]) }
    function grabText()  { _run(["ocr"]) }
    function openFolder(which) {
        toolbarOpen = false
        const dir = which === "rec" ? recDir : shotDir
        Quickshell.execDetached(["sh", "-c", "mkdir -p \"$1\" && xdg-open \"$1\"", "sh", dir])
    }
    function openLast() {
        if (!lastShot) return
        toolbarOpen = false
        Quickshell.execDetached(["xdg-open", lastShot])
    }

    IpcHandler {
        target: "screenshot"
        function toggle(): void { if (root.toolbarOpen) root.closeToolbar(); else root.openToolbar() }
        function open():   void { root.openToolbar() }
        function close():  void { root.closeToolbar() }
        function shot(mode: string):   void { root.shot(mode || "region") }
        function record(mode: string): void { root.record(mode || "screen") }
        function stop():   void { root.stopRecording() }
        // Called back by capture.sh.
        function recStarted(epoch: string): void {
            root.recStart = parseInt(epoch) || Math.floor(Date.now() / 1000)
            root.recElapsed = 0
            root.recording = true
        }
        function recStopped(): void { root.recording = false }
        function lastShot(path: string): void { root.lastShot = path }
    }
}
