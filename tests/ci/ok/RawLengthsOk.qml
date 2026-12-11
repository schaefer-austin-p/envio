import QtQuick 2.15
import QtQuick.Layouts 1.15

// Fixture: lengths that pass: Theme calls (also with a ternary inside),
// 0 and 1, a line-height multiplier, a -1 `not set`.
Item {
    required property var theme
    property bool wide: false
    width: theme.gu(wide ? 5 : 2)
    height: wide ? theme.gu(3) : theme.gu(2)
    spacing: 0
    Layout.preferredWidth: theme.gu(4)
    Layout.fillWidth: true
    property real lineHeight: 1.3
    property int loadedWidth: -1
    property var box: ({ width: theme.gu(2), height: 1 })
    readonly property real openHeight:
        (wide ? 2 : 3) * theme.touch
}
