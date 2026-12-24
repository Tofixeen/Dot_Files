import QtQuick

// MacShell-style Liquid Glass, drawn without a live screen capture (cheap: no shader, no per-frame GPU work).
// Sits over dwl's blurred wallpaper (glasslayers) and adds what makes MacShell's glass read as glass:
//   milky tint, a specular sheen on the upper part, a bright rim on top that fades along the sides,
//   a darker inner edge at the bottom, and MacShell's menu border (dark hairline + faint wallpaper tint).
Item {
    id: g
    property real cornerR: 14
    property real tint: 0.55          // body opacity of the dark tint
    property real sheen: look ? 0.10 : 0.16         // strength of the top highlight
    property bool border: true
    readonly property bool bright: !!look && look.bright
    function body(k) { const b = bright ? 0.87 : 0.15, c = bright ? 0.10 : 0.07; return Qt.rgba(b + Theme.glow.r * c, b + Theme.glow.g * c, b + Theme.glow.b * c, look ? Math.min(1, look.a * k) : 0) }
    property bool rim: true
    property bool light: false
    property var look: null            // from Theme.look(): glass that fits its background
    property real bezel: look ? 7 : 10            // width of the curved rim, px
    property real rimStrength: 0.9        // Tahoe Control Center: milky white glass instead of dark
    Rectangle {   // milky body
        anchors.fill: parent; radius: g.cornerR
        visible: !g.light && !g.look
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(Theme.raised.r * 0.5, Theme.raised.g * 0.5, Theme.raised.b * 0.5, Math.min(1, g.tint * 0.95)) }
            GradientStop { position: 1; color: Qt.rgba(Theme.bg.r * 0.4, Theme.bg.g * 0.4, Theme.bg.b * 0.4, Math.min(1, g.tint * 1.05)) }
        }
    }
    Rectangle {   // light glass: white milk over the blurred wallpaper, a little shade so white text stays readable
        visible: g.light && !g.look; anchors.fill: parent; radius: g.cornerR
        gradient: Gradient {
            // milk tinted by the wallpaper scheme, so the glass changes with the colours
            // dark liquid glass: smoky near-black, a hint of the scheme, the blur shows through
            GradientStop { position: 0; color: Qt.rgba(0.06 + Theme.accent.r * 0.08, 0.06 + Theme.accent.g * 0.08, 0.08 + Theme.accent.b * 0.08, Math.min(1, g.tint * 0.85)) }
            GradientStop { position: 1; color: Qt.rgba(0.02 + Theme.bg.r * 0.15, 0.02 + Theme.bg.g * 0.15, 0.03 + Theme.bg.b * 0.15, Math.min(1, g.tint * 1.15)) }
        }
    }
    Rectangle {   // clear glass with a hint of the wallpaper's colour; thinner at the top, where the light comes in
        visible: !!g.look; anchors.fill: parent; radius: g.cornerR
        gradient: Gradient {
            GradientStop { position: 0; color: g.body(0.92) }
            GradientStop { position: 1; color: g.body(1.06) }
        }
    }
    Rectangle {   // light gathers along the lower edge, like in a thick piece of glass
        visible: !!g.look && g.height > 40; anchors.fill: parent; radius: g.cornerR
        gradient: Gradient {
            GradientStop { position: Math.max(0.5, 1 - 26 / Math.max(1, g.height)); color: Qt.rgba(1, 1, 1, 0) }
            GradientStop { position: 1; color: Qt.rgba(1, 1, 1, g.look && g.look.bright ? 0.20 : 0.07) }
        }
    }
    Rectangle {   // specular sheen, fading out towards the middle
        anchors.fill: parent; radius: g.cornerR
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, g.sheen) }
            GradientStop { position: Math.min(0.5, 24 / Math.max(1, g.height)); color: Qt.rgba(1, 1, 1, g.sheen * 0.15) }
            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, g.sheen * 0.25) }
        }
    }
    ShaderEffect {   // Liquid Glass bezel: curved rim catching the light (static, redrawn only on resize)
        visible: g.rim && g.width > 2 && g.height > 2
        anchors.fill: parent
        property size size: Qt.size(width, height)
        property real radius: g.cornerR
        property real bezel: Math.min(g.bezel, Math.min(width, height) / 2)
        property real strength: g.rimStrength
        property real inner: 1
        fragmentShader: Qt.resolvedUrl("shaders/rim.frag.qsb")
    }
    MenuBorder { visible: g.border && !g.look; anchors.fill: parent; cornerR: g.cornerR; tint: Theme.accent }
}
