import QtQuick 2.15
import Envio.Portal 1.0

// The desktop's folder picker for Save: the FileChooser portal, called by
// qt/folder_portal.cpp (Qt.labs' FolderDialog loses the portal's answer).
// The interface of bindle's Platform/FolderDialogExport.qml, which Content
// falls back to when start() is false (no portal) or this file does not
// load (Envio.Portal is registered by qt/main.cpp and envio-qmltest).
Item {
    id: root
    property alias title: portal.title
    property alias folder: portal.folder

    signal chosen(string path)
    signal cancelled()

    function start() { return portal.start() }
    function finish() { portal.finish() }

    FolderPortal {
        id: portal
        objectName: "folderPortal"
        onChosen: root.chosen(path)
        onCancelled: root.cancelled()
    }
}
