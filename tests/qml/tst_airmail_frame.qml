import QtQuick 2.15
import QtTest 1.2
import QtQuick.Window 2.15
import "../../qml/platform"
import "../../qml/components"
import "../../qml/pages"

// #65: Airmail's ring (AirmailFrame) around the pages, Sheets and dialogs.
// Carbon keeps inset 0 and draws no Canvas.
Item {
    id: root
    width: 400
    height: 700

    Theme { id: thm }
    Component { id: coreComponent; MockCore {} }
    Component { id: freshTheme; Theme { name: "airmail" } }
    AirmailFrame {
        id: frame
        theme: thm
        width: 200
        height: 300
        Rectangle { anchors.fill: parent; color: "#00ff00" }
    }
    Sheet { id: sheet; theme: thm; title: "Sheet"; Item { width: 10; height: 40 } }
    AppDialog { id: dialog; theme: thm; title: "Dialog"; message: "Hello"; primaryText: "Ok" }

    TestCase {
        name: "AirmailFrame"
        when: windowShown

        function init() {
            thm.name = "carbon"; thm.darkMode = "light"; thm.roundedDisplay = true
            thm.windowVisibility = Window.AutomaticVisibility
        }
        function cleanup() { sheet.close(); dialog.close(); fsCore.fullscreen = false }

        function alpha(canvas, x, y) {
            return canvas.getContext("2d").getImageData(x, y, 1, 1).data[3]
        }
        function test_theme_roles() {
            compare(thm.frameInset, 0)
            thm.name = "airmail"
            compare(thm.frameInset, 10)
            compare(thm.frameOuterRadius, 30)   // roundedDisplay, set by init()
            thm.roundedDisplay = false
            compare(thm.frameOuterRadius, 0)
            compare(thm.frameTopOuterRadius, 0)
            compare(thm.frameInnerRadius, 20)
        }

        function test_carbon_has_no_ring_and_no_inset() {
            verify(!frame.ring.visible)
            compare(frame.area.x, 0)
            compare(frame.area.y, 0)
            compare(frame.area.width, 200)
            compare(frame.area.height, 300)
        }

        function test_airmail_ring_and_inset() {
            thm.name = "airmail"
            verify(frame.ring.visible)
            compare(frame.area.x, thm.frameInset)
            compare(frame.area.y, thm.frameInset)
            compare(frame.area.width, 200 - 2 * thm.frameInset)
            compare(frame.area.height, 300 - 2 * thm.frameInset)
        }

        // The band is drawn, the corner outside the outer radius and the
        // middle of the page are not, and the stripes follow the order red,
        // paper, blue, paper at 135 degrees (x + y = 14 * sqrt(2) * k).
        function test_ring_pixels() {
            thm.name = "airmail"
            const c = frame.ring
            tryVerify(function() { return c.available })
            c.requestPaint()
            wait(100)
            tryVerify(function() { return alpha(c, 100, 4) === 255 }, 2000)
            compare(alpha(c, 100, 4), 255)         // top band
            compare(alpha(c, 4, 150), 255)         // left band
            compare(alpha(c, 195, 150), 255)       // right band
            compare(alpha(c, 100, 150), 0)         // inside the ring
            compare(alpha(c, 1, 298), 0)           // outside the bottom outer radius
            compare(alpha(c, 12, 12), 255)         // the band covers the content corner
            compare(alpha(c, 17, 17), 0)           // inside the inner arc
            // No seam: the ring is whole along the top and the left edge.
            for (let x = 40; x < 160; x += 20) compare(alpha(c, x, 5), 255)
            for (let y = 40; y < 260; y += 20) compare(alpha(c, 5, y), 255)
            // Stripes along x + y: 14 * sqrt(2) = 19.8 wide; red from 79.2 to
            // 99, paper to 39.6 before it, blue from 39.6 to 59.4.
            const ctx = c.getContext("2d")
            compare(ctx.getImageData(80, 5, 1, 1).data[0], 0xB2)
            compare(ctx.getImageData(30, 5, 1, 1).data[0], 0xFB)
            compare(ctx.getImageData(50, 5, 1, 1).data[0], 0x1F)
        }

        // Windowed, the top edge meets the system bar, so the top corners are
        // square; the bottom ones meet the display's rounded corners.
        function test_top_corners_are_square_bottom_rounded() {
            compare(thm.frameTopOuterRadius, 0)
            thm.name = "airmail"
            compare(thm.frameTopOuterRadius, 0)
            thm.darkMode = "dark"
            compare(thm.frameTopOuterRadius, 0)
            thm.darkMode = "light"
            const c = frame.ring
            tryVerify(function() { return c.available })
            c.requestPaint()
            wait(100)
            tryVerify(function() { return alpha(c, 100, 4) === 255 }, 2000)
            compare(alpha(c, 2, 2), 255)
            compare(alpha(c, 197, 2), 255)
            compare(alpha(c, 2, 297), 0)
            compare(alpha(c, 197, 297), 0)
        }

        // Repaints the ring and waits until the top band is drawn.
        function painted(c) {
            tryVerify(function() { return c.available })
            c.requestPaint()
            wait(100)
            tryVerify(function() { return alpha(c, 100, 4) === 255 }, 2000)
        }

        // #81: in fullscreen the indicator panel is gone, so the top corners
        // meet the display's rounded corners: the top radius follows the
        // window and equals the bottom one, in light and dark.
        function test_fullscreen_rounds_the_top_corners_data() {
            return [{ tag: "light", mode: "light" }, { tag: "dark", mode: "dark" }]
        }
        function test_fullscreen_rounds_the_top_corners(data) {
            thm.name = "airmail"
            thm.darkMode = data.mode
            const c = frame.ring
            painted(c)
            compare(alpha(c, 2, 2), 255)       // windowed: square, the band fills it
            compare(alpha(c, 197, 2), 255)
            thm.windowVisibility = Window.FullScreen
            verify(thm.fullscreen)
            compare(thm.frameTopOuterRadius, thm.frameOuterRadius)
            compare(thm.frameTopOuterRadius, 30)
            tryVerify(function() { return alpha(c, 2, 2) === 0 }, 2000)
            compare(alpha(c, 2, 2), 0)         // outside the top outer radius
            compare(alpha(c, 197, 2), 0)
            compare(alpha(c, 2, 297), 0)       // the bottom ones as before
            compare(alpha(c, 197, 297), 0)
            compare(alpha(c, 100, 4), 255)     // the top band is still whole
            compare(alpha(c, 4, 150), 255)
            compare(alpha(c, 100, 150), 0)     // inside the ring
            // Back to windowed: square again.
            thm.windowVisibility = Window.Windowed
            compare(thm.frameTopOuterRadius, 0)
            tryVerify(function() { return alpha(c, 2, 2) === 255 }, 2000)
            compare(alpha(c, 197, 2), 255)
        }

        // Only a rounded display rounds them: fullscreen on a square screen,
        // and Carbon, keep the top corners square.
        function test_fullscreen_on_a_square_display_stays_square() {
            thm.windowVisibility = Window.FullScreen
            compare(thm.frameTopOuterRadius, 0)   // Carbon
            thm.name = "airmail"
            thm.roundedDisplay = false
            compare(thm.frameTopOuterRadius, 0)
            const c = frame.ring
            painted(c)
            compare(alpha(c, 0, 0), 255)
            compare(alpha(c, 199, 0), 255)
        }

        // Maximized and the other states keep the indicator panel.
        function test_only_fullscreen_rounds_the_top() {
            thm.name = "airmail"
            for (const v of [Window.Windowed, Window.Maximized, Window.AutomaticVisibility, Window.Minimized]) {
                thm.windowVisibility = v
                verify(!thm.fullscreen)
                compare(thm.frameTopOuterRadius, 0)
            }
        }

        // The setting turns the window fullscreen, and the window's state
        // reaches the ring, wired as Main.qml wires it: WindowMode drives the
        // window's visibility, Theme reads it back.
        function test_the_setting_turns_on_fullscreen_and_rounds_the_ring() {
            const w = fsWindow
            fsCore.fullscreen = false
            tryVerify(function() { return w.visible })
            verify(w.visibility !== Window.FullScreen)
            verify(!fsTheme.fullscreen)
            const c = fsFrame.ring
            painted(c)
            compare(alpha(c, 2, 2), 255)
            fsCore.fullscreen = true
            compare(fsMode.visibility, Window.FullScreen)
            tryCompare(w, "visibility", Window.FullScreen)
            verify(fsTheme.fullscreen)
            compare(fsTheme.frameTopOuterRadius, 30)
            tryVerify(function() { return alpha(c, 2, 2) === 0 }, 2000)
            fsCore.fullscreen = false
            tryVerify(function() { return w.visibility !== Window.FullScreen })
            verify(!fsTheme.fullscreen)
            compare(fsTheme.frameTopOuterRadius, 0)
            tryVerify(function() { return alpha(c, 2, 2) === 255 }, 2000)
        }

        // #343: in a square window (desktop) the stripes reach the bottom
        // corners; the display's rounded corners are the phone's only.
        function test_square_display_band_reaches_bottom_corners() {
            thm.name = "airmail"
            thm.roundedDisplay = false
            compare(thm.frameOuterRadius, 0)
            compare(thm.frameInnerRadius, 20)
            const c = frame.ring
            tryVerify(function() { return c.available })
            c.requestPaint()
            wait(100)
            tryVerify(function() { return alpha(c, 100, 4) === 255 }, 2000)
            compare(alpha(c, 0, 299), 255)
            compare(alpha(c, 1, 298), 255)
            compare(alpha(c, 199, 299), 255)
            compare(alpha(c, 198, 298), 255)
            compare(alpha(c, 100, 150), 0)
        }

        // The default: square; Main binds it from DisplayCorners (#348).
        function test_default_display_is_square() {
            const t = freshTheme.createObject(root)
            compare(t.roundedDisplay, false)
            compare(t.frameOuterRadius, 0)
            t.destroy()
        }

        function test_rounded_display_keeps_the_bottom_radius() {
            thm.name = "airmail"
            thm.roundedDisplay = true
            compare(thm.frameOuterRadius, 30)
            const c = frame.ring
            tryVerify(function() { return c.available })
            c.requestPaint()
            wait(100)
            tryVerify(function() { return alpha(c, 100, 4) === 255 }, 2000)
            compare(alpha(c, 1, 298), 0)
            compare(alpha(c, 198, 298), 0)
            compare(alpha(c, 110, 295), 255)   // mid-stripe: a stripe seam is antialiased
        }

        function test_shell_page_width() {
            thm.name = "airmail"
            const c = coreComponent.createObject(root)
            c.accounts.append({ key: "ann", name: "Ann", display: "Ann", label: "", email: "ann@example.org", status: "", state: "ok", unread: 0, unreadText: "" })
            const s = shellComponent.createObject(root, {
                theme: thm, core: c, accounts: c.accounts, folders: c.folders,
                messages: c.messages, outbox: c.outbox, suggestions: c.suggestions,
                searchResults: c.searchResults
            })
            c.ready = true
            tryVerify(function() { return s.depth === 1 && s.currentPage })
            tryCompare(s.currentPage, "width", 400 - 2 * thm.frameInset)
            thm.name = "carbon"
            tryCompare(s.currentPage, "width", 400)
            s.destroy()
            c.destroy()
        }

        // One ring, the shell's: a Sheet or dialog has no frame of its own,
        // shows its own background, and lies inside the ring's inner area.
        function test_sheet_lies_inside_the_one_ring() {
            thm.name = "airmail"
            sheet.open()
            tryVerify(function() { return sheet.opened })
            verify(sheet.background.visible)
            compare(sheet.background.radius, thm.sheetRadius)
            verify(!sheet.contentItem.ring)
            compare(sheet.x, thm.frameInset)
            compare(sheet.width, 400 - 2 * thm.frameInset)
            compare(sheet.y + sheet.height, 700 - thm.frameInset)
        }

        function test_dialog_lies_inside_the_one_ring() {
            thm.name = "airmail"
            dialog.open()
            tryVerify(function() { return dialog.opened })
            verify(dialog.background.visible)
            compare(dialog.background.radius, thm.dialogRadius)
            verify(!dialog.contentItem.ring)
            verify(dialog.x >= thm.frameInset)
            verify(dialog.x + dialog.width <= 400 - thm.frameInset)
            compare(dialog.padding, thm.gu(2.5))
        }

        function test_carbon_sheet_and_dialog_geometry_is_unchanged() {
            sheet.open()
            dialog.open()
            tryVerify(function() { return sheet.opened && dialog.opened })
            compare(sheet.x, 0)
            compare(sheet.width, 400)
            compare(sheet.y + sheet.height, 700)
            compare(sheet.background.radius, thm.gu(2))
            compare(dialog.x, thm.gu(2))
            compare(dialog.y, thm.gu(15))
            compare(dialog.width, 400 - thm.gu(4))
            compare(dialog.padding, thm.gu(2.5))
            compare(dialog.background.radius, thm.gu(1.5))
        }

        function test_dark_mode_repaints_the_stripes() {
            thm.name = "airmail"
            const c = frame.ring
            tryVerify(function() { return c.available })
            c.requestPaint()
            tryVerify(function() { return c.getContext("2d").getImageData(80, 5, 1, 1).data[0] === 0xB2 }, 2000)
            thm.darkMode = "dark"
            // Dark red is #C4473F.
            tryVerify(function() { return c.getContext("2d").getImageData(80, 5, 1, 1).data[0] === 0xC4 }, 2000)
        }

        function test_problem_page_sits_inside_the_ring() {
            thm.name = "airmail"
            const c = coreComponent.createObject(root)
            const s = shellComponent.createObject(root, {
                theme: thm, core: c, accounts: c.accounts, folders: c.folders,
                messages: c.messages, outbox: c.outbox, suggestions: c.suggestions,
                searchResults: c.searchResults, problem: "The store is locked."
            })
            let page = null
            const area = s.frameArea
            for (let i = 0; i < area.children.length; i++)
                if (area.children[i].objectName === "problemPage") page = area.children[i]
            verify(page !== null)
            verify(page.visible)
            compare(page.width, 400 - 2 * thm.frameInset)
            compare(page.x, 0)
            s.destroy()
            c.destroy()
        }
    }

    // A window wired like Main.qml's (#81), on a stand-in phone session.
    MockCore { id: fsCore }
    Window {
        id: fsWindow
        width: 200
        height: 300
        visible: true
        visibility: fsMode.visibility
        WindowMode { id: fsMode; phoneSession: true; source: Qt.resolvedUrl("StubFullscreen.qml"); fullscreen: fsCore.fullscreen }
        Theme { id: fsTheme; name: "airmail"; darkMode: "light"; roundedDisplay: true; windowVisibility: fsWindow.visibility }
        AirmailFrame { id: fsFrame; theme: fsTheme; width: 200; height: 300 }
    }

    Component {
        id: shellComponent
        AppShell { width: 400; height: 700; uriSource: "" }
    }
}
