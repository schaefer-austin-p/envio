// expect: raw length 'width: 40'
import QtQuick 2.15

// Fixture: a width not through Theme.gu or px.
Item {
    required property var theme
    width: 40
}
