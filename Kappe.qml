import QtQuick

// A key drawn as a keycap ("Esc", "Tab"), with a hairline at the bottom as its edge.
Item {
    id: root
    property string text: ""
    property bool leuchtet: false

    implicitWidth: Math.max(implicitHeight, label.implicitWidth + 10)
    implicitHeight: Stil.pixel ? 16 : 18

    Flaeche {
        anchors.fill: parent
        radius: Stil.r(5)
        farbe: root.leuchtet ? Stil.alpha(Stil.accent, 0.22) : Stil.fill(0.075)
    }
    Rectangle {
        visible: !Stil.pixel
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 3
        anchors.rightMargin: 3
        height: 1
        color: Qt.rgba(0, 0, 0, 0.28)
    }
    Rectangle {
        visible: Stil.pixel
        anchors.fill: parent
        color: "transparent"
        border.width: 1
        border.color: root.leuchtet ? Stil.accent : Stil.pixelLine
    }
    Schrift {
        id: label
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -0.5
        text: root.text
        color: root.leuchtet ? Stil.accent : Stil.text
        opacity: root.leuchtet ? 1 : 0.82
        font.pixelSize: Stil.fs(10)
        font.weight: Font.DemiBold
    }
}
