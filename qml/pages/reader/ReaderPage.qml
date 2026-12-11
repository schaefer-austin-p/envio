import QtQuick 2.15
import QtQuick.Controls 2.15
import "../../platform"
import "../../components"
import "../inbox"
import "../../bindle/Platform" as Platform
import "../../components/richText.js" as RichText

// Reading one message (boards 2, 3, 4): header, the body as rich text with
// remote images blocked until the user allows them, attachments, and the
// actions. It asks the core to `open` the message when it is created and
// shows what `messageOpened` brings. A link only ever opens from the link
// sheet, after the user has seen its real address.
Item {
    id: root
    objectName: "readerPage"
    required property Theme theme
    required property var core
    required property var accounts
    required property var folders
    property real messageId: -1
    // In the right pane of the wide layout: Close in place of Back, a capped text measure.
    property bool wide: false
    // The window-level item the toasts sit on in the wide layout (the board:
    // centred at the bottom of the whole window, not of a pane); null on the
    // phone, where they sit above the footer.
    property Item toastHost: null

    // Set by messageOpened; null until then.
    property var view: null
    property string unavailable: ""
    property string accountName: ""
    // "open", "save" or "share" while an attachment is being saved.
    property string pendingMode: ""
    // Add to calendar was tapped; the invite's file comes as inviteExported,
    // apart from attachment saves, so neither takes the other's file.
    property bool calendarPending: false
    property int undoId: -1
    property bool started: false
    readonly property var noView: ({ from: "", to: [], cc: [], subject: "", date: 0, account: "" })
    // The platform's way to open a link and to export a file; the tests
    // replace them (neither can be observed there). Without the hub (the
    // desktop) Open goes through openUrl and Save through chooseFolder.
    property var openUrl: function(url) { outbound.open(url) }
    // Links out only: the app's incoming links are AppShell's.
    Platform.Uri { id: outbound; sourceFile: "" }
    // Whether Content Hub can take a file here; a test sets it.
    property bool hubAvailable: content.hubAvailable
    property var exportFile: function(path, mode) { content.exportFile(path, mode) }
    // Where there is no hub (the desktop), Save asks for a folder first;
    // `content` answers with folderChosen or folderCancelled. A test
    // replaces it and calls desktopSaveTo() itself.
    property var chooseFolder: function() { return content.chooseFolder(qsTr("Save attachment to")) }
    // The attachment ({ id, index }) waiting for its folder; null if none.
    property var desktopSave: null
    // The folder of the last desktop save, for the toast's Show folder.
    property string savedFolder: ""

    // The body is laid out once, after the push transition ends (a page
    // that is not in a StackView, as in the tests, is settled at once): a
    // rich-text relayout costs hundreds of ms on a big message.
    readonly property bool settled: StackView.view === null || StackView.status === StackView.Active
    // Once settled it stays so: a page pushed over the reader (reply,
    // forward) makes the status Inactive, and the body must not go away
    // and lay out again on Back.
    property bool everSettled: false
    onSettledChanged: if (settled) everSettled = true
    readonly property bool ready: view !== null && everSettled
    // What the body shows (a rich TextEdit's own `text` is Qt's re-serialised
    // HTML, so this is the value to read; an image redraw adds only an empty
    // comment).
    // Mail that sets its own colours (the core says so) sits on a light
    // paper card in both themes; nothing here reads the HTML.
    readonly property bool paper: view !== null && view.ownColours === true
    // Paper mail is the sender's own design: no injected line height (#173).
    readonly property string bodyHtml: ready ? RichText.withLinkColor(view.html, String(paper ? theme.paperLink : theme.link), paper ? 1.0 : theme.bodyLineHeight) : ""

    // Qt 5's rich TextEdit reserves a remote image's space but never draws
    // it once it arrives (#163). Hidden Images load the same URLs into Qt's
    // pixmap cache; each time some are in, the body is set again (a
    // different string, so the TextEdit lays out) and draws them from there.
    property int imageRedraws: 0
    // True from a long press until the next press: with a mouse, TapHandler
    // still reports `tapped` when a long press is released.
    property bool holdActive: false
    readonly property var remoteImages: view !== null && view.remoteImages !== undefined ? view.remoteImages : []
    // A redraw due for the last message must not lay out the next one.
    onViewChanged: {
        imageRedraw.stop()
        if (view === null) {
            // Reset, or the message is gone: no refit is waited for.
            refitting = false
            refitGuard.stop()
            scrollHeld = false
        } else if (refitting) {
            // Only the answer to the last refit ends it; a render at an older
            // width (an image-size report) does not.
            if (view.bodyWidth === loadedWidth) { refitting = false; refitGuard.stop(); restoreScroll() }
        } else if (started && loadedWidth >= 0 && bodyWidth !== loadedWidth) {
            // The width moved while the message was still opening.
            refitTimer.restart()
        }
    }

    // The body's width in pixels, which the core scales images to.
    readonly property int bodyWidth: Math.max(0, Math.round(wide ? Math.min(width - theme.gu(13), theme.gu(77)) : width - theme.gu(7)))

    // Where the body is scrolled to, 0..1 of (contentHeight - height). The
    // text lays out again at another width, so a pixel offset would land
    // elsewhere; the shell calls holdScroll() before it moves this page to
    // another parent and restoreScroll() after.
    property real scrollFraction: 0
    property bool scrollHeld: false
    property bool restoring: false
    function holdScroll() { scrollHeld = true }
    function restoreScroll() {
        scrollHeld = true
        restoring = true
        restoreTimer.restart()
        Qt.callLater(applyScroll)
    }
    function applyScroll() {
        const room = Math.max(0, flick.contentHeight - flick.height)
        flick.contentY = scrollFraction * room
    }
    // Layout after a width change lands in steps; each one re-applies the
    // fraction until the page has been still for a moment.
    Timer {
        id: restoreTimer
        interval: 300
        onTriggered: { root.restoring = false; root.scrollHeld = false }
    }

    // Leaving the page: Back, or a message that is no longer in this list.
    signal backRequested()
    // The compose id `startCompose` returned; the compose page follows it.
    signal composeOpened(var compose)

    // The body width the core last rendered (or was asked to render) for.
    property int loadedWidth: -1
    function load(images) {
        unavailable = ""
        loadedWidth = bodyWidth
        core.open(messageId, images, bodyWidth)
    }
    // The body width changes after open (window resize, a breakpoint, the
    // folder column, a grid unit change): the core fits images and fonts to
    // the width it is given, so it renders again once the width has stopped
    // moving (#192). The scroll fraction is held until the new body is in.
    property bool refitting: false
    function refit() {
        loadedWidth = bodyWidth
        core.refit(messageId, bodyWidth)
    }
    Timer {
        id: refitTimer
        interval: 250
        onTriggered: {
            if (!root.started || root.view === null) return
            if (root.bodyWidth === root.loadedWidth) {
                root.restoreScroll()
                return
            }
            root.refitting = true
            root.holdScroll()
            root.refit()
            refitGuard.restart()
        }
    }
    // The core answers a refit at once, but ignores one for a message it no
    // longer shows: the hold must not outlast that.
    Timer {
        id: refitGuard
        interval: 10000
        onTriggered: { root.refitting = false; root.scrollHeld = false }
    }
    function start() {
        if (started || messageId < 0 || width <= 0) return
        started = true
        load(false)
    }
    onWidthChanged: start()
    onBodyWidthChanged: {
        if (!started || view === null) return
        // The text lays out again at once; the scroll fraction must not
        // follow that, so it is held until the refit is settled.
        holdScroll()
        refitTimer.restart()
    }
    onMessageIdChanged: {
        started = false; view = null
        sizeReport.stop(); pendingSizes = ({}); reportedSizes = ({})
        refitTimer.stop(); refitGuard.stop(); refitting = false; scrollHeld = false
        // The pane reuses this page for the next message: nothing of the
        // last one stays (scroll, a queued action, a sheet).
        flick.contentY = 0
        scrollFraction = 0
        pendingMode = ""
        calendarPending = false
        undoId = -1
        more.close(); moveSheet.close(); linkSheet.close(); attachmentSheet.close()
        start()
    }
    Component.onCompleted: { if (settled) everSettled = true; start() }

    // Archive and Delete leave the page (the inbox offers the Undo); the
    // other actions go to the core for this message alone; the selection is
    // not touched. When sync has pruned the row the action does not run: the
    // page asks again, and the core answers with its unavailable notice if
    // the message is gone.
    function act(action, leave) {
        if (!core.actOn([messageId], action, 0)) {
            load(false)
            return
        }
        if (leave) backRequested()
    }
    // A Drafts-role message (the core says so): Edit replaces Reply and
    // Forward, and Archive and Move are gone.
    readonly property bool isDraft: view !== null && view.isDraft === true
    function compose(kind) {
        const id = core.startCompose(kind, messageId, view.account, "")
        if (id > 0) composeOpened(id)
    }
    // A forward carries the message's attachments; the compose page shows
    // them as chips the user can remove.
    // A long press on the body at (x, y) in its own coordinates: the word
    // under the finger is selected and the Copy menu opens beside it.
    function holdBody(x, y) {
        body.cursorPosition = body.positionAt(x, y)
        body.selectWord()
        if (body.selectedText !== "")
            showBodyMenu()
    }
    // Opens Copy / Select all clear of the selection handles, not at the
    // finger (which is on the handles' side of the selection).
    function showBodyMenu() {
        const at = bodyHandles.menuSpot(bodyMenu.implicitWidth, bodyMenu.openHeight, flick)
        bodyMenu.popup(body, at.x, at.y)
    }
    // Clears the selection, its handles and the menu.
    function dismissSelection() {
        bodyMenu.close()
        body.deselect()
    }
    // A tap on the body at (x, y) in its own coordinates: on a link it opens
    // the link sheet, anywhere it clears the selection. Links are found here,
    // not through TextEdit.linkActivated: the TapHandler takes a touch tap's
    // release, so on a touchscreen linkActivated never fires.
    function tapBody(x, y) {
        if (holdActive) return
        const link = body.linkAt(x, y)
        if (link !== "") linkTapped(link)
        else dismissSelection()
    }
    function linkTapped(link) {
        dismissSelection()
        linkSheet.show(link)
    }
    function forward() { compose("forward") }
    function save(mode) {
        if (mode === "save" && !hubAvailable) {
            desktopSave = { id: messageId, index: attachmentSheet.attachment.index }
            if (chooseFolder() === false) desktopSave = null
            return
        }
        pendingMode = mode
        core.saveAttachment(messageId, attachmentSheet.attachment.index, content.attachmentsDir)
    }
    // The desktop's folder dialog chose `dir`: the waiting attachment is
    // written there (the save that asked, even if the page moved on).
    function desktopSaveTo(dir) {
        if (desktopSave === null) return
        const want = desktopSave
        desktopSave = null
        pendingMode = "saved"
        core.saveAttachment(want.id, want.index, dir)
    }
    function fileUrl(path) {
        return "file://" + path.split("/").map(encodeURIComponent).join("/")
    }

    // The account's name for the header, from the accounts model.
    Repeater {
        model: root.accounts
        delegate: Item {
            id: account
            required property var model
            visible: false
            Binding {
                target: root
                property: "accountName"
                value: account.model.display
                when: root.view !== null && account.model.key === root.view.account
            }
        }
    }

    Repeater {
        model: root.remoteImages
        delegate: Image {
            required property string modelData
            objectName: "preloadedImage"
            visible: false
            source: modelData
            onStatusChanged: {
                if (status !== Image.Ready) return
                root.noteImageSize(modelData, implicitWidth, implicitHeight)
                imageRedraw.restart()
            }
        }
    }
    // Qt's rich text has no max-width: an image with no width draws at its
    // natural size. The core caps one wider than the body once it knows the
    // size (#170), so each loaded image's size goes to it once, in batches.
    property var pendingSizes: ({})
    property var reportedSizes: ({})
    function noteImageSize(url, w, h) {
        if (w <= 0 || h <= 0 || reportedSizes[url] !== undefined) return
        pendingSizes[url] = [Math.round(w), Math.round(h)]
        sizeReport.restart()
    }
    // The core takes at most this many sizes from one report.
    readonly property int sizesPerReport: 256
    function reportSizes() {
        const sizes = pendingSizes
        pendingSizes = ({})
        const urls = Object.keys(sizes)
        for (let i = 0; i < urls.length; i += sizesPerReport) {
            const batch = {}
            for (const url of urls.slice(i, i + sizesPerReport)) {
                batch[url] = sizes[url]
                reportedSizes[url] = true
            }
            core.reportImageSizes(messageId, JSON.stringify(batch))
        }
    }
    // Not stopped by a new view: the core shows the message again with the
    // sizes it has, and sizes still pending must reach it too.
    Timer {
        id: sizeReport
        interval: 300
        onTriggered: root.reportSizes()
    }
    // Several images arriving close together cost one layout.
    Timer {
        id: imageRedraw
        interval: 300
        onTriggered: root.imageRedraws += 1
    }

    TopBar {
        id: bar
        theme: root.theme
        width: parent.width
        showBack: true
        backIcon: root.wide ? "close" : "back"
        backLabel: root.wide ? qsTr("Close") : qsTr("Back")
        onBackClicked: root.backRequested()
        IconButton {
            objectName: "act-archive"
            visible: !root.isDraft
            theme: root.theme
            iconName: "archive"
            text: qsTr("Archive")
            enabled: root.view !== null
            onClicked: root.act("archive", true)
        }
        IconButton {
            objectName: "act-delete"
            theme: root.theme
            iconName: "trash"
            text: qsTr("Delete")
            enabled: root.view !== null
            onClicked: root.act("delete", true)
        }
        IconButton {
            objectName: "act-more"
            theme: root.theme
            iconName: "more"
            text: qsTr("More actions")
            enabled: root.view !== null
            onClicked: more.open()
        }
    }

    ImagesBanner {
        id: banner
        anchors.top: bar.bottom
        width: parent.width
        theme: root.theme
        objectName: "imagesBanner"
        visible: root.view !== null && root.view.blockedImages > 0
        height: visible ? implicitHeight : 0
        senderVerified: root.view !== null && root.view.senderVerified === true
        senderCheckable: root.view !== null && root.view.senderCheckable === true
        onLoadRequested: root.load(true)
        onAlwaysRequested: {
            root.core.allowImagesFrom(root.view.fromAddress)
            // This message only, as "Load images" does: it may not be
            // verified yet. Later mail goes through the core's check.
            root.load(true)
        }
    }

    Flickable {
        id: flick
        objectName: "readerFlick"
        anchors { top: banner.bottom; bottom: footer.top; left: parent.left; right: parent.right }
        visible: root.ready
        clip: true
        contentHeight: page.height + root.theme.gu(3)
        boundsBehavior: Flickable.StopAtBounds
        onContentYChanged: {
            if (root.scrollHeld) return
            const room = contentHeight - height
            root.scrollFraction = room > 0 ? Math.max(0, Math.min(1, contentY / room)) : 0
        }
        onContentHeightChanged: if (root.restoring) root.applyScroll()

        Column {
            id: page
            // Wide: left-aligned, 5 gu in from the pane edge (board frame 2).
            width: root.wide ? Math.min(flick.width - root.theme.gu(10), root.theme.gu(80)) : flick.width - root.theme.gu(4)
            x: root.wide ? root.theme.gu(5) : root.theme.gu(2)
            topPadding: root.theme.gu(1.5)
            spacing: root.theme.gu(2)

            HeaderBlock {
                width: parent.width
                theme: root.theme
                view: root.view !== null ? root.view : root.noView
                accountName: root.accountName
            }
            InviteCard {
                objectName: "inviteCard"
                width: parent.width
                theme: root.theme
                core: root.core
                view: root.view
                attachmentsDir: content.attachmentsDir
                hubAvailable: root.hubAvailable
                onCalendarRequested: root.calendarPending = true
            }
            // Above the body, so a long reply chain never pushes them out
            // of sight: they are on screen when the message opens.
            AttachmentList {
                width: parent.width
                theme: root.theme
                files: root.view !== null ? root.view.attachments : []
                onFileClicked: attachmentSheet.showFor(file)
            }
            Rectangle {
                objectName: "bodyCard"
                // Above the attachment rows: the start handle can reach above the card.
                z: 1
                width: parent.width
                height: body.height + root.theme.gu(3)
                radius: root.theme.cardRadius
                color: root.paper ? root.theme.paper : root.theme.surface
                // A read-only TextEdit: Qt 5 lays rich text out about 6x
                // faster there than in a Text. No cursor, focus or editing.
                TextEdit {
                    id: body
                    objectName: "bodyText"
                    x: root.theme.gu(1.5)
                    y: root.theme.gu(1.5)
                    width: parent.width - root.theme.gu(3)
                    readOnly: true
                    // Selection is by long press (the TapHandler below), never
                    // by drag: a drag on the body scrolls the page.
                    activeFocusOnPress: false
                    selectByMouse: false
                    cursorVisible: false
                    persistentSelection: true
                    // The core's HTML has no remote image unless the user
                    // allowed it; a link is only ever shown, never followed.
                    // An empty comment after an image redraw: same layout,
                    // but a new string, so the TextEdit takes the images
                    // from the cache.
                    text: root.bodyHtml + (root.imageRedraws % 2 === 1 ? "<!---->" : "")
                    textFormat: TextEdit.RichText
                    wrapMode: TextEdit.Wrap
                    color: root.paper ? root.theme.paperText : root.theme.text
                    font.family: root.theme.fontBody
                    font.pixelSize: root.theme.bodySize
                    // The text was reset (an image redraw or a new message):
                    // the selection is gone, so the menu's Copy would be stale.
                    onTextChanged: bodyMenu.close()
                    // A tap opens the link under the finger (or clears the
                    // selection); a long press selects the word under the
                    // finger and opens Copy / Select all, and opens no link
                    // (a mouse release after it is still reported as a tap,
                    // hence holdActive). A flick is neither.
                    TapHandler {
                        objectName: "bodyHold"
                        longPressThreshold: 0.5
                        onPressedChanged: if (pressed) root.holdActive = false
                        onTapped: root.tapBody(point.position.x, point.position.y)
                        onLongPressed: {
                            root.holdActive = true
                            root.holdBody(point.position.x, point.position.y)
                        }
                    }
                    EditMenu {
                        id: bodyMenu
                        objectName: "bodyMenu"
                        theme: root.theme
                        field: body
                        copyOnly: true
                    }
                }
                SelectionHandles {
                    id: bodyHandles
                    objectName: "bodyHandles"
                    theme: root.theme
                    edit: body
                    flick: flick
                    // The menu would sit on the old selection while a handle
                    // moves; it comes back beside the new one.
                    onDragStarted: bodyMenu.close()
                    onDragFinished: root.showBodyMenu()
                }
            }
        }
    }

    BusyLine {
        objectName: "loadingText"
        theme: root.theme
        anchors.centerIn: parent
        width: Math.min(implicitWidth, parent.width)
        running: !root.ready && root.unavailable === ""
        text: qsTr("Loading…")
    }
    Column {
        anchors.centerIn: parent
        width: parent.width - root.theme.gu(6)
        visible: root.unavailable !== ""
        spacing: root.theme.gu(2)
        Text {
            textFormat: Text.PlainText
            objectName: "unavailableText"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.unavailable
            wrapMode: Text.WordWrap
            color: root.theme.text
            font.family: root.theme.fontUi
            font.pixelSize: root.theme.fpx(16)
        }
        AppButton {
            objectName: "retry"
            anchors.horizontalCenter: parent.horizontalCenter
            theme: root.theme
            text: qsTr("Try again")
            onClicked: root.load(false)
        }
    }

    ReplyBar {
        id: footer
        objectName: "readerFooter"
        theme: root.theme
        visible: root.view !== null
        wide: root.wide
        isDraft: root.isDraft
        onEditRequested: root.compose("edit")
        onReplyRequested: root.compose("reply")
        onForwardRequested: root.forward()
    }

    Toast {
        id: undoToast
        objectName: "undoToast"
        theme: root.theme
        parent: root.toastHost !== null ? root.toastHost : root
        stackRank: 0
        z: 5
        x: Math.round((parent.width - width) / 2)
        y: root.toastHost !== null ? parent.height - height - root.theme.frameInset - root.theme.toastBottomMargin - undoToast.lift
                                   : footer.y - height - root.theme.toastBottomMargin
        onActionTriggered: root.core.undo(root.undoId)
    }
    // A desktop Save is done: where the file went, and its folder a tap away.
    Toast {
        id: savedToast
        objectName: "savedToast"
        theme: root.theme
        parent: root.toastHost !== null ? root.toastHost : root
        stackRank: 1
        z: 5
        x: Math.round((parent.width - width) / 2)
        y: root.toastHost !== null ? parent.height - height - root.theme.frameInset - root.theme.toastBottomMargin - savedToast.lift
                                   : footer.y - height - root.theme.toastBottomMargin - savedToast.lift
        onActionTriggered: root.openUrl(root.fileUrl(root.savedFolder))
    }

    ReaderMore {
        id: more
        theme: root.theme
        isDraft: root.isDraft
        onReplyAllRequested: root.compose("replyall")
        onMoveRequested: {
            moveSheet.openFor(root.view.account)
        }
        onFlagRequested: root.act(flagged ? "flag" : "unflag", false)
        onContactRequested: root.core.addContact(root.view.from, root.view.fromAddress)
    }
    MoveSheet {
        id: moveSheet
        theme: root.theme
        core: root.core
        folders: root.folders
        // The sheet moves this message itself, not the selection.
        targets: [root.messageId]
        onChosen: root.backRequested()
    }
    LinkSheet {
        id: linkSheet
        theme: root.theme
        core: root.core
        onOpenRequested: root.openUrl(url)
    }
    AttachmentsSheet {
        id: attachmentSheet
        theme: root.theme
        hubAvailable: root.hubAvailable
        onChosen: root.save(mode)
    }
    Content {
        id: content
        objectName: "content"
        anchors.fill: parent
        theme: root.theme
        onFolderChosen: root.desktopSaveTo(path)
        onFolderCancelled: root.desktopSave = null
    }

    Connections {
        target: root.core
        // A failed save says so with attachmentFailed (and a notice): forget
        // the pending export, or the next save would be exported in its
        // mode. Other notices are not the save's business.
        function onAttachmentFailed(id) {
            // A late failure from an earlier page's save is not ours.
            if (id === root.messageId) root.pendingMode = ""
        }
        // Only the reader's own offers (an invite answer); the inbox shows the rest.
        function onUndoOffer(undo, text, scope) {
            if (scope !== "reader") return
            root.undoId = undo
            undoToast.show(text, qsTr("Undo"))
        }
        function onUndoClosed(undo) { if (undo === root.undoId) undoToast.hide() }
        function onMessageOpened(view) {
            if (view.id !== root.messageId) return
            root.unavailable = ""
            root.view = view
        }
        function onMessageUnavailable(id, text) {
            if (id !== root.messageId) return
            root.view = null
            root.unavailable = text
        }
        function onInviteExported(id, path) {
            if (id !== root.messageId || !root.calendarPending) return
            root.calendarPending = false
            root.exportFile(path, "calendar")
        }
        function onInviteExportFailed(id) {
            if (id === root.messageId) root.calendarPending = false
        }
        function onAttachmentSaved(path) {
            if (root.pendingMode === "") return
            const mode = root.pendingMode
            root.pendingMode = ""
            if (mode === "saved") {
                // The name only: a whole path elides in the pill, and the
                // name may have gained a number. Show folder gives the rest.
                const cut = path.lastIndexOf("/")
                root.savedFolder = path.substring(0, cut)
                savedToast.show(qsTr("Saved as %1").arg(path.substring(cut + 1)), qsTr("Show folder"))
            } else if (mode === "open" && !root.hubAvailable) {
                // The desktop opens the file in its usual app.
                root.openUrl(root.fileUrl(path))
            } else {
                root.exportFile(path, mode)
            }
        }
    }
}
