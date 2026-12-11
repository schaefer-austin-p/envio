// expect: raw length 'cellWidth: 90'
import QtQuick 2.15
import QtQuick.Layouts 1.15

// Fixture: a *Width property.
Item {
    required property var theme
    property real cellWidth: 90
}
