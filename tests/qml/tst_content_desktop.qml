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
        }
    }
    SignalSpy { id: importedSpy; signalName: "filesImported" }

    TestCase {
        name: "ContentDesktop"
        when: windowShown

        function make(props) {
            const c = createTemporaryObject(contentComponent, page, props || {})
            importedSpy.clear()
            importedSpy.target = c
            return c
        }
        function dialogOf(c) {
            for (let i = 0; i < c.data.length; ++i) {
                const item = c.data[i].item
                if (item && item.starts !== undefined) return item
            }
            return null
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
