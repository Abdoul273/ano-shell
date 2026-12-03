pragma Singleton
import QtQuick

QtObject {
    property bool dark: true
    property bool tahoe: true
    property color accent: "#0A84FF"

    // Surfaces Liquid Glass (laissent respirer le flou natif Hyprland tout en gardant un contraste net)
    readonly property color windowBg: dark
        ? (tahoe ? Qt.rgba(0.075, 0.082, 0.105, 0.78) : Qt.rgba(0.110, 0.114, 0.129, 0.94))
        : (tahoe ? Qt.rgba(0.965, 0.972, 0.985, 0.84) : Qt.rgba(0.965, 0.965, 0.973, 0.96))

    readonly property color sidebarBg: dark
        ? (tahoe ? Qt.rgba(0.115, 0.125, 0.160, 0.56) : Qt.rgba(0.135, 0.140, 0.160, 0.86))
        : (tahoe ? Qt.rgba(0.980, 0.985, 0.995, 0.72) : Qt.rgba(0.925, 0.930, 0.945, 0.92))

    readonly property color capsuleBg: dark
        ? (tahoe ? Qt.rgba(1, 1, 1, 0.085) : Qt.rgba(1, 1, 1, 0.055))
        : (tahoe ? Qt.rgba(1, 1, 1, 0.72) : Qt.rgba(0, 0, 0, 0.05))

    readonly property color capsuleHover: dark
        ? Qt.rgba(1, 1, 1, 0.14)
        : Qt.rgba(0, 0, 0, 0.08)

    readonly property color panelBg: dark
        ? Qt.rgba(0.11, 0.12, 0.15, 0.92)
        : Qt.rgba(0.98, 0.985, 0.995, 0.95)

    readonly property color borderRim: dark
        ? Qt.rgba(1, 1, 1, tahoe ? 0.15 : 0.09)
        : Qt.rgba(0, 0, 0, tahoe ? 0.10 : 0.08)

    readonly property color specularTop: dark
        ? Qt.rgba(1, 1, 1, tahoe ? 0.22 : 0.08)
        : Qt.rgba(1, 1, 1, 0.85)

    readonly property color divider: dark
        ? Qt.rgba(1, 1, 1, 0.08)
        : Qt.rgba(0, 0, 0, 0.08)

    readonly property color textPrimary: dark ? "#F5F7FA" : "#181A20"
    readonly property color textSecondary: dark ? Qt.rgba(0.92, 0.94, 0.98, 0.62) : Qt.rgba(0.10, 0.11, 0.14, 0.60)
    readonly property color textMuted: dark ? Qt.rgba(0.92, 0.94, 0.98, 0.42) : Qt.rgba(0.10, 0.11, 0.14, 0.42)

    readonly property color rowHover: dark ? Qt.rgba(1, 1, 1, 0.065) : Qt.rgba(0, 0, 0, 0.045)
    readonly property color rowStripe: dark ? Qt.rgba(1, 1, 1, 0.025) : Qt.rgba(0, 0, 0, 0.024)
    readonly property color selectionFill: Qt.rgba(accent.r, accent.g, accent.b, dark ? 0.28 : 0.16)
    readonly property color selectionStrong: accent

    readonly property int windowRadius: tahoe ? 16 : 12
    readonly property int sidebarRadius: tahoe ? 14 : 0
    readonly property int capsuleRadius: tahoe ? 15 : 8
    readonly property int itemRadius: tahoe ? 9 : 6

    readonly property string fontFamily: "Inter, Rubik, Noto Sans, sans-serif"
    readonly property string monoFamily: "JetBrainsMono Nerd Font, Cascadia Code, monospace"
}
