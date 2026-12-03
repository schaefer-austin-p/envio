import QtQuick 2.15

// A desktop dialog that cannot show anything (start() is false).
Item {
    property string selection: "single"
    signal imported(var urls)
    signal cancelled()
    property int starts: 0
    function start() {
        starts++
        return false
    }
    function finish() {}
}
