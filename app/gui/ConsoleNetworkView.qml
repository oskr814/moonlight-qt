import QtQuick
import QtQuick.Controls

import ConsoleController 1.0
import StreamingPreferences 1.0

// Finds out the best resolution that the network can carry
FocusScope {
    id: view
    objectName: qsTr("Medir mi red")

    readonly property bool usesConsoleScene: true
    readonly property string sceneMode: page === "done" ? (pick.smooth ? "menu" : "confirm") : page === "busy" ? "confirm" :
                                        page === "error" ? "error" : "measuring"
    readonly property string page: ConsoleController.networkState
    readonly property bool busy: page === "starting" || page === "measuring"
    readonly property var pick: ConsoleController.networkPick
    readonly property var step: ConsoleController.networkSteps[ConsoleController.networkStep]
    readonly property bool picked: inUse(pick)
    // The resolutions come before the buttons, and can be chosen once measured
    readonly property int choices: page === "done" ? ConsoleController.networkSteps.length : 0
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
        if (page === "done" && !picked) {
            return [{ "text": qsTr("Usar %1 a %2 Mbps").arg(pick.name).arg(mbps(pick.kbps)), "run": function() { use(-1) } }, again, { "text": qsTr("Dejarlo como está"), "run": leave }]
        }
        return page === "error" ? [again, { "text": qsTr("Volver"), "run": leave }] : [{ "text": qsTr("Listo"), "run": leave }, again]
    }

    readonly property string explanation: {
        switch (page) {
        case "starting": return qsTr("Preparando la medición en el PC.")
        case "measuring": return qsTr("El PC envía datos como si jugaras en cada resolución a %1 fps, con algo de margen.").arg(StreamingPreferences.fps)
        case "error": return ConsoleController.networkError
        case "busy": return qsTr("%1 sigue abierto en el PC y alteraría la medición. Si lo cierras, perderás lo que no hayas guardado.").arg(ConsoleController.networkError)
        case "done":
            if (!pick.smooth) {
                return qsTr("Ninguna resolución llegó sin cortes. Usa cable o acerca el Mac al router, y mide otra vez.")
            }
            return picked ? qsTr("Ya usas la mejor opción para tu red.") : qsTr("Es la más alta que llegó sin cortes a %1 fps. También puedes elegir otra de la lista.").arg(StreamingPreferences.fps)
        }
        return ""
    }

    function inUse(result) {
        return result.width === StreamingPreferences.width && result.height === StreamingPreferences.height &&
               result.kbps === StreamingPreferences.bitrateKbps
    }

    function use(index) {
        ConsoleController.useNetworkResult(index)
        leave()
    }

    function mbps(kbps) {
        return Number(Math.round(kbps / 100) / 10).toLocaleString(Qt.locale("es"), "f", kbps % 1000 < 50 ? 0 : 1)
    }

    function verdict(step, index) {
        switch (step.quality) {
        case "smooth": return qsTr("Fluido")
        case "uneven": return step.stalls === 1 ? qsTr("Posibles tirones: 1 microcorte") :
                              step.stalls > 1 ? qsTr("Posibles tirones: %1 microcortes").arg(step.stalls) : qsTr("Posibles tirones")
        case "poor": return step.lost >= 0.1 ? qsTr("No alcanza: se pierde el %1 %").arg(Number(step.lost).toLocaleString(Qt.locale("es"), "f", 1)) : qsTr("No alcanza")
        case "unknown": return qsTr("No se pudo medir")
        }
        return page === "measuring" && index === ConsoleController.networkStep ? qsTr("Midiendo…") : ""
    }

    function leave() {
        ConsoleController.cancelNetworkTest()
        stackView.pop(StackView.Immediate)
    }

    function run() {
        if (current < choices) {
            use(current)
        }
        else if (entries[current - choices]) {
            entries[current - choices].run()
        }
    }

    readonly property int stepIndex: ConsoleController.networkStep
    onStepIndexChanged: advance()
    onPageChanged: {
        // Not "choices", which may not have been updated yet
        current = page === "done" ? ConsoleController.networkSteps.length : 0
        progress.stop()
        consoleScene.measured = 0
        advance()
    }

    // The ring moves on through the resolutions without ever going back
    function advance() {
        if (page === "measuring" && stepIndex < ConsoleController.networkSteps.length) {
            progress.stop()
            progress.to = (stepIndex + 1) / ConsoleController.networkSteps.length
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
        // Opening the test on the PC takes a moment too
        duration: (ConsoleController.networkSeconds + 1.5) * 1000
    }

    Item {
        id: keys
        focus: true
        Keys.onUpPressed: view.current = Math.max(0, view.current - 1)
        Keys.onDownPressed: view.current = Math.min(view.choices + view.entries.length - 1, view.current + 1)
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
                      view.pick.smooth ? qsTr("Te conviene %1").arg(view.pick.name) : qsTr("Tu red se queda corta")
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

            // What was found out about each resolution
            Column {
                visible: view.page === "measuring" || view.page === "done"
                x: -14
                bottomPadding: 6
                spacing: 2

                Repeater {
                    model: ConsoleController.networkSteps

                    Rectangle {
                        id: row
                        readonly property bool current: index < view.choices && index === view.current
                        readonly property color ink: current ? "#0c120a" : "#f2f7ee"
                        width: line.width + 28
                        height: 32
                        radius: 16
                        color: current ? "#f2fbea" : "transparent"
                        readonly property string quality: modelData.quality
                        readonly property bool active: view.page === "measuring" && index === ConsoleController.networkStep
                        opacity: quality !== "" || active ? 1 : 0.45

                        MouseArea {
                            anchors.fill: parent
                            enabled: view.choices > 0
                            hoverEnabled: true
                            // As with the buttons, a pointer at rest doesn't choose
                            onPositionChanged: function(mouse) {
                                if (consoleScene.pointerMoved(this, mouse)) {
                                    view.current = index
                                }
                            }
                            onClicked: view.use(index)
                        }

                        Row {
                            id: line
                            x: 14
                            anchors.verticalCenter: parent.verticalCenter

                            Rectangle {
                                y: 7
                                width: 10
                                height: 10
                                radius: 5
                                color: row.quality === "smooth" ? "#9bf06a" : row.quality === "uneven" ? "#f2c14e" :
                                       row.quality === "poor" ? "#ff6b57" : "#5d6a56"
                            }
                            Item { width: 14; height: 24 }
                            Text {
                                width: 74
                                text: modelData.name
                                color: row.ink
                                font { family: consoleScene.boldFont; pixelSize: 19 }
                            }
                            Text {
                                width: 100
                                text: qsTr("%1 Mbps").arg(view.mbps(modelData.kbps))
                                color: row.current ? row.ink : "#b4c1ac"
                                font { family: consoleScene.mediumFont; pixelSize: 18; features: { "tnum": 1 } }
                            }
                            Text {
                                text: view.verdict(modelData, index) + (view.inUse(modelData) ? qsTr(" · en uso") : "")
                                textFormat: Text.PlainText
                                color: row.ink
                                font { family: consoleScene.mediumFont; pixelSize: 18 }
                            }
                        }
                    }
                }
            }

            Column {
                x: -22
                spacing: 6

                Repeater {
                    model: view.entries

                    ConsoleButton {
                        text: modelData.text
                        current: view.choices + index === view.current
                        onHovered: view.current = view.choices + index
                        onClicked: {
                            view.current = view.choices + index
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
                text: view.step ? view.step.name : ""
                color: "#f2f7ee"
                font { family: consoleScene.boldFont; pixelSize: 80; features: { "tnum": 1 } }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: view.step ? qsTr("%1 Mbps de prueba").arg(view.step.sent) : ""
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
