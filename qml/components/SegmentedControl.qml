import QtQuick 2.15
import QtQuick.Controls 2.15
import "../platform"

// One choice out of a few short ones, side by side (Interface size): each
// segment is a radio button of touch height, outlined, the chosen one filled
// with the primary colour. Carbon rounds the group's two ends by the Chip
// radius, Airmail makes each segment a pill. `model` is a list of
// `{ value, label }`; `current` is the chosen `value`; a tap asks for
// `picked(value)` and leaves `current` to the caller.
Row {
    id: root
    required property Theme theme
    property var model: []
    property var current: undefined
    signal picked(var value)

    spacing: theme.airmail ? theme.px(8) : 0

    Repeater {
        model: root.model
        delegate: AbstractButton {
            id: seg
            required property var modelData
            required property int index
            readonly property bool selected: root.current === modelData.value
            readonly property bool first: index === 0
            readonly property bool last: index === root.model.length - 1
            objectName: "segment-" + modelData.value
            width: (root.width - root.spacing * (root.model.length - 1)) / root.model.length
            implicitHeight: root.theme.touch
            text: modelData.label
            Accessible.role: Accessible.RadioButton
            Accessible.checked: selected
            onClicked: root.picked(modelData.value)

            contentItem: Text {
                textFormat: Text.PlainText
                text: seg.text
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                color: seg.selected ? root.theme.primaryText : root.theme.text
                font.family: root.theme.fontLabel
                font.pixelSize: root.theme.fpx(14)
                font.weight: seg.selected ? Font.DemiBold : Font.Medium
            }
            background: Item {
                // Carbon: one outlined strip, its inner edges shared (the
                // next segment's left border covers this one's right).
                Rectangle {
                    anchors { fill: parent; leftMargin: root.theme.airmail || seg.first ? 0 : -1 }
                    radius: root.theme.airmail ? height / 2 : root.theme.chipRadius
                    color: seg.selected ? root.theme.primary : "transparent"
                    border.width: 1
                    border.color: seg.selected ? root.theme.primary : root.theme.field
                }
            }
        }
    }
}
