import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.modules.appearance
import qs.common

// "Identify displays": while MonitorService.identifying, every screen shows
// its number (same as the Monitors pane diagram) in the bottom-left corner.
// Click-through, no keyboard.
// Triggered from the Monitors pane or `qs ipc call monitormode identify`.
Scope {
    id: scope

    required property var theme

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData

            readonly property real uiScale: AppearanceService.scaleFor(modelData.name)
            readonly property string number: MonitorService.monitorNumber(modelData.name)

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "quickshell:monitor-identify"
            anchors { top: true; left: true; right: true; bottom: true }
            exclusiveZone: -1
            color: "transparent"
            // Fully click-through; mapped only for the pop in/out.
            mask: Region {}
            visible: pop.shown

            // Number badge, bottom-left: solid accent-tinted tile with a
            // glowing border, soft drop shadow and a small accent bar.
            Item {
                id: badge
                readonly property real s: win.uiScale
                readonly property color accent: scope.theme.primary
                anchors { left: parent.left; bottom: parent.bottom
                          leftMargin: 32 * s; bottomMargin: 32 * s }
                width:  148 * s
                height: 148 * s
                opacity: 0
                transform: PopAnim {
                    id: pop
                    item: badge
                    open: MonitorService.identifying
                    origin.x: 0
                    origin.y: badge.height
                }

                // Soft shadow (two stacked, offset layers).
                Repeater {
                    model: [ { spread: 10, alpha: 0.12 }, { spread: 4, alpha: 0.22 } ]
                    Rectangle {
                        required property var modelData
                        x: -modelData.spread * badge.s
                        y: (-modelData.spread + 8) * badge.s
                        width:  badge.width  + 2 * modelData.spread * badge.s
                        height: badge.height + 2 * modelData.spread * badge.s
                        radius: tile.radius + modelData.spread * badge.s
                        color: Qt.rgba(0, 0, 0, modelData.alpha)
                    }
                }

                // Outer glow ring.
                Rectangle {
                    anchors { fill: tile; margins: -5 * badge.s }
                    radius: tile.radius + 5 * badge.s
                    color: "transparent"
                    border.width: 3 * badge.s
                    border.color: Qt.rgba(badge.accent.r, badge.accent.g, badge.accent.b, 0.25)
                }

                Rectangle {
                    id: tile
                    anchors.fill: parent
                    radius: 36 * badge.s
                    // Solid fill: theme background lightly tinted with the accent.
                    color: Qt.tint(scope.theme.bg, Qt.rgba(badge.accent.r, badge.accent.g, badge.accent.b, 0.15))
                    border.width: Math.max(2, 2 * badge.s)
                    border.color: badge.accent

                    // Inner hairline for depth.
                    Rectangle {
                        anchors { fill: parent; margins: 7 * badge.s }
                        radius: tile.radius - 7 * badge.s
                        color: "transparent"
                        border.width: 1
                        border.color: Qt.rgba(scope.theme.fg.r, scope.theme.fg.g, scope.theme.fg.b, 0.08)
                    }

                    Text {
                        anchors { centerIn: parent; verticalCenterOffset: -6 * badge.s }
                        text: win.number || "?"
                        color: badge.accent
                        font.family: scope.theme.ff
                        font.bold: true
                        font.pixelSize: Math.round(92 * badge.s)
                    }

                    // Accent bar under the digit.
                    Rectangle {
                        anchors { horizontalCenter: parent.horizontalCenter
                                  bottom: parent.bottom; bottomMargin: 18 * badge.s }
                        width:  34 * badge.s
                        height: 4 * badge.s
                        radius: height / 2
                        color: badge.accent
                    }
                }
            }
        }
    }
}
