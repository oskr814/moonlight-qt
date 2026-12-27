import QtQuick

// Backdrop shared by the console screens. It lives behind the StackView, so
// that the moon carries on from one screen to the next.
Item {
    id: scene

    // "boot", "menu", "confirm", "stopping", "off", "error", "settings", "pairing" or "measuring"
    property string mode: "menu"
    // Progress of the boot sequence, from 0 to 3
    property int step: 0
    property real progress: 0
    // The focused action turns the PC off
    property bool dimmed: false
    // Time left until the plug is cut, from 0 to 1
    property real cutoff: 0
    // Progress of the network test, from 0 to 1
    property real measured: 0
    property string status: ""
    // Another app is in front, so there's no need to animate the menus
    property bool resting: false
    // The host has accepted the stream
    property bool launching: false
    // Everything comes to rest, because the window is about to freeze for a moment
    property bool holding: false
    // Black, to give way to the stream and to come back from it
    property bool covered: false

    readonly property bool boot: mode === "boot"
    readonly property string mediumFont: mediumLoader.name
    readonly property string semiBoldFont: semiBoldLoader.name
    readonly property string boldFont: boldLoader.name
    // Everything is laid out on a 1280x720 stage that is scaled to fit
    readonly property real unit: Math.max(0.01, Math.min(width / 1280, height / 720))

    // Opening of the boot animation: 0 black, 1 line of light, 2 ring, 3 complete
    property int act: 3

    property real light: 2.27
    property real red: 0
    property real spin: 0.4
    property real speed: 0.1
    property real kick: 0
    // Follows the kick with a soft start
    property real boost: 0
    property real ring: 1
    property real travel: 0
    property real arcSpin: 0
    property real wave: 1

    readonly property real targetLight: {
        switch (mode) {
        case "boot": return [2.27, 1.52, 0.92, 0.38][step]
        case "confirm": return dimmed ? 2.2 : 1.45
        case "stopping": return 2.9
        case "off": return 2.3
        case "error": return 0.75
        case "pairing": return 2
        case "measuring": return 2.2
        }
        return dimmed ? 1.75 : 0.42
    }

    readonly property real targetProgress: {
        switch (mode) {
        case "boot": return act < 2 ? 0 : act === 2 ? 0.04 : progress
        case "confirm": return dimmed ? 0.35 : 1
        case "stopping": return 0
        case "off": return cutoff
        case "error": return 0.62
        case "pairing": return 0.22
        case "measuring": return measured
        }
        return 1
    }

    // A pointer at rest also sends events whenever something appears or moves under it.
    // Tells whether it has really moved, so that it doesn't take the focus from the controller.
    property var pointer: null
    function pointerMoved(item, mouse) {
        var last = pointer
        var now = item.mapToGlobal(mouse.x, mouse.y)
        if (last && Math.abs(now.x - last.x) < 3 && Math.abs(now.y - last.y) < 3) {
            return false
        }
        pointer = now
        return last !== null
    }

    function playIntro() {
        intro.restart()
    }

    onBootChanged: {
        intro.stop()
        act = 3
        if (boot) {
            playIntro()
        }
    }
    onStepChanged: if (boot && step > 0) { wave = 0; kick = 1 }
    onLaunchingChanged: if (launching) { wave = 0; kick = 1; flash.restart() }

    SequentialAnimation {
        id: intro
        PropertyAction { target: scene; property: "act"; value: 0 }
        PropertyAction { target: scene; property: "light"; value: 2.27 }
        PauseAnimation { duration: 400 }
        PropertyAction { target: scene; property: "act"; value: 1 }
        PauseAnimation { duration: 800 }
        PropertyAction { target: scene; property: "act"; value: 2 }
        PauseAnimation { duration: 900 }
        PropertyAction { target: scene; property: "act"; value: 3 }
    }

    FontLoader { id: mediumLoader; source: "qrc:/res/console/RedHatDisplay-Medium.ttf" }
    FontLoader { id: semiBoldLoader; source: "qrc:/res/console/RedHatDisplay-SemiBold.ttf" }
    FontLoader { id: boldLoader; source: "qrc:/res/console/RedHatDisplay-Bold.ttf" }

    FrameAnimation {
        running: scene.visible && (scene.boot || !scene.resting)
        onTriggered: {
            // After a late frame, carry on from where we were instead of jumping ahead
            var dt = Math.min(frameTime, 0.034)
            function ease(from, to, time) { return from + (to - from) * (1 - Math.exp(-dt / time)) }

            var cruise = !scene.boot ? 0.08 : scene.launching ? 4.5 : scene.holding ? 0 :
                         scene.act < 3 ? 0.3 : [0.55, 0.9, 1.35, 2][scene.step]
            var still = scene.holding && !scene.launching
            scene.speed = ease(scene.speed, cruise, still ? 0.14 : 0.45)
            scene.kick *= Math.exp(-dt / (still ? 0.1 : 0.4))
            scene.boost = ease(scene.boost, scene.kick, 0.15)
            var v = scene.speed + scene.boost * 1.6
            // The target moves once per second, so chase it instead of animating every change
            scene.ring = scene.act < 2 ? scene.targetProgress : ease(scene.ring, scene.targetProgress, scene.holding ? 0.2 : scene.boot ? 0.7 : 0.25)

            scene.travel = (scene.travel + dt * v * 0.55) % 1.5
            scene.arcSpin += dt * v * 1.6
            scene.spin = (scene.spin + dt * (still ? v * 0.75 : scene.boot ? 0.15 + v * 0.75 : 0.07)) % (2 * Math.PI)
            scene.light = ease(scene.light, scene.targetLight,
                               scene.mode === "stopping" ? 1.6 : scene.boot ? 0.9 : 0.4)
            scene.red = ease(scene.red, scene.mode === "error" ? 1 : 0, 0.4)
            if (scene.wave < 1) {
                scene.wave = Math.min(1, scene.wave + dt)
            }
            if (scene.boot && scene.act > 1) {
                icons.advance(dt * v)
            }
        }
    }

    ShaderEffect {
        anchors.fill: parent
        readonly property real travel: scene.travel
        property real tail: scene.boot ? 0.012 + (scene.speed + scene.boost * 1.6) * 0.05 : 0.012
        property real gain: scene.boot ? (scene.act > 1 ? 1 : 0) : 0.45
        readonly property real wave: scene.wave
        property real footer: scene.boot || scene.mode === "stopping" ? 1 : 0
        readonly property vector2d size: Qt.vector2d(width / scene.unit, height / scene.unit)
        readonly property vector2d center: Qt.vector2d(size.x / 2 + disc.centerX - 640, size.y / 2 + disc.centerY - 360)
        fragmentShader: "qrc:/gui/shaders/sky.frag.qsb"
        Behavior on gain { NumberAnimation { duration: 600 } }
        Behavior on footer { NumberAnimation { duration: 600 } }
    }

    Item {
        id: stage
        width: 1280
        height: 720
        anchors.centerIn: parent
        scale: scene.unit

        // Icons that fly towards the viewer
        Item {
            id: icons
            readonly property var names: ["gamepad", "dpad", "bolt", "sword", "trophy", "heart", "gem"]
            property var items: names.map(function(name, i) {
                return { "angle": clear(i * 2.4 + 0.5), "radius": 155 + (i * 37) % 65, "depth": 0.25 + i * 0.2 }
            })
            property real trail: (scene.speed + scene.boost * 1.6) * 0.022
            x: 640
            y: 360
            opacity: scene.boot && scene.act > 1 ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 600 } }

            // Keeps the icons away from the texts at the bottom
            function clear(angle) {
                return Math.sin(angle) > 0.2 && Math.abs(Math.cos(angle)) > 0.35 ? -angle : angle
            }

            function advance(distance) {
                for (var i = 0; i < items.length; i++) {
                    var item = items[i]
                    item.depth -= distance * 0.33
                    if (item.depth < 0.14) {
                        item.depth += 1.4
                        item.angle = clear(item.angle + 2.1)
                    }
                }
                itemsChanged()
            }

            Repeater {
                // Each icon is followed by three ghosts
                model: icons.names.length * 4

                Image {
                    readonly property var item: icons.items[Math.floor(index / 4)]
                    readonly property int ghost: 3 - index % 4
                    readonly property real depth: item.depth + ghost * icons.trail
                    readonly property real distance: item.radius / depth * 0.62
                    width: 28
                    height: 28
                    sourceSize: Qt.size(168, 168)
                    source: "qrc:/res/console/" + icons.names[Math.floor(index / 4)] + ".svg"
                    mipmap: true
                    visible: distance < 800
                    x: Math.cos(item.angle) * distance - 14
                    y: Math.sin(item.angle) * distance * 0.8 - 14
                    scale: 1.7 / depth
                    rotation: Math.sin(item.angle * 3) * 20
                    opacity: Math.max(0, Math.min(1, (1.35 - item.depth) * 2) * Math.min(1, (item.depth - 0.13) * 8)) *
                             (ghost ? 0.16 : 0.95)
                }
            }
        }

        // Moon and ring
        Item {
            id: disc
            readonly property var place: {
                if (scene.boot) {
                    return scene.launching ? [640, 360, 0.7] : [640, 360, 0.434]
                }
                switch (scene.mode) {
                case "stopping": return [640, 360, 0.48]
                case "settings": return [1260, 320, 1.05]
                }
                return [930, 360, 1]
            }
            property real centerX: place[0]
            property real centerY: place[1]
            width: 600
            height: 600
            x: centerX - 300
            y: centerY - 300
            scale: place[2]
            opacity: scene.boot && scene.act < 1 ? 0 : scene.mode === "settings" ? 0.3 : 1

            Behavior on centerX { enabled: scene.act === 3; NumberAnimation { duration: 900; easing.type: Easing.InOutCubic } }
            Behavior on centerY { enabled: scene.act === 3; NumberAnimation { duration: 900; easing.type: Easing.InOutCubic } }
            Behavior on scale { enabled: scene.act === 3; NumberAnimation { duration: 900; easing.type: Easing.InOutCubic } }
            Behavior on opacity { enabled: scene.act > 0; NumberAnimation { duration: 600 } }

            ShaderEffect {
                anchors.centerIn: parent
                width: 1240
                height: 1240
                property real core: 0
                property color tint: scene.mode === "error" ? "#ff6b54" : "#9bf06a"
                opacity: {
                    switch (scene.mode) {
                    case "boot": return scene.act < 2 ? 0.05 : scene.act < 3 ? 0.35 : 0.5 + scene.step * 0.15
                    case "stopping":
                    case "off": return 0.3
                    }
                    return 0.75
                }
                fragmentShader: "qrc:/gui/shaders/glow.frag.qsb"
                Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.InOutQuad } }
                Behavior on tint { ColorAnimation { duration: 600 } }
            }

            Image {
                id: moonMap
                source: "qrc:/res/console/moon.jpg"
                mipmap: true
                visible: false
            }

            ShaderEffect {
                anchors.centerIn: parent
                width: 524
                height: 524
                readonly property var map: moonMap
                readonly property real spin: scene.spin
                readonly property real light: scene.light
                readonly property real red: scene.red
                opacity: scene.boot && scene.act < 2 ? 0 : 1
                fragmentShader: "qrc:/gui/shaders/moon.frag.qsb"
                Behavior on opacity { enabled: scene.act > 1; NumberAnimation { duration: 1200 } }
            }

            ShaderEffect {
                id: ring
                anchors.centerIn: parent
                width: 860
                height: 860
                readonly property real side: width
                readonly property real radius: 290
                // Keeps the ring as thick when the moon is small
                readonly property real line: 0.55 + 0.45 / disc.scale
                readonly property real progress: scene.ring
                property real head: scene.boot && !scene.launching && scene.act > 1 ? 1 : 0
                property real arcs: scene.boot && scene.act === 3 ? 1 : 0
                readonly property real spin: scene.arcSpin
                property color tint: scene.mode === "error" ? "#ff6b54" : "#9bf06a"
                opacity: scene.boot && scene.act < 2 ? 0 : 1
                fragmentShader: "qrc:/gui/shaders/ring.frag.qsb"
                Behavior on head { NumberAnimation { duration: 600 } }
                Behavior on arcs { NumberAnimation { duration: 600 } }
                Behavior on tint { ColorAnimation { duration: 600 } }
                Behavior on opacity { enabled: scene.act > 1; NumberAnimation { duration: 600 } }
            }
        }

        // Line of light that the ring is born from
        Rectangle {
            readonly property bool lit: scene.boot && scene.act === 1
            width: 1000
            height: 4
            radius: 2
            x: 140
            y: 358 - (scene.act > 1 ? 126 : 0)
            opacity: lit ? 1 : 0
            transform: Scale {
                origin.x: 500
                xScale: scene.act === 1 ? 0.62 : scene.act === 0 ? 0 : 0.05
                Behavior on xScale { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }
            }
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#009bf06a" }
                GradientStop { position: 0.5; color: "#eaffdc" }
                GradientStop { position: 1; color: "#009bf06a" }
            }
            Behavior on opacity { NumberAnimation { duration: 500 } }
            Behavior on y { enabled: scene.act === 2; NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }
        }

        // What is going on, kept out of the way
        Row {
            x: 56
            y: 640
            spacing: 14
            opacity: scene.status !== "" && scene.act === 3 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 500 } }

            Image {
                width: 21
                height: 21
                anchors.verticalCenter: parent.verticalCenter
                source: "qrc:/res/console/spinner.svg"
                sourceSize: Qt.size(104, 104)
                mipmap: true
                // Runs on the render thread, so it goes on while the window is frozen
                RotationAnimator on rotation {
                    running: scene.visible && scene.status !== ""
                    from: 0; to: 360
                    duration: 900
                    loops: Animation.Infinite
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: scene.status
                textFormat: Text.PlainText
                color: "#c3cfbc"
                font { family: scene.mediumFont; pixelSize: 17 }
            }
        }

        // Flash that gives way to the game
        ShaderEffect {
            id: flashLight
            anchors.centerIn: parent
            width: 2700
            height: 2700
            scale: 0.02
            opacity: 0
            property real core: 1
            property color tint: "#9bf06a"
            fragmentShader: "qrc:/gui/shaders/glow.frag.qsb"
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: scene.covered ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            SequentialAnimation {
                // Let the flash be seen first
                PauseAnimation { duration: scene.covered ? 250 : 0 }
                NumberAnimation { duration: scene.covered ? 350 : 600 }
            }
        }
    }

    ParallelAnimation {
        id: flash
        NumberAnimation { target: flashLight; property: "scale"; from: 0.02; to: 1; duration: 700; easing.type: Easing.InOutCubic }
        SequentialAnimation {
            NumberAnimation { target: flashLight; property: "opacity"; from: 0; to: 1; duration: 150 }
            PauseAnimation { duration: 650 }
            NumberAnimation { target: flashLight; property: "opacity"; to: 0; duration: 900 }
        }
    }
}
