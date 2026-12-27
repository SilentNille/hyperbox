// env: HYPERBOX_DEMO_STATE=send-reject
import QtCore
import QtQuick
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. A mail from the box under a chat that the server refuses: it waits
// in the Outbox, and Edit puts its text back in the box of its chat, with its people, from another
// chat too. No text is lost when that box has a new one.
Item {
    id: test
    readonly property bool busy: driver.busy
    property int timeout: 40000
    property var window: null
    Settings { id: look; location: AppInfo.settingsFile; category: "appearance" }
    Settings { id: composeFile; location: AppInfo.settingsFile; category: "compose" }
    Component { id: appWindow; Main { width: 1440; height: 900 } }
    Component.onCompleted: {
        look.setValue("mailView", "chat")
        look.sync()
        composeFile.setValue("undoSend", 0)
        composeFile.sync()
        window = appWindow.createObject(test)
    }
    readonly property var parts: window?.contentItem.children[0].children ?? []
    readonly property var shell: parts.find(c => c.item && c.item.compose)?.item ?? null
    readonly property var flow: shell?.compose ?? null
    readonly property var box: shell?.chatBox ?? null
    readonly property var failed: JSON.parse(Composer.outboxJson || "[]").filter(m => m.state === "failed")
    readonly property string pair: "1/p/karim.mansour@example.org,lina.haddad@example.com"
    readonly property string omar: "2/p/omar.farouk@example.org"
    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function shows(chat) { return !!shell?.chatActive && shell.chat.key === chat && box.chat.key === chat }
    function people() { return box.people.map(p => p.email).join() }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.shell?.chatList?.sections.groups.total > 1, then: () => test.shell.openChat(test.pair) },
            { what: "a group", until: () => test.shows(test.pair), then: () => {
                test.box.textArea.insert(0, "First line\nSecond line")
                test.box.send()
            } },
            { what: "the server refuses it", until: () => test.failed.length === 1 && test.flow.toast.visible && test.flow.toast.error, then: () => {
                test.check(test.box.textArea.text === "" && test.failed[0].subject === "First line", "it waits in the Outbox, got " + test.failed[0].subject)
                test.flow.toast.close()
                test.shell.openChat(test.omar)
            } },
            { what: "Edit from another chat", until: () => test.shows(test.omar), then: () => test.flow.undo(test.failed[0].id, test.flow, "outbox") },
            { what: "the text is back in its chat", until: () => test.shows(test.pair) && test.box.textArea.text !== "", then: () => {
                test.check(test.box.textArea.text === "First line\nSecond line" && test.box.subjectField.text === "", "as it was written, got " + test.box.textArea.text)
                test.check(test.people() === "karim.mansour@example.org,lina.haddad@example.com" && test.box.message.account === 1, "for the group, got " + test.people())
                test.check(test.flow.chats.states[test.omar] === undefined, "and in no other chat")
                test.box.send()
            } },
            { what: "refused again", until: () => test.failed.length === 1 && test.box.textArea.text === "", then: () => {
                test.box.textArea.insert(0, "A new one")
                test.flow.undo(test.failed[0].id, test.flow, "outbox")
            } },
            { what: "Edit over a new text", until: () => test.flow.sheet.opened, then: () => {
                test.check(test.flow.sheet.bodyEditor.getText(0, 10) === "First line", "the refused one is in the sheet")
                test.check(test.flow.sheetState.recipients.map(r => r.email).join() === "karim.mansour@example.org,lina.haddad@example.com", "for the group")
                test.check(test.box.textArea.text === "A new one", "the new one stays, got " + test.box.textArea.text)
                test.flow.sheet.discardClicked()
                test.flow.toast.close()
                look.setValue("mailView", undefined)
                composeFile.setValue("undoSend", undefined)
            } },
            { what: "at rest", until: () => !test.flow.sheet.visible, then: () => test.flow.toast.close() },
            { what: "closed", until: () => !test.flow.toast.visible },
        ]
    }
}
