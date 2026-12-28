import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. In a group's chat R answers everyone (docs/adr/0031), and a reply
// that is there already keeps its people: a text to one person never comes back as a reply to all,
// by R, the reply button, a message's own buttons, in full view, in a window, after Undo and after a
// restart. Shift R makes a hidden reply smaller, never larger. Classic switches the reply as before.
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
        composeFile.setValue("undoSend", 30)
        composeFile.sync()
        window = appWindow.createObject(test)
    }
    TestEvent { id: input }

    readonly property var parts: window?.contentItem.children[0].children ?? []
    readonly property var shell: parts.find(c => c.item && c.item.compose)?.item ?? null
    readonly property var flow: shell?.compose ?? null
    readonly property var reader: shell?.readerWindows[0] ?? null
    readonly property var drafts: JSON.parse(Composer.draftsJson || "[]")
    readonly property var outbox: JSON.parse(Composer.outboxJson || "[]")
    readonly property string pair: "1/p/karim.mansour@example.org,lina.haddad@example.com"
    readonly property string both: "karim.mansour@example.org,lina.haddad@example.com"
    readonly property string words: "Between us"
    // The one person that the private reply goes to, its message and its thread.
    property string one
    property real message: -1
    property real thread: -1

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function key(k, modifiers = Qt.NoModifier) { input.keyClick(k, modifiers, -1) }
    function type(text) { for (const c of text) input.keyClickChar(c, Qt.NoModifier, -1) }
    function emails(state) { return state.recipients.map(r => r.email).sort().join() }
    function replyText() { return flow.replyEditor.editor.getText(0, flow.replyEditor.editor.length) }
    // The box has the private text, for its one person only.
    function isPrivate(what) {
        const state = flow.replyState
        check(state.kind === "reply" && flow.replyEditor.mode === "reply", what + ": a reply, got " + state.kind)
        check(emails(state) === one, what + ": to one person, got " + emails(state))
        check(replyText() === words, what + ": its text, got " + replyText())
        check(state.message === message, what + ": to its message")
    }
    // Esc in the box: the text waits on its line.
    function close() {
        flow.replyEditor.editor.forceActiveFocus()
        key(Qt.Key_Escape)
        check(!flow.replying && flow.replyLine?.text === words, "Esc closes it to its line")
        shell.focusList()
    }
    function shows(chat) { return !!shell?.chatActive && shell.chat.key === chat }
    function saved() { return Object.keys(flow.writes).length === 0 }

    StepDriver {
        id: driver
        windows: test.window ? [test.window].concat(test.shell?.readerWindows ?? [], test.flow?.windows ?? []) : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.shell?.chatList?.sections.groups.total > 1, then: () => test.shell.openChat(test.pair) },
            { what: "a group", until: () => test.shows(test.pair) && test.shell.chatPane.listView.count > 0, then: () => test.shell.chatPane.threadOpened(0) },
            { what: "its thread", until: () => test.shell.thread !== null && test.flow.message >= 0, then: () => {
                test.thread = test.shell.currentThread
                test.shell.focusList()
                test.key(Qt.Key_R, Qt.ShiftModifier)
            } },
            { what: "Shift R answers one person", until: () => test.flow.replying && test.flow.replyEditor.editor.activeFocus, then: () => {
                test.one = test.emails(test.flow.replyState)
                test.message = test.flow.replyState.message
                test.check(test.flow.replyState.kind === "reply" && !test.one.includes(","), "one, got " + test.one)
                test.type(test.words)

                // The box is open, and the keys are with the messages.
                test.shell.focusList()
                test.key(Qt.Key_R)
            } },
            { what: "R goes to the open reply", until: () => test.flow.replyEditor.editor.activeFocus, then: () => {
                test.isPrivate("R on the open box")
                test.shell.focusList()
                test.flow.reply(true)
            } },
            { what: "so does the reply button", until: () => test.flow.replyEditor.editor.activeFocus, then: () => {
                test.isPrivate("the button on the open box")
                // The keys are on another message.
                const other = test.flow.threadMessages.find(id => id !== test.message)
                const target = test.flow.keyTarget
                test.check(other !== undefined, "the thread has another message")
                test.flow.keyTarget = () => other
                test.shell.focusList()
                test.key(Qt.Key_R)
                test.isPrivate("R on another message")
                test.shell.focusList()
                test.key(Qt.Key_R, Qt.ShiftModifier)
                test.isPrivate("Shift R on another message")
                test.shell.focusList()
                test.flow.reply(true)
                test.isPrivate("the button on another message")
                test.check(test.flow.awaiting === null && !test.flow.toast.visible, "it does not move")
                test.flow.keyTarget = target
                test.close()
                test.key(Qt.Key_R)
            } },

            // Closed to its line.
            { what: "R after Esc", until: () => test.flow.replying, then: () => {
                test.isPrivate("R after Esc")
                test.close()
                test.flow.reply(true)
            } },
            { what: "the reply button after Esc", until: () => test.flow.replying, then: () => {
                test.isPrivate("the button after Esc")
                test.close()
                test.shell.messageStack.composeRequested("replyAll", test.message)
            } },
            { what: "a message's Reply all after Esc", until: () => test.flow.replying, then: () => {
                test.isPrivate("Reply all of the message after Esc")
                // On the box that shows, the person sees who is added.
                test.shell.messageStack.composeRequested("replyAll", test.message)
            } },
            { what: "and on the open box", until: () => test.flow.replyState.kind === "replyAll", then: () => {
                test.check(test.emails(test.flow.replyState) === test.both && test.flow.replyEditor.recipients.length === 2, "names both")

                // A text to everyone that is out of sight can lose people.
                test.close()
                test.key(Qt.Key_R)
            } },
            { what: "R on a reply to all", until: () => test.flow.replying, then: () => {
                test.check(test.flow.replyState.kind === "replyAll" && test.emails(test.flow.replyState) === test.both, "it stays one, got " + test.emails(test.flow.replyState))
                test.close()
                test.key(Qt.Key_R, Qt.ShiftModifier)
            } },
            { what: "Shift R makes it private", until: () => test.flow.replying, then: () => {
                test.isPrivate("Shift R after Esc")
                test.close()
                test.shell.toggleFullView()
            } },
            { what: "full view", until: () => test.shell.readerPaged, then: () => test.key(Qt.Key_R) },
            { what: "R in full view", until: () => test.flow.replying, then: () => {
                test.isPrivate("full view")
                test.close()
                test.shell.toggleFullView()
            } },

            // A forward with a text does not become a reply.
            { what: "the forward", until: () => !test.shell.readerPaged, then: () => test.shell.messageStack.composeRequested("forward", test.message) },
            { what: "of the message", until: () => test.flow.replying, then: () => {
                test.check(test.flow.replyState.kind === "forward" && test.emails(test.flow.replyState) === "", "to nobody yet")
                test.close()
                test.key(Qt.Key_R)
            } },
            { what: "R on a forward", until: () => test.flow.replying, then: () => {
                test.check(test.flow.replyState.kind === "forward" && test.emails(test.flow.replyState) === "", "it stays a forward, got " + test.emails(test.flow.replyState))
                test.flow.replyEditor.mode = "reply"
                test.isPrivate("the mode switch")

                // Sent, and Undo.
                test.flow.replyEditor.editor.forceActiveFocus()
                test.key(Qt.Key_Return, Qt.ControlModifier)
            } },
            { what: "sent", until: () => test.outbox.length === 1 && !test.flow.replying, then: () => test.flow.undo(test.outbox[0].id) },
            { what: "Undo", until: () => test.flow.replying && test.outbox.length === 0 && test.flow.sends.records.length === 0, then: () => {
                test.isPrivate("Undo")
                test.close()
                test.key(Qt.Key_R)
            } },
            { what: "R after Undo", until: () => test.flow.replying, then: () => {
                test.isPrivate("R after Undo")
                test.close()
                test.check(test.flow.mayQuit(), "the quit saves it")
            } },

            // A restart: only the saved draft is there.
            { what: "saved", until: () => test.saved() && test.drafts.length === 1, then: () => {
                test.window.destroy()
                test.window = null
            } },
            { what: "the window is gone", until: () => test.window === null, then: () => {
                test.window = appWindow.createObject(test)
                test.window.requestActivate()
            } },
            { what: "a new window", until: () => test.shell?.chatList?.sections.groups.total > 1, then: () => test.shell.openChat(test.pair) },
            { what: "the group again", until: () => test.shows(test.pair) && test.shell.chatPane.listView.count > 0, then: () => test.shell.chatPane.threadOpened(0) },
            { what: "the saved reply", until: () => test.window.active && test.shell.thread !== null && test.flow.storedReply !== null, then: () => {
                test.shell.focusList()
                test.key(Qt.Key_R)
            } },
            { what: "R on a saved reply", until: () => test.flow.replying, then: () => {
                test.isPrivate("saved")
                test.close()
                test.check(test.flow.mayQuit(), "saved once more")
                test.window.destroy()
                test.window = null
            } },
            { what: "gone again", until: () => test.window === null, then: () => {
                test.window = appWindow.createObject(test)
                test.window.requestActivate()
            } },
            { what: "another window", until: () => test.shell?.chatList?.sections.groups.total > 1, then: () => test.shell.openChat(test.pair) },
            { what: "the group once more", until: () => test.shows(test.pair) && test.shell.chatPane.listView.count > 0, then: () => test.shell.chatPane.threadOpened(0) },
            { what: "the saved reply again", until: () => test.window.active && test.shell.thread !== null && test.flow.storedReply !== null,
              then: () => test.shell.messageStack.composeRequested("replyAll", test.message) },
            { what: "Reply all of the message on a saved reply", until: () => test.flow.replying, then: () => {
                test.isPrivate("Reply all, saved")
                test.close()
                // A thread in a window of its own, with Reply all as the setting.
                test.check(test.flow.mayQuit(), "saved again")
                composeFile.setValue("defaultReply", "replyAll")
                test.shell.openThreadWindow(test.thread)
            } },
            { what: "the thread's window", until: () => !!test.reader?.pane?.thread && test.reader.active && test.reader.pane.stack.keyTarget() >= 0,
              then: () => {
                  test.shell.defaultReplyAll = true
                  test.key(Qt.Key_R)
              } },
            { what: "R there", until: () => test.flow.windows.length === 1, then: () => {
                const state = test.flow.windows[0].state
                test.check(state.kind === "reply" && test.emails(state) === test.one, "a reply to one person, got " + test.emails(state))
                test.flow.windows[0].close()
            } },
            { what: "it is closed", until: () => test.flow.windows.length === 0 && test.saved(),
              then: () => test.reader.pane.stack.composeRequested("replyAll", test.message) },
            { what: "Reply all there", until: () => test.flow.windows.length === 1, then: () => {
                const state = test.flow.windows[0].state
                test.check(state.kind === "reply" && test.emails(state) === test.one, "still one person, got " + test.emails(state))
                test.flow.windows[0].close()
            } },
            { what: "closed too", until: () => test.flow.windows.length === 0 && test.saved(), then: () => test.flow.open("reply", test.message) },
            { what: "the text in the main window or its own", until: () => test.flow.replying || test.flow.windows.length === 1, then: () => {
                if (test.flow.windows.length) return
                test.reader.pane.stack.composeRequested("replyAll", test.message)
            } },
            { what: "Reply all there of the box here", until: () => test.flow.windows.length === 1, then: () => {
                const state = test.flow.windows[0].state
                test.check(state.kind === "reply" && test.emails(state) === test.one, "the box keeps its person, got " + test.emails(state))
                test.flow.windows[0].close()
            } },
            { what: "closed once more", until: () => test.flow.windows.length === 0 && test.saved(), then: () => test.flow.open("reply", test.message) },
            { what: "here again", until: () => test.flow.replying, then: () => {
                test.flow.closeReply()
                test.check(test.flow.closedReply !== null, "a closed reply here")
                test.reader.pane.stack.composeRequested("replyAll", test.message)
            } },
            { what: "Reply all there of the closed one", until: () => test.flow.windows.length === 1, then: () => {
                const win = test.flow.windows[0]
                test.check(win.state.kind === "reply" && test.emails(win.state) === test.one, "the closed one keeps its person, got " + test.emails(win.state))
                // A reply to all stays one where the setting is Reply.
                test.flow.switchMode(win, "replyAll")
                test.check(test.emails(win.state) === test.both, "the switch in its window adds the others")
                win.close()
                test.shell.defaultReplyAll = false
                test.reader.requestActivate()
            } },
            { what: "a reply to all", until: () => test.flow.windows.length === 0 && test.saved() && test.reader.active, then: () => test.key(Qt.Key_R) },
            { what: "R there on a reply to all", until: () => test.flow.windows.length === 1, then: () => {
                const win = test.flow.windows[0]
                test.check(win.state.kind === "replyAll" && test.emails(win.state) === test.both, "it stays one, got " + test.emails(win.state))
                test.flow.switchMode(win, "reply")
                win.close()
                test.shell.defaultReplyAll = true
                test.reader.close()
            } },

            // Classic: R is the setting, also on a reply that is there.
            { what: "the windows are gone", until: () => test.flow.windows.length === 0 && test.shell.readerWindows.length === 0 && test.saved(), then: () => {
                test.shell.chatMode = false
                test.shell.showDraftThread(1, test.thread)
            } },
            { what: "Classic", until: () => !test.shell.chatsShown && test.shell.currentThread === test.thread && test.flow.storedReply !== null, then: () => {
                test.shell.messageStack.forceActiveFocus()
                test.flow.replyByKey(false)
            } },
            // A draft last written in a window opens in one.
            { what: "R in Classic", until: () => test.flow.windows.length === 1, then: () => {
                const state = test.flow.windows[0].state
                test.check(state.kind === "replyAll" && test.emails(state) === test.both, "the setting, got " + test.emails(state))
                test.flow.windows[0].close()
                look.setValue("mailView", undefined)
                composeFile.setValue("undoSend", undefined)
                composeFile.setValue("defaultReply", undefined)
                test.flow.toast.close()
            } },
            { what: "at rest", until: () => !test.flow.toast.visible && test.flow.windows.length === 0 },
        ]
    }
}
