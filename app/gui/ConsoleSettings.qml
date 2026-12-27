import QtQuick 2.9
import QtQuick.Controls 2.2

import ConsoleController 1.0

GroupBox {
    id: consoleSettings
    padding: 12
    title: "<font color=\"skyblue\">" + qsTr("Consola y Home Assistant") + "</font>"
    font.pointSize: 12

    Component.onDestruction: ConsoleController.saveSettings()

    Connections {
        target: ConsoleController
        function onConnectionTested(ok, message) {
            statusLabel.color = ok ? "#a5d6a7" : "#ff8a80"
            statusLabel.text = message
        }
    }

    component Field: Column {
        property alias label: fieldLabel.text
        property alias text: fieldInput.text
        property alias placeholder: fieldInput.placeholderText
        property alias echoMode: fieldInput.echoMode
        signal edited(string text)

        width: parent.width

        Label {
            id: fieldLabel
            width: parent.width
            wrapMode: Text.Wrap
            font.pointSize: 12
        }

        TextField {
            id: fieldInput
            width: parent.width
            font.pointSize: 12
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            onTextEdited: parent.edited(text)
        }
    }

    component NumberSlider: Column {
        property string label
        property string unit
        property alias from: slider.from
        property alias to: slider.to
        property alias stepSize: slider.stepSize
        property alias value: slider.value
        signal edited(int value)

        width: parent.width

        Label {
            width: parent.width
            text: parent.label + ": " + slider.value + " " + parent.unit
            wrapMode: Text.Wrap
            font.pointSize: 12
        }

        Slider {
            id: slider
            width: parent.width
            snapMode: Slider.SnapAlways
            onMoved: parent.edited(value)
        }
    }

    Column {
        anchors.fill: parent
        spacing: 8

        Field {
            label: qsTr("URL de Home Assistant")
            text: ConsoleController.haUrl
            onEdited: function(text) { ConsoleController.haUrl = text }
        }

        Field {
            id: tokenField
            property string pending: ""
            label: qsTr("Token de acceso de larga duración (se guarda en el Llavero)")
            placeholder: ConsoleController.hasToken ? qsTr("Guardado. Escribe para reemplazarlo.") : ""
            echoMode: TextInput.Password
            onEdited: function(text) { pending = text }

            function store() {
                if (pending.trim() === "") {
                    return true
                }
                var saved = ConsoleController.setToken(pending)
                if (saved) {
                    pending = ""
                    text = ""
                }
                return saved
            }

            Component.onDestruction: store()
        }

        Field {
            label: qsTr("Script para encender")
            text: ConsoleController.powerOnScript
            onEdited: function(text) { ConsoleController.powerOnScript = text }
        }

        Field {
            label: qsTr("Script para programar el corte")
            text: ConsoleController.cutoffScript
            onEdited: function(text) { ConsoleController.cutoffScript = text }
        }

        Field {
            label: qsTr("Temporizador del corte")
            text: ConsoleController.cutoffTimer
            onEdited: function(text) { ConsoleController.cutoffTimer = text }
        }

        CheckBox {
            id: tvCheckBox
            width: parent.width
            text: qsTr("Si el televisor está apagado, encenderlo y poner HDMI al abrir la aplicación")
            font.pointSize: 12
            checked: ConsoleController.tvEnabled
            onToggled: ConsoleController.tvEnabled = checked
        }

        Field {
            visible: tvCheckBox.checked
            label: qsTr("Dirección MAC del televisor")
            placeholder: "00:00:00:00:00:00"
            text: ConsoleController.tvMac
            onEdited: function(text) { ConsoleController.tvMac = text }
        }

        Field {
            visible: tvCheckBox.checked
            label: qsTr("Script que cambia el televisor a HDMI")
            text: ConsoleController.tvScript
            onEdited: function(text) { ConsoleController.tvScript = text }
        }

        Button {
            text: qsTr("Guardar y probar conexión")
            onClicked: {
                if (tokenField.store()) {
                    statusLabel.color = "white"
                    statusLabel.text = qsTr("Probando…")
                    ConsoleController.testConnection()
                }
                else {
                    statusLabel.color = "#ff8a80"
                    statusLabel.text = qsTr("No se pudo guardar el token en el Llavero.")
                }
            }
        }

        Label {
            id: statusLabel
            width: parent.width
            visible: text !== ""
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.pointSize: 12
        }

        Label {
            text: qsTr("PC")
            font.pointSize: 12
        }

        AutoResizingComboBox {
            id: hostComboBox
            textRole: "name"
            width: parent.width
            displayText: currentIndex < 0 ? qsTr("Ninguno emparejado") : currentText

            Component.onCompleted: {
                model = ConsoleController.pairedHosts()
                currentIndex = model.length === 1 ? 0 : -1
                for (var i = 0; i < model.length; i++) {
                    if (model[i].uuid === ConsoleController.hostUuid) {
                        currentIndex = i
                    }
                }
                if (currentIndex < 0 && model.length > 1) {
                    displayText = qsTr("Elige un PC")
                }
            }
            onActivated: {
                displayText = Qt.binding(function() { return currentText })
                ConsoleController.hostUuid = model[currentIndex].uuid
            }
        }

        Button {
            text: qsTr("Emparejar o administrar equipos")
            onClicked: stackView.push("qrc:/gui/PcView.qml")
        }

        Field {
            label: qsTr("Aplicación de Sunshine que se abre al jugar")
            text: ConsoleController.appName
            onEdited: function(text) { ConsoleController.appName = text }
        }

        Field {
            label: qsTr("Aplicación de Sunshine que apaga el PC")
            text: ConsoleController.shutdownAppName
            onEdited: function(text) { ConsoleController.shutdownAppName = text }
        }

        NumberSlider {
            label: qsTr("Cortar el enchufe tras apagar")
            unit: qsTr("min")
            from: 5; to: 120; stepSize: 5
            value: ConsoleController.cutoffMinutes
            onEdited: function(value) { ConsoleController.cutoffMinutes = value }
        }

        NumberSlider {
            label: qsTr("Tiempo máximo de arranque")
            unit: qsTr("s")
            from: 60; to: 600; stepSize: 30
            value: ConsoleController.bootTimeout
            onEdited: function(value) { ConsoleController.bootTimeout = value }
        }

        NumberSlider {
            label: qsTr("Espera a que Windows inicie sesión")
            unit: qsTr("s")
            from: 0; to: 90; stepSize: 5
            value: ConsoleController.settleSeconds
            onEdited: function(value) { ConsoleController.settleSeconds = value }
        }

        CheckBox {
            width: parent.width
            text: qsTr("Encender y jugar al abrir la aplicación")
            font.pointSize: 12
            checked: ConsoleController.autoStart
            onToggled: ConsoleController.autoStart = checked
        }

        Button {
            text: qsTr("Elegir qué abre el botón de inicio del mando")
            onClicked: {
                var error = ConsoleController.openHomeButtonSettings()
                if (error) {
                    statusLabel.color = "#ff8a80"
                    statusLabel.text = error
                }
            }
        }
    }
}
