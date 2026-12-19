import QtQuick 2.15
import QtTest 1.2
import "../../qml/platform"

// Attaching on the desktop (#494): with no Content Hub, importFiles() opens
// the desktop's file dialog, and what the user picks reaches the same
// `filesImported` the phone's picker feeds.
Item {
    id: page
    width: 400
    height: 400

    Theme { id: thm }

    Component {
        id: contentComponent
        Content {
            anchors.fill: parent
            theme: thm
            hubPickerSource: Qt.resolvedUrl("Missing.qml")
            desktopPickerSource: Qt.resolvedUrl("FakeDesktopPicker.qml")
            portalFolderSource: Qt.resolvedUrl("FakeNoPortal.qml")
            desktopFolderSource: Qt.resolvedUrl("FakeFolderDialog.qml")
        }
    }
    SignalSpy { id: importedSpy; signalName: "filesImported" }
    SignalSpy { id: chosenSpy; signalName: "folderChosen" }
    SignalSpy { id: cancelledSpy; signalName: "folderCancelled" }

    TestCase {
        name: "ContentDesktop"
        when: windowShown

        function make(props) {
            const c = createTemporaryObject(contentComponent, page, props || {})
            importedSpy.clear()
            importedSpy.target = c
            chosenSpy.clear()
            chosenSpy.target = c
            cancelledSpy.clear()
            cancelledSpy.target = c
            return c
        }
        function dialogOf(c) {
            for (let i = 0; i < c.data.length; ++i) {
                const item = c.data[i].item
                if (item && item.starts !== undefined && item.selection !== undefined) return item
            }
            return null
        }
        function folderDialogOf(c) {
            const loader = folderLoader(c)
            return loader ? loader.item : null
        }
        function portalOf(wrapper) {
            for (let i = 0; i < wrapper.data.length; i++)
                if (wrapper.data[i].objectName === "folderPortal") return wrapper.data[i]
            return null
        }

        function folderLoader(c) {
            for (let i = 0; i < c.data.length; ++i)
                if (c.data[i].objectName === "folderDialogLoader") return c.data[i]
            return null
        }

        // Saving on the desktop: chooseFolder() asks for a folder, and the
        // answer comes back as folderChosen(path) or folderCancelled().
        function test_choose_folder_opens_the_dialog_with_its_title() {
            const c = make()
            verify(c.chooseFolder("Save attachment to"))
            const d = folderDialogOf(c)
            verify(d !== null)
            compare(d.starts, 1)
            compare(d.title, "Save attachment to")
            compare(String(d.folder), "")
        }

        function test_the_chosen_folder_arrives_and_is_where_the_next_starts() {
            const c = make()
            c.chooseFolder("Save")
            folderDialogOf(c).chosen("/home/me/my dl")
            compare(chosenSpy.count, 1)
            compare(chosenSpy.signalArguments[0][0], "/home/me/my dl")
            compare(folderDialogOf(c), null)
            c.chooseFolder("Save")
            // String() of a url shows it decoded.
            compare(String(folderDialogOf(c).folder), "file:///home/me/my dl")
        }

        function test_a_cancelled_folder_dialog_says_so_and_unloads() {
            const c = make()
            c.chooseFolder("Save")
            folderDialogOf(c).cancelled()
            compare(cancelledSpy.count, 1)
            compare(chosenSpy.count, 0)
            compare(folderDialogOf(c), null)
        }

        function test_no_folder_dialog_is_false() {
            const c = make({ desktopFolderSource: Qt.resolvedUrl("Missing.qml") })
            ignoreWarning(new RegExp(".*Missing.qml.*"))
            compare(c.chooseFolder("Save"), false)
            compare(folderDialogOf(c), null)
        }

        // The FileChooser portal is asked first: Qt.labs' FolderDialog
        // loses the folder the portal answers with.
        function test_the_portal_is_asked_first() {
            const c = make({ portalFolderSource: Qt.resolvedUrl("FakeFolderDialog.qml"),
                             desktopFolderSource: Qt.resolvedUrl("FakeNoPortal.qml") })
            verify(c.chooseFolder("Save"))
            const d = folderDialogOf(c)
            compare(d.objectName, "")
            compare(d.starts, 1)
            compare(d.title, "Save")
            d.chosen("/home/me/dl")
            compare(chosenSpy.signalArguments[0][0], "/home/me/dl")
        }

        function test_no_portal_falls_back_to_the_desktop_dialog() {
            const c = make()
            verify(c.chooseFolder("Save"))
            const d = folderDialogOf(c)
            compare(d.objectName, "")
            compare(d.starts, 1)
            compare(d.title, "Save")
        }

        function test_a_portal_dialog_that_does_not_load_falls_back() {
            const c = make({ portalFolderSource: Qt.resolvedUrl("Missing.qml") })
            ignoreWarning(new RegExp(".*Missing.qml.*"))
            verify(c.chooseFolder("Save"))
            compare(folderDialogOf(c).starts, 1)
        }

        // The real wrapper needs Envio.Portal, which only the app registers:
        // here it does not compile and the desktop dialog is used.
        // The real wrapper loads with Envio.Portal (registered as in the
        // app), and its FolderPortal's answers reach folderChosen and
        // folderCancelled. start() is never called: it would ask the bus.
        function test_the_real_portal_wrapper_reaches_folder_chosen() {
            const c = make({ portalFolderSource: Qt.resolvedUrl("../../qml/platform/PortalFolderDialog.qml") })
            const loader = folderLoader(c)
            loader.setSource(c.portalFolderSource, { title: "Save", folder: "file:///home/me" })
            compare(loader.status, Loader.Ready)
            const inner = portalOf(loader.item)
            verify(inner !== null)
            compare(inner.title, "Save")
            compare(inner.folder, "file:///home/me")
            inner.chosen("/home/me/a b")
            compare(chosenSpy.count, 1)
            compare(chosenSpy.signalArguments[0][0], "/home/me/a b")
            compare(loader.source, "")

            loader.setSource(c.portalFolderSource, { title: "Save" })
            portalOf(loader.item).cancelled()
            compare(cancelledSpy.count, 1)
            compare(loader.source, "")
        }

        function test_neither_dialog_is_false() {
            const c = make({ desktopFolderSource: Qt.resolvedUrl("FakeNoPortal.qml") })
            compare(c.chooseFolder("Save"), false)
            compare(folderDialogOf(c), null)
        }

        // bindle's real dialog loads here (Qt.labs.platform is in the CI
        // image) and its answer reaches folderChosen; it is never opened.
        function test_the_real_folder_dialog_reaches_folder_chosen() {
            const c = make({ desktopFolderSource: Qt.resolvedUrl("../../qml/bindle/Platform/FolderDialogExport.qml") })
            const loader = folderLoader(c)
            loader.setSource(c.desktopFolderSource, { title: "Save" })
            compare(loader.status, Loader.Ready)
            let inner = null
            for (let i = 0; i < loader.item.data.length; i++)
                if (loader.item.data[i].objectName === "folderDialog") inner = loader.item.data[i]
            verify(inner !== null)
            inner.folder = "file:///home/me/a%20b"
            inner.accepted()
            compare(chosenSpy.count, 1)
            compare(chosenSpy.signalArguments[0][0], "/home/me/a b")
            compare(folderDialogOf(c), null)
        }

        function test_import_opens_the_desktop_dialog_for_several_files() {
            const c = make()
            ignoreWarning(new RegExp(".*Missing.qml.*"))
            c.importFiles()
            const d = dialogOf(c)
            verify(d !== null)
            compare(d.starts, 1)
            compare(d.selection, "multiple")
        }

        function test_the_chosen_files_arrive_as_paths_with_no_transfer() {
            const c = make()
            ignoreWarning(new RegExp(".*Missing.qml.*"))
            c.importFiles()
            dialogOf(c).imported(["file:///home/me/a%20b.pdf", "file:///tmp/c.txt"])
            compare(importedSpy.count, 1)
            compare(importedSpy.signalArguments[0][0], ["/home/me/a b.pdf", "/tmp/c.txt"])
            compare(importedSpy.signalArguments[0][1], null)
            compare(dialogOf(c), null)
        }

        function test_cancel_imports_nothing_and_closes_the_dialog() {
            const c = make()
            ignoreWarning(new RegExp(".*Missing.qml.*"))
            c.importFiles()
            dialogOf(c).cancelled()
            compare(importedSpy.count, 0)
            compare(dialogOf(c), null)
        }

        function test_a_dialog_that_does_not_open_is_unloaded() {
            const c = make({ desktopPickerSource: Qt.resolvedUrl("FakeClosedPicker.qml") })
            ignoreWarning(new RegExp(".*Missing.qml.*"))
            c.importFiles()
            compare(importedSpy.count, 0)
            compare(dialogOf(c), null)
        }

        function test_a_second_click_asks_the_open_dialog_again() {
            const c = make()
            ignoreWarning(new RegExp(".*Missing.qml.*"))
            c.importFiles()
            const d = dialogOf(c)
            c.importFiles()
            verify(dialogOf(c) === d)
            compare(d.starts, 2)
        }

        function test_no_hub_and_no_dialog_does_nothing() {
            const c = make({ desktopPickerSource: Qt.resolvedUrl("Missing.qml") })
            ignoreWarning(new RegExp(".*Missing.qml.*"))
            ignoreWarning(new RegExp(".*Missing.qml.*"))
            c.importFiles()
            compare(importedSpy.count, 0)
        }
    }
}
