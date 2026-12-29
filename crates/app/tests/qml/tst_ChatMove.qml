// env: HYPERBOX_DEMO_STATE=send-copy
import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. A thread that the person put in another chat (docs/adr/0031), on the
// real window: Move to another chat…, a reply in it, a new mail from the box of that chat, a restart,
// Move back and Undo. The box writes to the people of its chat alone, and a reply goes to the people of
// the thread alone. Who got each mail is read back from the server's copy.
Item {
    id: test
    readonly property bool busy: driver.busy
    property int timeout: 90000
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
    TestEvent { id: input }

    readonly property var parts: window?.contentItem.children[0].children ?? []
    readonly property var shell: parts.find(c => c.item && c.item.compose)?.item ?? null
    readonly property var flow: shell?.compose ?? null
    readonly property var box: shell?.chatBox ?? null
    readonly property var book: shell?.chatList?.book ?? null
    readonly property var pane: shell?.chatPane ?? null
    readonly property var picker: shell?.mergePicker ?? null
    readonly property string friend: "lina.haddad@example.com"
    readonly property string customer: "karim.mansour@example.org"
    readonly property string pairOf: customer + "," + friend
    readonly property string lina: "1/p/" + friend
    readonly property string karim: "1/p/" + customer
    readonly property string pair: "1/p/" + pairOf
    // The thread to move.
    property real thread: -1

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function key(k, modifiers = Qt.NoModifier) { input.keyClick(k, modifiers, -1) }
    function type(text) { for (const c of text) input.keyClickChar(c, Qt.NoModifier, -1) }
    function find(item, name) {
        for (const c of item?.children ?? []) {
            const found = !c.visible ? null : c.objectName === name ? c : find(c, name)
            if (found) return found
        }
        return null
    }
    function emails(list) { return list.map(p => p.email).sort().join() }
    function shows(chat) { return !!shell?.chatActive && shell.chat.key === chat && box.chat.key === chat && shell.chatRowsIn && pane.listView.count > 0 }
    function gone() { return flow.sends.records.every(r => r.phase === "sent") && !box.sending && !flow.replying }
    // The box of the chat shows and holds these people alone.
    function goesTo(people, what) {
        check(emails(box.people) === people && emails(box.message.recipients) === people, what + ": the box writes to " + people + ", got " + emails(box.people))
        check(!find(box, "chatDiffers"), what + ": and no warning")
    }
    function item(label) {
        const menu = shell.readerActions.menu
        for (let i = 0; i < menu.count; ++i) if (menu.itemAt(i).text === label) return menu.itemAt(i)
        return null
    }
    function choose(label) {
        const found = item(label)
        check(found !== null, "the menu has " + label)
        if (found) input.mouseClick(found, found.width / 2, found.height / 2, Qt.LeftButton, Qt.NoModifier, -1)
    }
    // The note of the thread on the timeline; empty without one.
    function note(id) {
        const row = shell.threads.rowOf(id)
        pane.listView.positionViewAtIndex(row, ListView.Contain)
        return find(pane.listView.itemAtIndex(row), "chatMoved")?.text ?? ""
    }
    function openSteps(chat) {
        return [
            { what: "open " + chat, then: () => test.shell.openChat(chat) },
            { what: "it shows", until: () => test.shows(chat) && test.shell.chat.unread === 0 },
        ]
    }
    function menuSteps(label) {
        return [
            { what: "the menu of the thread", until: () => !test.shell.readerActions.menusOpen, then: () => {
                const row = test.shell.threads.rowOf(test.thread)
                test.pane.listView.positionViewAtIndex(row, ListView.Contain)
                test.pane.listView.itemAtIndex(row).askMenu(0, 0, true)
            } },
            { what: label, until: () => test.shell.readerActions.menu.opened, then: () => test.choose(label) },
        ]
    }
    // The thread goes from the open chat to the chat that `words` find.
    function moveSteps(words, chat) {
        return [
            ...menuSteps("Move to another chat…"),
            { what: "the chats", until: () => test.picker.opened && test.picker.input.activeFocus && test.picker.items.length > 1, then: () => {
                test.check(!test.picker.items.some(i => test.book.holds(i.other, test.thread)), "not one that has the thread")
                test.check(test.picker.items.every(i => i.other.startsWith("1/")), "those of the account")
                test.type(words)
            } },
            { what: "the chat", until: () => test.picker.items[0]?.other === chat, then: () => test.key(Qt.Key_Return) },
            { what: "it is there", until: () => !test.picker.visible && test.book.holds(chat, test.thread) },
        ]
    }
    // R in the open thread answers `people`, and the server's copy of `text` says so too.
    function replySteps(text, people) {
        return [
            { what: "open the thread", then: () => test.pane.threadOpened(test.shell.threads.rowOf(test.thread)) },
            { what: "its messages", until: () => test.shell.currentThread === test.thread && !!test.shell.thread && test.flow.message >= 0 && !test.flow.replying, then: () => {
                test.shell.focusList()
                test.key(Qt.Key_R)
            } },
            { what: "the reply", until: () => test.flow.replying && test.flow.replyEditor.editor.activeFocus, then: () => {
                test.check(test.emails(test.flow.replyState.recipients) === people, "a reply goes to " + people + ", got " + test.emails(test.flow.replyState.recipients))
                test.type(text)
                test.key(Qt.Key_Return, Qt.ControlModifier)
            } },
            { what: "it left", until: () => test.gone(), then: () => MailService.retry() },
            { what: "the server's copy of " + text, until: () => test.shell.allMessages.some(m => m.snippet?.includes(text) || m.plain?.includes(text) || JSON.stringify(m).includes(text)), then: () => {
                const m = test.shell.allMessages.find(m => JSON.stringify(m).includes(text))
                test.check(test.emails(m.to.concat(m.cc, m.bcc)) === people, text + ": the copy says " + people + ", got " + test.emails(m.to.concat(m.cc, m.bcc)))
            } },
        ]
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => !!test.book && test.book.has(test.lina) && test.book.has(test.pair) },
            ...test.openSteps(test.karim),
            { what: "the menu at first", then: () => {
                test.thread = test.pane.listView.itemAtIndex(0).threadId
                test.pane.listView.itemAtIndex(0).askMenu(0, 0, true)
            } },
            { what: "has no further choice", until: () => test.shell.readerActions.menu.opened, then: () => {
                test.check(!test.item("Move to another chat…") && !test.item("Move back to its chat"), "nothing to move")
                test.key(Qt.Key_Escape)
                test.shell.chatTools = true
            } },

            // The customer's thread in the chat of a friend.
            ...test.moveSteps("lina.h", test.lina),
            { what: "its own chat is empty", until: () => !test.book.has(test.karim) },
            ...test.openSteps(test.lina),
            { what: "the friend's chat", then: () => {
                test.goesTo(test.friend, "with the customer's thread")
                test.check(test.emails(test.shell.chat.people) === test.friend, "the customer is no person of the chat")
                test.check(test.note(test.thread) === "Moved here from the chat with " + test.customer, "the thread says who it is with, got " + test.note(test.thread))
            } },
            ...test.replySteps("Dear customer", test.customer),
            { what: "a new mail to the friend", then: () => {
                test.goesTo(test.friend, "after the reply")
                test.box.focusText()
                test.type("Dear friend")
                test.key(Qt.Key_Return, Qt.ControlModifier)
            } },
            { what: "the mail to the friend left", until: () => test.gone() && test.box.state === null, then: () => MailService.retry() },
            { what: "its thread", until: () => {
                const row = [...Array(test.pane.listView.count).keys()].find(r => test.shell.threads.data(test.shell.threads.index(r, 0), 0x0100 + 2) === "Dear friend")
                if (row === undefined) return false
                test.pane.threadOpened(row)
                return true
            } },
            { what: "the server's copy", until: () => test.shell.thread?.subject === "Dear friend" && test.shell.allMessages.length === 1, then: () => {
                const m = test.shell.allMessages[0]
                test.check(test.emails(m.to.concat(m.cc, m.bcc)) === test.friend, "to the friend alone, got " + test.emails(m.to.concat(m.cc, m.bcc)))
                test.window.destroy()
                test.window = null
            } },

            // All of it after a restart, and the way back without the further choices.
            { what: "a new window", until: () => test.window === null, then: () => {
                test.window = appWindow.createObject(test)
                test.window.requestActivate()
            } },
            { what: "its chats", until: () => test.window.active && !!test.book && test.book.has(test.lina) },
            ...test.openSteps(test.lina),
            { what: "it is still there", until: () => test.book.holds(test.lina, test.thread) && !test.book.has(test.karim), then: () => {
                test.check(!test.shell.chatTools, "the further choices are off")
                test.goesTo(test.friend, "after the restart")
            } },
            ...test.replySteps("Dear customer again", test.customer),
            ...test.menuSteps("Move back to its chat"),
            { what: "its chat is back", until: () => test.book.holds(test.karim, test.thread) && !test.book.holds(test.lina, test.thread), then: () => test.goesTo(test.friend, "without the thread") },
            ...test.openSteps(test.karim),
            { what: "the customer's chat", then: () => {
                test.goesTo(test.customer, "back again")
                test.check(test.note(test.thread) === "", "and no note")
                test.shell.chatTools = true
            } },

            // In the chat of a group a reply is for everyone, but not in a thread of somebody else.
            ...test.moveSteps("karim", test.pair),
            ...test.openSteps(test.pair),
            { what: "the group", then: () => test.goesTo(test.pairOf, "the group") },
            ...test.replySteps("Not for the group", test.customer),
            ...test.menuSteps("Move back to its chat"),
            { what: "it left the group", until: () => test.book.holds(test.karim, test.thread) && !test.book.holds(test.pair, test.thread) && test.shell.threads.rowOf(test.thread) < 0, then: () => {
                test.thread = test.pane.listView.itemAtIndex(0).threadId
            } },

            // A thread of the group in the chat of one of them: a reply is still for the group.
            ...test.moveSteps("lina.h", test.lina),
            ...test.openSteps(test.lina),
            { what: "the friend's chat again", then: () => test.goesTo(test.friend, "with a thread of the group") },
            ...test.replySteps("For the group", test.pairOf),
            { what: "Undo", then: () => {
                const before = test.shell.chatMerges
                test.shell.moveThread(test.shell.chat, test.thread, "")
                test.check(test.shell.chatMerges !== before, "it moves back")
                test.shell.toast.actionClicked()
                test.check(test.shell.chatMerges === before, "Undo puts it there again")
                test.shell.moveThread(test.shell.chat, test.thread, "")
            } },
            { what: "the group has it", until: () => test.book.holds(test.pair, test.thread) && !test.book.holds(test.lina, test.thread), then: () => {
                for (const name of ["mailView", "chatMerges"]) look.setValue(name, undefined)
                composeFile.setValue("undoSend", undefined)
            } },
        ]
    }
}
