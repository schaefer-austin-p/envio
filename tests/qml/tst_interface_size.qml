import QtQuick 2.15
import QtTest 1.2
import "../../qml/platform"
import "../../qml/components"
import "../../qml/pages"
import "../../qml/pages/settings"

// #523 part 2: the Interface size. The setting reaches the Theme only on a
// desktop (a phone session stays at 1), the Appearance page offers it as a
// segmented control, Ctrl + / Ctrl - / Ctrl 0 step it from anywhere and say
// so in a toast. With ENVIO_SHOTS_DIR set the screens are saved as PNGs for
// the design review (docs/design/*-interface-size.html).
Item {
    id: root
    width: 400
    height: 700

    Theme { id: thm }
    MockCore { id: core }
    InterfaceSize { id: desktop; phoneSession: false; percent: core.interfaceSize }
    InterfaceSize { id: phone; phoneSession: true; percent: core.interfaceSize }
    AppearancePage { id: appearance; theme: thm; core: core; interfaceSizeAvailable: true; anchors.fill: parent; visible: false }
    AppearancePage { id: appearancePhone; theme: thm; core: core; anchors.fill: parent; visible: false }
    Item {
        id: shortWindow
        width: 400
        height: 420
        visible: false
        AppearancePage { id: appearanceShort; theme: thm; core: core; interfaceSizeAvailable: true; fullscreenAvailable: true; anchors.fill: parent }
    }
    Component { id: radioComponent; RadioRow { text: "Light"; selected: true; width: 300 } }
    ShortcutsDialog { id: help; theme: thm }
    ShortcutsDialog { id: helpZoom; theme: thm; zoomKeys: true }
    Component { id: coreComponent; MockCore {} }
    Component {
        id: shellComponent
        AppShell { width: 400; height: 700; uriSource: "" }
    }

    TestCase {
        name: "InterfaceSize"
        when: windowShown

        readonly property var ann: ({ key: "ann", name: "Ann", display: "Ann", label: "", email: "ann@example.org", status: "", state: "ok", unread: 0, unreadText: "" })

        function init() {
            thm.interfaceScale = 1
            thm.name = "carbon"
            core.interfaceSize = 0
            core.reset()
            appearance.visible = false
            appearancePhone.visible = false
        }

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

        // A shell as a desktop (`available`) or a phone session.
        function boot(available, size) {
            const c = coreComponent.createObject(root)
            c.accounts.append(ann)
            c.interfaceSize = size
            const s = createTemporaryObject(shellComponent, root, {
                theme: thm, core: c, accounts: c.accounts, folders: c.folders,
                messages: c.messages, outbox: c.outbox, suggestions: c.suggestions,
                searchResults: c.searchResults, interfaceSizeAvailable: available
            })
            c.ready = true
            tryVerify(function() { return s.depth === 1 })
            return { core: c, shell: s }
        }

        // The scale: a desktop follows the setting, a phone stays at 1, and
        // 0 (settings not yet known) is 1.
        function test_the_desktop_follows_the_setting_and_the_phone_stays_at_1() {
            compare(desktop.scale, 1)
            core.interfaceSize = 125
            compare(desktop.scale, 1.25)
            compare(phone.scale, 1)
            compare(desktop.available, true)
            compare(phone.available, false)
            core.interfaceSize = 150
            compare(desktop.scale, 1.5)
            compare(phone.scale, 1)
        }

        function test_the_theme_takes_the_scale() {
            thm.interfaceScale = Qt.binding(function() { return desktop.scale })
            core.interfaceSize = 150
            compare(thm.gu(10), 120)
            compare(thm.fpx(16), 24)
            thm.interfaceScale = Qt.binding(function() { return phone.scale })
            compare(thm.gu(10), 80)
        }

        function test_the_group_shows_only_on_the_desktop() {
            appearance.visible = true
            verify(find(appearance, "interfaceSizeControl").visible)
            verify(find(appearance, "interfaceSizeHint").visible)
            appearance.visible = false
            appearancePhone.visible = true
            verify(!find(appearancePhone, "interfaceSizeControl").visible)
            verify(!find(appearancePhone, "interfaceSizeHint").visible)
        }

        function test_the_control_shows_the_setting_and_a_tap_asks_for_a_size() {
            appearance.visible = true
            const sel = function(p) { return find(appearance, "segment-" + p).selected }
            verify(sel(100), "100 % while the setting is unknown")
            core.interfaceSize = 125
            verify(sel(125) && !sel(100) && !sel(115) && !sel(150))
            core.autoEcho = false
            find(appearance, "segment-150").clicked()
            compare(core.called("chooseInterfaceSize").length, 1)
            compare(core.called("chooseInterfaceSize")[0].args[0], 150)
            verify(sel(125), "the control follows the core, not the tap")
            compare(find(appearance, "segment-115").text, "115 %")
            core.autoEcho = true
        }

        // At 150 % the page is longer than the window: it scrolls.
        function test_the_page_scrolls_when_it_does_not_fit() {
            shortWindow.visible = true
            const flick = find(appearanceShort, "appearanceFlick")
            thm.interfaceScale = 1.5
            tryVerify(function() { return flick.contentHeight > flick.height }, 2000, "content " + flick.contentHeight + " in " + flick.height)
            thm.interfaceScale = 1
            shortWindow.visible = false
        }

        // The page scrolls (short window at 150 %) and a row still takes its tap.
        function test_a_toggle_works_while_the_page_scrolls() {
            shortWindow.visible = true
            thm.interfaceScale = 1.5
            const flick = find(appearanceShort, "appearanceFlick")
            tryVerify(function() { return flick.contentHeight > flick.height })
            verify(flick.interactive)
            const sw = find(appearanceShort, "fullscreenSwitch")
            flick.contentY = flick.contentHeight - flick.height
            const p = sw.mapToItem(shortWindow, sw.width / 2, sw.height / 2)
            mouseClick(shortWindow, p.x, p.y)
            compare(core.called("chooseFullscreen").length, 1)
            thm.interfaceScale = 1
            shortWindow.visible = false
        }

        // And where everything fits (the Flickable has nothing to scroll).
        function test_a_toggle_works_while_the_page_fits() {
            shortWindow.height = 700
            shortWindow.visible = true
            const flick = find(appearanceShort, "appearanceFlick")
            tryVerify(function() { return flick.contentHeight < flick.height })
            const sw = find(appearanceShort, "fullscreenSwitch")
            const p = sw.mapToItem(shortWindow, sw.width / 2, sw.height / 2)
            mouseClick(shortWindow, p.x, p.y)
            compare(core.called("chooseFullscreen").length, 1)
            shortWindow.visible = false
            shortWindow.height = 420
        }

        // The keyboard legend lists the zoom keys only where they work.
        function test_the_shortcut_dialog_lists_the_zoom_keys_on_the_desktop() {
            compare(help.rows.length, 6)
            compare(helpZoom.rows.length, 9)
            const keys = helpZoom.rows.slice(6).map(function(r) { return r.keys.join(" ") })
            compare(keys, ["Ctrl +", "Ctrl −", "Ctrl 0"])
        }

        function test_the_shell_gives_the_dialog_the_zoom_keys_only_on_the_desktop() {
            const d = boot(true, 100)
            const p = boot(false, 100)
            function dialogOf(s) {
                for (let i = 0; i < s.data.length; i++) if (s.data[i].objectName === "shortcutsDialog") return s.data[i]
                return null
            }
            verify(dialogOf(d.shell) !== null, "no dialog in the shell")
            compare(dialogOf(d.shell).rows.length, 9)
            compare(dialogOf(p.shell).rows.length, 6)
        }

        function test_ctrl_plus_steps_up_with_a_toast_and_stops_at_150() {
            const b = boot(true, 115)
            const toast = find(b.shell, "sizeToast")
            verify(!toast.visible)
            b.shell.zoomInShortcut.activated()
            compare(b.core.called("chooseInterfaceSize")[0].args[0], 125)
            verify(toast.visible)
            compare(toast.text, "Interface size 125 %")
            b.shell.zoomInShortcut.activated()
            compare(b.core.called("chooseInterfaceSize")[1].args[0], 150)
            b.core.reset()
            b.shell.zoomInShortcut.activated()
            compare(b.core.called("chooseInterfaceSize").length, 0, "no step past 150")
            compare(toast.text, "Interface size 150 %")
        }

        function test_ctrl_minus_steps_down_and_stops_at_100() {
            const b = boot(true, 125)
            b.shell.zoomOutShortcut.activated()
            compare(b.core.called("chooseInterfaceSize")[0].args[0], 115)
            compare(find(b.shell, "sizeToast").text, "Interface size 115 %")
            b.shell.zoomOutShortcut.activated()
            compare(b.core.called("chooseInterfaceSize")[1].args[0], 100)
            b.core.reset()
            b.shell.zoomOutShortcut.activated()
            compare(b.core.called("chooseInterfaceSize").length, 0)
            compare(find(b.shell, "sizeToast").text, "Interface size 100 %")
        }

        function test_ctrl_0_goes_back_to_100() {
            const b = boot(true, 150)
            b.shell.zoomResetShortcut.activated()
            compare(b.core.called("chooseInterfaceSize")[0].args[0], 100)
            compare(find(b.shell, "sizeToast").text, "Interface size 100 %")
        }

        // Two presses before the core has answered: the second steps from
        // the size the first asked for.
        function test_a_second_press_before_the_answer_steps_on() {
            const b = boot(true, 100)
            b.core.autoEcho = false
            b.shell.zoomInShortcut.activated()
            b.shell.zoomInShortcut.activated()
            compare(b.core.called("chooseInterfaceSize").map(function(c) { return c.args[0] }), [115, 125])
        }

        function test_the_keys_do_nothing_on_the_phone() {
            const b = boot(false, 100)
            verify(!b.shell.zoomInShortcut.enabled)
            verify(!b.shell.zoomOutShortcut.enabled)
            verify(!b.shell.zoomResetShortcut.enabled)
            b.shell.stepInterfaceSize(1)
            compare(b.core.called("chooseInterfaceSize").length, 0)
            verify(!find(b.shell, "sizeToast").visible)
        }

        // A real key press through the window, not `activated()`: Ctrl + =
        // and Ctrl + 0 (the sequences the shell registers).
        function test_real_key_presses_reach_the_shortcuts() {
            const b = boot(true, 115)
            keyClick(Qt.Key_Equal, Qt.ControlModifier)
            compare(b.core.called("chooseInterfaceSize").length, 1)
            compare(b.core.called("chooseInterfaceSize")[0].args[0], 125)
            keyClick(Qt.Key_Minus, Qt.ControlModifier)
            compare(b.core.called("chooseInterfaceSize")[1].args[0], 115)
            keyClick(Qt.Key_0, Qt.ControlModifier)
            compare(b.core.called("chooseInterfaceSize")[2].args[0], 100)
            compare(find(b.shell, "sizeToast").text, "Interface size 100 %")
        }

        function test_real_key_presses_do_nothing_on_the_phone() {
            const b = boot(false, 115)
            keyClick(Qt.Key_Equal, Qt.ControlModifier)
            keyClick(Qt.Key_0, Qt.ControlModifier)
            compare(b.core.called("chooseInterfaceSize").length, 0)
        }

        // A save that does not take: the core says so (a notice and a Settings
        // echo with the old size). The toast named 125 %, but the next key
        // steps from what is applied, 115 %.
        function test_a_failed_save_does_not_leave_the_next_step_stale() {
            const b = boot(true, 115)
            b.core.autoEcho = false
            b.shell.zoomInShortcut.activated()
            compare(b.core.called("chooseInterfaceSize")[0].args[0], 125)
            b.core.notice("Could not save the settings")
            b.core.settingsEchoed()
            compare(b.core.interfaceSize, 115)
            b.shell.zoomInShortcut.activated()
            compare(b.core.called("chooseInterfaceSize").length, 2)
            compare(b.core.called("chooseInterfaceSize")[1].args[0], 125)
        }

        // 360 px wide at 150 % is 240 layout px: the title ("Inbox") must
        // not be squeezed to "I..." by the three icons.
        function test_the_inbox_title_keeps_its_room_in_a_narrow_window() {
            for (const look of ["carbon", "airmail"]) for (const pct of [100, 115, 125, 150]) {
                thm.name = look
                const b = boot(true, pct)
                thm.interfaceScale = pct / 100
                b.shell.width = 360
                b.shell.height = 640
                const title = find(b.shell.currentPage, "title")
                verify(title !== null)
                tryVerify(function() { return title.width > 0 })
                verify(!title.truncated, look + " " + pct + " %: title elided, width " + title.width)
                verify(find(b.shell.currentPage, "searchButton").visible)
                const refresh = find(b.shell.currentPage, "refreshButton")
                compare(refresh.visible, pct < 150, look + " " + pct)
                b.shell.destroy()
                b.core.destroy()
            }
        }

        // 22 * 1.15 and 10 * 1.25 are not whole pixels: the ring of the
        // radio rows must be, or it is drawn notched.
        function test_the_radio_ring_is_whole_pixels_at_every_size() {
            const row = createTemporaryObject(radioComponent, root, { theme: thm })
            for (const pct of [100, 115, 125, 150]) {
                thm.interfaceScale = pct / 100
                compare(row.ringSize, Math.round(row.ringSize), pct + " %")
                compare(row.ringBorder, Math.round(row.ringBorder))
                compare(row.dotSize, Math.round(row.dotSize))
                compare((row.ringSize - row.dotSize) % 2, 0, "the dot centres on whole pixels at " + pct + " %")
            }
            thm.interfaceScale = 1.15
            compare(row.ringSize, 25)
            compare(row.ringBorder, 2)
            compare(find(row, "radioRing").border.width, 2)
            compare(find(row, "radioRing").width, 25)
        }

        // Frame 8: in a phone (Lomiri) session the group is absent and the
        // page ends with the colour scheme.
        function test_shot_of_the_appearance_page_in_a_phone_session() {
            thm.darkMode = "light"
            appearancePhone.visible = true
            appearancePhone.parent.width = 360
            appearancePhone.parent.height = 640
            verify(!find(appearancePhone, "interfaceSizeControl").visible)
            verify(!find(appearancePhone, "interfaceSizeHint").visible)
            save(appearancePhone, "appearance-carbon-light-100-lomiri-phone")
            appearancePhone.parent.width = 400
            appearancePhone.parent.height = 700
        }

        // 360 px at 150 % leaves 312 px for four labels: none may elide.
        function test_no_size_label_is_elided_in_a_phone_width_window() {
            appearance.visible = true
            appearance.parent.width = 360
            appearance.parent.height = 640
            for (const look of ["carbon", "airmail"]) for (const pct of [100, 115, 125, 150]) {
                thm.name = look
                thm.interfaceScale = pct / 100
                core.interfaceSize = pct
                for (const p of [100, 115, 125, 150]) {
                    const seg = find(appearance, "segment-" + p)
                    // Layout first: a stale state must not pass.
                    tryVerify(function() { return seg.width > 0 && seg.contentItem.width > 0 && seg.contentItem.contentWidth > 0 })
                    waitForRendering(appearance)
                    verify(!seg.contentItem.truncated, look + " " + pct + " %: label " + p + " elided")
                }
            }
            appearance.parent.width = 400
            appearance.parent.height = 700
        }

        function test_the_keys_are_the_zoom_keys() {
            const b = boot(true, 100)
            compare(b.shell.zoomInShortcut.sequences.length, 2)
            compare(b.shell.zoomInShortcut.sequences[1], "Ctrl+=")
            compare(b.shell.zoomOutShortcut.sequences.length, 1)
            compare(b.shell.zoomResetShortcut.sequence.toString(), "Ctrl+0")
        }

        function test_the_toast_goes_after_1500_ms() {
            const b = boot(true, 100)
            b.shell.zoomInShortcut.activated()
            const toast = find(b.shell, "sizeToast")
            verify(toast.visible)
            compare(toast.duration, 1500)
            tryVerify(function() { return !toast.visible }, 3000)
        }

        // The design review's shots, only with ENVIO_SHOTS_DIR set.
        function save(item, name) {
            if (shotsDir === "") return
            const ground = Qt.createQmlObject('import QtQuick 2.15; Rectangle { z: -1; anchors.fill: parent }', item)
            ground.color = thm.ground
            waitForRendering(item)
            let done = false
            item.grabToImage(function(res) { res.saveToFile(shotsDir + "/" + name + ".png"); done = true })
            tryVerify(function() { return done })
            ground.destroy()
        }

        function test_shots_of_the_appearance_page() {
            if (shotsDir === "") skip("ENVIO_SHOTS_DIR is not set")
            for (const look of ["carbon", "airmail"]) for (const dark of ["light", "dark"]) for (const pct of [100, 115, 125, 150]) {
                thm.name = look
                thm.darkMode = dark
                core.interfaceSize = pct
                thm.interfaceScale = pct / 100
                for (const [w, h, tag] of [[360, 640, "phone"], [1280, 800, "wide"], [380, 640, "narrow"]]) {
                    appearance.visible = true
                    appearance.parent.width = w
                    appearance.parent.height = h
                    // The stored size is the selected one in every shot.
                    tryVerify(function() { return find(appearance, "segment-" + pct).selected })
                    const flick = find(appearance, "appearanceFlick")
                    flick.contentY = 0
                    save(appearance, "appearance-" + look + "-" + dark + "-" + pct + "-" + tag)
                    if (pct === 150) {
                        // The control sits below the fold: shoot the bottom too.
                        flick.contentY = Math.max(0, flick.contentHeight - flick.height)
                        verify(flick.contentY > 0, "scrolls at " + tag)
                        save(appearance, "appearance-" + look + "-" + dark + "-" + pct + "-" + tag + "-end")
                        flick.contentY = 0
                    }
                }
            }
            appearance.parent.width = 400
            appearance.parent.height = 700
        }
    }
}
