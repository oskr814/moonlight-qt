import QtQuick
import QtQuick.Controls
import QtQml.Models

import ComputerManager 1.0
import ComputerModel 1.0
import ConsoleController 1.0

// Pairs a PC with the PIN that Sunshine asks for
FocusScope {
    id: view
    objectName: qsTr("Empareja tu PC")

    readonly property bool usesConsoleScene: true
    readonly property string sceneMode: page === "error" ? "error" : page === "done" ? "menu" : "pairing"

    // "list", "address", "searching", "pin", "done" or "error"
    property string page: "list"
    property int current: 0
    property var candidates: []
    property var pairedBefore: []
    property string pin: ""
    property string hostName: ""
    property string error: ""

    readonly property var entries: {
        var list = []
        switch (page) {
        case "list":
            list = candidates.map(function(host) {
                return { "text": host.name, "run": function() { pair(host) } }
            })
            list.push({ "text": qsTr("Escribir la dirección"), "run": function() { page = "address"; editor.open("") } })
            break
        case "error":
            list.push({ "text": qsTr("Intentar otra vez"), "run": function() { page = "list" } })
            break
        case "done":
            return [{ "text": qsTr("Listo"), "run": leave }]
        }
        list.push({ "text": qsTr("Cancelar"), "run": goBack })
        return list
    }

    readonly property string explanation: {
        switch (page) {
        case "list": return candidates.length > 0 ? qsTr("Elige el PC. Tiene que estar encendido y con Sunshine abierto.") :
                                                    qsTr("Buscando en tu red. El PC tiene que estar encendido y con Sunshine abierto.")
        case "searching": return qsTr("Buscando el PC en esa dirección.")
        case "pin": return qsTr("En %1, abre el panel de Sunshine, entra en la sección PIN y escribe este número.").arg(hostName)
        case "done": return qsTr("%1 está listo para jugar desde aquí.").arg(hostName)
        case "error": return error
        }
        return ""
    }

    // Lists the PCs that can be paired right now
    function refresh() {
        var list = []
        for (var i = 0; i < computers.count; i++) {
            var host = computers.objectAt(i)
            if (host && host.candidate) {
                list.push({ "name": host.name, "index": i })
            }
        }
        if (JSON.stringify(list) !== JSON.stringify(candidates)) {
            candidates = list
            current = Math.min(current, entries.length - 1)
        }
    }

    function pair(host) {
        pairedBefore = ConsoleController.pairedHosts().map(function(h) { return h.uuid })
        hostName = host.name
        pin = computerModel.generatePinString()
        page = "pin"
        computerModel.pairComputer(host.index, pin)
    }

    function fail(text) {
        error = text
        page = "error"
    }

    function leave() {
        stackView.pop(StackView.Immediate)
    }

    function goBack() {
        // A request to pair can't be taken back, but it does nothing without the PIN
        page === "list" || page === "done" ? leave() : page = "list"
    }

    function run() {
        if (entries[current]) {
            entries[current].run()
        }
    }

    onPageChanged: {
        current = 0
        if (page !== "address") {
            keys.forceActiveFocus()
        }
    }

    StackView.onActivated: {
        toolBar.visible = false
        keys.forceActiveFocus()
    }

    ComputerModel {
        id: computerModel
        Component.onCompleted: initialize(ComputerManager)
        onPairingCompleted: function(error) {
            if (view.page !== "pin") {
                return
            }
            if (error) {
                view.fail(error)
                return
            }
            // Play on the PC that has just been paired
            var added = ConsoleController.pairedHosts().filter(function(h) { return view.pairedBefore.indexOf(h.uuid) < 0 })
            if (added.length === 1) {
                ConsoleController.hostUuid = added[0].uuid
                ConsoleController.saveSettings()
            }
            view.page = "done"
        }
    }

    Instantiator {
        id: computers
        model: computerModel
        delegate: QtObject {
            readonly property string name: model.name
            readonly property bool candidate: model.online && !model.paired && !model.statusUnknown
            onNameChanged: Qt.callLater(view.refresh)
            onCandidateChanged: Qt.callLater(view.refresh)
        }
        onObjectAdded: Qt.callLater(view.refresh)
        onObjectRemoved: Qt.callLater(view.refresh)
    }

    Connections {
        target: ComputerManager
        function onComputerAddCompleted(success, detectedPortBlocking) {
            if (view.page !== "searching") {
                return
            }
            if (success) {
                view.page = "list"
            }
            else {
                view.fail(qsTr("No se encontró Sunshine en esa dirección. Comprueba que el PC esté encendido."))
            }
        }
    }

    Item {
        id: keys
        focus: true
        Keys.onUpPressed: view.current = Math.max(0, view.current - 1)
        Keys.onDownPressed: view.current = Math.min(view.entries.length - 1, view.current + 1)
        Keys.onReturnPressed: view.run()
        Keys.onEnterPressed: view.run()
        Keys.onSpacePressed: view.run()
        Keys.onEscapePressed: view.goBack()
        Keys.onBackPressed: view.goBack()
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
                text: view.page === "done" ? qsTr("PC emparejado") : view.page === "error" ? qsTr("Algo no salió bien") : view.objectName
                wrapMode: Text.Wrap
                color: "#f2f7ee"
                font { family: consoleScene.boldFont; pixelSize: 44; letterSpacing: -1 }
            }

            Text {
                width: 430
                height: Math.max(implicitHeight, 56)
                visible: view.page !== "address"
                text: view.explanation
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: "#b4c1ac"
                lineHeight: 1.12
                font { family: consoleScene.mediumFont; pixelSize: 18 }
            }

            ConsoleEditor {
                id: editor
                width: 440
                visible: view.page === "address"
                title: qsTr("Dirección del PC")
                placeholder: "192.168.1.20"
                help: qsTr("La muestra Windows en los ajustes de red.")
                onAccepted: function(text) {
                    if (text !== "") {
                        view.page = "searching"
                        ComputerManager.addNewHostManually(text)
                    }
                }
                onCancelled: view.page = "list"
            }

            Column {
                x: -22
                spacing: 6
                visible: view.page !== "address"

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

        // The PIN, in the middle of the moon
        Text {
            x: 930 - width / 2
            y: 360 - height / 2
            opacity: view.page === "pin" ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 400 } }
            text: view.pin
            color: "#f2f7ee"
            font { family: consoleScene.boldFont; pixelSize: 88; letterSpacing: 8; features: { "tnum": 1 } }
        }

        Row {
            x: 72
            y: 654
            spacing: 26

            ConsoleHint {
                button: "A"
                text: view.page === "address" ? qsTr("Buscar") : qsTr("Elegir")
            }

            ConsoleHint {
                button: "B"
                text: view.page === "list" || view.page === "done" ? qsTr("Volver") : qsTr("Cancelar")
                onClicked: view.goBack()
            }
        }
    }
}
