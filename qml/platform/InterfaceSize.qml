import QtQuick 2.15

// The desktop's Interface size (#523) as a scale for Theme.interfaceScale.
// Only a desktop session has it: a Lomiri session (`phoneSession`, as
// WindowMode reads it) scales through Suru's grid unit and stays at 1, whatever
// the settings file holds. `percent` is the core's setting, 0 until the
// settings are known. Main binds `scale` to the Theme and `available` to the
// shell, which shows the Appearance group and listens for the keys.
Item {
    id: root
    visible: false

    property bool phoneSession: typeof lomiriSession !== "undefined" && lomiriSession === true
    property int percent: 0
    // The sizes on offer, in percent: the one list the Appearance control
    // and the keys step along. It repeats the store's INTERFACE_SIZES
    // (crates/envio-store/src/userdata.rs), which snaps what it reads;
    // crates/envio-store/tests/userdata.rs fails when the two differ.
    readonly property var sizes: [100, 115, 125, 150]

    readonly property bool available: !phoneSession
    readonly property real scale: available && percent > 0 ? percent / 100 : 1
}
