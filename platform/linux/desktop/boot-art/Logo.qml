import QtQuick

Item {
    id: logo
    // Omarchy's Splash.qml supplies the theme accent to Logo.
    required property color color

    // The splash positions its password field from the bottom of this item.
    // Give the stacked art room above that edge, including on short displays.
    Image {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        width: parent.width
        height: Math.max(0, Math.min(400, logo.parent.height * 0.56, logo.y + logo.height - 24))
        source: "nooken-lock-banner.png"
        fillMode: Image.PreserveAspectFit
        verticalAlignment: Image.AlignBottom
        smooth: false
    }
}
