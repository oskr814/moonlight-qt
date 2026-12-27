import QtQuick
import QtQuick.Controls
import "qrc:/gui"

// Stands in for main.qml
Item {
    width: 1920
    height: 1080
    Item { id: toolBar }
    Rectangle {
        anchors.fill: parent
        color: "#050705"
        ConsoleScene { id: consoleScene; objectName: "scene"; anchors.fill: parent }
    }
    StackView {
        id: stackView
        objectName: "stack"
        anchors.fill: parent
        initialItem: "qrc:/gui/ConsoleView.qml"
    }
}
