import QtQuick 2.15
import "../platform"
import "../bindle/Controls" as Controls

// One choice out of a few short ones, side by side (Interface size): bindle's
// SegmentedControl in the app's look. Segments are touch height, outlined,
// the chosen one filled with the primary colour. Carbon makes one strip
// rounded by the Chip radius, Airmail a pill per segment (half the height). `model` is a list
// of `{ value, label }`; `current` is the chosen `value`; a tap asks for
// `picked(value)` and leaves `current` to the caller.
Controls.SegmentedControl {
    id: root
    required property Theme theme

    segmentHeight: theme.touch
    segmentRadius: theme.airmail ? height / 2 : theme.chipRadius
    segmentSpacing: theme.airmail ? theme.px(8) : 0
    borderWidth: 1
    selectedFillColor: theme.primary
    selectedBorderColor: theme.primary
    borderColor: theme.field
    textColor: theme.text
    selectedTextColor: theme.primaryText
    fontFamily: theme.fontLabel
    fontPixelSize: theme.fpx(13)
    // Tight padding: four labels share a 360 px window at 150 %.
    segmentPadding: theme.px(2)
}
