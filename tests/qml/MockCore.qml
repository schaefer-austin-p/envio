import QtQuick 2.15

// A stand-in for EnvioCore with the same properties, signals and
// invokables (names, argument order and types, see qt/src/core_object.rs).
// Every invokable records `{ name, args }` in `calls`; the tests emit the
// signals themselves. The models are ListModels.
Item {
    id: root

    property bool ready: false
    property string theme: "carbon"
    property string darkMode: "system"
    property bool imagesAlways: false
    property string defaultAccount: ""
    // The addresses whose images always load.
    property var allowedSenders: []
    // envio_ui::OlderRow: 0 hidden, 1 ready, 2 loading, 3 done.
    property int olderRow: 0
    // The sync window in days; 0 is all mail.
    property int syncDays: 30
    // Whether a notification shows the sender and subject.
    property bool notifyShowText: false
    // The Fullscreen switch in Appearance.
    property bool fullscreen: false
    // The list pane width in gu (0 until the settings arrive).
    property int listPaneGu: 0
    // The desktop interface size in percent (0 until the settings arrive).
    property int interfaceSize: 0
    // The message the reader shows; 0 for none (`setOpenMessage` sets it).
    property real openMessage: 0
    // The keyboard-focus row (`stepFocus` moves it); 0 for none.
    property real focusMessage: 0
    // The shown list is a Drafts-role folder; the selection holds a local
    // draft (a pseudo-row). Both follow `Ui` in the real core.
    property bool listIsDrafts: false
    property bool selectionHasLocal: false
    // Whether a pull to refresh can do anything for the shown list (`Ui::can_refresh_shown`).
    property bool canRefresh: true
    // The account the shown list refreshes ("" for every one): the real
    // core's `Ui::refresh_scope_shown`.
    property string refreshScope: ""
    property real lastTicket: 0
    signal refreshed(real ticket)

    // What the page called, in order.
    property var calls: []
    property string note: "To find your mail servers, Envio asks the Thunderbird configuration database, your mail provider and the DNS records of your domain. Only the part of your address after the @ is sent."
    // The model roles are those of envio-ui's rows (crates/envio-ui/src/rows.rs).
    // Tests fill them; the page gets them as properties, as Main hands over
    // the RowsModels it attached.
    property ListModel accounts: ListModel {}
    property ListModel folders: ListModel {}
    property ListModel messages: ListModel {}
    property ListModel outbox: ListModel {}
    property ListModel suggestions: ListModel {}
    property ListModel searchResults: ListModel {}
    // The models handed to attachModel.
    property var models: []

    function record(name, args) { calls.push({ name: name, args: args }) }
    function called(name) { return calls.filter(function(c) { return c.name === name }) }
    function reset() { calls = [] }

    signal settingsEchoed()
    signal notice(string text)
    signal storeProblem(string text)
    signal workerRestarted(string text)
    signal detected(string email, string text, bool needsConfirm, string setupJson, string servers, string oauthProvider, string appHint, string appHelpUrl)
    signal setupProblem(string email, string text)
    signal setupRefused(string email, string title, string text, bool manualOk)
    signal mailOnMicrosoft(string email, string title, string text)
    signal oauthBrowser(string email, string url)
    signal oauthConfirm(string email, string signedInAs, string text)
    signal oauthMismatch(string email, string title, string text)
    signal oauthDone(string email, string outcome, string text)
    signal trustPrompt(string email, string service, string host, string title, string fingerprint, string hex, string text)
    signal accountAdded(string account, string email)
    signal confirmRemove(string account, string text)
    signal messageOpened(var view)
    signal messageUnavailable(real id, string text)
    signal attachmentSaved(string path)
    signal attachmentFailed(real id)
    signal listSwitched(real folder)
    signal inviteExported(real id, string path)
    signal inviteExportFailed(real id)
    signal undoOffer(real undo, string text, string scope)
    signal undoClosed(real undo)
    signal composeReady(real compose, var draft, string quoted, string note)
    signal draftSaved(real compose)
    signal draftStored(real compose, real atMs)
    signal composeRefused(real compose, string text)
    signal openInboxRequested(string account)
    signal queued(real compose, string text)
    signal attached(real compose, string path, string name, real size)
    signal attachFailed(real compose, string text)
    signal searchFailed(string text)
    signal searchDone()
    signal statusText(string account, string text)
    signal startFailed(string text)

    function start() { record("start", []) }
    function stop() { record("stop", []) }
    function setActive(active) { record("setActive", [active]) }
    function refresh(account) { record("refresh", [account]); lastTicket += 1; return lastTicket }
    function ispdbNote() { record("ispdbNote", []); return note }
    function detect(email) { record("detect", [email]) }
    function startOAuth(email, account, kind) { record("startOAuth", [email, account, kind]) }
    // The real one is envio_core::app_password_setup; the mock names the
    // account after the address and gives made-up hosts.
    // The real one is envio_core::app_password_help_url.
    function appPasswordHelpUrl(provider) {
        return { "icloud": "https://account.apple.com/account/manage",
                 "gmail": "https://myaccount.google.com/apppasswords",
                 "yahoo": "https://login.yahoo.com/account/security",
                 "aol": "https://login.aol.com/account/security" }[provider] || ""
    }
    function appPasswordSetup(provider, email) {
        record("appPasswordSetup", [provider, email])
        if (["icloud", "gmail", "yahoo"].indexOf(provider) < 0) return ""
        return JSON.stringify({ name: email.split("@")[0], email: email, username: email,
            imapHost: "imap." + provider + ".example", imapPort: 993, imapSecurity: "tls",
            smtpHost: "smtp." + provider + ".example", smtpPort: 465, smtpSecurity: "tls",
            source: "provider", needsConfirm: false })
    }
    function oauthRedirect(url) { record("oauthRedirect", [url]) }
    function openLink(link) { record("openLink", [link]) }
    function confirmOAuth(accept) { record("confirmOAuth", [accept]) }
    function cancelOAuth() { record("cancelOAuth", []) }
    function connect(setupJson, password, serversConfirmed) {
        record("connect", [setupJson, password, serversConfirmed])
    }
    function acceptSetupCertificate(service, hex) { record("acceptSetupCertificate", [service, hex]) }
    function acceptCertificate(account, service, hex) { record("acceptCertificate", [account, service, hex]) }
    function updatePassword(account, password) { record("updatePassword", [account, password]) }
    function switchAnyway(account) { record("switchAnyway", [account]) }
    function removeAccount(account, confirmed) { record("removeAccount", [account, confirmed]) }
    function setAccountLabel(account, label) { record("setAccountLabel", [account, label]) }
    function listFolders(account) { record("listFolders", [account]) }
    function drawerAccount(account) { record("drawerAccount", [account]) }
    // Like Rust's open_list: the open message goes with the old list, but
    // re-selecting the list already shown keeps it.
    property var shownList: null
    function openList(kind, id) {
        record("openList", [kind, id])
        const same = shownList !== null && shownList[0] === kind && shownList[1] === id
        shownList = [kind, id]
        if (!same) clearOpen()
    }
    function more() { record("more", []) }
    function loadOlder() { record("loadOlder", []) }
    function loadOlderNearEnd() { record("loadOlderNearEnd", []) }
    function setSyncWindow(days) { record("setSyncWindow", [days]) }
    function setNotify(account, on) { record("setNotify", [account, on]) }
    function setNotifyText(on) { record("setNotifyText", [on]) }
    function chooseFullscreen(on) { record("chooseFullscreen", [on]) }
    // The list pane's bounds and default in gu (the store's constants).
    property var paneLimits: [36, 70, 50]
    function listPaneMinGu() { return paneLimits[0] }
    function listPaneMaxGu() { return paneLimits[1] }
    function listPaneDefaultGu() { return paneLimits[2] }
    // The real core echoes the settings after every save; a test sets
    // `autoEcho` false to deliver the echo itself with `echoSettings`.
    property bool autoEcho: true
    function chooseInterfaceSize(percent) {
        record("chooseInterfaceSize", [percent])
        if (autoEcho) { interfaceSize = percent; settingsEchoed() }
    }
    function setListPane(gu) {
        record("setListPane", [gu])
        if (autoEcho) echoSettings(gu)
    }
    function echoSettings(gu) { listPaneGu = gu; settingsEchoed() }
    function select(id, on) { record("select", [id, on]) }
    function stepFocus(delta) {
        record("stepFocus", [delta])
        const n = messages.count
        if (n === 0) return
        let at = -1
        for (let i = 0; i < n; i++) if (messages.get(i).id === focusMessage) at = i
        const to = at < 0 ? 0 : Math.max(0, Math.min(n - 1, at + delta))
        focusMessage = messages.get(to).id
        for (let i = 0; i < n; i++) messages.setProperty(i, "kbdFocus", i === to)
    }
    function messageIndex(id) {
        for (let i = 0; i < messages.count; i++) if (messages.get(i).id === id) return i
        return -1
    }
    // The local draft behind a row (empty for a server message).
    function draftIdOf(id) {
        for (let i = 0; i < messages.count; i++) {
            const r = messages.get(i)
            if (r.id === id) return r.draftId === undefined ? "" : r.draftId
        }
        return ""
    }
    // The id Enter opens: the focused row, else the open message.
    function openFocused() { record("openFocused", []); return focusMessage !== 0 ? focusMessage : openMessage }
    function clearFocus() {
        focusMessage = 0
        for (let i = 0; i < messages.count; i++) messages.setProperty(i, "kbdFocus", false)
    }
    function clearOpen() {
        clearFocus()
        openMessage = 0
        for (let i = 0; i < messages.count; i++) messages.setProperty(i, "open", false)
    }
    function setOpenMessage(id) {
        record("setOpenMessage", [id])
        openMessage = id
        for (let i = 0; i < messages.count; i++) messages.setProperty(i, "open", messages.get(i).id === id)
    }
    function clearSelection() { record("clearSelection", []) }
    // False: the selected row is gone, nothing was acted on.
    property bool actRuns: true
    function act(action, folder) { record("act", [action, folder]); return actRuns }
    function actOn(ids, action, folder) { record("actOn", [ids, action, folder]); return actRuns }
    function answerInvite(id, answer, note) { record("answerInvite", [id, answer, note]) }
    function undo(id) { record("undo", [id]) }
    function open(id, loadImages, widthPx) { record("open", [id, loadImages, widthPx]) }
    function refit(id, widthPx) { record("refit", [id, widthPx]) }
    function reportImageSizes(id, sizesJson) { record("reportImageSizes", [id, sizesJson]) }
    function allowImagesFrom(address) { record("allowImagesFrom", [address]) }
    function disallowImagesFrom(address) { record("disallowImagesFrom", [address]) }
    function saveAttachment(id, index, dir) { record("saveAttachment", [id, index, dir]) }
    function exportInvite(id, dir) { record("exportInvite", [id, dir]) }
    function startCompose(kind, id, account, mailto) { record("startCompose", [kind, id, account, mailto]); return 1 }
    function draftChanged(compose, draftJson) { record("draftChanged", [compose, draftJson]) }
    function closeCompose(compose, discard) { record("closeCompose", [compose, discard]) }
    function send(compose, draftJson) { record("send", [compose, draftJson]) }
    function attach(compose, path) { record("attach", [compose, path]) }
    function listOutbox() { record("listOutbox", []) }
    function decideOutbox(item, decision) { record("decideOutbox", [item, decision]) }
    function editOutbox(item) { record("editOutbox", [item]); return 1 }
    function search(scope, query, server) { record("search", [scope, query, server]) }
    function autocomplete(query) { record("autocomplete", [query]) }
    function addContact(name, address) { record("addContact", [name, address]) }
    function saveSettings(theme, darkMode, imagesAlways, defaultAccount) {
        record("saveSettings", [theme, darkMode, imagesAlways, defaultAccount])
    }
    // The parts `linkView` answers per address; any other address is shown whole.
    property var linkViews: ({})
    function linkView(url) {
        record("linkView", [url])
        return linkViews[url] || { "beforeHost": "", "userinfo": "", "host": "", "unicodeHost": "", "unicodeNote": "",
                                   "afterHost": url, "warning": "", "openable": true }
    }
    function countText(kind, n) { return kind + " " + n }
    function dateBucket(unixSecs) { return "time" }
    function attachModel(model) { models.push(model) }
}
