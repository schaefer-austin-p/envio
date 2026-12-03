import QtQuick 2.15

// Stands in for bindle's Platform/FileDialogImport.qml: the same interface,
// and the test says what the user did.
Item {
    property string selection: "single"
    signal imported(var urls)
    signal cancelled()
    property int starts: 0
    function start() { starts++ }
    function finish() {}
}
