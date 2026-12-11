// expect: raw length 'Layout.preferredWidth: 40'
import QtQuick 2.15
import QtQuick.Layouts 1.15

// Fixture: a Layout size.
Item {
    required property var theme
    Layout.preferredWidth: 40
}
