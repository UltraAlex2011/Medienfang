import QtQuick

// Kopfzeile: Titel, leiser Untertitel, rechts die wichtigsten Tasten als Kappen.
Item {
    id: root
    property string titel: ""
    property string untertitel: ""
    property var tasten: []     // [["Esc", "schließen"], ...]

    implicitHeight: 26

    Schrift {
        id: titelText
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        text: root.titel
        font.family: Stil.displayFont
        font.pixelSize: Stil.fs(16)
        font.weight: Font.DemiBold
        font.letterSpacing: Stil.pixel ? 0 : -0.2
    }
    Schrift {
        anchors.left: titelText.right
        anchors.leftMargin: 12
        anchors.right: tastenReihe.left
        anchors.rightMargin: 12
        anchors.baseline: titelText.baseline
        text: root.untertitel
        color: Stil.textMuted
        opacity: 0.9
        elide: Text.ElideRight
        font.pixelSize: Stil.fs(12)
    }
    Row {
        id: tastenReihe
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 14
        Repeater {
            model: root.tasten
            Row {
                required property var modelData
                spacing: 6
                Kappe {
                    anchors.verticalCenter: parent.verticalCenter
                    text: parent.modelData[0]
                }
                Schrift {
                    anchors.verticalCenter: parent.verticalCenter
                    text: parent.modelData[1]
                    color: Stil.textMuted
                    opacity: 0.8
                    font.pixelSize: Stil.fs(11)
                }
            }
        }
    }
}
