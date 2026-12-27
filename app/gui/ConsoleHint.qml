import QtQuick

// Controller button with its action
Row {
    id: hint
    property string button
    property string text
    signal clicked()

    spacing: 8

    Rectangle {
        width: Math.max(25, key.implicitWidth + 14)
        height: 25
        radius: 12.5
        color: "transparent"
        border { width: 1.5; color: "#7f8d78" }

        Text {
            id: key
            anchors.centerIn: parent
            text: hint.button
            color: "#b4c1ac"
            font { family: consoleScene.boldFont; pixelSize: 13 }
        }
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: hint.text
        color: "#b4c1ac"
        font { family: consoleScene.mediumFont; pixelSize: 16 }
    }

    TapHandler { onTapped: hint.clicked() }
}
