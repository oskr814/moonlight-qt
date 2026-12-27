import QtQuick

// Entry of a console menu. The menu decides which one is current.
Rectangle {
    id: button

    property string text
    property bool current: false
    signal hovered()
    signal clicked()

    width: label.implicitWidth + 44
    height: 52
    radius: 26
    color: current ? "#f2ffe9" : "#00f2ffe9"
    Behavior on color { ColorAnimation { duration: 150 } }

    Text {
        id: label
        x: 22
        anchors.verticalCenter: parent.verticalCenter
        text: button.text
        textFormat: Text.PlainText
        color: button.current ? "#0a1206" : "#e3ecdd"
        font { family: consoleScene.semiBoldFont; pixelSize: 24 }
        Behavior on color { ColorAnimation { duration: 150 } }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onPositionChanged: function(mouse) {
            if (consoleScene.pointerMoved(this, mouse)) {
                button.hovered()
            }
        }
        onClicked: button.clicked()
    }
}
