import QtQuick 2.9
import QtQuick.Controls 2.2

// Large button for use from the couch
Button {
    id: button
    implicitWidth: 460
    implicitHeight: 72
    font.pointSize: 22
    activeFocusOnTab: true
    opacity: enabled ? 1 : 0.4

    background: Rectangle {
        radius: 10
        color: button.activeFocus ? "#3F51B5" : (button.hovered ? "#484848" : "#3a3a3a")
        border.color: "white"
        border.width: button.activeFocus ? 3 : 0
    }

    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
}
