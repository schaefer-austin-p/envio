import QtQuick 2.15
import QtTest 1.2
import "../../qml/platform"
import "../../qml/components"
import "../../qml/pages"
import "../../qml/pages/accounts"
import "../../qml/pages/inbox"

// #523: composed views follow Theme.interfaceScale, not only the unit
// maths in tst_theme: the wide/narrow switch, and the sizes the review of
// part 1 found raw (sign-in text, focus border, canvas strokes).
Item {
    id: root
    width: 400
    height: 700

    Theme { id: thm }
    Component { id: coreComponent; MockCore {} }
    Component {
        id: shellComponent
        AppShell { width: 400; height: 700; uriSource: "" }
    }
    Component { id: fieldComponent; Field { theme: thm; width: 300 } }
    Component { id: busyComponent; BusyLine { theme: thm; running: true; text: "Busy" } }
    Component { id: pullComponent; PullIndicator { theme: thm; width: 300; height: 80; progress: 0.5 } }
    Component {
        id: stepComponent
        SignInStep { theme: thm; width: 360; height: 600; oauthProvider: "microsoft" }
    }

    TestCase {
        name: "InterfaceScale"
        when: windowShown

        readonly property var ann: ({ key: "ann", name: "Ann", display: "Ann", label: "", email: "ann@example.org", status: "", state: "ok", unread: 0, unreadText: "" })

        function cleanup() { thm.interfaceScale = 1 }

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

        function shell() {
            const c = coreComponent.createObject(root)  // outlives the shell, which reads it while it goes
            c.accounts.append(ann)
            const s = createTemporaryObject(shellComponent, root, {
                theme: thm, core: c, accounts: c.accounts, folders: c.folders,
                messages: c.messages, outbox: c.outbox, suggestions: c.suggestions,
                searchResults: c.searchResults
            })
            c.ready = true
            tryVerify(function() { return s.depth === 1 })
            return s
        }

        // The window keeps its size; a larger interface makes it narrow,
        // and back at 100 % it is wide again.
        function test_a_larger_interface_switches_the_window_to_one_pane() {
            const s = shell()
            s.width = thm.gu(100)
            tryCompare(s, "wide", true)
            thm.interfaceScale = 1.5
            tryCompare(s, "wide", false)
            thm.interfaceScale = 1
            tryCompare(s, "wide", true)
        }

        // At 150 % a window 100 scaled gu wide is wide, its list pane 50
        // scaled gu.
        function test_the_list_pane_scales_with_the_interface() {
            const s = shell()
            thm.interfaceScale = 1.5
            s.width = thm.gu(100)
            tryCompare(s, "wide", true)
            compare(s.listWidth, thm.gu(50))
            compare(thm.gu(50), 600)
        }

        function test_the_focus_border_scales() {
            const f = createTemporaryObject(fieldComponent, root)
            const frame = find(f, "fieldInput").parent
            thm.interfaceScale = 1.5
            compare(frame.border.width, 1, "unfocused hairline stays 1")
            find(f, "fieldInput").forceActiveFocus()
            tryVerify(function() { return frame.border.width === 3 }, 1000, "focus border " + frame.border.width)
        }

        function test_the_sign_in_explanation_text_scales() {
            const st = createTemporaryObject(stepComponent, root)
            const t = find(st, "oauthExplain")
            compare(t.font.pixelSize, 15)
            thm.interfaceScale = 1.5
            compare(t.font.pixelSize, 23)
            st.noticeKind = "info"
            compare(t.font.pixelSize, 21)
        }

        // Alpha summed along the canvas's middle row: about twice the
        // stroke width times its opacity, so it grows with the line width.
        function ink(canvas) {
            const y = Math.floor(canvas.height / 2)
            const d = canvas.getContext("2d").getImageData(0, y, canvas.width, 1).data
            let sum = 0
            for (let i = 3; i < d.length; i += 4) sum += d[i]
            return sum
        }

        function strokeGrowth(canvas) {
            tryVerify(function() { return canvas.available })
            tryVerify(function() { return ink(canvas) > 0 }, 2000, "nothing painted")
            const at1 = ink(canvas)
            thm.interfaceScale = 1.5
            canvas.requestPaint()
            tryVerify(function() { return ink(canvas) > at1 * 1.3 }, 2000,
                      "the stroke did not grow: " + at1 + " -> " + ink(canvas))
        }

        function test_the_busy_spinner_stroke_scales() {
            strokeGrowth(find(createTemporaryObject(busyComponent, root), "busySpinner"))
        }

        function test_the_pull_ring_stroke_scales() {
            strokeGrowth(find(createTemporaryObject(pullComponent, root), "pullRing"))
        }
    }
}
