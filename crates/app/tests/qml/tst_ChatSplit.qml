// env: HYPERBOX_DEMO_SHARED_THREAD=1
import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. A thread that holds the mail of two people who have nothing to do
// with each other (docs/adr/0031): each has a chat of their own, that shows only their messages. A
// reply from it goes to its one person and names the address, a text that waits in one chat is not
// in the other, and read, star, archive, delete and a move leave the other person's mail alone.
// Folders have the thread as one.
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
        composeFile.setValue("undoSend", 0)
        composeFile.sync()
        window = appWindow.createObject(test)
    }
    TestEvent { id: input }

    readonly property var parts: window?.contentItem.children[0].children ?? []
    readonly property var shell: parts.find(c => c.item && c.item.compose)?.item ?? null
    readonly property var flow: shell?.compose ?? null
    readonly property var book: shell?.chatList?.book ?? null
    readonly property var pane: shell?.chatPane ?? null
    readonly property string nora: "1/p/nora@customer.example.net"
    readonly property string ben: "1/p/ben@example.org"
    readonly property string lina: "1/p/lina.haddad@example.com"
    property real thread: -1
    property real asked: 0
    // What the menu of the thread knows, by chat ("" is the whole thread).
    property var menus: ({})
    Connections {
        target: MailService
        function onThreadMenuReady(id, json) {
            const value = JSON.parse(json)
            if (id === test.thread && value) test.menus = Object.assign({}, test.menus, { [value.chat]: value })
        }
    }

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function key(k, modifiers = Qt.NoModifier) { input.keyClick(k, modifiers, -1) }
    function type(text) { for (const c of text) input.keyClickChar(c, Qt.NoModifier, -1) }
    function chips(item, found = []) {
        for (const c of item.children) {
            if (c.visible && c instanceof RecipientChip) found.push(c.name)
            chips(c, found)
        }
        return found
    }
    function shows(chat) { return !!shell.chatActive && shell.chat?.key === chat && shell.chatRowsIn && pane.listView.count === 1 }
    function reads(n) { return shell.thread?.messages.length === n && flow.message >= 0 }
    function senders() { return shell.thread.messages.map(m => m.sender.email) }
    // Roles from Qt.UserRole in ThreadListModel's order.
    function value(role) { return shell.threads.data(shell.threads.index(0, 0), 0x0100 + role) }
    // The entry in the timeline and the people of the box.
    function entry(subject, count, email, text) {
        check(value(2) === subject && value(6) === count, "its own subject and number, got " + value(2) + ", " + value(6))
        check(value(18) === email && value(20) === text, "its own first message, got " + value(18) + ", " + value(20))
        const to = shell.chatBox.people.map(p => p.email)
        check(to.join() === email, "the box writes to one person, got " + to)
    }
    function ask() {
        menus = {}
        for (const chat of [nora, ben, ""]) MailService.requestThreadMenu(thread, chat)
    }
    // The menus say so now.
    function all(match) {
        if (Object.keys(menus).length === 3 && match(menus[nora], menus[ben])) return true
        if (Date.now() - asked > 100) {
            asked = Date.now()
            ask()
        }
        return false
    }
    function open(chat, n) {
        return [
            { what: "open " + chat, then: () => test.shell.openChat(chat) },
            { what: "the chat", until: () => test.shows(chat), then: () => test.pane.threadOpened(0) },
            { what: "its messages", until: () => test.reads(n) },
        ]
    }
    // R answers `address` and nobody else, and the box says where the mail goes.
    function answers(address, name) {
        return [
            { what: "R", then: () => {
                test.shell.focusList()
                test.key(Qt.Key_R)
            } },
            { what: "the box", until: () => test.flow.replying && test.flow.replyEditor.editor.activeFocus, then: () => {
                const to = test.flow.replyState.recipients.map(r => r.field + " " + r.email)
                test.check(to.join() === "to " + address, "the reply goes to one person, got " + to)
                const shown = test.chips(test.flow.replyEditor)
                test.check(shown.join() === address + " (" + name + ")", "the box shows the address, got " + shown)
            } },
        ]
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "a chat each", until: () => !!test.book && test.book.has(test.nora) && test.book.has(test.ben), then: () => {
                test.check(JSON.parse(test.book.unreadIn(test.nora)).length === 1 && JSON.parse(test.book.unreadIn(test.ben)).length === 1, "both have unread mail")
            } },

            ...test.open(test.nora, 2),
            { what: "only her mail", then: () => {
                test.entry("Price list", 2, "nora@customer.example.net", "Could you send us the new price list?")
                test.thread = test.shell.currentThread
                test.check(!test.senders().includes("ben@example.org"), "no mail of the other one, got " + test.senders())
                test.check(test.shell.thread.subject === "Price list" && test.flow.threadMessages.length === 2, "her subject and messages")
            } },
            { what: "it is read, his is not", until: () => JSON.parse(test.book.unreadIn(test.nora)).length === 0,
              then: () => test.check(JSON.parse(test.book.unreadIn(test.ben)).length === 1, "his mail stays unread") },
            ...test.answers("nora@customer.example.net", "Nora Quist"),
            { what: "a text that waits", then: () => {
                test.type("For Nora")
                test.key(Qt.Key_Escape)
                test.check(test.flow.replyLine?.text === "For Nora", "it waits in her chat")
            } },

            ...test.open(test.ben, 1),
            { what: "only his mail", then: () => {
                test.entry("Re: Price list", 1, "ben@example.org", "Beach on Saturday? I bring the ball.")
                test.check(test.shell.currentThread === test.thread && test.senders().join() === "ben@example.org", "the same thread, got " + test.senders())
                test.check(test.flow.replyLine === null && !test.flow.replying, "her text is not here")
            } },
            ...test.answers("ben@example.org", "Ben Ode"),
            { what: "no text", then: () => test.flow.discardReply() },

            { what: "the menus", until: () => test.all((n, b) => !b.unread) && test.shell.readerActions.current?.chat === test.ben, then: () => {
                test.check(test.menus[test.nora].fromAddress === "nora@customer.example.net" && test.menus[test.ben].fromAddress === "ben@example.org", "each its own sender")
                test.check(test.menus[test.nora].newest !== test.menus[test.ben].newest, "and its own newest message")
                test.check(test.menus[test.ben].split && !test.menus[""].split, "in Folders the thread is whole")
                const items = test.shell.readerActions.threadItems([test.shell.readerActions.current], true)
                for (const id of ["openWindow", "savePdf"]) test.check(items.find(i => i.id === id).reason !== "", id + " would show both people's mail")
                test.shell.toggleStar()
            } },
            { what: "a star", until: () => test.all((n, b) => b.starred), then: () => {
                test.check(!test.menus[test.nora].starred, "only on his mail")
                test.shell.archive()
            } },
            { what: "archive", until: () => test.all((n, b) => !b.inInbox), then: () => {
                test.check(test.menus[test.nora].inInbox, "hers stays in the Inbox")
            } },
            { what: "the head of his thread", until: () => test.shell.thread !== null && !test.shell.thread.folders.includes("Inbox"), then: () => {
                test.key(Qt.Key_Z)
            } },
            { what: "Undo", until: () => test.all((n, b) => b.inInbox), then: () => {
                const b = test.menus[test.ben]
                MailService.moveThread(test.thread, b.spamId, b.inboxId, test.ben)
            } },
            { what: "a move to Spam", until: () => test.all((n, b) => b.inSpam), then: () => {
                test.check(test.menus[test.nora].inInbox && !test.menus[test.nora].inSpam, "hers is no spam")
                const b = test.menus[test.ben]
                MailService.moveThread(test.thread, b.inboxId, b.spamId, test.ben)
            } },
            { what: "back", until: () => test.all((n, b) => b.inInbox && !b.inSpam) && test.book.has(test.ben) },
            ...test.open(test.ben, 1),
            { what: "delete", until: () => test.shell.readerActions.current?.chat === test.ben && test.shell.readerActions.current.canDelete, then: () => test.shell.trash() },
            { what: "his chat is gone", until: () => !test.book.has(test.ben) && test.all((n, b) => b.inTrash), then: () => {
                test.check(test.book.has(test.nora) && test.menus[test.nora].inInbox && !test.menus[test.nora].inTrash, "hers is there")
                test.key(Qt.Key_Z)
            } },
            { what: "Undo of the delete", until: () => test.book.has(test.ben) && test.all((n, b) => b.inInbox && !b.inTrash) },

            // A reply on its way shows in its own chat.
            ...test.open(test.nora, 2),
            { what: "her text", then: () => {
                test.check(test.flow.replyLine?.text === "For Nora", "it still waits, got " + JSON.stringify(test.flow.replyLine))
                test.flow.openLine()
            } },
            { what: "in the box", until: () => test.flow.replying && test.flow.replyEditor.editor.activeFocus, then: () => test.key(Qt.Key_Return, Qt.ControlModifier) },
            { what: "it leaves", until: () => test.shell.outgoing.length === 1, then: () => {
                const to = test.flow.sends.records[0].state.recipients.map(r => r.email)
                test.check(to.join() === "nora@customer.example.net", "to her, got " + to)
            } },
            ...test.open(test.ben, 1),
            { what: "not in his chat", then: () => {
                test.check(test.shell.outgoing.length === 0 && test.senders().join() === "ben@example.org", "her reply is not here")
                MailService.retry()
            } },
            { what: "the copy is hers", until: () => test.flow.sends.records.every(r => r.phase === "sent"), then: () => test.shell.openChat(test.nora) },
            { what: "her chat", until: () => test.shows(test.nora), then: () => test.pane.threadOpened(0) },
            { what: "the reply is there", until: () => (test.shell.thread?.messages.length ?? 0) + test.shell.outgoing.length >= 3, then: () => {
                test.check(!test.senders().includes("ben@example.org"), "still without him, got " + test.senders())
                // Her part moves alone, and never to the chat of the other one.
                test.shell.moveThread(test.shell.chat, test.thread, test.ben)
                test.check(test.book.has(test.nora) && JSON.parse(test.book.unreadIn(test.ben)).length === 0, "each part has its chat")
                test.shell.moveThread(test.shell.chat, test.thread, test.lina)
                test.shell.openChat(test.lina)
            } },
            { what: "her part in another chat", until: () => test.shell.chat?.key === test.lina && test.shell.chatRowsIn && test.shell.threads.rowOf(test.thread) >= 0,
              then: () => test.pane.threadOpened(test.shell.threads.rowOf(test.thread)) },
            { what: "only hers", until: () => test.shell.currentThread === test.thread && test.senders().includes("nora@customer.example.net"), then: () => {
                test.check(!test.senders().includes("ben@example.org") && !test.book.has(test.nora) && test.book.has(test.ben), "his part stays, got " + test.senders())
            } },
            ...test.answers("nora@customer.example.net", "Nora Quist"),
            { what: "back", then: () => {
                test.shell.moveThread(test.shell.chat, test.thread, "")
                test.check(test.book.has(test.nora) && !test.book.holds(test.lina, test.thread), "it is in her chat again")
                test.shell.chatMode = false
            } },
            { what: "Classic has the whole thread", until: () => !test.shell.chatsShown && test.shell.threads.rowOf(test.thread) >= 0,
              then: () => test.shell.listPane.currentIndex = test.shell.threads.rowOf(test.thread) },
            { what: "of both", until: () => test.shell.currentThread === test.thread && !!test.shell.thread, then: () => {
                test.check(test.senders().includes("ben@example.org") && test.senders().includes("nora@customer.example.net"), "everybody's mail, got " + test.senders())
                look.setValue("mailView", undefined)
                look.setValue("chatRead", undefined)
                composeFile.setValue("undoSend", undefined)
            } },
        ]
    }
}
