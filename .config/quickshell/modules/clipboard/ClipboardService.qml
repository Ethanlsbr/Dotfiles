pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.common

// Clipboard history (cliphist). Entries {id, preview} from `cliphist list`;
// copying restores the original bytes via `cliphist decode <id> | wl-copy`.
// Image entries ("[[ binary data 12 KiB png 300x200 ]]") also carry
// {image, format, size, imgWidth, imgHeight}; their bytes are decoded once
// into thumbDir/<id>.<format> and listed in `thumbs` (id -> file path).
Singleton {
    id: root

    property bool clipboardOpen:    false
    property var  clipboardList:    []
    property var  _clipboardBuffer: []
    // id -> decoded image path; reassigned (not mutated) so bindings update.
    property var  thumbs:           ({})

    readonly property string thumbDir: Paths.cacheDir + "/cliphist"
    readonly property var _binaryRe: /^\[\[ binary data (.+) (\w+) (\d+)x(\d+) \]\]$/

    function openClipboard() {
        FocusService.captureThenOpen(() => { root.clipboardOpen = true; root.refreshClipboard() })
    }
    function closeClipboard() { clipboardOpen = false }
    onClipboardOpenChanged: if (!clipboardOpen) FocusService.refocusLastWindow()

    function refreshClipboard() {
        clipboardListProc.running = false
        clipboardListProc.running = true
    }
    function copyClipboardEntry(id) {
        copyClipboardProc.target = id
        copyClipboardProc.running = false
        copyClipboardProc.running = true
    }
    function deleteClipboardEntry(id) {
        deleteClipboardProc.target = id
        deleteClipboardProc.running = false
        deleteClipboardProc.running = true
    }

    // External control: `qs ipc call clipboard toggle|open|close`
    IpcHandler {
        target: "clipboard"
        function toggle() {
            if (root.clipboardOpen) root.clipboardOpen = false
            else                    root.openClipboard()
        }
        function open()   { root.openClipboard()  }
        function close()  { root.closeClipboard() }
    }

    Process {
        id: clipboardListProc
        command: ["cliphist", "list"]
        onRunningChanged: if (running) root._clipboardBuffer = []
        stdout: SplitParser {
            onRead: line => {
                const t = line.indexOf("\t")
                if (t <= 0) return
                const entry = {
                    id:      line.substring(0, t),
                    preview: line.substring(t + 1),
                    image:   false
                }
                const m = root._binaryRe.exec(entry.preview)
                if (m) {
                    entry.image     = true
                    entry.size      = m[1]
                    entry.format    = m[2].toLowerCase()
                    entry.imgWidth  = parseInt(m[3])
                    entry.imgHeight = parseInt(m[4])
                }
                root._clipboardBuffer.push(entry)
            }
        }
        onExited: {
            root.clipboardList = root._clipboardBuffer.slice()
            root._decodeThumbs()
        }
    }

    // Decode every image entry not yet cached and drop cache files whose
    // entry is gone; `thumbs` is published once the files exist.
    function _decodeThumbs() {
        const files = root.clipboardList
            .filter(e => e.image)
            .map(e => e.id + "." + e.format.replace(/[^a-z0-9]/g, ""))
        thumbProc.files = files
        thumbProc.running = false
        thumbProc.running = true
    }
    Process {
        id: thumbProc
        property var files: []
        command: ["sh", "-c", `
            dir="$1"; shift
            mkdir -p "$dir" || exit 1
            keep=" $* "
            for f in "$@"; do
                [ -s "$dir/$f" ] && continue
                cliphist decode "\${f%.*}" > "$dir/$f.part" && mv "$dir/$f.part" "$dir/$f"
                rm -f "$dir/$f.part"
            done
            for p in "$dir"/*; do
                [ -e "$p" ] || continue
                case "$keep" in *" \${p##*/} "*) ;; *) rm -f "$p" ;; esac
            done`, "sh", root.thumbDir].concat(files)
        onExited: {
            const map = {}
            for (const f of files)
                map[f.substring(0, f.lastIndexOf("."))] = root.thumbDir + "/" + f
            root.thumbs = map
        }
    }
    Process {
        id: copyClipboardProc
        property string target: ""
        environment: ({ ID: target })
        command: ["sh", "-c", "cliphist decode \"$ID\" | wl-copy"]
    }
    Process {
        id: deleteClipboardProc
        property string target: ""
        environment: ({ ID: target })
        // cliphist delete takes "id<TAB>preview" on stdin; pipe only the
        // matching line.
        command: ["sh", "-c",
                  "cliphist list | awk -v id=\"$ID\" 'index($0,id\"\\t\")==1' | cliphist delete"]
        onExited: root.refreshClipboard()
    }
}
