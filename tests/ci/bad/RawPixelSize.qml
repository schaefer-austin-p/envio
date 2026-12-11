// expect: raw length 'pixelSize: 14'
import QtQuick 2.15

// Fixture: a font size not through Theme.fpx.
Text {
    textFormat: Text.PlainText
    font.pixelSize: 14
}
