import QtQuick

// Asks for a text. Typing needs a keyboard, but the controller can leave it.
Column {
    id: editor

    property string title
    property string help
    property alias placeholder: hint.text
    property alias secret: secretMode.when
    signal accepted(string text)
    signal cancelled()

    function open(text) {
        input.text = text
        input.selectAll()
        input.forceActiveFocus()
    }

    spacing: 14

    Text {
        width: parent.width
        text: editor.title
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: "#f2f7ee"
        font { family: consoleScene.semiBoldFont; pixelSize: 24 }
    }

    Rectangle {
        width: parent.width
        height: 52
        radius: 16
        color: "#d91b221a"
        border { width: 2; color: "#9bf06a" }

        TextInput {
            id: input
            anchors { fill: parent; leftMargin: 20; rightMargin: 20 }
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            color: "#f2f7ee"
            selectionColor: "#2f7d32"
            selectedTextColor: "#ffffff"
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            font { family: consoleScene.mediumFont; pixelSize: 18 }
            Binding on echoMode { id: secretMode; when: false; value: TextInput.Password }

            Keys.onReturnPressed: editor.accepted(text.trim())
            Keys.onEnterPressed: editor.accepted(text.trim())
            Keys.onEscapePressed: editor.cancelled()
            Keys.onBackPressed: editor.cancelled()
            // Keep the window from acting on them
            Keys.onMenuPressed: {}
            Keys.onHangupPressed: {}
        }

        Text {
            id: hint
            anchors { fill: parent; leftMargin: 20; rightMargin: 20 }
            verticalAlignment: Text.AlignVCenter
            visible: input.text === ""
            elide: Text.ElideRight
            color: "#7f8d78"
            font: input.font
        }
    }

    Text {
        width: parent.width
        text: editor.help
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: "#b4c1ac"
        font { family: consoleScene.mediumFont; pixelSize: 16 }
    }
}
