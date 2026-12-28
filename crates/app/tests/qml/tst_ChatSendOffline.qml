// env: HYPERBOX_DEMO_STATE=send-offline
import QtCore
import QtQuick
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. A mail from the box under a chat with no network: it waits in the
// Outbox, the pill says so, and Undo gives the text back to its chat; sent again, it leaves once the
// network is back, once and to the same person.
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
    readonly property var outbox: JSON.parse(Composer.outboxJson || "[]")
    readonly property string omar: "2/p/omar.farouk@example.org"
    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function shows(chat) { return !!shell?.chatActive && shell.chat.key === chat && box.chat.key === chat }
    function find(item, name) {
        for (const c of item?.children ?? []) {
            const found = !c.visible ? null : c.objectName === name ? c : find(c, name)
            if (found) return found
        }
        return null
    }
    // The pill does not cover the mail that waits at the end of the chat.
    function uncovered() {
        const mail = find(shell.chatPane.listView.headerItem, "chatSent")
        return !!mail && mail.mapToItem(null, 0, mail.height).y <= flow.toast.messageItem.mapToItem(null, 0, 0).y
    }
    function people() { return box.people.map(p => p.email).join() }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.shell?.chatList?.sections.people.total > 1, then: () => test.shell.openChat(test.omar) },
            { what: "a chat", until: () => test.shows(test.omar), then: () => {
                test.box.textArea.insert(0, "No network here")
                test.box.send()
            } },
            { what: "it waits", until: () => test.outbox.length === 1 && test.flow.toast.visible && test.flow.toast.message.startsWith("Queued") && test.uncovered(), then: () => {
                test.check(test.box.textArea.text === "", "the box is empty, got " + test.box.textArea.text)
                test.check(test.outbox[0].account === 2 && test.outbox[0].to.join() === "Omar Farouk", "for Omar, got " + JSON.stringify(test.outbox[0]))
                test.flow.toast.actionClicked()
            } },
            { what: "Undo", until: () => test.outbox.length === 0 && test.box.textArea.text !== "", then: () => {
                test.check(test.box.textArea.text === "No network here" && test.people() === "omar.farouk@example.org", "the text is back, got " + test.box.textArea.text)
                test.box.send()
            } },
            { what: "it waits again", until: () => test.outbox.length === 1 && test.box.textArea.text === "", then: () => MailService.retry() },
            { what: "it leaves with the network", until: () => test.outbox.length === 0 && test.flow.sends.records.every(r => r.phase === "sent"), then: () => {
                test.check(JSON.parse(Composer.outboxDoneJson).filter(o => o.how === "sent").length === 1, "once, got " + Composer.outboxDoneJson)
                test.check(test.box.textArea.text === "", "nothing comes back")
                look.setValue("mailView", undefined)
                composeFile.setValue("undoSend", undefined)
                test.flow.toast.close()
            } },
            { what: "closed", until: () => !test.flow.toast.visible },
        ]
    }
}
