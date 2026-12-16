import QtQuick

// Text in the shell's font. In pixel style rendered natively (the block font
// stays sharp) with a shadow offset by one font-pixel step.
Text {
    id: t

    color: Stil.text
    font.family: Stil.font
    font.pixelSize: Stil.fs(13)
    font.styleName: Stil.pixel && font.pixelSize >= 16 ? "Regular" : ""
    renderType: Stil.pixel ? Text.NativeRendering : Text.QtRendering

    Loader {
        z: -1
        active: Stil.pixel && t.text !== ""
        readonly property int step: Math.max(1, Math.round(t.font.pixelSize / 8))
        x: step
        y: step
        width: t.width
        height: t.height
        sourceComponent: Text {
            width: t.width
            height: t.height
            text: t.text
            font: t.font
            color: Qt.rgba(t.color.r / 4, t.color.g / 4, t.color.b / 4, t.color.a)
            textFormat: t.textFormat
            elide: t.elide
            wrapMode: t.wrapMode
            maximumLineCount: t.maximumLineCount
            horizontalAlignment: t.horizontalAlignment
            verticalAlignment: t.verticalAlignment
            lineHeight: t.lineHeight
            lineHeightMode: t.lineHeightMode
            leftPadding: t.leftPadding
            rightPadding: t.rightPadding
            renderType: Text.NativeRendering
        }
    }
}
