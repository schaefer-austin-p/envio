import QtQuick 2.15

// Stands in for PortalFolderDialog.qml where there is no FileChooser
// portal: it loads, but start() says nothing will answer.
FakeFolderDialog {
    objectName: "noPortal"
    opens: false
}
