import QtQuick 2.15
import QtTest 1.2
import "../../qml/platform"
import "../../qml/pages"

// #499: after a window resize with a compose in the wide layout's pane, the
// pane starts at the list/pane hairline and fills the rest of the frame, in
// every direction (narrow, wide, very wide), also after a burst of resizes
// as a tiling compositor sends them.
Item {
    id: root
    width: 400
    height: 700

    Theme { id: thm }
    Component { id: coreComponent; MockCore {} }
    Component {
        id: shellComponent
        AppShell {
            width: 400
            height: 700
            uriSource: ""
        }
    }

    TestCase {
        name: "PaneWidth"
        when: windowShown

        readonly property var ann: ({ key: "ann", name: "Ann", display: "Ann", label: "", email: "ann@example.org", status: "", state: "ok", unread: 0, unreadText: "" })
        readonly property var composeDraft: ({ account: "ann", to: ["Bob <bob@example.org>"], cc: [], bcc: [], subject: "Plans",
            body: "Hello", inReplyTo: "", references: [], attachments: [] })

        function cleanup() { thm.name = "carbon" }

        function find(item, name) {
            if (item.objectName === name) return item
            const kids = item.children || []
            for (let i = 0; i < kids.length; i++) {
                const hit = find(kids[i], name)
                if (hit !== null) return hit
            }
            if (item.contentItem && item.contentItem !== item) return find(item.contentItem, name)
            return null
        }

        // A booted shell at 100 gu with compose 4 open in the pane.
        function wideCompose() {
            const c = coreComponent.createObject(root)
            c.accounts.append(ann)
            const s = shellComponent.createObject(root, {
                theme: thm, core: c, accounts: c.accounts, folders: c.folders,
                messages: c.messages, outbox: c.outbox, suggestions: c.suggestions,
                searchResults: c.searchResults
            })
            c.ready = true
            s.width = thm.gu(100)
            tryVerify(function() { return s.depth === 1 })
            s.composeOpened(4)
            c.composeReady(4, composeDraft, "", "")
            verify(find(s, "composePage") !== null, "no compose in the pane")
            return { core: c, shell: s }
        }

        // The pane starts at the hairline and ends at the frame's right edge.
        function checkPane(s, what) {
            const pane = find(s, "pane")
            const line = find(s, "paneHairline")
            if (!s.wide) {
                verify(!pane.visible, what + ": the pane shows while narrow")
                return
            }
            verify(pane.visible, what + ": no pane while wide")
            compare(line.x, s.drawerWidth + thm.gu(50), what + ": hairline x")
            compare(pane.x, line.x, what + ": pane x (hairline at " + line.x + ")")
            compare(pane.x + pane.width, s.frameArea.width, what + ": pane right edge")
        }

        function themes() { return [{ tag: "carbon", theme: "carbon" }, { tag: "airmail", theme: "airmail" }] }

        function test_the_pane_follows_each_resize_data() { return themes() }
        function test_the_pane_follows_each_resize(data) {
            thm.name = data.theme
            const b = wideCompose()
            checkPane(b.shell, "100 gu")
            for (const gu of [70, 120, 200, 120, 200, 70, 200, 120, 70]) {
                b.shell.width = thm.gu(gu)
                checkPane(b.shell, gu + " gu")
            }
            b.shell.destroy()
        }

        // Hyprland sends several sizes in a row while a neighbour opens or
        // closes; only the last one counts.
        function test_a_burst_of_resizes_ends_right_data() { return themes() }
        function test_a_burst_of_resizes_ends_right(data) {
            thm.name = data.theme
            const b = wideCompose()
            const bursts = [[150, 200, 185, 178], [178, 175, 120], [130, 190, 95, 210],
                            [210, 88, 60, 140], [140, 177, 179, 181], [181, 100, 87, 85]]
            for (const burst of bursts) {
                for (const gu of burst) b.shell.width = thm.gu(gu)
                checkPane(b.shell, "after " + burst.join(" → ") + " gu")
                wait(0)
                checkPane(b.shell, "a frame after " + burst.join(" → ") + " gu")
            }
            b.shell.destroy()
        }

        // #332 from very wide: the drawer leaving must not resize the pane
        // while the compose is still in it, on its way to the stack.
        function test_narrowing_from_very_wide_leaves_the_pane_alone_until_the_compose_left() {
            const b = wideCompose()
            b.shell.width = thm.gu(200)
            compare(b.shell.veryWide, true)
            const page = find(b.shell, "composePage")
            const pane = find(b.shell, "pane")
            const seen = []
            b.shell.paneWidthChanged.connect(function () { seen.push(page.parent === pane) })
            b.shell.width = thm.gu(70)
            compare(b.shell.wide, false)
            compare(b.shell.currentPage, page)
            compare(seen.indexOf(true), -1, "the pane changed width with the compose in it")
            b.shell.destroy()
        }
    }
}
