import QtQuick 2.15

// Stands in for bindle's Platform/FolderDialogExport.qml: the same interface,
// and the test says what the user did.
Item {
    property string title: ""
    property url folder
    signal chosen(string path)
    signal cancelled()
    property int starts: 0
    // false: the dialog could not show anything.
    property bool opens: true
    function start() {
        starts++
        return opens
    }
    function finish() {}
}
