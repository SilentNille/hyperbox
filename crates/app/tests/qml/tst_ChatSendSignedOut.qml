// env: HYPERBOX_DEMO_STATE=send-signin
import QtCore
import QtQuick
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. A mail from the box under a chat whose account is signed out: it
// waits in the Outbox for the sign-in, it goes from no other account, and Edit gives the text back to
// its chat.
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
    function people() { return box.people.map(p => p.email).join() }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.shell?.chatList?.sections.people.total > 1, then: () => test.shell.openChat(test.omar) },
            { what: "a chat", until: () => test.shows(test.omar), then: () => {
                test.box.textArea.insert(0, "Signed out")
                test.box.send()
            } },
            { what: "it waits for the sign-in", until: () => test.outbox.length === 1 && test.flow.toast.visible && test.flow.toast.error, then: () => {
                test.check(test.box.textArea.text === "", "the box is empty, got " + test.box.textArea.text)
                test.check(test.outbox[0].account === 2 && test.outbox[0].to.join() === "Omar Farouk", "for Omar, from the same account, got " + JSON.stringify(test.outbox[0]))
                test.flow.undo(test.outbox[0].id, test.flow, "outbox")
            } },
            { what: "Edit", until: () => test.outbox.length === 0 && test.box.textArea.text !== "", then: () => {
                test.check(test.box.textArea.text === "Signed out" && test.people() === "omar.farouk@example.org" && test.box.message.account === 2,
                           "the text is back, got " + test.box.textArea.text)
                test.check(JSON.parse(Composer.outboxDoneJson).every(o => o.how !== "sent"), "nothing left, got " + Composer.outboxDoneJson)
                look.setValue("mailView", undefined)
                composeFile.setValue("undoSend", undefined)
                test.flow.toast.close()
            } },
            { what: "closed", until: () => !test.flow.toast.visible },
        ]
    }
}
