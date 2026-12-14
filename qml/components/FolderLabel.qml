import QtQuick 2.15
import "../platform"

// A folder's name for people: the translated role name when the folder has
// a role, never its raw path ("INBOX", "[Gmail]/Sent Mail"); the server's
// name for a folder without one. A qualifier (the server path, set when two
// folders would otherwise look the same, #536) follows a role name in
// brackets and replaces a plain folder's name.
Text {
    textFormat: Text.PlainText
    id: root
    required property Theme theme
    property string role: ""
    property string folderName: ""
    property string qualifier: ""

    readonly property string roleName: {
        switch (role) {
        case "inbox": return qsTr("Inbox")
        case "sent": return qsTr("Sent")
        case "drafts": return qsTr("Drafts")
        case "trash": return qsTr("Trash")
        case "archive": return qsTr("Archive")
        case "junk": return qsTr("Junk")
        default: return ""
        }
    }

    text: {
        if (roleName === "")
            return qualifier !== "" ? qualifier : folderName
        // TRANSLATORS: a folder's role name, then its name on the server
        return qualifier !== "" ? qsTr("%1 (%2)").arg(roleName).arg(qualifier) : roleName
    }
    elide: Text.ElideRight
    color: theme.text
    font.family: theme.fontUi
    font.pixelSize: root.theme.fpx(16)
}
