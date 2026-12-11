// expect: raw length 'pixelSize: 15'
import QtQuick 2.15
import QtQuick.Layouts 1.15

// Fixture: a number in a ternary arm.
Item {
    required property var theme
    font.pixelSize: theme.wide ? 14 : 15
}
