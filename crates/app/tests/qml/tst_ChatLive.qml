// env: HYPERBOX_DEMO_STATE=send-copy-late
import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. What happens to mail while its chat shows (docs/adr/0031), on the
// real window: a mail from the box shows at once, Undo takes it out, it leaves once, and the
// server's copy takes its place in the same turn, never beside it; a delete and its Undo, also from
// another chat and with the only thread of a chat; Mark all as read.
Item {
    id: test
    readonly property bool busy: driver.busy
    property int timeout: 60000
    property var window: null
    Settings { id: look; location: AppInfo.settingsFile; category: "appearance" }
    Settings { id: composeFile; location: AppInfo.settingsFile; category: "compose" }
    Component { id: appWindow; Main { width: 1440; height: 900 } }
    Component.onCompleted: {
        look.setValue("mailView", "chat")
        // Not when the chat opens: tst_ChatRead.
        look.setValue("chatRead", "message")
        look.sync()
        undoTime(30)
        window = appWindow.createObject(test)
    }
    TestEvent { id: input }
    function undoTime(seconds) {
        composeFile.setValue("undoSend", seconds)
        composeFile.sync()
    }

    readonly property var parts: window?.contentItem.children[0].children ?? []
    readonly property var shell: parts.find(c => c.item && c.item.compose)?.item ?? null
    readonly property var flow: shell?.compose ?? null
    readonly property var pane: shell?.chatPane ?? null
    readonly property var box: shell?.chatBox ?? null
    readonly property var outbox: JSON.parse(Composer.outboxJson || "[]")
    readonly property string lina: "1/p/lina.haddad@example.com"
    readonly property string omar: "2/p/omar.farouk@example.org"
    readonly property string words: "Shown only once"
    property real thread: -1
    property int threads: 0

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function shows(chat) { return !!shell?.chatActive && shell.chat.key === chat && shell.chatRowsIn && shell.threads.rowCount() > 0 }
    function find(item, match) {
        for (const c of item?.children ?? []) {
            if (!c.visible) continue
            const found = match(c) ? c : find(c, match)
            if (found) return found
        }
        return null
    }
    function sentMail() { return find(pane.listView.headerItem, c => c.objectName === "chatSent") }
    function sentState() { return find(sentMail(), c => c.objectName === "chatSentState")?.text ?? "" }
    function copies() {
        let n = 0
        for (let row = 0; row < shell.threads.rowCount(); ++row)
            if (shell.threads.data(shell.threads.index(row, 0), 0x0100 + 2) === words) n++
        return n
    }
    function send() {
        box.textArea.insert(0, words)
        box.send()
    }
    // From the last Send on, every turn has the mail once.
    property bool watching: false
    property int turns: 0
    property int wrong: 0
    function look1() {
        if (!watching) return
        turns++
        if (copies() + pane.shownSends.filter(m => m.subject === words).length !== 1) wrong++
    }
    Timer { interval: 1; repeat: true; running: test.watching; onTriggered: test.look1() }
    Connections {
        target: test.shell?.threads ?? null
        function onLoaded() { test.look1() }
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.shell?.chatList?.sections.people.total > 1, then: () => test.shell.openChat(test.lina) },
            { what: "a chat", until: () => test.shows(test.lina), then: () => {
                test.threads = test.shell.threads.rowCount()
                test.send()
            } },
            { what: "the mail shows at once", until: () => test.sentState() === "Sending soon", then: () => {
                test.check(test.box.textArea.text === "" && test.outbox.length === 1, "the box let it go")
                test.check(test.pane.listView.above < 1, "the end shows, " + test.pane.listView.above + " px under")
                test.flow.undo(test.flow.sends.records[0].outbox)
            } },
            { what: "Undo takes it out", until: () => test.outbox.length === 0 && test.box.textArea.text === test.words, then: () => {
                test.check(test.sentMail() === null && test.copies() === 0, "it is in the box only")
                test.undoTime(0)
                test.pane.listView.contentY -= 400
                test.box.send()
            } },
            { what: "it left", until: () => test.sentState() === "Sent", then: () => {
                test.check(test.box.textArea.text === "" && test.copies() === 0, "the copy is not here yet")
                test.check(test.pane.listView.above < 1, "the messages went to the end")
                test.watching = true
                // Another chat does not show it.
                test.shell.openChat(test.omar)
                test.watching = false
            } },
            { what: "another chat", until: () => test.shows(test.omar), then: () => {
                test.check(test.sentMail() === null, "not in another chat")
                test.shell.openChat(test.lina)
            } },
            { what: "back", until: () => test.shows(test.lina) && test.sentState() === "Sent" && test.flow.sends.records.length === 0, then: () => {
                test.watching = true
                MailService.retry()
            } },
            { what: "the server's copy takes its place", until: () => test.copies() === 1 && test.shell.threads.rowCount() === test.threads + 1, then: () => {
                test.check(test.sentMail() === null, "once")
                const role = r => test.shell.threads.data(test.shell.threads.index(0, 0), 0x0100 + r)
                test.check(role(21) === true && role(19) > 1e9, "the roles that ChatSends reads, got " + role(21) + " and " + role(19))
                test.look1()
                test.watching = false
                test.check(test.turns > 1 && test.wrong === 0, "never twice or gone, wrong in " + test.wrong + " of " + test.turns + " turns")
                test.check(JSON.parse(Composer.outboxDoneJson).filter(o => o.how === "sent").length === 1, "sent once, got " + Composer.outboxDoneJson)
                test.thread = test.shell.threads.threadId(0)
                test.shell.threads.trash(test.thread)
                test.shell.offerUndoTrash([test.thread])
            } },

            // Delete, and Undo from another chat.
            { what: "deleted", until: () => test.shell.threads.rowOf(test.thread) < 0 && !test.shell.chatList.book.chatOf(test.thread), then: () => {
                test.check(test.sentMail() === null && test.copies() === 0, "a deleted mail does not come back as a sent one")
                test.shell.openChat(test.omar)
            } },
            { what: "another chat", until: () => test.shows(test.omar), then: () => test.flow.toast.actionClicked() },
            { what: "Undo", until: () => test.shell.chatList.book.chatOf(test.thread) === test.lina, then: () => test.shell.openChat(test.lina) },
            { what: "it is back", until: () => test.shows(test.lina) && test.shell.threads.rowOf(test.thread) === 0, then: () => {
                test.check(test.copies() === 1 && test.shell.threads.rowCount() === test.threads + 1, "once")
                test.shell.openChat(test.omar)
            } },
            { what: "a chat with one thread", until: () => test.shows(test.omar) && test.shell.threads.rowCount() === 1, then: () => {
                test.thread = test.shell.threads.threadId(0)
                test.shell.threads.trash(test.thread)
                test.shell.offerUndoTrash([test.thread])
            } },
            { what: "the chat is gone", until: () => test.shell.chat === null, then: () => test.flow.toast.actionClicked() },
            { what: "Undo brings it back", until: () => test.shows(test.omar) && test.shell.threads.rowOf(test.thread) === 0, then: () => {
                MailService.setUnread(test.thread, true, "")
            } },

            // Mark all as read.
            { what: "an unread thread", until: () => test.shell.chat?.unread === 1, then: () => {
                const button = test.find(test.pane, c => c.objectName === "chatReadAll")
                test.check(!!button, "the button shows")
                input.mouseClick(button, button.width / 2, button.height / 2, Qt.LeftButton, Qt.NoModifier, -1)
            } },
            { what: "all is read", until: () => test.shell.chat?.unread === 0 && test.find(test.pane, c => c.objectName === "chatReadAll") === null, then: () => {
                look.setValue("mailView", undefined)
                look.setValue("chatRead", undefined)
                composeFile.setValue("undoSend", undefined)
                test.flow.toast.close()
            } },
            { what: "closed", until: () => !test.flow.toast.visible },
        ]
    }
}
