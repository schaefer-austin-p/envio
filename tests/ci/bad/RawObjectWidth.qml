// expect: raw length 'width: 40'
import QtQuick 2.15
import QtQuick.Layouts 1.15

// Fixture: a number ending in a comma, in a JS object.
Item {
    required property var theme
    property var box: ({ width: 40, height: theme.gu(2) })
}
