import QtQuick 2.15
import Qt.labs.platform 1.1 as Labs
import "fileUrl.js" as FileUrl

// Attachments and the Content Hub. Pages use this and never import Lomiri
// themselves: the hub's pickers are `ut/ContentExport.qml` and
// `ut/ContentImport.qml`, loaded only when something is exported or
// imported. Where they do not exist (desktop, tests) an export logs a line
// and does nothing, and an import opens the desktop's file dialog (bindle's
// Platform/FileDialogImport.qml; the portal's on Wayland, see main.cpp).
// Saving on the desktop has no hub to hand the file to: chooseFolder() asks
// for a folder with the FileChooser portal (PortalFolderDialog.qml), or,
// where there is none, the desktop's dialog (bindle's
// Platform/FolderDialogExport.qml), and the page writes the file there.
// Fill the page, so the picker can cover it.
Item {
    id: root
    required property Theme theme

    // Where attachments are written before they are handed over: the app's
    // own cache (the same folder as the Rust side's cache directory).
    readonly property string attachmentsDir: {
        const base = decodeURIComponent(Labs.StandardPaths.writableLocation(Labs.StandardPaths.GenericCacheLocation).toString())
        return base.replace(/^file:\/\//, "") + "/" + Qt.application.name + "/attachments"
    }

    // Whether the hub's picker exists here: its file needs Lomiri.Content,
    // which only the phone has. Compiled, not shown.
    readonly property bool hubAvailable: {
        const probe = Qt.createComponent(Qt.resolvedUrl("ut/ContentExport.qml"))
        const ok = probe.status === Component.Ready
        probe.destroy()
        return ok
    }

    // The paths of the files the user picked to attach.
    signal filesImported(var paths, var transfer)
    // The folder chooseFolder() asked for, as a path; or none.
    signal folderChosen(string path)
    signal folderCancelled()

    // The desktop's file dialog, for where there is no Content Hub (tests
    // point it at a fake).
    property url hubPickerSource: Qt.resolvedUrl("ut/ContentImport.qml")
    property url desktopPickerSource: Qt.resolvedUrl("../bindle/Platform/FileDialogImport.qml")
    // Tried first; desktopFolderSource when it does not load or start.
    property url portalFolderSource: Qt.resolvedUrl("PortalFolderDialog.qml")
    property url desktopFolderSource: Qt.resolvedUrl("../bindle/Platform/FolderDialogExport.qml")
    // The folder the last save went to, where the next dialog starts.
    property string lastFolder: ""

    // Asks the user for files; `filesImported` follows (with a null
    // transfer from the desktop dialog: the files stay where they are and
    // the core copies them). Closing the dialog imports nothing.
    function importFiles() {
        picker.setSource(hubPickerSource, { theme: root.theme })
        if (picker.status === Loader.Ready) {
            picker.item.start()
            return
        }
        picker.source = ""
        // A second click while the dialog is up asks it again (no second
        // dialog; a no-op for a dialog that is showing).
        if (desktop.item) {
            desktop.item.start()
            return
        }
        desktop.setSource(desktopPickerSource, { selection: "multiple" })
        if (desktop.status !== Loader.Ready) {
            console.info("No Content Hub or file dialog here; nothing was imported")
            desktop.source = ""
            return
        }
        // false: the Qt platform theme has no file dialog, nothing will answer.
        if (desktop.item.start() === false) {
            console.info("The file dialog did not open; nothing was imported")
            desktop.source = ""
        }
    }

    // Closes the desktop dialog if it is up; nothing is imported. For a page
    // that went away while the dialog (which does not block the app) was open.
    function cancelImport() {
        desktop.source = ""
    }

    // Asks for a folder with the desktop's dialog; `folderChosen` or
    // `folderCancelled` follows. False (and no signal) where there is no
    // dialog.
    function chooseFolder(title) {
        if (folderDialog.item) {
            folderDialog.item.start()
            return true
        }
        const options = { title: title }
        if (root.lastFolder !== "") options.folder = "file://" + root.lastFolder.split("/").map(encodeURIComponent).join("/")
        const sources = [root.portalFolderSource, root.desktopFolderSource]
        for (let i = 0; i < sources.length; i++) {
            folderDialog.setSource(sources[i], options)
            // false: this dialog will not answer; try the next one.
            if (folderDialog.status === Loader.Ready && folderDialog.item.start() !== false)
                return true
            folderDialog.source = ""
        }
        console.info("No folder dialog opened here; nothing was saved")
        return false
    }

    // `mode` is "open", "save", "share" or "calendar". (Not `export`: that is a
    // reserved word in JavaScript.)
    function exportFile(path, mode) {
        hub.setSource("ut/ContentExport.qml", { theme: root.theme })
        if (hub.status !== Loader.Ready) {
            console.info("Content Hub is not available here; nothing was exported")
            hub.source = ""
            return
        }
        hub.item.start(path, mode)
    }

    Loader {
        id: hub
        anchors.fill: parent
        z: 20
    }
    Loader {
        id: picker
        anchors.fill: parent
        z: 20
    }
    Loader {
        id: desktop
    }
    Loader {
        id: folderDialog
        objectName: "folderDialogLoader"
    }
    Connections {
        target: folderDialog.item
        ignoreUnknownSignals: true
        function onChosen(path) {
            folderDialog.source = ""
            root.lastFolder = path
            root.folderChosen(path)
        }
        function onCancelled() {
            folderDialog.source = ""
            root.folderCancelled()
        }
    }
    Connections {
        target: desktop.item
        ignoreUnknownSignals: true
        function onImported(urls) {
            const raw = []
            for (let i = 0; i < urls.length; i++) raw.push(String(urls[i]))
            desktop.source = ""
            root.filesImported(FileUrl.pathsOfUrls(raw), null)
        }
        function onCancelled() { desktop.source = "" }
    }
    Connections {
        target: picker.item
        ignoreUnknownSignals: true
        function onImported(paths, transfer) { root.filesImported(paths, transfer) }
        function onDone() { picker.source = "" }
    }
    Connections {
        target: hub.item
        ignoreUnknownSignals: true
        function onDone() { hub.source = "" }
    }
}
