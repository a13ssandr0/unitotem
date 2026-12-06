import QtQuick
// No Assets page: same geometry as manager/templates/no-assets.html.j2 (1vw = width / 100, line-height factors of the CSS)
Item {
    id: root
    width: 1920; height: 1080
    property string version: "UniTotem 2026.12~dev2"
    property string osVersion: "Running on Debian GNU/Linux 13 (trixie)"
    property string ip: "IP address: 10.0.2.15"
    property string host: "Hostname: unitotem-77818e"
    property bool snapY: true
    readonly property real vw: width / 100
    FontLoader { id: dejavu; source: "file:///usr/share/fonts/truetype/dejavu/DejaVuSans.ttf" }
    Rectangle { anchors.fill: parent; color: "black" }
    component Line: Text {
        property real baselineY: 0
        color: "white"
        font.family: dejavu.name
        font.hintingPreference: Font.PreferNoHinting
        renderType: Text.NativeRendering
        y: root.snapY ? Math.round(baselineY - baselineOffset) : baselineY - baselineOffset
    }
    // h1: 3.5vw, line-height 1.2, block centered on the page (height = line + 0.5rem margin)
    Line {
        id: h1
        text: "No Assets"
        font.pointSize: 3.5 * root.vw * 0.75
        x: (root.width - width) / 2
        baselineY: {
            const fs = 3.5 * root.vw, lh = 1.2 * fs, blockH = lh + 8
            const top = root.height / 2 - blockH / 2
            const content = (1901 + 483) / 2048 * fs
            return top + (lh - content) / 2 + 1901 / 2048 * fs
        }
    }
    // sysinfo: 1vw, line-height 1.5, 4 lines, margin 1vw from the left and the bottom
    Repeater {
        model: [root.version, root.osVersion, root.ip, root.host]
        Line {
            required property int index
            required property string modelData
            text: modelData
            font.pointSize: root.vw * 0.75
            x: root.vw
            baselineY: {
                const fs = root.vw, lh = 1.5 * fs
                const top = root.height - root.vw - 4 * lh
                const content = (1901 + 483) / 2048 * fs
                return top + index * lh + (lh - content) / 2 + 1901 / 2048 * fs
            }
        }
    }
}
