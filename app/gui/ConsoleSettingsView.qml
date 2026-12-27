import QtQuick
import QtQuick.Controls

import ConsoleController 1.0
import StreamingPreferences 1.0
import SystemProperties 1.0

// Settings of the console, made for the controller
FocusScope {
    id: view
    objectName: qsTr("Configuración")

    readonly property bool usesConsoleScene: true
    readonly property string sceneMode: "settings"

    property int section: 0
    property int current: 0
    // Whether the focus is on the rows or on the sections
    property bool inRows: false
    // Row whose text is being edited, if any
    property var editing: null

    property var hosts: []
    property string connection: ""
    property string connectionHelp: ""
    property string homeButtonError: ""

    readonly property int recommended: StreamingPreferences.getDefaultBitrate(StreamingPreferences.width, StreamingPreferences.height,
                                                                              StreamingPreferences.fps, StreamingPreferences.enableYUV444)

    readonly property var sections: [
        { "title": qsTr("Video"), "rows": videoRows },
        { "title": qsTr("Red"), "rows": networkRows },
        { "title": qsTr("Audio"), "rows": audioRows },
        { "title": qsTr("Mando"), "rows": controllerRows },
        { "title": qsTr("Encendido"), "rows": powerRows },
        { "title": qsTr("PC"), "rows": pcRows },
        { "title": qsTr("Televisor"), "rows": tvRows },
        { "title": qsTr("Home Assistant"), "rows": homeAssistantRows },
        { "title": qsTr("Avanzado"), "rows": advancedRows }
    ]
    readonly property var rows: sections[section].rows
    readonly property var row: rows[Math.min(current, rows.length - 1)]

    // Kinds of rows. All of them may have "help" and "disabled".
    function choice(title, help, options, index, set) {
        return { "title": title, "help": help, "options": options, "index": index, "set": set }
    }
    function toggle(title, help, on, set) {
        return { "title": title, "help": help, "on": on, "set": set }
    }
    function number(title, help, value, from, to, step, unit, set) {
        return { "title": title, "help": help, "value": value, "from": from, "to": to, "step": step, "unit": unit, "set": set }
    }
    function action(title, help, label, run) {
        return { "title": title, "help": help, "label": label, "run": run }
    }
    function text(title, help, value, set) {
        return { "title": title, "help": help, "label": value !== "" ? value : qsTr("Sin definir"), "text": value, "set": set }
    }

    // Picks one of the apps in Sunshine. Those that already have another use are left out,
    // because measuring the network with the one that turns the PC off would be a nasty surprise.
    function hostApp(title, help, name, set) {
        function same(a, b) { return a.trim().toLowerCase() === b.trim().toLowerCase() }
        var used = [ConsoleController.appName, ConsoleController.shutdownAppName, ConsoleController.networkAppName]
        var apps = ConsoleController.hostApps.filter(function(app) {
            return same(app, name) || !used.some(function(other) { return same(app, other) })
        })
        if (ConsoleController.hostApps.length === 0) {
            return action(title, qsTr("Enciende el PC para ver sus aplicaciones."), name, ConsoleController.refreshHostApps)
        }
        var index = apps.findIndex(function(app) { return same(app, name) })
        return choice(title, index < 0 ? qsTr("Sunshine no tiene \"%1\". Elige otra.").arg(name) : help, apps, index,
                      function(i) { set(apps[i]) })
    }

    function updateBitrate() {
        if (StreamingPreferences.autoAdjustBitrate) {
            StreamingPreferences.bitrateKbps = recommended
        }
    }

    readonly property string bitrateHelp: StreamingPreferences.autoAdjustBitrate ?
        qsTr("El bitrate se ajusta solo al recomendado: %1 Mbps.").arg(recommended / 1000) :
        qsTr("El bitrate está fijo en %1 Mbps. El recomendado es %2 Mbps.").arg(StreamingPreferences.bitrateKbps / 1000).arg(recommended / 1000)

    readonly property var videoRows: {
        var sizes = [[1280, 720, "720p"], [1920, 1080, "1080p"], [2560, 1440, "1440p"], [3840, 2160, "4K"]]
        var size = sizes.findIndex(function(s) { return s[0] === StreamingPreferences.width && s[1] === StreamingPreferences.height })
        if (size < 0) {
            size = sizes.length
            sizes.push([StreamingPreferences.width, StreamingPreferences.height, StreamingPreferences.width + " × " + StreamingPreferences.height])
        }
        var rates = [30, 60, 120]
        if (rates.indexOf(StreamingPreferences.fps) < 0) {
            rates.push(StreamingPreferences.fps)
        }

        var hdr = toggle(qsTr("HDR"), SystemProperties.supportsHdr ? qsTr("Necesita una pantalla y un juego compatibles.") :
                                                                     qsTr("Este Mac no puede mostrarlo."),
                         SystemProperties.supportsHdr && StreamingPreferences.enableHdr,
                         function(on) { StreamingPreferences.enableHdr = on })
        hdr.disabled = !SystemProperties.supportsHdr
        var pacing = toggle(qsTr("Suavizar fotogramas"), StreamingPreferences.enableVsync ? qsTr("Reduce los microtirones a cambio de un poco de retraso.") :
                                                                                            qsTr("Necesita V-Sync."),
                            StreamingPreferences.enableVsync && StreamingPreferences.framePacing,
                            function(on) { StreamingPreferences.framePacing = on })
        pacing.disabled = !StreamingPreferences.enableVsync

        return [
            choice(qsTr("Resolución"), bitrateHelp, sizes.map(function(s) { return s[2] }), size, function(i) {
                StreamingPreferences.width = sizes[i][0]
                StreamingPreferences.height = sizes[i][1]
                updateBitrate()
            }),
            choice(qsTr("Fotogramas por segundo"), bitrateHelp, rates.map(String), rates.indexOf(StreamingPreferences.fps), function(i) {
                StreamingPreferences.fps = rates[i]
                updateBitrate()
            }),
            toggle(qsTr("Bitrate automático"), qsTr("Usa el valor recomendado para la resolución y los fotogramas que elijas."),
                   StreamingPreferences.autoAdjustBitrate, function(on) {
                StreamingPreferences.autoAdjustBitrate = on
                updateBitrate()
            }),
            number(qsTr("Bitrate"), StreamingPreferences.autoAdjustBitrate ? qsTr("Si lo cambias a mano, se queda fijo y se desactiva el automático.") : bitrateHelp,
                   StreamingPreferences.bitrateKbps / 1000, 5, StreamingPreferences.unlockBitrate ? 500 : 150, 5, qsTr("Mbps"), function(value) {
                StreamingPreferences.autoAdjustBitrate = false
                StreamingPreferences.bitrateKbps = value * 1000
            }),
            hdr,
            toggle(qsTr("V-Sync"), qsTr("Evita cortes en la imagen a cambio de un poco de retraso."),
                   StreamingPreferences.enableVsync, function(on) { StreamingPreferences.enableVsync = on }),
            pacing
        ]
    }

    readonly property var networkRows: [
        action(qsTr("Medir mi red"), qsTr("Prueba 720p, 1080p, 1440p y 4K a %1 fps y te dice cuál usar. Tarda medio minuto.").arg(StreamingPreferences.fps),
               qsTr("Medir"), measure),
        action(qsTr("Última medición"), qsTr("Mide de nuevo si cambias de router, mueves el Mac o cambias los fotogramas por segundo."),
               ConsoleController.networkSummary || qsTr("Sin medir"), measure),
        toggle(qsTr("Avisar si la red no alcanza"), qsTr("Al volver del juego, propone un bitrate menor si se perdieron fotogramas."),
               ConsoleController.networkHints, function(on) { ConsoleController.networkHints = on }),
        hostApp(qsTr("Aplicación de medición"), qsTr("La de Sunshine que ejecuta: iperf3.exe -s -1"),
             ConsoleController.networkAppName, function(value) { ConsoleController.networkAppName = value })
    ]

    readonly property var audioRows: [
        choice(qsTr("Salida"), qsTr("Elige lo que tengas conectado al Mac."), [qsTr("Estéreo"), "5.1", "7.1"],
               StreamingPreferences.audioConfig, function(i) { StreamingPreferences.audioConfig = i }),
        toggle(qsTr("Silenciar los altavoces del PC"), qsTr("El sonido se oye solo aquí mientras juegas."),
               !StreamingPreferences.playAudioOnHost, function(on) { StreamingPreferences.playAudioOnHost = !on })
    ]

    readonly property var controllerRows: [
        toggle(qsTr("Intercambiar A/B y X/Y"), qsTr("Para mandos con distribución de Nintendo."),
               StreamingPreferences.swapFaceButtons, function(on) { StreamingPreferences.swapFaceButtons = on }),
        toggle(qsTr("Usar el mando como ratón"), qsTr("Mantén pulsado Start durante el juego para activarlo."),
               StreamingPreferences.gamepadMouse, function(on) { StreamingPreferences.gamepadMouse = on }),
        action(qsTr("Botón de inicio"), homeButtonError || qsTr("Abre el ajuste de macOS para que el mando abra esta aplicación."),
               qsTr("Elegir"), function() { homeButtonError = ConsoleController.openHomeButtonSettings() })
    ]

    readonly property var powerRows: [
        toggle(qsTr("Jugar al abrir la aplicación"), qsTr("Enciende el PC y entra a jugar sin pasar por el menú."),
               ConsoleController.autoStart, function(on) { ConsoleController.autoStart = on }),
        number(qsTr("Quitar la corriente tras apagar"), qsTr("Home Assistant solo la quita si el PC ya no consume."),
               ConsoleController.cutoffMinutes, 5, 120, 5, qsTr("min"), function(value) { ConsoleController.cutoffMinutes = value }),
        number(qsTr("Tiempo máximo de arranque"), qsTr("Cuánto esperar antes de mostrar un error."),
               ConsoleController.bootTimeout, 60, 600, 30, qsTr("s"), function(value) { ConsoleController.bootTimeout = value }),
        number(qsTr("Espera a que Windows inicie sesión"), qsTr("Súbelo si aparece el escritorio en vez del juego."),
               ConsoleController.settleSeconds, 0, 90, 5, qsTr("s"), function(value) { ConsoleController.settleSeconds = value })
    ]

    readonly property var pcRows: {
        var host = hosts.findIndex(function(h) { return h.uuid === ConsoleController.hostUuid })
        if (host < 0 && hosts.length === 1) {
            host = 0
        }
        var pcHelp = qsTr("Es el equipo que se enciende y se apaga.")
        return [
            hosts.length === 0 ? action(qsTr("PC de juegos"), pcHelp, qsTr("Ninguno emparejado"), pair) :
                                 choice(qsTr("PC de juegos"), pcHelp, hosts.map(function(h) { return h.name }), host,
                                        function(i) { ConsoleController.hostUuid = hosts[i].uuid }),
            action(qsTr("Emparejar otro PC"), qsTr("Necesitas el panel de Sunshine abierto en ese PC."), qsTr("PIN"), pair),
            hostApp(qsTr("Al jugar, abrir"), qsTr("Es una de las aplicaciones de Sunshine."),
                 ConsoleController.appName, function(value) { ConsoleController.appName = value }),
            hostApp(qsTr("Para apagar, usar"), qsTr("La de Sunshine que ejecuta: shutdown /s /t 10"),
                 ConsoleController.shutdownAppName, function(value) { ConsoleController.shutdownAppName = value })
        ]
    }

    readonly property var tvRows: [
        toggle(qsTr("Encender el televisor"), qsTr("Al abrir la aplicación, si está apagado, lo enciende y pone HDMI."),
               ConsoleController.tvEnabled, function(on) { ConsoleController.tvEnabled = on }),
        text(qsTr("Dirección MAC"), qsTr("Es la del televisor. La muestran sus ajustes de red o tu router."),
             ConsoleController.tvMac, function(value) { ConsoleController.tvMac = value }),
        text(qsTr("Script"), qsTr("El de Home Assistant que enciende el televisor y pone HDMI."),
             ConsoleController.tvScript, function(value) { ConsoleController.tvScript = value })
    ]

    readonly property var homeAssistantRows: {
        var token = text(qsTr("Token"), qsTr("Es el de larga duración de tu perfil. Se guarda en el Llavero de macOS y no se muestra."), "", function(value) {
            if (value !== "" && !ConsoleController.setToken(value)) {
                connection = qsTr("Error")
                connectionHelp = qsTr("No se pudo guardar el token en el Llavero.")
                current = 0
            }
        })
        token.label = ConsoleController.hasToken ? qsTr("Guardado") : qsTr("Sin definir")
        token.placeholder = ConsoleController.hasToken ? qsTr("Guardado. Escribe para reemplazarlo.") : ""
        token.secret = true

        return [
            action(qsTr("Conexión"), connectionHelp || qsTr("Comprueba la dirección, el token y los nombres de abajo."),
                   connection || qsTr("Probar"), function() {
                connection = qsTr("Probando…")
                connectionHelp = ""
                ConsoleController.testConnection()
            }),
            text(qsTr("Dirección"), qsTr("Por ejemplo, http://homeassistant.local:8123"),
                 ConsoleController.haUrl, function(value) { ConsoleController.haUrl = value }),
            token,
            text(qsTr("Script para encender"), qsTr("Enciende el enchufe del PC."),
                 ConsoleController.powerOnScript, function(value) { ConsoleController.powerOnScript = value }),
            text(qsTr("Script para cortar"), qsTr("Programa el corte de corriente."),
                 ConsoleController.cutoffScript, function(value) { ConsoleController.cutoffScript = value }),
            text(qsTr("Temporizador"), qsTr("Lleva la cuenta hasta el corte."),
                 ConsoleController.cutoffTimer, function(value) { ConsoleController.cutoffTimer = value })
        ]
    }

    readonly property var advancedRows: {
        var codecs = [StreamingPreferences.VCC_AUTO, StreamingPreferences.VCC_FORCE_H264, StreamingPreferences.VCC_FORCE_HEVC, StreamingPreferences.VCC_FORCE_AV1]
        var decoders = [StreamingPreferences.VDS_AUTO, StreamingPreferences.VDS_FORCE_HARDWARE, StreamingPreferences.VDS_FORCE_SOFTWARE]
        var modes = [StreamingPreferences.WM_FULLSCREEN, StreamingPreferences.WM_FULLSCREEN_DESKTOP, StreamingPreferences.WM_WINDOWED]
        var automatic = qsTr("Déjalo en automático salvo que tengas problemas.")
        return [
            choice(qsTr("Códec de video"), automatic, [qsTr("Automático"), "H.264", "HEVC", "AV1"],
                   codecs.indexOf(StreamingPreferences.videoCodecConfig), function(i) { StreamingPreferences.videoCodecConfig = codecs[i] }),
            choice(qsTr("Decodificador"), automatic, [qsTr("Automático"), qsTr("Por hardware"), qsTr("Por software")],
                   decoders.indexOf(StreamingPreferences.videoDecoderSelection), function(i) { StreamingPreferences.videoDecoderSelection = decoders[i] }),
            choice(qsTr("Pantalla del juego"), qsTr("Usa pantalla completa. Las otras son para resolver problemas."),
                   [qsTr("Completa"), qsTr("Sin bordes"), qsTr("Ventana")],
                   modes.indexOf(StreamingPreferences.windowMode), function(i) { StreamingPreferences.windowMode = modes[i] }),
            toggle(qsTr("Mostrar estadísticas al jugar"), qsTr("Fotogramas, retraso y calidad de la red en pantalla."),
                   StreamingPreferences.showPerformanceOverlay, function(on) { StreamingPreferences.showPerformanceOverlay = on }),
            action(qsTr("Equipos guardados"), qsTr("Cambiar el nombre o borrar un PC, en la pantalla clásica de Moonlight."), qsTr("Abrir"),
                   function() { openClassic("qrc:/gui/PcView.qml") }),
            action(qsTr("Otros ajustes"), qsTr("Los que casi nunca hacen falta, en la pantalla clásica de Moonlight."), qsTr("Abrir"),
                   function() { openClassic("qrc:/gui/SettingsView.qml") })
        ]
    }

    function pair() {
        stackView.push("qrc:/gui/ConsolePairingView.qml", {}, StackView.Immediate)
    }

    function measure() {
        stackView.push("qrc:/gui/ConsoleNetworkView.qml", {}, StackView.Immediate)
    }

    function openClassic(url) {
        toolBar.visible = true
        stackView.push(url)
    }

    function save() {
        StreamingPreferences.save()
        ConsoleController.saveSettings()
    }

    // Moves the value of the current row. wrap goes back to the first option after the last one.
    // Returns whether there was anything to change.
    function change(direction, wrap) {
        var r = row
        if (r.disabled) {
            return false
        }
        if (r.on !== undefined) {
            // Left is off and right is on
            if (!wrap && r.on === (direction > 0)) {
                return false
            }
            r.set(!r.on)
            return true
        }
        else if (r.options) {
            var next = r.index + direction
            next = wrap ? next % r.options.length : Math.max(0, Math.min(r.options.length - 1, next))
            if (next !== r.index) {
                r.set(next)
                return true
            }
        }
        else if (r.step) {
            var steps = direction > 0 ? Math.floor(r.value / r.step) + 1 : Math.ceil(r.value / r.step) - 1
            var value = Math.max(r.from, Math.min(r.to, steps * r.step))
            if (value !== r.value) {
                r.set(value)
                return true
            }
        }
        return false
    }

    // The rows of all the sections make up a single list
    function move(direction) {
        var next = current + direction
        if (next < 0) {
            if (section > 0) {
                section--
                current = rows.length - 1
            }
        }
        else if (next < rows.length) {
            current = next
        }
        else if (section < sections.length - 1) {
            section++
            current = 0
        }
    }

    function run() {
        if (!inRows) {
            enterRows()
        }
        else if (row.run) {
            row.run()
        }
        else if (row.text !== undefined) {
            editing = row
            editor.open(row.text)
        }
        else {
            change(1, true)
        }
    }

    function enterRows() {
        current = 0
        inRows = true
    }

    function select(index) {
        section = (index + sections.length) % sections.length
        current = 0
    }

    function goBack() {
        if (inRows) {
            inRows = false
        }
        else {
            stackView.pop(StackView.Immediate)
        }
    }

    function stopEditing() {
        editing = null
        keys.forceActiveFocus()
    }

    StackView.onActivated: {
        toolBar.visible = false
        hosts = ConsoleController.pairedHosts()
        ConsoleController.refreshHostApps()
        keys.forceActiveFocus()
    }
    // Save now, so that the session can observe the changes
    StackView.onDeactivating: save()
    // There's no deactivating signal if the user just quits
    Component.onDestruction: save()

    Connections {
        target: ConsoleController
        function onConnectionTested(ok, message) {
            view.connection = ok ? qsTr("Correcta") : qsTr("Error")
            view.connectionHelp = message
        }
    }

    Item {
        id: keys
        focus: true
        Keys.onUpPressed: view.inRows ? view.move(-1) : view.select(view.section - 1)
        Keys.onDownPressed: view.inRows ? view.move(1) : view.select(view.section + 1)
        // Once there's nothing left to lower, go back to the sections
        Keys.onLeftPressed: if (view.inRows && !view.change(-1, false)) view.inRows = false
        Keys.onRightPressed: view.inRows ? view.change(1, false) : view.enterRows()
        Keys.onReturnPressed: view.run()
        Keys.onEnterPressed: view.run()
        Keys.onSpacePressed: view.run()
        Keys.onEscapePressed: view.goBack()
        Keys.onBackPressed: view.goBack()
        // We are already in the settings
        Keys.onMenuPressed: {}
        Keys.onHangupPressed: {}
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
                view.select(view.section + (event.key === Qt.Key_PageUp ? -1 : 1))
                event.accepted = true
            }
        }
    }

    Item {
        id: stage
        width: 1280
        height: 720
        anchors.centerIn: parent
        scale: consoleScene.unit

        Item {
            id: content
            anchors.fill: parent

            ParallelAnimation {
                running: true
                NumberAnimation { target: content; property: "opacity"; from: 0; to: 1; duration: 350 }
                NumberAnimation { target: content; property: "anchors.leftMargin"; from: -18; to: 0; duration: 450; easing.type: Easing.OutCubic }
            }

            Text {
                x: 72
                y: 64
                text: view.objectName
                color: "#f2f7ee"
                font { family: consoleScene.boldFont; pixelSize: 34; letterSpacing: -0.5 }
            }

            Column {
                x: 54
                y: 142
                spacing: 4

                Repeater {
                    model: view.sections.length

                    Rectangle {
                        id: tab
                        readonly property bool selected: index === view.section
                        readonly property bool active: selected && !view.inRows && !view.editing
                        width: 200
                        height: 42
                        radius: 21
                        color: active ? "#f2ffe9" : selected ? "#263022" : "#00263022"
                        Behavior on color { ColorAnimation { duration: 150 } }

                        Text {
                            x: 18
                            anchors.verticalCenter: parent.verticalCenter
                            text: view.sections[index].title
                            color: tab.active ? "#0a1206" : tab.selected ? "#f2ffe9" : "#b4c1ac"
                            font { family: consoleScene.semiBoldFont; pixelSize: 18 }
                        }

                        TapHandler {
                            onTapped: {
                                view.stopEditing()
                                view.inRows = false
                                view.select(index)
                            }
                        }
                    }
                }
            }

            Column {
                x: 296
                y: 142
                width: 760
                spacing: 6
                visible: !view.editing

                Repeater {
                    // Only the number, so that a change of value doesn't rebuild the rows
                    model: view.rows.length

                    Rectangle {
                        id: line
                        readonly property var row: view.rows[index] || ({})
                        readonly property bool active: view.inRows && index === view.current
                        readonly property color ink: active ? "#0a1206" : "#e3ecdd"
                        width: 760
                        height: 46
                        radius: 14
                        color: active ? "#f2ffe9" : "#d11b221a"
                        Behavior on color { ColorAnimation { duration: 150 } }

                        Text {
                            x: 22
                            anchors.verticalCenter: parent.verticalCenter
                            text: line.row.title || ""
                            color: line.ink
                            opacity: line.row.disabled ? 0.45 : 1
                            font { family: consoleScene.mediumFont; pixelSize: 18 }
                        }

                        Row {
                            anchors { right: parent.right; rightMargin: 22; verticalCenter: parent.verticalCenter }
                            spacing: 14
                            opacity: line.row.disabled ? 0.45 : 1

                            // Position of a number within its range
                            Rectangle {
                                visible: line.row.step !== undefined
                                anchors.verticalCenter: parent.verticalCenter
                                width: 130
                                height: 5
                                radius: 2.5
                                color: line.active ? "#c4d3bb" : "#3a4635"

                                Rectangle {
                                    height: 5
                                    radius: 2.5
                                    width: line.row.step === undefined ? 0 :
                                           parent.width * Math.max(0, Math.min(1, (line.row.value - line.row.from) / (line.row.to - line.row.from)))
                                    color: line.active ? "#2f7d32" : "#9bf06a"
                                    Behavior on width { NumberAnimation { duration: 120 } }
                                }
                            }

                            Text {
                                visible: line.row.on === undefined
                                anchors.verticalCenter: parent.verticalCenter
                                width: line.row.step !== undefined ? 84 : undefined
                                horizontalAlignment: Text.AlignRight
                                textFormat: Text.PlainText
                                text: {
                                    var r = line.row
                                    if (r.step !== undefined) {
                                        return r.value + " " + r.unit
                                    }
                                    if (r.options) {
                                        var name = r.options[r.index] || qsTr("Elegir")
                                        return line.active ? "‹  " + name + "  ›" : name
                                    }
                                    var label = r.label || ""
                                    return label.length > 42 ? label.slice(0, 41) + "…" : label
                                }
                                color: line.ink
                                font { family: consoleScene.boldFont; pixelSize: 18 }
                            }

                            Rectangle {
                                id: track
                                visible: line.row.on !== undefined
                                width: 48
                                height: 26
                                radius: 13
                                color: line.row.on ? (line.active ? "#2f7d32" : "#9bf06a") : line.active ? "#c4d3bb" : "#3a4635"
                                Behavior on color { ColorAnimation { duration: 150 } }

                                Rectangle {
                                    x: line.row.on ? 25 : 3
                                    y: 3
                                    width: 20
                                    height: 20
                                    radius: 10
                                    color: line.active ? (line.row.on ? "#ffffff" : "#0a1206") : line.row.on ? "#0a1206" : "#b4c1ac"
                                    Behavior on x { NumberAnimation { duration: 150 } }
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onPositionChanged: function(mouse) {
                                if (consoleScene.pointerMoved(this, mouse)) {
                                    view.current = index
                                    view.inRows = true
                                }
                            }
                            onClicked: {
                                view.current = index
                                view.inRows = true
                                view.run()
                            }
                        }
                    }
                }

                Text {
                    x: 22
                    topPadding: 8
                    width: 716
                    text: view.inRows ? view.row.help : qsTr("Pulsa la derecha para entrar en esta sección.")
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: "#b4c1ac"
                    font { family: consoleScene.mediumFont; pixelSize: 16 }
                }
            }

            ConsoleEditor {
                id: editor
                x: 296
                y: 142
                width: 760
                visible: !!view.editing
                title: view.editing ? view.editing.title : ""
                help: view.editing ? view.editing.help : ""
                placeholder: view.editing && view.editing.placeholder ? view.editing.placeholder : ""
                secret: !!view.editing && view.editing.secret === true
                onAccepted: function(text) {
                    view.editing.set(text)
                    open("")
                    view.stopEditing()
                }
                onCancelled: {
                    open("")
                    view.stopEditing()
                }
            }
        }

        Row {
            x: 72
            y: 654
            spacing: 26

            ConsoleHint {
                visible: view.inRows && !view.editing
                button: "‹ ›"
                text: qsTr("Cambiar")
            }

            ConsoleHint {
                button: "A"
                text: view.editing ? qsTr("Guardar") : qsTr("Elegir")
            }

            ConsoleHint {
                visible: !view.editing
                button: "LB RB"
                text: qsTr("Sección")
            }

            ConsoleHint {
                button: "B"
                text: view.editing ? qsTr("Cancelar") : view.inRows ? qsTr("Volver") : qsTr("Guardar y volver")
                onClicked: view.editing ? editor.cancelled() : view.goBack()
            }
        }
    }
}
