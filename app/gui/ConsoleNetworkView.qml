import QtQuick
import QtQuick.Controls

import ConsoleController 1.0
import StreamingPreferences 1.0

// Measures whether the network can carry the stream
FocusScope {
    id: view
    objectName: qsTr("Medir mi red")

    readonly property bool usesConsoleScene: true
    readonly property string sceneMode: page === "done" ? (ConsoleController.networkEnough ? "menu" : "confirm") : page === "busy" ? "confirm" :
                                        page === "error" ? "error" : "measuring"
    readonly property string page: ConsoleController.networkState
    readonly property bool busy: page === "starting" || page === "measuring"
    readonly property bool lower: ConsoleController.networkBitrate < StreamingPreferences.bitrateKbps / 1000
    property int current: 0

    readonly property var entries: {
        var again = { "text": qsTr("Medir otra vez"), "run": function() { ConsoleController.measureNetwork(false) } }
        if (busy) {
            return [{ "text": qsTr("Cancelar"), "run": leave }]
        }
        if (page === "busy") {
            return [{ "text": qsTr("Cancelar"), "run": leave },
                    { "text": qsTr("Cerrar y medir"), "run": function() { ConsoleController.measureNetwork(true) } }]
        }
        if (page === "done" && !ConsoleController.networkEnough && lower) {
            return [{ "text": qsTr("Bajar a %1 Mbps").arg(ConsoleController.networkBitrate), "run": function() {
                        ConsoleController.answerSuggestion(ConsoleController.networkBitrate)
                        leave()
                    }}, again, { "text": qsTr("Dejarlo como está"), "run": leave }]
        }
        return page === "error" ? [again, { "text": qsTr("Volver"), "run": leave }] : [{ "text": qsTr("Listo"), "run": leave }, again]
    }

    readonly property string explanation: {
        var lost = Number(ConsoleController.networkLost).toLocaleString(Qt.locale("es"), "f", 1)
        switch (page) {
        case "starting": return qsTr("Preparando la medición en el PC.")
        case "measuring": return qsTr("El PC está enviando datos a este Mac, con más velocidad de la que necesitas para jugar.")
        case "error": return ConsoleController.networkError
        case "busy": return qsTr("%1 sigue abierto en el PC y alteraría la medición. Si lo cierras, perderás lo que no hayas guardado.").arg(ConsoleController.networkError)
        case "done":
            if (ConsoleController.networkEnough) {
                return qsTr("Llegaron %1 Mbps casi sin pérdidas. Hay margen para los %2 Mbps que usas al jugar.")
                       .arg(ConsoleController.networkReceived).arg(StreamingPreferences.bitrateKbps / 1000)
            }
            return qsTr("Llegaron %1 de %2 Mbps y se perdió el %3 % de los datos.").arg(ConsoleController.networkReceived)
                   .arg(ConsoleController.networkSent).arg(lost) + " " +
                   (lower ? qsTr("Con %1 Mbps deberías jugar sin cortes.").arg(ConsoleController.networkBitrate) :
                            qsTr("Prueba con cable o acerca el Mac al router."))
        }
        return ""
    }

    function leave() {
        ConsoleController.cancelNetworkTest()
        stackView.pop(StackView.Immediate)
    }

    function run() {
        if (entries[current]) {
            entries[current].run()
        }
    }

    onPageChanged: {
        current = 0
        progress.stop()
        consoleScene.measured = 0
        if (page === "measuring") {
            progress.start()
        }
    }

    StackView.onActivated: {
        toolBar.visible = false
        keys.forceActiveFocus()
        ConsoleController.measureNetwork(false)
    }

    NumberAnimation {
        id: progress
        target: consoleScene
        property: "measured"
        from: 0
        to: 1
        duration: ConsoleController.networkSeconds * 1000
    }

    Item {
        id: keys
        focus: true
        Keys.onUpPressed: view.current = Math.max(0, view.current - 1)
        Keys.onDownPressed: view.current = Math.min(view.entries.length - 1, view.current + 1)
        Keys.onReturnPressed: view.run()
        Keys.onEnterPressed: view.run()
        Keys.onSpacePressed: view.run()
        Keys.onEscapePressed: view.leave()
        Keys.onBackPressed: view.leave()
        Keys.onMenuPressed: {}
        Keys.onHangupPressed: {}
    }

    Item {
        width: 1280
        height: 720
        anchors.centerIn: parent
        scale: consoleScene.unit

        Column {
            x: 72
            width: 480
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: 10
            spacing: 14

            Text {
                width: parent.width
                text: view.busy ? qsTr("Midiendo tu red") : view.page === "error" ? qsTr("No se pudo medir") :
                      view.page === "busy" ? qsTr("Hay algo abierto") :
                      ConsoleController.networkEnough ? qsTr("Tu red aguanta") : qsTr("Tu red se queda corta")
                wrapMode: Text.Wrap
                color: "#f2f7ee"
                font { family: consoleScene.boldFont; pixelSize: 44; letterSpacing: -1 }
            }

            Text {
                width: 430
                height: Math.max(implicitHeight, 56)
                text: view.explanation
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: "#b4c1ac"
                lineHeight: 1.12
                font { family: consoleScene.mediumFont; pixelSize: 18 }
            }

            Column {
                x: -22
                spacing: 6

                Repeater {
                    model: view.entries

                    ConsoleButton {
                        text: modelData.text
                        current: index === view.current
                        onHovered: view.current = index
                        onClicked: {
                            view.current = index
                            view.run()
                        }
                    }
                }
            }
        }

        // Speed of the test, in the middle of the moon
        Column {
            x: 930 - width / 2
            y: 360 - height / 2
            opacity: view.page === "measuring" ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 400 } }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: ConsoleController.networkSent
                color: "#f2f7ee"
                font { family: consoleScene.boldFont; pixelSize: 80; features: { "tnum": 1 } }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Mbps de prueba")
                color: "#c3cfbc"
                font { family: consoleScene.mediumFont; pixelSize: 17 }
            }
        }

        Row {
            x: 72
            y: 654
            spacing: 26

            ConsoleHint {
                button: "A"
                text: qsTr("Elegir")
                onClicked: view.run()
            }

            ConsoleHint {
                button: "B"
                text: view.busy ? qsTr("Cancelar") : qsTr("Volver")
                onClicked: view.leave()
            }
        }
    }
}
