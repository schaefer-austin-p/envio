import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQml 2.15
import "../platform"
import "../components"
import "../bindle/Platform" as Platform
import "../bindle/Behaviours"
import "accounts"
import "compose"
import "inbox"
import "reader"
import "search"
import "settings"

// The app below the window: which page shows (the wizard while there are no
// accounts, else the inbox), the pages the inbox leads to, compose (from the
// inbox, the reader, the Outbox or a mailto: link) and the full-page problem
// screen. Main creates EnvioCore and its models and hands them in, so tests
// can hand in a MockCore.
Item {
    id: root
    required property Theme theme
    required property var core
    // The Fullscreen switch in Appearance shows only where the platform has it.
    property bool fullscreenAvailable: false
    // The Interface size setting and its keys (#523): the desktop only,
    // never in a Lomiri session (Main binds it).
    property bool interfaceSizeAvailable: false
    required property var accounts
    required property var folders
    required property var messages
    required property var outbox
    required property var suggestions
    // The search model (message rows for the search page).
    required property var searchResults
    // A start or store problem in words, shown full-page until "Try again".
    property string problem: ""
    property bool retrying: false

    readonly property int accountCount: accountRows.count

    // What the bottom of the stack is: "wizard", "inbox" or "" (nothing yet).
    property string rootKind: ""
    // The first page once the core is ready: the wizard without accounts.
    // The stack is replaced only when its root has to change, so a page the
    // user opened (the Outbox) survives a worker restart.
    function route() {
        const want = accountCount === 0 ? "wizard" : "inbox"
        if (rootKind === want && stack.depth > 0) return
        rootKind = want
        dropItems()
        stack.replace(null, want === "wizard" ? wizardPage : inboxPage)
    }
    // Back from the wizard: where it came from, or the inbox once the first
    // account exists. With none, there is nowhere else to go.
    function wizardClosed() {
        if (accountCount === 0) return
        if (stack.depth > 1) stack.pop()
        else {
            rootKind = "inbox"
            dropItems()
            stack.replace(null, inboxPage)
            startPendingMailto()
            startPendingShare()
        }
    }

    // The account a new message starts from: the default one, else the
    // first.
    property string firstAccount: ""
    readonly property string composeAccount: core.defaultAccount !== "" ? core.defaultAccount : firstAccount

    Repeater {
        id: accountRows
        model: root.accounts
        delegate: Item {
            id: accountRow
            required property var model
            required property int index
            visible: false
            readonly property string key: model.key
            Binding {
                target: root
                property: "firstAccount"
                value: accountRow.model.key
                restoreMode: Binding.RestoreNone
                when: accountRow.index === 0
            }
        }
    }

    // For tests: the page on top and how many there are.
    readonly property Item currentPage: stack.currentItem
    readonly property int depth: stack.depth
    // The ring's inside, where pages, sheets, dialogs and the problem page lie.
    readonly property Item frameArea: frame.area

    // Wide layout: the list and a pane side by side from 90 gu, back to the
    // page stack only below 86 gu, so a window dragged around the edge does
    // not flap.
    readonly property bool wide: _wide
    property bool _wide: false
    // The decision is bindle's AdaptiveSwitch; `_wide` is flipped by
    // toWide/toNarrow, which read the layout before it changes.
    AdaptiveSwitch {
        id: wideSwitch
        width: root.width
        wideAt: root.theme ? root.theme.gu(90) : 0
        narrowBelow: root.theme ? root.theme.gu(86) : 0
        onSwitched: root.checkWide()
    }
    // Brings `_wide` (and the layout) to the switch's verdict. The switch
    // decides; this runs the layout change around it. Also called when the
    // grid unit or frame inset changes, in case the two ever disagree.
    function checkWide() {
        if (!theme) return
        if (!_wide && wideSwitch.wide) toWide()
        else if (_wide && !wideSwitch.wide) toNarrow()
        layoutPane()
    }
    // The third column (the folders drawer) from 180 gu, back to the overlay
    // drawer below 176 gu; only ever while wide.
    AdaptiveSwitch {
        id: veryWideSwitch
        width: root.width
        wideAt: root.theme ? root.theme.gu(180) : 0
        narrowBelow: root.theme ? root.theme.gu(176) : 0
    }
    readonly property bool veryWide: _wide && veryWideSwitch.wide
    // The inbox page (the stack's root while the inbox is the root), which
    // the inline drawer steers.
    property Item inboxItem: null
    // The inline drawer's width, the room it takes from the list and pane.
    readonly property real drawerWidth: veryWide ? theme.gu(30) : 0
    onDrawerWidthChanged: layoutPane()
    // The pane's width is set here, after the decision above, not bound to
    // the window: a binding would squeeze a compose in the pane for a moment
    // before it is moved, and the text would re-wrap and scroll (#332).
    property real paneWidth: 0
    // Clears only on a real mouse move with no finger down, away from the
    // last touch: a touch drag's synthesized mouse moves do not (#397).
    TouchSafeHover { id: touchSafe }
    // Only while wide (the pane is hidden when narrow), and not while the
    // width is below the switch's edge (a switch is pending, or about to be):
    // toWide lays out before the items move in. The order of the width
    // handlers and the switch's width binding is undefined, and a pane
    // resized while the compose is still in it re-wraps its text (#332).
    // It runs again on a change of each value it reads (the frame's width,
    // the list's and the drawer's), never on what those are derived from: a
    // handler of `veryWide` ran before the `drawerWidth` binding caught up,
    // and the pane kept the old drawer's width (#499).
    function layoutPane() {
        if (!_wide || width < wideSwitch.narrowBelow) return
        paneWidth = Math.max(0, frame.area.width - listWidth - drawerWidth)
    }

    // The list pane's width (the splitter, #192): the splitter owns what is
    // shown (the saved width or the live drag, held to the bounds the core
    // gives and to what the window leaves: the reader keeps 40 gu). Narrowing
    // the window only clamps what is shown; the saved width is never
    // rewritten, so widening brings it back.
    readonly property int readerMinGu: 40
    readonly property real listGu: splitter.shownGu
    readonly property real listWidth: splitter.shownWidth
    onListWidthChanged: layoutPane()
    Connections {
        target: frame.area
        function onWidthChanged() { root.layoutPane() }
    }
    Connections {
        target: root.theme
        function onGridUnitChanged() { root.checkWide() }
        function onInterfaceScaleChanged() { root.checkWide() }
        function onFrameInsetChanged() { root.checkWide() }
    }
    // The compose the pane shows (an id), 0 for none. `core` has no compose
    // id of its own.
    property int paneCompose: 0
    onPaneComposeChanged: syncPane()

    // The reader and the compose are single items, made once and moved
    // between the stack (narrow) and the pane (wide) when the window crosses
    // the breakpoint: nothing reopens or reloads, and the core is told only
    // of the reader's new body width (`refit`, once the width has settled;
    // #192). `closeCompose` is only for Close, Send, a discard and a row click.
    // A page pushed from a component (Search's reader, a second compose) is
    // not one of these and stays a stack page.
    property Item readerItem: null
    property Item composeItem: null
    // How long a retired item lives on: the stack's pop transition may still
    // be drawing it.
    readonly property int retireMs: 600

    // Sized by its host, not by the stack (which sizes only items that did
    // not set a size).
    function fit(item, host) {
        item.x = 0
        item.y = 0
        item.width = Qt.binding(function() { return host.width })
        item.height = Qt.binding(function() { return host.height })
    }
    // Shows a page by hand. A StackView with `Immediate` runs no transitions,
    // so the `popEnter` that would bring back a page the push above hid
    // (`pushExit` sets its opacity to 0) never runs: the page is the current
    // item, takes taps and stays invisible. Every Immediate pop is followed
    // by this for the page it uncovers (#485). The compose path needs no
    // reveal: `composeOpened` pushes it Immediate too, so nothing hid the page.
    function reveal(item) {
        item.visible = true
        item.opacity = 1
    }
    function toPane(item) {
        item.parent = pane
        item.wide = true
        reveal(item)
        fit(item, pane)
    }
    function toStack(item) {
        item.wide = false
        reveal(item)
        fit(item, stack)
        stack.push(item, StackView.Immediate)
    }
    function retire(item) {
        item.visible = false
        // Out of the pane at once (a new item may take its place); on the
        // stack it stays until its pop transition is over.
        if (item.parent === pane) item.parent = null
        item.destroy(retireMs)
    }
    function retireReader() {
        if (readerItem === null) return
        const item = readerItem
        readerItem = null
        retire(item)
    }
    // The stack is about to be replaced: the items that were on it (or in the
    // pane) go, and a later wide `syncPane` makes them again.
    function dropItems() {
        retireReader()
        retireCompose()
    }
    function retireCompose() {
        if (composeItem === null) return
        const item = composeItem
        composeItem = null
        retire(item)
    }
    // The pane shows the compose, else the reader of the open message, else
    // the empty state (a Loader). A reader under a compose waits, hidden.
    function syncPane() {
        if (!wide) return
        if (paneCompose > 0 && (composeItem === null || composeItem.compose !== paneCompose)) {
            retireCompose()
            composeItem = composePage.createObject(root, { compose: paneCompose })
            toPane(composeItem)
        }
        const open = Number(core.openMessage)
        if (open > 0 && readerItem === null) {
            readerItem = readerPage.createObject(root, { messageId: open })
            toPane(readerItem)
        } else if (readerItem !== null && readerItem.parent === pane) {
            if (open > 0) readerItem.messageId = open
            else retireReader()
        }
        // A compose that is no longer the pane's goes (whoever cleared
        // paneCompose closed it in the core).
        if (paneCompose === 0 && composeItem !== null && composeItem.parent === pane) retireCompose()
        if (composeItem !== null && composeItem.parent === pane) composeItem.visible = paneCompose > 0
        if (readerItem !== null && readerItem.parent === pane) readerItem.visible = paneCompose === 0
    }
    Connections {
        target: root.core
        function onOpenMessageChanged() { root.syncPane() }
    }
    // Narrowing: the reader that was beside the list and the compose go onto
    // the stack, the reader first so Back from the compose returns to it.
    // The state is read before `_wide` flips: the layout change moves and
    // hides the items (focus and scroll go with it).
    function toNarrow() {
        // Another page above the list (Settings, Search) covers the window:
        // the reader stays in the pane, hidden, and keeps the open message,
        // rather than being pushed over that page.
        const reader = stack.depth === 1 && readerItem !== null && readerItem.parent === pane && core.openMessage > 0 ? readerItem : null
        const compose = paneCompose > 0 && composeItem !== null && composeItem.parent === pane ? composeItem : null
        const view = compose !== null ? compose.viewState() : null
        if (reader !== null) reader.holdScroll()
        _wide = false
        paneCompose = 0
        if (reader !== null) { toStack(reader); reader.restoreScroll() }
        if (compose !== null) { toStack(compose); compose.restoreView(view) }
    }
    // Widening: when only the reader and the compose are above the list they
    // move into the pane and the stack pops to the list; with another page on
    // top they stay, as the stack's pages.
    function toWide() {
        let items = []
        let only = stack.depth >= 2 && rootKind === "inbox"
        for (let i = 1; only && i < stack.depth; i++) {
            const page = stack.get(i, StackView.DontLoad)
            if (page !== readerItem && page !== composeItem) only = false
            items.push(page)
        }
        if (!only) { _wide = true; layoutPane(); syncPane(); return }
        const view = composeItem !== null && items.indexOf(composeItem) >= 0 ? composeItem.viewState() : null
        for (const page of items) if (page === readerItem) page.holdScroll()
        _wide = true
        layoutPane()
        stack.pop(null, StackView.Immediate)
        if (inboxItem !== null) reveal(inboxItem)
        for (const page of items) {
            if (page === readerItem) {
                toPane(page)
                if (Number(core.openMessage) !== page.messageId) core.setOpenMessage(page.messageId)
                page.restoreScroll()
            } else {
                toPane(page)
                paneCompose = page.compose
                page.restoreView(view)
            }
        }
        syncPane()
    }

    // Compose pages: the core made the compose, the page follows it. Wide,
    // over the list (nothing on top of it), it opens in the pane.
    function composeOpened(compose) {
        const atList = stack.depth === 1 && rootKind === "inbox"
        if (wide && atList) {
            // One compose in the pane: the one that was there closes first
            // (its draft stays in Drafts), and its page goes with it.
            if (paneCompose > 0 && paneCompose !== compose && composeItem !== null) composeItem.leave()
            paneCompose = compose
        } else if (atList && composeItem === null) {
            composeItem = composePage.createObject(root, { compose: compose })
            toStack(composeItem)
        } else stack.push(composePage, { compose: compose })
    }
    // A tap on a row: the pane when wide, else the reader page. With a compose
    // in the pane the compose closes first, as `leave()` does, and its draft
    // stays in Drafts.
    function openMessageFromRow(message) {
        if (!wide) {
            if (stack.depth === 1 && readerItem === null) {
                readerItem = readerPage.createObject(root, { messageId: message })
                readerItem.wide = false
                readerItem.visible = true
                fit(readerItem, stack)
                stack.push(readerItem)
            } else stack.push(readerPage, { messageId: message })
        } else if (paneCompose > 0 && composeItem !== null) {
            // A message on its way out is in the Outbox: closing it here
            // would put a second copy in Drafts. Leave the click alone.
            if (composeItem.sending) return
            // leave() hands the core the fields (a typed address included)
            // and the core's close saves the draft at once.
            composeItem.leave()
            core.setOpenMessage(message)
            sentToast.show(qsTr("Draft saved"))
        } else core.setOpenMessage(message)
    }
    // Back (or a message that is gone) on a reader page.
    function readerBack(page) {
        if (page !== readerItem) { stack.pop(); return }
        if (page.parent === pane) core.setOpenMessage(0)
        else {
            stack.pop()
            retireReader()
            if (core.openMessage > 0) core.setOpenMessage(0)
        }
    }
    // The compose page is done (Close, Discard, Send): in the pane the pane
    // empties, on the stack the page pops. `sentToast` is the caller's.
    function composeDone(page, text) {
        if (page === composeItem && page.parent === pane) {
            paneCompose = 0
            retireCompose()
        } else if (stack.currentItem === page) {
            stack.pop()
            if (page === composeItem) retireCompose()
        } else if (text !== undefined) page.done = true
        else {
            stack.pop()
            if (page === composeItem) retireCompose()
        }
    }
    // A tap on a local draft's row: Compose opens on it at once.
    function openDraft(draftId) {
        const id = core.startCompose("draft", 0, "", draftId)
        if (id > 0) composeOpened(id)
    }
    function newMessage() {
        const id = core.startCompose("new", 0, composeAccount, "")
        if (id > 0) composeOpened(id)
    }
    // A notification click (the core's openInboxRequested, from the platform
    // glue): that account's Inbox, once the core is up and the inbox is the
    // root. Pages above the list close, except while a compose is open
    // (stacked, buried or in the pane: its text is not ours to drop) or any
    // other page that is not closable (see closablePages) is open. An account that is gone is ignored. A request
    // that waited for the start is tried once after route(), then dropped.
    property string pendingInbox: ""
    function openAccountInbox(account) {
        pendingInbox = account
        startPendingInbox()
    }
    function hasAccount(key) {
        for (let i = 0; i < accountRows.count; i++) if (accountRows.itemAt(i) !== null && accountRows.itemAt(i).key === key) return true
        return false
    }
    // The pages a jump to an Inbox may close: they hold nothing typed. An
    // allowlist, so a page that takes input (compose, the wizard, the
    // password and sign-in pages) or any page added later, is left alone
    // until someone decides it is safe to close.
    readonly property var closablePages: ["readerPage", "settingsPage", "appearancePage", "syncPage",
        "notificationsPage", "imagesPage", "aboutPage", "searchPage", "outboxPage"]
    // Whether the jump has to leave the stack alone: a compose in the pane
    // or any page above the list that is not closable.
    function editingPageOpen() {
        if (paneCompose > 0 || composeItem !== null) return true
        for (let i = 1; i < stack.depth; i++) {
            const page = stack.get(i, StackView.DontLoad)
            if (page === null || closablePages.indexOf(page.objectName) < 0) return true
        }
        return false
    }
    function startPendingInbox() {
        if (pendingInbox === "" || !core.ready || rootKind !== "inbox" || inboxItem === null) return
        const key = pendingInbox
        pendingInbox = ""
        if (!hasAccount(key) || editingPageOpen()) return
        if (stack.depth > 1) {
            retireReader()
            stack.pop(null, StackView.Immediate)
            reveal(inboxItem)
        }
        if (core.openMessage > 0) core.setOpenMessage(0)
        inboxItem.showAccount(key)
    }
    Connections {
        target: root.core
        function onOpenInboxRequested(account) { root.openAccountInbox(account) }
    }

    // A mailto: link waits until the core is up and there is an account to
    // write from; then the core fills the compose from it.
    property alias uriSource: links.sourceFile
    readonly property var uriSchemes: links.schemes
    property string pendingMailto: ""
    function openMailto(link) {
        pendingMailto = link
        startPendingMailto()
    }
    function startPendingMailto() {
        // Not over the wizard: its Options step comes after the account exists.
        if (pendingMailto === "" || !core.ready || accountCount === 0 || rootKind !== "inbox") return
        const link = pendingMailto
        pendingMailto = ""
        const id = core.startCompose("mailto", 0, "", link)
        if (id > 0) composeOpened(id)
    }

    // Files shared in from another app wait the same way (no account: the
    // wizard shows meanwhile); then a new message opens with them attached.
    // The core copies each file out of the hub's inbox (attach).
    // [{ paths, transfer }]
    property var pendingShare: []
    // compose id -> paths: attached once the core's worker has recorded the
    // compose (`composeReady`); attach runs on another thread and fails for a
    // compose the worker does not know yet.
    property var shareWaiting: ({})
    // Main turns this on: only the real app listens to the Content Hub.
    property bool receiveShares: false
    function openShared(paths, transfer) {
        pendingShare = pendingShare.concat([{ paths: paths, transfer: transfer }])
        startPendingShare()
    }
    function startPendingShare() {
        if (pendingShare.length === 0 || !core.ready || accountCount === 0 || rootKind !== "inbox") return
        const entries = pendingShare
        pendingShare = []
        const id = core.startCompose("new", 0, composeAccount, "")
        if (id <= 0) return
        let paths = []
        for (const e of entries) paths = paths.concat(e.paths)
        shareIn.track(id, paths.length, entries.map(function(e) { return e.transfer }))
        const waiting = shareWaiting
        waiting[id] = paths
        shareWaiting = waiting
        composeOpened(id)
    }
    // The compose ended before it was ready (refused, or Back): nothing is
    // attached, so the transfer is done with. Once the files are handed to
    // the core they settle through its Attached and AttachFailed instead.
    function dropShare(compose) {
        if (shareWaiting[compose] === undefined) return
        delete shareWaiting[compose]
        shareIn.cancel(compose)
    }
    // Attaching follows composeReady, so the page's fill() has run before
    // any Attached arrives (the attach result is an event queued after it).
    function attachShared(compose) {
        const paths = shareWaiting[compose]
        if (paths === undefined) return
        delete shareWaiting[compose]
        for (const p of paths) core.attach(compose, p)
    }

    // For tests: where a transfer is handed in (`shares.accept(transfer)`).
    readonly property alias shares: shareIn
    ShareIn {
        id: shareIn
        listening: root.receiveShares
        onFilesShared: function(paths, transfer) { root.openShared(paths, transfer) }
    }

    Platform.Uri {
        id: links
        schemes: ["mailto"]
        onOpened: function(uri) { root.openMailto(uri) }
    }

    // The browser's redirect after a Microsoft sign-in comes back as an
    // `enviooauth:` link; it waits until the core is up, then goes to it. The
    // core ignores one it did not ask for.
    property string pendingRedirect: ""
    function openRedirect(link) {
        pendingRedirect = link
        sendPendingRedirect()
    }
    function sendPendingRedirect() {
        if (pendingRedirect === "" || !core.ready) return
        const link = pendingRedirect
        pendingRedirect = ""
        core.oauthRedirect(link)
    }
    Connections {
        target: root.core
        function onReadyChanged() { root.sendPendingRedirect() }
    }
    Platform.Uri {
        id: redirects
        objectName: "redirectUri"
        schemes: ["enviooauth"]
        sourceFile: links.sourceFile
        onOpened: function(uri) { root.openRedirect(uri) }
    }
    // For tests: where a redirect is offered.
    readonly property alias redirectUri: redirects

    // A tapped new-mail card arrives as an `envio:` link (`envio://inbox/<account>`),
    // as an argument when it started the app, else from the URL dispatcher.
    // QML only forwards the string: the core parses it, ignores what it does
    // not know, and answers with openInboxRequested. It waits until the core
    // is up (the answer has no listener before).
    property string pendingLink: ""
    function openLink(link) {
        pendingLink = link
        sendPendingLink()
    }
    function sendPendingLink() {
        if (pendingLink === "" || !core.ready) return
        const link = pendingLink
        pendingLink = ""
        core.openLink(link)
    }
    Connections {
        target: root.core
        function onReadyChanged() { root.sendPendingLink() }
    }
    Platform.Uri {
        id: appLinks
        objectName: "appLinkUri"
        schemes: ["envio"]
        sourceFile: links.sourceFile
        onOpened: function(uri) { root.openLink(uri) }
    }
    // For tests: where a link is offered.
    readonly property alias appLinkUri: appLinks

    // The page that leaves is hidden at once; the new one slides in a little
    // and fades in. The style's own transitions keep both pages (whose roots
    // are transparent) on screen together for about half a second.
    AirmailFrame {
        id: frame
        theme: root.theme
        anchors.fill: parent
        StackView {
            id: stack
            objectName: "stack"
            // Beside the pane the stack is the list's 50 gu and ends at the
            // hairline; pages above the inbox hide the pane and get it all.
            anchors { top: parent.top; bottom: parent.bottom; left: parent.left; leftMargin: inlineDrawer.visible ? inlineDrawer.width : 0 }
            width: pane.visible ? root.listWidth : parent.width - anchors.leftMargin
            clip: pane.visible
            readonly property int enterMs: 150
            readonly property real enterShift: root.theme.px(24)

            pushEnter: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: stack.enterMs; easing.type: Easing.OutCubic }
                    NumberAnimation { property: "x"; from: stack.enterShift; to: 0; duration: stack.enterMs; easing.type: Easing.OutCubic }
                }
            }
            pushExit: Transition { PropertyAction { property: "opacity"; value: 0 } }
            popEnter: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: stack.enterMs; easing.type: Easing.OutCubic }
                    NumberAnimation { property: "x"; from: -stack.enterShift; to: 0; duration: stack.enterMs; easing.type: Easing.OutCubic }
                }
            }
            popExit: Transition { PropertyAction { property: "opacity"; value: 0 } }
            replaceEnter: Transition {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: stack.enterMs; easing.type: Easing.OutCubic }
            }
            replaceExit: Transition { PropertyAction { property: "opacity"; value: 0 } }
        }

        // The folders drawer as a third column on very wide windows, beside
        // the inbox at the root only (full-window pages cover it, as they
        // cover the pane). The overlay drawer of the inbox page stays closed.
        FoldersDrawer {
            id: inlineDrawer
            objectName: "inlineDrawer"
            inline: true
            visible: root.veryWide && stack.depth === 1 && root.rootKind === "inbox" && root.inboxItem !== null
            anchors { top: parent.top; bottom: parent.bottom; left: parent.left }
            width: root.theme.gu(30)
            theme: root.theme
            core: root.core
            accounts: root.accounts
            folders: root.folders
            outboxCount: root.inboxItem !== null ? root.inboxItem.outboxCount : 0
            unifiedSelected: root.inboxItem !== null && root.inboxItem.unified
            selectedFolder: root.inboxItem !== null ? root.inboxItem.folderId : -1
            onUnifiedRequested: if (root.inboxItem) root.inboxItem.showUnified()
            onFolderRequested: function(folder, label) { if (root.inboxItem) root.inboxItem.showFolder(folder, label) }
            onOutboxRequested: stack.push(outboxPage)
            onAccountsRequested: stack.push(accountsPage)
            onSettingsRequested: stack.push(settingsPage)
            Rectangle {
                anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
                width: 1
                color: root.theme.hairline
            }
        }

        // The hairline between the list and the pane.
        Rectangle {
            objectName: "paneHairline"
            visible: pane.visible
            x: root.drawerWidth + root.listWidth
            width: 1
            height: parent.height
            color: root.theme.hairline
            z: 1
        }
        ListSplitter {
            id: splitter
            theme: root.theme
            core: root.core
            room: frame.area.width / root.theme.gu(1) - root.drawerWidth / root.theme.gu(1) - root.readerMinGu
            leftEdge: root.drawerWidth
            active: root.wide && pane.visible
            touchSeen: touchSafe.touched
            height: parent.height
        }
        // The right pane of the wide layout, beside the inbox at the root.
        // Pages above the inbox (Search, Outbox, Settings, Accounts) cover
        // the whole window, so the pane is not shown over them. It holds the
        // reader and the compose (moved in and out, see `toPane`) or the
        // empty state.
        Item {
            id: pane
            objectName: "pane"
            visible: root.wide && stack.depth === 1 && root.rootKind === "inbox"
            anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
            width: root.paneWidth
            // Opaque: the pages are transparent, so without it the list
            // shows through.
            Rectangle {
                objectName: "paneBackground"
                anchors.fill: parent
                z: -1
                color: root.theme.ground
            }
            Loader {
                anchors.fill: parent
                active: root.wide && root.paneCompose === 0 && Number(root.core.openMessage) === 0
                sourceComponent: emptyC
            }
        }

        ProblemPage {
            anchors.fill: parent
            z: 10
            visible: root.problem !== ""
            theme: root.theme
            text: root.problem
            busy: root.retrying
            // The page stays up, busy, until the core is ready or reports again.
            onRetry: {
                root.retrying = true
                root.core.start()
                root.core.refresh("")
            }
        }
    }

    Component { id: emptyC; ReaderPane { theme: root.theme } }
    Component {
        id: inboxPage
        InboxPage {
            id: inboxRoot
            // The list pane when wide, else the whole page (the stack does
            // not resize an item that sets its own size).
            width: root.wide ? root.listWidth : stack.width
            height: stack.height
            theme: root.theme
            core: root.core
            accounts: root.accounts
            folders: root.folders
            messages: root.messages
            outbox: root.outbox
            showOpen: root.paneCompose === 0
            toastHost: root.wide ? root : null
            drawerInline: root.veryWide
            Component.onCompleted: root.inboxItem = inboxRoot
            Component.onDestruction: if (root.inboxItem === inboxRoot) root.inboxItem = null
            onMessageRequested: root.openMessageFromRow(message)
            onDraftRequested: function(draftId) { root.openDraft(draftId) }
            onAccountsRequested: stack.push(accountsPage)
            onOutboxRequested: stack.push(outboxPage)
            onComposeRequested: root.newMessage()
            onSearchRequested: function(folder) { stack.push(searchPage, { folderId: folder }) }
            onSettingsRequested: stack.push(settingsPage)
        }
    }
    Component {
        id: searchPage
        SearchPage {
            theme: root.theme
            core: root.core
            accounts: root.accounts
            results: root.searchResults
            onBackRequested: stack.pop()
            onMessageRequested: function(message) { stack.push(readerPage, { messageId: message }) }
        }
    }
    Component {
        id: settingsPage
        SettingsPage {
            theme: root.theme
            interfaceSizeAvailable: root.interfaceSizeAvailable
            core: root.core
            onBackRequested: stack.pop()
            onAppearanceRequested: stack.push(appearancePage)
            onSyncRequested: stack.push(syncPage)
            onNotificationsRequested: stack.push(notificationsPage)
            onImagesRequested: stack.push(imagesPage)
            onAccountsRequested: stack.push(accountsPage)
            onAboutRequested: stack.push(aboutPage)
        }
    }
    Component {
        id: appearancePage
        AppearancePage { theme: root.theme; core: root.core; fullscreenAvailable: root.fullscreenAvailable; interfaceSizeAvailable: root.interfaceSizeAvailable; onBackRequested: stack.pop() }
    }
    Component {
        id: syncPage
        SyncPage { theme: root.theme; accounts: root.accounts; core: root.core; onBackRequested: stack.pop() }
    }
    Component {
        id: notificationsPage
        NotificationsPage { theme: root.theme; accounts: root.accounts; core: root.core; onBackRequested: stack.pop() }
    }
    Component {
        id: imagesPage
        ImagesPage { theme: root.theme; core: root.core; onBackRequested: stack.pop() }
    }
    Component {
        id: aboutPage
        AboutPage { theme: root.theme; onBackRequested: stack.pop() }
    }
    Component {
        id: readerPage
        ReaderPage {
            id: reader
            theme: root.theme
            core: root.core
            accounts: root.accounts
            folders: root.folders
            toastHost: root.wide ? root : null
            onBackRequested: root.readerBack(reader)
            onComposeOpened: function(compose) { root.composeOpened(compose) }
        }
    }
    Component {
        id: wizardPage
        WizardPage {
            objectName: "wizardPage"
            canLeave: root.accountCount > 0
            theme: root.theme
            core: root.core
            onClosed: root.wizardClosed()
        }
    }
    Component {
        id: accountsPage
        AccountsPage {
            objectName: "accountsPage"
            theme: root.theme
            core: root.core
            accounts: root.accounts
            onBackRequested: stack.pop()
            onAddRequested: stack.push(wizardPage)
            onUpdatePasswordRequested: stack.push(updatePasswordPage, { account: account, accountName: name })
            onSignInAgainRequested: stack.push(signInAgainPage, { account: account })
            onUpdateSignInRequested: stack.push(updateSignInPage, { account: account })
        }
    }
    Component {
        id: updateSignInPage
        UpdateSignInPage {
            objectName: "updateSignInPage"
            theme: root.theme
            core: root.core
            accounts: root.accounts
            onClosed: stack.pop()
            onSignInAgainRequested: function(account) { stack.push(signInAgainPage, { account: account }) }
        }
    }
    Component {
        id: signInAgainPage
        SignInAgainPage {
            objectName: "signInAgainPage"
            theme: root.theme
            core: root.core
            accounts: root.accounts
            onClosed: stack.pop()
        }
    }
    Component {
        id: updatePasswordPage
        UpdatePasswordPage {
            theme: root.theme
            core: root.core
            onClosed: stack.pop()
        }
    }
    Component {
        id: outboxPage
        OutboxPage {
            objectName: "outboxPage"
            theme: root.theme
            core: root.core
            outbox: root.outbox
            accounts: root.accounts
            onAccountsRequested: stack.push(accountsPage)
            onSignInAgainRequested: function(account) { stack.push(signInAgainPage, { account: account }) }
            onBackRequested: stack.pop()
            onComposeOpened: function(compose) { root.composeOpened(compose) }
        }
    }
    Component {
        id: composePage
        ComposePage {
            id: page
            // Set when the message was queued while another page was on top.
            property bool done: false
            StackView.onStatusChanged: {
                // Later: the pop that showed this page is still completing.
                if (done && StackView.status === StackView.Active)
                    Qt.callLater(function() { if (stack.currentItem === page) root.composeDone(page) })
            }
            toastHost: root.wide ? root : null
            theme: root.theme
            core: root.core
            accounts: root.accounts
            suggestions: root.suggestions
            onClosed: { root.dropShare(compose); root.composeDone(page) }
            // Like Queued: this page, wherever it sits, not whatever is on top.
            onRefused: function(text) {
                root.dropShare(compose)
                sentToast.show(text)
                root.composeDone(page, text)
            }
            onAttachStarted: function(count, transfer) { shareIn.expectPick(compose, count, transfer) }
            // Queued arrives late: close this page, not whatever is on top
            // by now. A page below the top closes when it is shown again.
            // The toast comes first: a page the StackView made is destroyed
            // by its pop, and the ids of this file go with it (#530).
            onSent: function(text) {
                sentToast.show(text)
                root.composeDone(page, text)
            }
        }
    }

    // Ctrl+N: a new message, from the list. Wide, the ShortcutLayer has it.
    readonly property alias newShortcut: newKey
    Shortcut {
        id: newKey
        sequence: "Ctrl+N"
        enabled: !root.wide && root.core.ready && root.rootKind === "inbox" && stack.depth === 1 && root.paneCompose === 0
        onActivated: root.newMessage()
    }

    // F5: refresh the list. Wide, the ShortcutLayer has it.
    readonly property alias refreshShortcut: refreshKey
    Shortcut {
        id: refreshKey
        sequence: "F5"
        enabled: !root.wide && root.core.ready && root.rootKind === "inbox" && stack.depth === 1 && root.theme.popupsUp === 0
        onActivated: root.refreshList()
    }
    function refreshList() { if (inboxItem) inboxItem.refresh() }

    // The wide layout's keys (frame 7). Not over a page (Search, Settings,
    // Outbox) and not under the shortcuts dialog.
    readonly property alias shortcuts: keys
    readonly property alias shortcutsDialog: help
    ShortcutLayer {
        id: keys
        active: root.wide && root.core.ready && root.rootKind === "inbox" && stack.depth === 1 && root.theme.popupsUp === 0
        onMoveFocus: function(delta) { root.core.stepFocus(delta) }
        onOpenFocusedRequested: {
            const id = Number(root.core.openFocused())
            const draft = String(root.core.draftIdOf(id))
            if (draft !== "") root.openDraft(draft)
            else if (id > 0) root.openMessageFromRow(id)
        }
        // The open message, not the checked rows; nothing while a compose
        // fills the pane (no message is shown then).
        onDeleteRequested: {
            const id = Number(root.core.openMessage)
            if (root.paneCompose === 0 && id > 0) root.core.actOn([id], "delete", 0)
        }
        onNewRequested: if (root.paneCompose === 0) root.newMessage()
        onRefreshRequested: root.refreshList()
        onReplyRequested: {
            const r = root.readerItem
            if (root.paneCompose === 0 && r !== null && r.parent === pane && r.view !== null && !r.isDraft) r.compose("reply")
        }
        // Compose asks first (Discard or Save draft); else the reader closes.
        onCloseRequested: {
            if (root.paneCompose > 0 && root.composeItem !== null) root.composeItem.askClose()
            else if (Number(root.core.openMessage) > 0) root.core.setOpenMessage(0)
        }
        onHelpRequested: help.open()
    }
    ShortcutsDialog { id: help; theme: root.theme; zoomKeys: root.interfaceSizeAvailable }

    // Ctrl + (and Ctrl =), Ctrl - and Ctrl 0 change the interface size from
    // anywhere in the window, and say so in a toast. A press before the
    // core's answer arrives steps from the size it asked for.
    InterfaceSize { id: sizeList }
    readonly property var interfaceSizes: sizeList.sizes
    property int interfaceSizeAsked: 0
    function interfaceSizeNow() {
        return interfaceSizeAsked > 0 ? interfaceSizeAsked : (root.core.interfaceSize > 0 ? root.core.interfaceSize : 100)
    }
    // `delta` steps along the sizes, clamped at both ends; null resets to 100.
    function stepInterfaceSize(delta) {
        if (!interfaceSizeAvailable) return
        const sizes = interfaceSizes
        const at = Math.max(0, sizes.indexOf(interfaceSizeNow()))
        const to = delta === null ? 100 : sizes[Math.max(0, Math.min(sizes.length - 1, at + delta))]
        if (to !== interfaceSizeNow()) {
            interfaceSizeAsked = to
            root.core.chooseInterfaceSize(to)
        }
        sizeToast.show(qsTr("Interface size %1 %").arg(to))
    }
    Connections {
        target: root.core
        // Every Settings event answers the ask, applied or not: a save that
        // did not take leaves interfaceSize as it was (with a notice), and
        // the next key steps from that, not from the size that was asked for.
        function onSettingsEchoed() { root.interfaceSizeAsked = 0 }
        function onInterfaceSizeChanged() { root.interfaceSizeAsked = 0 }
    }
    readonly property alias zoomInShortcut: zoomIn
    readonly property alias zoomOutShortcut: zoomOut
    readonly property alias zoomResetShortcut: zoomReset
    Shortcut {
        id: zoomIn
        sequences: [StandardKey.ZoomIn, "Ctrl+="]
        context: Qt.ApplicationShortcut
        enabled: root.interfaceSizeAvailable
        onActivated: root.stepInterfaceSize(1)
    }
    Shortcut {
        id: zoomOut
        sequences: [StandardKey.ZoomOut]
        context: Qt.ApplicationShortcut
        enabled: root.interfaceSizeAvailable
        onActivated: root.stepInterfaceSize(-1)
    }
    Shortcut {
        id: zoomReset
        sequence: "Ctrl+0"
        context: Qt.ApplicationShortcut
        enabled: root.interfaceSizeAvailable
        onActivated: root.stepInterfaceSize(null)
    }

    Toast {
        id: sizeToast
        objectName: "sizeToast"
        theme: root.theme
        duration: 1500
        z: 5
        stackRank: 3
        x: Math.round((parent.width - width) / 2)
        y: parent.height - height - root.theme.frameInset - root.theme.toastBottomMargin - lift
    }

    Toast {
        id: sentToast
        objectName: "sentToast"
        theme: root.theme
        z: 5
        stackRank: 2
        x: Math.round((parent.width - width) / 2)
        y: parent.height - height - root.theme.frameInset - root.theme.toastBottomMargin - lift
    }

    Connections {
        target: root.core
        function onReadyChanged() {
            if (!root.core.ready) return
            // The core came up (maybe by itself, after a store problem).
            root.problem = ""
            root.retrying = false
            root.route()
            root.startPendingInbox()
            // Not applicable after the route (the wizard is the root): stale.
            root.pendingInbox = ""
            root.startPendingMailto()
            root.startPendingShare()
        }
        function onComposeReady(compose) { root.attachShared(compose) }
        function onComposeRefused(compose) { root.dropShare(compose) }
        function onAttached(compose) { shareIn.settle(compose) }
        function onAttachFailed(compose) { shareIn.settle(compose) }
        function onStoreProblem(text) { root.retrying = false; root.problem = text }
        function onStartFailed(text) { root.retrying = false; root.problem = text }
        // A trust prompt is the setup wizard's; it answers its own. Nothing
        // outside the wizard accepts a certificate.
    }
    // The last account was removed: back to the wizard.
    onAccountCountChanged: {
        if (core.ready && accountCount === 0) route()
        startPendingMailto()
        startPendingShare()
    }

    Connections {
        target: Qt.application
        function onStateChanged() { root.core.setActive(Qt.application.state === Qt.ApplicationActive) }
    }
    Component.onCompleted: { checkWide(); if (core.ready) route() }
}
