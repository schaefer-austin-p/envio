import QtQuick 2.15
import QtTest 1.2
import "../../qml/platform"
import "../../qml/pages"

// Screenshots for the design review of the Interface size (#523): the inbox,
// the toast after Ctrl +, the reader with a mail that sets its own font size.
// Only with ENVIO_SHOTS_DIR set (shotsDir); the tests assert nothing else.
// The reader's html is what envio-mime hands over: at 150 % the core has
// already rewritten 12px to 18px (crates/envio-mime/tests/font_scale.rs).
Item {
    id: root
    width: 1300
    height: 820

    Theme { id: thm }
    Component { id: coreComponent; MockCore {} }
    Component { id: shellComponent; AppShell { uriSource: "" } }

    TestCase {
        name: "InterfaceSizeShots"
        when: windowShown

        readonly property var ann: ({ key: "ann", name: "Ann", display: "Ann", label: "", email: "ann@example.org", status: "", state: "ok", unread: 0, unreadText: "" })
        readonly property var senders: ["Lucia", "Marco", "Ana Ruiz", "Jonas", "Priya", "Tom", "Ida", "Omar"]

        function message(id) {
            return { id: id, account: "ann", accountName: "Ann", from: senders[id % senders.length], fromAddress: "x@example.org",
                     subject: "Plans for the weekend " + id, preview: "I found a train that leaves at nine", date: 0,
                     dateBucket: "time", unread: id % 3 === 0, flagged: false, hasAttachments: id % 4 === 0,
                     selected: false, open: false, kbdFocus: false }
        }

        function boot(w, h, pct) {
            const c = coreComponent.createObject(root)
            c.accounts.append(ann)
            for (let i = 1; i <= 8; i++) c.messages.append(message(i))
            c.interfaceSize = pct
            thm.interfaceScale = Qt.binding(function() { return c.interfaceSize / 100 })
            const s = shellComponent.createObject(root, {
                theme: thm, core: c, accounts: c.accounts, folders: c.folders,
                messages: c.messages, outbox: c.outbox, suggestions: c.suggestions,
                searchResults: c.searchResults, interfaceSizeAvailable: true, width: w, height: h
            })
            c.ready = true
            tryVerify(function() { return s.depth === 1 })
            return { core: c, shell: s }
        }

        function done(b) {
            b.shell.destroy()
            b.core.destroy()
            thm.interfaceScale = 1
            wait(50)
        }

        function save(item, name) {
            if (shotsDir === "") return
            const ground = Qt.createQmlObject('import QtQuick 2.15; Rectangle { z: -1; anchors.fill: parent }', item)
            ground.color = thm.ground
            waitForRendering(item)
            let finished = false
            item.grabToImage(function(res) { res.saveToFile(shotsDir + "/" + name + ".png"); finished = true })
            tryVerify(function() { return finished })
            ground.destroy()
        }

        function test_shots_of_the_inbox() {
            if (shotsDir === "") skip("ENVIO_SHOTS_DIR is not set")
            for (const look of ["carbon", "airmail"]) for (const pct of [100, 150]) for (const [w, h, tag] of [[360, 640, "phone"], [1280, 800, "wide"]]) {
                thm.name = look
                thm.darkMode = "light"
                const b = boot(w, h, pct)
                wait(150)
                save(b.shell, "inbox-" + look + "-light-" + pct + "-" + tag)
                done(b)
            }
        }

        // Frame 6: a 1000x700 window at 150 % is 666 layout px, under the
        // 720 where the second pane appears: one pane.
        function test_a_1000_window_at_150_is_one_pane() {
            thm.name = "carbon"
            thm.darkMode = "light"
            const b = boot(1000, 700, 150)
            verify(!b.shell.wide, "one pane at 666 layout px")
            const b100 = boot(1000, 700, 100)
            verify(b100.shell.wide, "two panes at 100 %")
            done(b100)
            if (shotsDir !== "") {
                wait(150)
                save(b.shell, "inbox-carbon-light-150-1000x700")
            }
            done(b)
        }

        function test_shots_of_the_toast() {
            if (shotsDir === "") skip("ENVIO_SHOTS_DIR is not set")
            for (const look of ["carbon", "airmail"]) {
                thm.name = look
                thm.darkMode = "light"
                const b = boot(1280, 800, 115)
                b.shell.zoomInShortcut.activated()
                wait(150)
                save(b.shell, "toast-" + look + "-light-125-wide")
                done(b)
            }
        }

        function test_shots_of_the_reader() {
            if (shotsDir === "") skip("ENVIO_SHOTS_DIR is not set")
            thm.name = "carbon"
            thm.darkMode = "light"
            for (const [pct, px] of [[100, 12], [150, 18]]) {
                const b = boot(1280, 800, pct)
                b.shell.currentPage.messageRequested(2)
                const reader = b.shell.readerItem
                verify(reader !== null, "no reader item")
                const html = '<p>Hi, the plan for Saturday:</p><p style="font-size:' + px + 'px">Small print: the train leaves at 09:12 from platform 4, bring the tickets.</p><p>Back by six.</p>'
                b.core.messageOpened({ id: 2, html: html, blockedImages: 0, from: "Ana Ruiz", fromAddress: "ana@example.org",
                    to: ["me@example.org"], cc: [], subject: "Plans for the weekend 2", date: 1700000000, account: "ann",
                    senderKnown: false, senderVerified: true, senderCheckable: false, attachments: [] })
                tryVerify(function() { return reader.ready })
                wait(300)
                save(b.shell, "reader-carbon-light-" + pct + "-wide")
                done(b)
            }
        }
    }
}
