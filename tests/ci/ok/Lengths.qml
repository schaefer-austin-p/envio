import QtQuick 2.15

// Fixture: lengths through the Theme, and the plain numbers that stay.
Item {
    required property var theme
    width: theme.gu(5)
    height: 1
    x: 0
    spacing: theme.px(8)
    Text {
        textFormat: Text.PlainText
        font.pixelSize: theme.fpx(14)
    }
}
