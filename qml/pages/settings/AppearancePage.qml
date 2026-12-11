import QtQuick 2.15
import QtQuick.Controls 2.15
import "../../platform"
import "../../components"

// Appearance (board 13a): the look (Carbon or Airmail) as two cards with a
// preview strip, and Light, Dark or System. A choice is saved at once; the
// core answers with the settings and the theme follows.
Item {
    id: root
    objectName: "appearancePage"
    required property Theme theme
    required property var core
    // Phone only (WindowMode.available): the row is hidden elsewhere.
    property bool fullscreenAvailable: false
    // Desktop only (#523): the Interface size group is absent on the phone.
    property bool interfaceSizeAvailable: false
    // The sizes the control offers, in percent (the store's INTERFACE_SIZES).
    readonly property var sizes: [100, 115, 125, 150]
    signal backRequested()

    function save(look, dark) {
        core.saveSettings(look, dark, core.imagesAlways, core.defaultAccount)
    }

    TopBar {
        id: bar
        theme: root.theme
        width: parent.width
        showBack: true
        title: qsTr("Appearance")
        onBackClicked: root.backRequested()
    }

    Flickable {
        id: flick
        objectName: "appearanceFlick"
        anchors { top: bar.bottom; bottom: parent.bottom; left: parent.left; right: parent.right }
        clip: true
        contentHeight: col.height + root.theme.gu(4)
        boundsBehavior: Flickable.StopAtBounds
        // Still when everything fits: nothing to drag, and the rows take the touches.
        interactive: contentHeight > height

        Column {
            id: col
            x: root.theme.gu(2)
            y: root.theme.gu(2)
            width: parent.width - root.theme.gu(4)
            spacing: root.theme.gu(1.5)

            Row {
                width: parent.width
                spacing: root.theme.gu(1.5)
                Repeater {
                    model: [
                        { key: "carbon", label: qsTr("Carbon") },
                        { key: "airmail", label: qsTr("Airmail") }
                    ]
                    delegate: AbstractButton {
                        id: card
                        required property var modelData
                        readonly property var preview: root.theme.roles[modelData.key][root.theme.dark ? "dark" : "light"]
                        objectName: "themeCard-" + modelData.key
                        width: (parent.width - root.theme.gu(1.5)) / 2
                        implicitHeight: root.theme.gu(14)
                        property bool selected: root.core.theme === modelData.key
                        text: modelData.label
                        Accessible.role: Accessible.RadioButton
                        Accessible.checked: selected
                        onClicked: root.save(modelData.key, root.core.darkMode)
                        background: Rectangle {
                            radius: root.theme.optionRadius
                            color: card.preview.ground
                            border.width: card.selected ? root.theme.px(3) : 1
                            border.color: card.selected ? root.theme.primary : root.theme.hairline
                        }
                        contentItem: Item {
                            Rectangle {
                                x: root.theme.gu(1.5)
                                y: root.theme.gu(1.5)
                                width: parent.width - root.theme.gu(3)
                                height: root.theme.gu(1.5)
                                color: card.preview.primary
                            }
                            Rectangle {
                                x: root.theme.gu(1.5)
                                y: root.theme.gu(4.5)
                                width: (parent.width - root.theme.gu(3)) * 0.7
                                height: root.theme.gu(1)
                                color: card.preview.surface
                                border.width: 1
                                border.color: card.preview.hairline
                            }
                            Rectangle {
                                x: root.theme.gu(1.5)
                                y: root.theme.gu(6.5)
                                width: root.theme.gu(3)
                                height: root.theme.gu(1)
                                color: card.preview.accent
                            }
                            Text {
                                textFormat: Text.PlainText
                                anchors { left: parent.left; bottom: parent.bottom; margins: root.theme.gu(1.5) }
                                text: card.text
                                color: card.preview.text
                                font.family: root.theme.fontUi
                                font.pixelSize: root.theme.fpx(15)
                                font.weight: Font.Medium
                            }
                        }
                    }
                }
            }

            Text {
                textFormat: Text.PlainText
                text: qsTr("Colour scheme")
                color: root.theme.secondary
                font.family: root.theme.eyebrowFamily
                font.pixelSize: root.theme.eyebrowSize
                font.weight: root.theme.eyebrowWeight
                font.letterSpacing: root.theme.eyebrowSpacing
                font.capitalization: root.theme.eyebrowCaps ? Font.AllUppercase : Font.MixedCase
            }
            Repeater {
                model: [
                    { key: "light", label: qsTr("Light") },
                    { key: "dark", label: qsTr("Dark") },
                    { key: "system", label: qsTr("System") }
                ]
                delegate: RadioRow {
                    required property var modelData
                    objectName: "darkMode-" + modelData.key
                    theme: root.theme
                    width: parent.width
                    text: modelData.label
                    selected: root.core.darkMode === modelData.key
                    onActivated: root.save(root.core.theme, modelData.key)
                }
            }

            ListRow {
                id: fullscreenRow
                objectName: "fullscreenRow"
                visible: root.fullscreenAvailable
                theme: root.theme
                width: parent.width
                separator: false
                implicitHeight: Math.max(root.theme.touch + root.theme.gu(2.5), fullscreenCol.height + root.theme.gu(2.5))
                onClicked: root.core.chooseFullscreen(!root.core.fullscreen)
                Column {
                    id: fullscreenCol
                    anchors.verticalCenter: parent.verticalCenter
                    x: root.theme.gu(2)
                    width: parent.width - x - fullscreenToggle.width - root.theme.gu(4)
                    Text {
                        textFormat: Text.PlainText
                        width: parent.width
                        text: qsTr("Fullscreen")
                        wrapMode: Text.WordWrap
                        color: root.theme.text
                        font.family: root.theme.fontUi
                        font.pixelSize: root.theme.fpx(16)
                    }
                    Text {
                        textFormat: Text.PlainText
                        width: parent.width
                        text: qsTr("Hides the indicator bar at the top of the screen. Swipe down from the top edge to bring it back.")
                        wrapMode: Text.WordWrap
                        color: root.theme.secondary
                        font.family: root.theme.fontUi
                        font.pixelSize: root.theme.fpx(13)
                    }
                }
                Toggle {
                    id: fullscreenToggle
                    objectName: "fullscreenSwitch"
                    theme: root.theme
                    anchors { right: parent.right; rightMargin: root.theme.gu(2); verticalCenter: parent.verticalCenter }
                    text: qsTr("Fullscreen")
                    checked: root.core.fullscreen
                    onToggled: root.core.chooseFullscreen(checked)
                    Connections {
                        target: root.core
                        // A save that did not take leaves `fullscreen` as it was: a notice
                        // puts the switch back to it.
                        function onNotice() { fullscreenToggle.checked = Qt.binding(function() { return root.core.fullscreen }) }
                        function onFullscreenChanged() { fullscreenToggle.checked = Qt.binding(function() { return root.core.fullscreen }) }
                    }
                }
            }

            Text {
                visible: root.interfaceSizeAvailable
                textFormat: Text.PlainText
                text: qsTr("Interface size")
                color: root.theme.secondary
                font.family: root.theme.eyebrowFamily
                font.pixelSize: root.theme.eyebrowSize
                font.weight: root.theme.eyebrowWeight
                font.letterSpacing: root.theme.eyebrowSpacing
                font.capitalization: root.theme.eyebrowCaps ? Font.AllUppercase : Font.MixedCase
            }
            SegmentedControl {
                id: sizeControl
                objectName: "interfaceSizeControl"
                visible: root.interfaceSizeAvailable
                theme: root.theme
                // Capped, so four steps do not stretch over a wide window.
                width: Math.min(parent.width, root.theme.gu(45))
                model: root.sizes.map(function(p) { return { value: p, label: qsTr("%1 %").arg(p) } })
                current: root.core.interfaceSize > 0 ? root.core.interfaceSize : 100
                onPicked: function(value) { root.core.chooseInterfaceSize(value) }
            }
            Text {
                objectName: "interfaceSizeHint"
                visible: root.interfaceSizeAvailable
                textFormat: Text.PlainText
                width: Math.min(parent.width, root.theme.gu(45))
                wrapMode: Text.WordWrap
                text: qsTr("Text and controls together, the whole window at once. Ctrl\u00a0+ and Ctrl\u00a0\u2212 change it too, Ctrl\u00a00 goes back to 100\u00a0%.")
                color: root.theme.secondary
                font.family: root.theme.fontUi
                font.pixelSize: root.theme.fpx(13)
            }
        }
    }
}
