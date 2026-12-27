import QtQuick
import QtQuick.Controls

import ComputerManager 1.0
import ConsoleController 1.0
import StreamingPreferences 1.0

FocusScope {
    id: consoleView
    objectName: qsTr("Consola")
    focus: true

    // Shows the scene in the background of the window
    readonly property bool usesConsoleScene: true

    property bool startedOnce: false
    property bool starting: false
    // Set while a session is on screen so we can report how it ended
    property bool sessionConnected: false
    property string sessionError: ""

    // Question on screen, if any: "shutdown", "other" or "quit"
    property string question: ""
    property string otherAppName: ""
    property int current: 0

    readonly property int phase: ConsoleController.phase
    readonly property bool inMenu: phase === ConsoleController.PhaseMenu
    readonly property bool shuttingDown: phase === ConsoleController.PhaseShuttingDown ||
                                         phase === ConsoleController.PhaseScheduling ||
                                         phase === ConsoleController.PhaseWaitingOffline
    // Requests to the PC can't be taken back once they're on their way
    readonly property bool cancellable: page === "boot" && !inMenu && phase !== ConsoleController.PhaseClosingApp &&
                                        phase !== ConsoleController.PhaseStreaming

    // Depends on nothing that changes every second, so the menu isn't rebuilt under the user
    readonly property string page: {
        if (phase === ConsoleController.PhaseFailed) {
            return "error"
        }
        if (shuttingDown) {
            return "stopping"
        }
        if (!inMenu) {
            return "boot"
        }
        if (!startedOnce) {
            // Waiting for the keychain
            return ConsoleController.autoStart ? "boot" : "loading"
        }
        if (question !== "") {
            return question
        }
        if (!ConsoleController.configured) {
            return "setup"
        }
        if (ConsoleController.suggestedBitrate > 0) {
            return "suggestion"
        }
        return !ConsoleController.hostOnline ? "off" : ConsoleController.appRunning ? "paused" : "menu"
    }

    readonly property var entries: {
        var settings = { "text": qsTr("Configuración"), "run": function() { stackView.push("qrc:/gui/ConsoleSettingsView.qml", {}, StackView.Immediate) } }
        var quit = { "text": qsTr("Salir"), "run": function() { Qt.quit() } }
        var shutDown = { "text": qsTr("Apagar PC"), "off": true, "run": function() { ask("shutdown") } }
        var cancel = { "text": qsTr("Cancelar"), "run": goBack }

        switch (page) {
        case "menu":
            return [{ "text": qsTr("Jugar"), "run": ConsoleController.play }, shutDown, settings, quit]
        case "paused":
            return [{ "text": qsTr("Continuar"), "run": ConsoleController.play }, shutDown, settings, quit]
        case "off":
            return [{ "text": qsTr("Jugar"), "run": ConsoleController.play }, settings, quit]
        case "setup":
            return [settings, quit]
        case "error":
            return [{ "text": qsTr("Reintentar"), "run": ConsoleController.retry },
                    { "text": qsTr("Volver al menú"), "run": goBack }, settings]
        case "shutdown":
            return [cancel, { "text": qsTr("Apagar PC"), "off": true, "run": function() {
                question = ""
                ConsoleController.shutDown()
            }}]
        case "other":
            return [cancel, { "text": qsTr("Cerrar y continuar"), "run": function() {
                question = ""
                ConsoleController.quitRunningAppAndPlay()
            }}]
        case "quit":
            return [cancel, quit]
        case "suggestion":
            return [{ "text": qsTr("Bajar a %1 Mbps").arg(ConsoleController.suggestedBitrate),
                      "run": function() { ConsoleController.answerSuggestion(ConsoleController.suggestedBitrate) } },
                    { "text": qsTr("Dejarlo en %1 Mbps").arg(StreamingPreferences.bitrateKbps / 1000), "run": goBack }]
        }
        return []
    }

    readonly property bool turningOff: entries[current] !== undefined && entries[current].off === true

    readonly property string title: {
        switch (page) {
        case "menu": return qsTr("Listo para jugar")
        case "paused": return qsTr("Sigue jugando")
        case "off": return qsTr("PC apagado")
        case "setup": return qsTr("Conecta tu PC")
        case "error": return qsTr("Algo no salió bien")
        case "shutdown": return qsTr("¿Apagar el PC?")
        case "other": return qsTr("Hay otra cosa abierta")
        case "quit": return qsTr("¿Salir de la app?")
        case "suggestion": return qsTr("La red se quedó corta")
        }
        return ""
    }

    readonly property string explanation: {
        var minutes = ConsoleController.cutoffMinutes
        switch (page) {
        case "error": return ConsoleController.error
        case "setup": return qsTr("Abre Configuración para conectar Home Assistant y emparejar tu PC.")
        case "shutdown": return qsTr("Se cerrarán todos los programas y perderás lo que no hayas guardado. Se le quitará la corriente %1 minutos después.").arg(minutes)
        case "other": return qsTr("%1 está abierto en el PC. Si lo cierras, perderás lo que no hayas guardado.").arg(otherAppName)
        case "quit": return qsTr("El PC se queda como está.")
        case "suggestion": return qsTr("Se perdió el %1 % de los fotogramas en esta partida. Bajar de %2 a %3 Mbps debería reducirlo.")
                                  .arg(Number(ConsoleController.lostFrames).toLocaleString(Qt.locale("es"), "f", 1))
                                  .arg(StreamingPreferences.bitrateKbps / 1000).arg(ConsoleController.suggestedBitrate)
        }
        if (ConsoleController.notice !== "" && current === 0) {
            return ConsoleController.notice
        }
        if (page === "off") {
            return ConsoleController.cutoffSeconds > 0 ?
                        qsTr("Al terminar la cuenta, el PC se queda sin corriente. Si juegas antes, se cancela.") :
                        qsTr("Al jugar se enciende el enchufe y arranca el PC.")
        }
        switch (current) {
        case 0: return page === "paused" ? qsTr("Vuelve a %1, que sigue abierto en el PC.").arg(ConsoleController.appName) :
                                           qsTr("Entra directo a %1.").arg(ConsoleController.appName)
        case 1: return qsTr("Cierra Windows y quita la corriente %1 minutos después.").arg(minutes)
        case 2: return qsTr("Video, audio, mando, enchufe y Home Assistant.")
        }
        return qsTr("Vuelve a macOS. El PC sigue encendido.")
    }

    readonly property string stepText: {
        switch (phase) {
        case ConsoleController.PhaseChecking: return qsTr("Buscando el PC")
        case ConsoleController.PhasePoweringOn: return qsTr("Encendiendo el PC")
        case ConsoleController.PhaseWaitingHost: return qsTr("Iniciando Windows")
        case ConsoleController.PhaseClosingApp: return qsTr("Cerrando la aplicación abierta")
        case ConsoleController.PhaseSettling: return qsTr("Iniciando sesión")
        case ConsoleController.PhaseLaunching:
        case ConsoleController.PhaseStreaming: return qsTr("Abriendo %1").arg(ConsoleController.appName)
        case ConsoleController.PhaseShuttingDown: return qsTr("Cerrando Windows")
        case ConsoleController.PhaseScheduling: return qsTr("Programando el corte de corriente")
        case ConsoleController.PhaseWaitingOffline: return qsTr("Esperando a que el PC se apague")
        }
        return ""
    }

    readonly property int bootStep: {
        switch (phase) {
        case ConsoleController.PhaseWaitingHost: return 1
        case ConsoleController.PhaseSettling: return 2
        case ConsoleController.PhaseLaunching:
        case ConsoleController.PhaseStreaming: return 3
        }
        return 0
    }

    // Booting takes most of the time and says nothing about
    // its progress, so keep the ring moving, ever more slowly
    readonly property real bootProgress: bootStep === 1 ?
                                             0.3 + 0.42 * (1 - Math.exp(-ConsoleController.elapsed / 45)) :
                                             [0.15, 0, 0.82, 1][bootStep]

    function clock(seconds) {
        var s = seconds % 60
        return Math.floor(seconds / 60) + ":" + (s < 10 ? "0" : "") + s
    }

    function ask(what) {
        question = what
    }

    function goBack() {
        if (question !== "") {
            question = ""
        }
        else if (page === "suggestion") {
            ConsoleController.answerSuggestion(0)
        }
        else if (page === "error" || cancellable) {
            ConsoleController.cancel()
        }
        else if (inMenu && startedOnce) {
            ask("quit")
        }
    }

    function run() {
        if (entries[current]) {
            entries[current].run()
        }
    }

    function onSessionCreated(appName, session) {
        sessionConnected = false
        sessionError = ""
        session.connectionStarted.connect(function() { consoleView.sessionConnected = true })

        stackView.push("qrc:/gui/StreamSegue.qml", {
            "appName": appName,
            "session": session,
            "usesConsoleScene": true,
            "errorHandler": function(text) { consoleView.sessionError = text }
        }, StackView.Immediate)
    }

    function onOtherAppRunning(appName) {
        otherAppName = appName
        ask("other")
    }

    onPageChanged: current = 0

    Component.onCompleted: {
        ConsoleController.sessionCreated.connect(onSessionCreated)
        ConsoleController.otherAppRunning.connect(onOtherAppRunning)
        ConsoleController.initialize(ComputerManager)
    }

    StackView.onActivated: {
        toolBar.visible = false

        if (phase === ConsoleController.PhaseStreaming) {
            ConsoleController.sessionEnded(sessionConnected, sessionError)
        }
        start()
        forceActiveFocus()
    }

    // Only on a cold start. Coming back from a stream leads to the menu.
    function start() {
        // Playing emits the signal that leads here
        if (startedOnce || starting || !ConsoleController.ready) {
            return
        }
        starting = true
        if (ConsoleController.autoStart && ConsoleController.configured) {
            ConsoleController.play()
        }
        startedOnce = true
    }

    Connections {
        target: ConsoleController
        function onChanged() { consoleView.start() }
    }

    StackView.onDeactivating: {
        // The stream takes over the whole window as well
        toolBar.visible = false
    }

    Keys.onUpPressed: current = Math.max(0, current - 1)
    Keys.onDownPressed: current = Math.min(entries.length - 1, current + 1)
    Keys.onReturnPressed: run()
    Keys.onEnterPressed: run()
    Keys.onSpacePressed: run()
    Keys.onEscapePressed: goBack()
    Keys.onBackPressed: goBack()
    // The settings are only a shortcut away in the menus
    Keys.onMenuPressed: function(event) { event.accepted = !inMenu || question !== "" }
    Keys.onHangupPressed: function(event) { event.accepted = !inMenu || question !== "" }

    Binding { target: consoleScene; property: "step"; value: consoleView.bootStep }
    Binding { target: consoleScene; property: "progress"; value: consoleView.bootProgress }
    Binding { target: consoleScene; property: "dimmed"; value: consoleView.turningOff }
    Binding {
        target: consoleScene; property: "cutoff"
        value: ConsoleController.cutoffSeconds / (60 * Math.max(1, ConsoleController.cutoffMinutes))
    }
    Binding { target: consoleScene; property: "status"; value: consoleView.stepText }
    Binding {
        target: consoleScene; property: "mode"
        value: {
            var top = stackView.currentItem
            if (top && top.sceneMode) {
                return top.sceneMode
            }
            switch (consoleView.page) {
            case "boot":
            case "stopping":
            case "error":
            case "off": return consoleView.page
            case "loading":
            case "setup": return "off"
            case "shutdown":
            case "other":
            case "suggestion":
            case "quit": return "confirm"
            }
            return "menu"
        }
    }

    Item {
        id: stage
        readonly property bool menu: consoleView.entries.length > 0
        width: 1280
        height: 720
        anchors.centerIn: parent
        scale: consoleScene.unit

        // Status bar
        Row {
            x: 72
            y: 44
            spacing: 12
            visible: stage.menu

            Rectangle {
                width: 10
                height: 10
                radius: 5
                anchors.verticalCenter: parent.verticalCenter
                color: consoleView.page === "error" ? "#ff6b54" : ConsoleController.hostOnline ? "#9bf06a" : "#7f8d78"
            }

            Text {
                text: ConsoleController.hostName || qsTr("Sin PC configurado")
                textFormat: Text.PlainText
                color: "#c3cfbc"
                font { family: consoleScene.mediumFont; pixelSize: 17 }
            }

            Text {
                visible: ConsoleController.hostName !== ""
                text: consoleView.page === "off" ? qsTr("Apagado") :
                      !ConsoleController.hostOnline ? qsTr("Sin respuesta") :
                      ConsoleController.appRunning ? qsTr("Con una aplicación abierta") : qsTr("Encendido")
                color: "#98a590"
                font { family: consoleScene.mediumFont; pixelSize: 17 }
            }
        }

        Text {
            id: timeLabel
            anchors.right: parent.right
            anchors.rightMargin: 72
            y: 44
            visible: stage.menu
            color: "#c3cfbc"
            font { family: consoleScene.mediumFont; pixelSize: 17 }

            Timer {
                interval: 1000
                running: timeLabel.visible
                repeat: true
                triggeredOnStart: true
                onTriggered: timeLabel.text = Qt.formatTime(new Date(), "hh:mm")
            }
        }

        // Menu
        Column {
            id: menu
            x: 72
            width: 540
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: 10
            visible: stage.menu
            spacing: 14

            Text {
                width: parent.width
                text: consoleView.title
                wrapMode: Text.Wrap
                color: "#f2f7ee"
                lineHeight: 0.92
                font { family: consoleScene.boldFont; pixelSize: 44; letterSpacing: -1 }
            }

            Text {
                width: 430
                // Two lines, so that the menu stays put when the text changes
                height: Math.max(implicitHeight, 56)
                text: consoleView.explanation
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
                    model: consoleView.entries

                    ConsoleButton {
                        text: modelData.text
                        current: index === consoleView.current
                        onHovered: consoleView.current = index
                        onClicked: {
                            consoleView.current = index
                            consoleView.run()
                        }
                    }
                }
            }
        }

        // Entrance, played whenever the screen changes
        ParallelAnimation {
            id: entrance
            NumberAnimation { target: menu; property: "x"; from: 54; to: 72; duration: 450; easing.type: Easing.OutCubic }
            NumberAnimation { target: menu; property: "opacity"; from: 0; to: 1; duration: 350 }
        }
        Connections {
            target: consoleView
            function onPageChanged() { entrance.restart() }
        }

        // Countdown, in the middle of the moon
        Column {
            x: 930 - width / 2
            y: 360 - height / 2
            opacity: consoleView.page === "off" && ConsoleController.cutoffSeconds > 0 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 600 } }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: consoleView.clock(ConsoleController.cutoffSeconds)
                color: "#f2f7ee"
                font { family: consoleScene.boldFont; pixelSize: 80; features: { "tnum": 1 } }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("para quitar la corriente del PC")
                color: "#c3cfbc"
                font { family: consoleScene.mediumFont; pixelSize: 17 }
            }
        }

        // Hints
        Row {
            x: 72
            y: 654
            spacing: 30
            visible: stage.menu

            ConsoleHint {
                button: "A"
                text: qsTr("Elegir")
                onClicked: consoleView.run()
            }

            ConsoleHint {
                button: "B"
                text: consoleView.question !== "" ? qsTr("Cancelar") :
                      consoleView.page === "error" || consoleView.page === "suggestion" ? qsTr("Volver") : qsTr("Salir")
                onClicked: consoleView.goBack()
            }
        }

        ConsoleHint {
            anchors.right: parent.right
            anchors.rightMargin: 56
            y: 638
            visible: consoleView.cancellable && consoleScene.act === 3
            button: "B"
            text: qsTr("Cancelar")
            onClicked: consoleView.goBack()
        }
    }
}
