import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Window 2.2

import ComputerManager 1.0
import ConsoleController 1.0

FocusScope {
    id: consoleView
    objectName: qsTr("Consola")
    focus: true

    property bool startedOnce: false
    // Set while a session is on screen so we can report how it ended
    property bool sessionConnected: false
    property string sessionError: ""

    readonly property int phase: ConsoleController.phase
    readonly property bool inMenu: phase === ConsoleController.PhaseMenu
    readonly property bool failed: phase === ConsoleController.PhaseFailed
    readonly property bool shuttingDown: phase === ConsoleController.PhaseShuttingDown ||
                                         phase === ConsoleController.PhaseScheduling ||
                                         phase === ConsoleController.PhaseWaitingOffline
    readonly property bool busy: !inMenu && !failed

    function focusDefault() {
        if (!StackView.view || StackView.status !== StackView.Active) {
            return
        }
        if (inMenu) {
            playButton.forceActiveFocus(Qt.TabFocus)
        }
        else if (failed) {
            retryButton.forceActiveFocus(Qt.TabFocus)
        }
        else {
            cancelButton.forceActiveFocus(Qt.TabFocus)
        }
    }

    // A closing dialog returns the focus to the button that opened
    // it, which may have been hidden in the meantime
    function restoreFocus() {
        var item = Window.activeFocusItem
        if (!item || !item.visible || !item.enabled) {
            focusDefault()
        }
    }

    function stepText() {
        switch (phase) {
        case ConsoleController.PhaseChecking: return qsTr("Comprobando el PC…")
        case ConsoleController.PhasePoweringOn: return qsTr("Encendiendo el enchufe…")
        case ConsoleController.PhaseWaitingHost: return qsTr("Esperando a que el PC arranque…")
        case ConsoleController.PhaseClosingApp: return qsTr("Cerrando la aplicación abierta…")
        case ConsoleController.PhaseSettling: return qsTr("Esperando a que Windows inicie sesión…")
        case ConsoleController.PhaseLaunching:
        case ConsoleController.PhaseStreaming: return qsTr("Abriendo %1…").arg(ConsoleController.appName)
        case ConsoleController.PhaseShuttingDown: return qsTr("Apagando el PC…")
        case ConsoleController.PhaseScheduling: return qsTr("Programando el corte del enchufe…")
        case ConsoleController.PhaseWaitingOffline: return qsTr("Esperando a que el PC se apague…")
        }
        return ""
    }

    // Position within the power on sequence
    function stepIndex() {
        switch (phase) {
        case ConsoleController.PhaseChecking:
        case ConsoleController.PhasePoweringOn: return 0
        case ConsoleController.PhaseWaitingHost:
        case ConsoleController.PhaseSettling: return 1
        }
        return 2
    }

    function clock(seconds) {
        var s = seconds % 60
        return Math.floor(seconds / 60) + ":" + (s < 10 ? "0" : "") + s
    }

    function onSessionCreated(appName, session) {
        sessionConnected = false
        sessionError = ""
        session.connectionStarted.connect(function() { consoleView.sessionConnected = true })

        stackView.push("qrc:/gui/StreamSegue.qml", {
            "appName": appName,
            "session": session,
            "errorHandler": function(text) { consoleView.sessionError = text }
        }, StackView.Immediate)
    }

    function onOtherAppRunning(appName) {
        otherAppDialog.appName = appName
        otherAppDialog.open()
    }

    // Wait for the buttons to be shown or hidden for the new phase
    onPhaseChanged: Qt.callLater(focusDefault)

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
        else if (!startedOnce && ConsoleController.autoStart && ConsoleController.configured) {
            // Only on a cold start. Coming back from a stream leads to the menu.
            ConsoleController.play()
        }
        startedOnce = true
        focusDefault()
    }

    StackView.onDeactivating: {
        toolBar.visible = true
    }

    // B cancels whatever is in progress. In the menu it falls
    // through to the window, which offers to quit.
    Keys.onEscapePressed: function(event) {
        if (inMenu) {
            event.accepted = false
        }
        else {
            ConsoleController.cancel()
        }
    }

    // Don't leave for the settings in the middle of a sequence
    Keys.onMenuPressed: function(event) { event.accepted = busy }
    Keys.onHangupPressed: function(event) { event.accepted = busy }

    Column {
        anchors.centerIn: parent
        spacing: 28
        width: Math.min(parent.width - 80, 900)

        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: ConsoleController.hostName || qsTr("Sin PC configurado")
            textFormat: Text.PlainText
            font.pointSize: 40
            font.bold: true
        }

        // Progress
        BusyIndicator {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 90
            height: 90
            visible: consoleView.busy
            running: visible
        }

        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: consoleView.busy
            text: consoleView.stepText()
            textFormat: Text.PlainText
            font.pointSize: 26
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: consoleView.busy && !consoleView.shuttingDown
            spacing: 30

            Repeater {
                model: [qsTr("Enchufe"), qsTr("Sunshine"), ConsoleController.appName]

                Label {
                    readonly property int current: consoleView.stepIndex()
                    text: (index < current ? "✓ " : (index === current ? "● " : "○ ")) + modelData
                    textFormat: Text.PlainText
                    font.pointSize: 18
                    opacity: index <= current ? 1 : 0.5
                }
            }
        }

        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: consoleView.busy
            text: consoleView.clock(ConsoleController.elapsed)
            font.pointSize: 18
            opacity: 0.7
        }

        // Status
        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            visible: text !== "" && !consoleView.busy
            text: consoleView.failed ? ConsoleController.error :
                  !ConsoleController.configured ? qsTr("Abre Configuración para conectar Home Assistant y emparejar tu PC.") :
                  ConsoleController.notice
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.pointSize: 20
            color: consoleView.failed ? "#ff8a80" : "white"
        }

        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: ConsoleController.cutoffSeconds > 0 && (consoleView.inMenu || consoleView.shuttingDown)
            text: qsTr("El enchufe se cortará en %1").arg(consoleView.clock(ConsoleController.cutoffSeconds))
            font.pointSize: 18
            opacity: 0.8
        }

        // Actions
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 14

            ConsoleButton {
                id: playButton
                visible: consoleView.inMenu
                text: ConsoleController.appRunning ? qsTr("Continuar") : qsTr("Jugar")
                KeyNavigation.down: shutDownButton
                onClicked: ConsoleController.play()
            }

            ConsoleButton {
                id: shutDownButton
                visible: consoleView.inMenu
                enabled: ConsoleController.hostOnline
                text: qsTr("Apagar PC")
                KeyNavigation.up: playButton
                KeyNavigation.down: settingsMenuButton
                onClicked: shutDownDialog.open()
            }

            ConsoleButton {
                id: retryButton
                visible: consoleView.failed
                text: qsTr("Reintentar")
                KeyNavigation.down: backButton
                onClicked: ConsoleController.retry()
            }

            ConsoleButton {
                id: backButton
                visible: consoleView.failed
                text: qsTr("Volver al menú")
                KeyNavigation.up: retryButton
                KeyNavigation.down: settingsMenuButton
                onClicked: ConsoleController.cancel()
            }

            ConsoleButton {
                id: settingsMenuButton
                visible: !consoleView.busy
                text: qsTr("Configuración")
                KeyNavigation.up: consoleView.failed ? backButton : shutDownButton
                KeyNavigation.down: exitButton
                onClicked: stackView.push("qrc:/gui/SettingsView.qml")
            }

            ConsoleButton {
                id: exitButton
                visible: !consoleView.busy
                text: qsTr("Salir")
                KeyNavigation.up: settingsMenuButton
                onClicked: Qt.quit()
            }

            ConsoleButton {
                id: cancelButton
                visible: consoleView.busy
                // Requests to the PC can't be taken back once they're on their way
                enabled: !consoleView.shuttingDown &&
                         consoleView.phase !== ConsoleController.PhaseClosingApp
                text: qsTr("Cancelar")
                onClicked: ConsoleController.cancel()
            }
        }
    }

    NavigableMessageDialog {
        id: shutDownDialog
        standardButtons: Dialog.Yes | Dialog.No
        text: qsTr("¿Apagar el PC? Se cerrarán todos los programas y perderás lo que no hayas guardado.")
        onAccepted: ConsoleController.shutDown()
        onClosed: Qt.callLater(consoleView.restoreFocus)
    }

    NavigableMessageDialog {
        id: otherAppDialog
        property string appName: ""
        standardButtons: Dialog.Yes | Dialog.No
        text: qsTr("%1 está abierto en el PC. ¿Cerrarlo y continuar? Perderás lo que no hayas guardado.").arg(appName)
        onAccepted: ConsoleController.quitRunningAppAndPlay()
        onClosed: Qt.callLater(consoleView.restoreFocus)
    }
}
