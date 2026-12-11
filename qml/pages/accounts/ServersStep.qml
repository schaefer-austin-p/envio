import QtQuick 2.15
import "../../platform"
import "../../components"
import "../../bindle/Platform" as Platform

// Manual setup: typed IMAP and SMTP servers. `setupJson(email)` is the
// setup record `connect` takes (same keys as `detected` carries), with no
// source and nothing to confirm: the user typed these hosts.
Item {
    id: root
    required property Theme theme
    property string email: ""
    property string error: ""
    property bool busy: false
    property alias password: passwordField.text
    readonly property bool valid: imapHost.text.trim() !== "" && smtpHost.text.trim() !== ""
        && portOk(imapPort.text) && portOk(smtpPort.text)
        && username.text.trim() !== "" && passwordField.text !== ""
    signal continued()

    function portOk(text) {
        const n = Number(text)
        return text !== "" && Number.isInteger(n) && n >= 1 && n <= 65535
    }
    // The fields from a setup record (the keys `detected` carries);
    // null puts the defaults back.
    function prefill(setup) {
        const s = setup || ({})
        username.text = s.username !== undefined ? s.username : root.email
        imapHost.text = s.imapHost !== undefined ? s.imapHost : ""
        imapPort.text = s.imapPort !== undefined ? String(s.imapPort) : "993"
        imapStarttls.checked = s.imapSecurity === "starttls"
        smtpHost.text = s.smtpHost !== undefined ? s.smtpHost : ""
        smtpPort.text = s.smtpPort !== undefined ? String(s.smtpPort) : "587"
        // Last: the port's change handler sets the toggle from the port.
        smtpStarttls.checked = setup ? s.smtpSecurity === "starttls" : true
    }
    function setupJson() {
        return JSON.stringify({
            name: root.email,
            email: root.email,
            username: username.text.trim(),
            imapHost: imapHost.text.trim(),
            imapPort: Number(imapPort.text),
            imapSecurity: imapStarttls.checked ? "starttls" : "tls",
            smtpHost: smtpHost.text.trim(),
            smtpPort: Number(smtpPort.text),
            smtpSecurity: smtpStarttls.checked ? "starttls" : "tls",
            source: null,
            needsConfirm: false
        })
    }

    Platform.KeyboardAvoider { objectName: "keyboardAvoider"; flickable: flick }

    Flickable {
        id: flick
        objectName: "stepFlick"
        anchors { top: parent.top; bottom: footer.top; left: parent.left; right: parent.right }
        contentHeight: col.height + root.theme.gu(4)
        clip: true

        Column {
            id: col
            x: root.theme.gu(2.5)
            y: root.theme.gu(2)
            width: root.width - root.theme.gu(5)
            spacing: theme.gu(2)

            Field { id: imapHost; objectName: "imapHost"; width: parent.width; theme: root.theme
                label: qsTr("IMAP server"); inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase }
            Field { id: imapPort; objectName: "imapPort"; width: parent.width; theme: root.theme
                label: qsTr("IMAP port"); text: "993"; inputMethodHints: Qt.ImhDigitsOnly }
            Row {
                width: parent.width
                spacing: root.theme.gu(1)
                Text {
                    textFormat: Text.PlainText
                    width: parent.width - imapStarttls.width - root.theme.gu(1)
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Upgrade with STARTTLS (otherwise TLS from the start)")
                    wrapMode: Text.WordWrap
                    color: root.theme.text
                    font.family: root.theme.fontUi
                    font.pixelSize: root.theme.fpx(14)
                }
                Toggle { id: imapStarttls; objectName: "imapStarttls"; theme: root.theme; text: qsTr("IMAP STARTTLS") }
            }
            Field { id: smtpHost; objectName: "smtpHost"; width: parent.width; theme: root.theme
                label: qsTr("SMTP server"); inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase }
            Field { id: smtpPort; objectName: "smtpPort"; width: parent.width; theme: root.theme
                label: qsTr("SMTP port"); text: "587"; inputMethodHints: Qt.ImhDigitsOnly
                // Port 465 is TLS from the start; any other starts with STARTTLS.
                // The switch can still be turned either way afterwards.
                onTextChanged: if (smtpStarttls) smtpStarttls.checked = text !== "465" }
            Row {
                width: parent.width
                spacing: root.theme.gu(1)
                Text {
                    textFormat: Text.PlainText
                    width: parent.width - smtpStarttls.width - root.theme.gu(1)
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Upgrade with STARTTLS (otherwise TLS from the start)")
                    wrapMode: Text.WordWrap
                    color: root.theme.text
                    font.family: root.theme.fontUi
                    font.pixelSize: root.theme.fpx(14)
                }
                Toggle { id: smtpStarttls; objectName: "smtpStarttls"; theme: root.theme; checked: true; text: qsTr("SMTP STARTTLS") }
            }
            Field { id: username; objectName: "username"; width: parent.width; theme: root.theme
                label: qsTr("User name"); text: root.email; inputMethodHints: Qt.ImhNoAutoUppercase }
            Field { id: passwordField; objectName: "serversPassword"; width: parent.width; theme: root.theme
                label: qsTr("Password"); password: true }
            Text {
                textFormat: Text.PlainText
                objectName: "stepError"
                width: parent.width
                visible: root.error !== ""
                text: root.error
                wrapMode: Text.WordWrap
                color: root.theme.accent
                font.family: root.theme.fontUi
                font.pixelSize: root.theme.fpx(14)
            }
        }
    }

    PageFooter {
        id: footer
        theme: root.theme
        busy: root.busy
        busyText: qsTr("Connecting…")
    AppButton {
        objectName: "connectButton"
        width: parent.width
        theme: root.theme
        primary: true
        text: qsTr("Connect")
        enabled: !root.busy && root.valid
        onClicked: root.continued()
    }
    }
}
