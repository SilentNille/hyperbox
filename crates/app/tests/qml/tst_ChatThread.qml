// env: HYPERBOX_DEMO_LONG_CHAT=1
import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. The thread pane of a chat (docs/adr/0031) on the real window: a
// message opens its thread, another one changes it, and Close, Esc and F8 close it; the messages
// stay where they were. The same beside and below the messages, in full view, and one page at a
// time in a medium and a narrow window; a thread that leaves while it is open; another chat; and
// Classic, which keeps its own full view.
Item {
    id: test
    readonly property bool busy: driver.busy
    property int timeout: 60000
    property var window: null
    Settings { id: look; location: AppInfo.settingsFile; category: "appearance" }
    Component { id: appWindow; Main { width: 1440; height: 900 } }
    Component.onCompleted: {
        look.setValue("mailView", "chat")
        look.sync()
        window = appWindow.createObject(test)
    }
    TestEvent { id: input }

    readonly property var parts: window?.contentItem.children[0].children ?? []
    readonly property var shell: parts.find(c => c.item && c.item.compose)?.item ?? null
    readonly property var chats: shell?.chatList ?? null
    readonly property var pane: shell?.chatPane ?? null
    readonly property var rows: pane?.listView ?? null
    // The place of each message on screen, by thread, to compare with.
    property var before: ({})
    property real opened: -1
    property string lina

    function check(ok, what) {
        if (!ok) console.error("FAIL: " + what)
    }
    function find(item, match) {
        if (!item) return null
        for (const c of item.children) {
            if (!c.visible) continue
            const found = match(c) ? c : find(c, match)
            if (found) return found
        }
        return null
    }
    function click(item, what) {
        check(!!item, what)
        if (item) input.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, -1)
    }
    function key(k) { input.keyClick(k, Qt.NoModifier, -1) }
    function tool(text) { return find(shell.readerPane.toolbar, c => c.text === text && c.clicked !== undefined) }
    function chat(section, name) { return chats.sections[section].chats.find(c => chats.nameOf(c) === name) }
    // The rows of the messages that are whole on the screen, the lowest (newest) first.
    function whole() {
        return Array.from({ length: rows.count }, (_, i) => i).filter(i => {
            const item = rows.itemAtIndex(i)
            return item && item.y >= rows.contentY && item.y + item.height <= rows.contentY + rows.height
        })
    }
    function place(row) { return rows.itemAtIndex(row).y + rows.itemAtIndex(row).height - rows.contentY }
    function places() {
        const at = {}
        for (const row of whole()) at[shell.threads.threadId(row)] = place(row)
        return at
    }
    function note() { before = places() }
    // Every message that was whole on the screen is where it was.
    function still(what) {
        const now = places()
        check(Object.keys(before).length > 1, what + ": there are messages")
        for (const id of Object.keys(before))
            check(Math.abs((now[id] ?? -1e6) - before[id]) < 0.5, what + ": a message went from " + before[id] + " to " + now[id])
    }
    // The open message is where it was; the others may have other heights in another width.
    function openedStill(what) {
        const at = places()[opened] ?? -1e6
        check(Math.abs(at - before[opened]) < 0.5, what + ": the open message went from " + before[opened] + " to " + at)
    }
    function openMessage(n) {
        const row = whole()[n]
        opened = shell.threads.threadId(row)
        click(find(rows.itemAtIndex(row), c => c.objectName === "chatEntry"), "a message")
    }
    readonly property bool shown: !!shell?.thread && shell.currentThread === opened && shell.threadShown === opened
    readonly property bool beside: shown && shell.paneOpen && shell.readerPane.visible && shell.listPane.visible
    readonly property bool closed: !!shell && !shell.paneOpen && !shell.readerPane.visible && shell.listPane.visible
    // Only the open message has the ring.
    function marked(what) {
        for (const row of whole()) {
            const entry = rows.itemAtIndex(row)
            const ring = Qt.colorEqual(find(entry, c => c.objectName === "chatEntry").background.border.color, Theme.accent)
            check(ring === (entry.threadId === opened), what + ": the mark is on the open message only")
        }
    }
    function onScreen() { return test.whole().includes(shell.threads.rowOf(opened)) }
    // A step that changes nothing a condition could wait for.
    function rest(what, then) { return [{ what: what + ": a turn" }, { what: what + ": another turn" }, { what, then }] }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 6000
        steps: [
            { what: "the chats", until: () => test.chats?.sections.people.total > 0 && !!test.chat("people", "Lina Haddad"),
              then: () => {
                  test.lina = test.chat("people", "Lina Haddad").key
                  test.shell.openChat(test.chat("people", "Dalia Aziz").key)
              } },

            // The last thread of a chat.
            { what: "a chat with one thread", until: () => test.shell.chatActive && test.rows.count === 1 && test.whole().length === 1,
              then: () => test.openMessage(0) },
            { what: "its thread", until: () => test.beside, then: () => test.key(Qt.Key_Delete) },
            { what: "the chat is gone, and no empty pane stays", until: () => test.closed && test.shell.threads.threadCount === 0 && test.shell.chat === null,
              then: () => test.shell.openChat(test.lina) },

            { what: "the chat", until: () => test.shell.chatActive && test.rows.count === 50 && test.rows.itemAtIndex(0) !== null,
              then: () => {
                  test.key(Qt.Key_F8)
                  check(test.closed, "F8 opens no empty pane")
                  check(!test.shell.paneItems().some(i => i.id === "togglePane"), "nor does the palette offer it")
                  test.shell.chooseLayout("right")
                  check(test.closed, "nor does a layout chosen in Settings")
                  test.rows.contentY -= 1500
              } },
            ...rest("older messages", () => { test.note(); test.openMessage(2) }),

            // Beside the messages.
            { what: "a click opens the thread beside", until: () => test.beside, then: () => {} },
            ...rest("the pane is open", () => {
                test.openedStill("the pane opens")
                test.marked("open")
                test.click(test.tool("Close pane"), "Close")
            }),
            { what: "Close", until: () => test.closed, then: () => {} },
            ...rest("closed", () => {
                test.still("the pane closes")
                test.key(Qt.Key_Return)
            }),
            { what: "Enter opens it again", until: () => test.beside, then: () => {} },
            ...rest("open again", () => { test.note(); test.openMessage(3) }),
            { what: "another message changes the thread", until: () => test.beside, then: () => {} },
            ...rest("changed", () => {
                test.still("another thread")
                test.marked("changed")
                const at = test.place(test.rows.currentIndex)
                test.key(Qt.Key_J)
                check(test.place(test.rows.currentIndex) > at, "J goes down on the screen")
                test.key(Qt.Key_K)
                check(test.shell.currentThread === test.opened, "K goes up again")
                test.key(Qt.Key_K)
                check(test.place(test.rows.currentIndex) < at, "K goes up")
                test.key(Qt.Key_Down)
                check(test.shell.currentThread === test.opened, "Down is the way of J")
            }),
            { what: "the thread of the keys", until: () => test.beside, then: () => {
                  test.note()
                  test.shell.readerPane.flickable.forceActiveFocus()
                  test.key(Qt.Key_Escape)
              } },
            { what: "Esc closes the pane, also from the thread", until: () => test.closed, then: () => {} },
            ...rest("closed with Esc", () => {
                test.openedStill("Esc")
                check(test.rows.activeFocus, "the messages have the keyboard")
                test.key(Qt.Key_F8)
            }),
            { what: "F8 opens it", until: () => test.beside, then: () => test.note() },

            // Full view.
            { what: "Full view", then: () => test.click(test.tool("Full view"), "Full view") },
            { what: "the thread has the window", until: () => test.shell.readerPaged && test.shown && !test.shell.listPane.visible,
              then: () => {
                  check(test.tool("Back to chat") !== null && test.tool("Back to list") === null, "the way back names the chat")
                  test.key(Qt.Key_Escape)
              } },
            { what: "Esc goes back to the chat", until: () => test.shell.page === 1 && test.shell.listPane.visible, then: () => {} },
            ...rest("the chat in full view", () => {
                check(test.shell.chatKey === test.lina && test.shell.fullView, "the same chat")
                test.openedStill("back from full view")
                test.note()
                test.openMessage(1)
            }),
            { what: "a message in full view", until: () => test.shell.readerPaged && test.shown,
              then: () => test.click(test.tool("Back to chat"), "Back to chat") },
            { what: "back to the chat", until: () => test.shell.page === 1 && test.shell.listPane.visible, then: () => {} },
            ...rest("the messages after full view", () => { test.still("full view"); test.key(Qt.Key_Return) }),
            { what: "the thread page", until: () => test.shell.readerPaged && test.shown, then: () => {
                  const row = test.rows.currentIndex
                  test.click(test.tool("Next thread"), "the arrow down")
                  check(test.rows.currentIndex === row - 1, "the arrow down goes to the message below")
              } },
            { what: "the thread below", until: () => test.shell.thread !== null && test.shell.currentThread !== test.opened && test.tool("Previous thread").enabled,
              then: () => test.click(test.tool("Previous thread"), "the arrow up") },
            { what: "the arrow up goes back to the message above", until: () => test.shown,
              then: () => test.click(test.tool("Exit full view"), "Exit full view") },
            { what: "back beside the messages", until: () => test.beside && !test.shell.paged, then: () => {} },
            ...rest("the pane after full view", () => {
                check(test.onScreen(), "the open message is on the screen")
                // Below the messages.
                test.shell.chooseLayout("bottom")
            }),
            { what: "the layout Bottom", until: () => test.beside && test.shell.below, then: () => {} },
            ...rest("the layout changed", () => {
                check(test.onScreen(), "the open message shows over its thread")
                test.key(Qt.Key_Escape)
            }),
            { what: "closed below", until: () => test.closed, then: () => {} },
            ...rest("the messages alone", () => { test.note(); test.openMessage(test.whole().length - 1) }),
            { what: "the highest message opens below", until: () => test.beside, then: () => {} },
            ...rest("the thread is below", () => {
                check(test.onScreen(), "the message that opened still shows")
                test.shell.closePane()
            }),
            { what: "it closes", until: () => test.closed, then: () => {} },
            ...rest("the messages after the pane below", () => {
                test.still("the pane below")
                test.key(Qt.Key_Return)
            }),
            { what: "open below again", until: () => test.beside, then: () => test.shell.chooseLayout("right") },
            { what: "beside again", until: () => test.beside && test.shell.beside, then: () => {} },

            // Past the messages that are loaded.
            ...rest("the oldest loaded message", () => {
                check(test.onScreen(), "the open message beside its thread again")
                check(test.rows.count === 50, "one page is loaded, got " + test.rows.count)
                test.shell.listPane.listView.currentIndex = 49
                test.key(Qt.Key_K)
            }),
            { what: "K loads older mail and goes on", until: () => test.rows.count > 50 && test.rows.currentIndex === 50, then: () => {} },
            ...rest("the older message", () => {
                test.opened = test.shell.currentThread
                check(test.onScreen(), "the older message is on the screen")
                test.pane.showNewest()
            }),
            ...rest("the newest again", () => test.openMessage(2)),
            { what: "a thread near the newest", until: () => test.beside, then: () => {} },

            // A thread that leaves while it is open.
            ...rest("the thread to delete", () => {
                const next = test.shell.threads.threadId(test.rows.currentIndex + 1)
                test.key(Qt.Key_Delete)
                test.opened = next
            }),
            { what: "the older thread opens in its place", until: () => test.beside, then: () => {} },
            ...rest("after the delete", () => {
                check(test.onScreen(), "its message is on the screen")
                test.marked("after a delete")
                check(test.shell.readerActions.current.inInbox, "it is in the Inbox")
                test.key(Qt.Key_E)
            }),
            { what: "an archived thread stays open in its chat", until: () => test.beside && test.shell.readerActions.current?.inInbox === false,
              then: () => test.shell.readerActions.runOpen(test.opened, "inbox") },
            { what: "so does one that moves to another folder", until: () => test.beside && test.shell.readerActions.current?.inInbox === true,
              then: () => {
                  const next = test.shell.threads.threadId(test.rows.currentIndex + 1)
                  test.shell.readerActions.runOpen(test.opened, "spam")
                  test.opened = next
              } },
            { what: "spam leaves the chat, and the older thread opens", until: () => test.beside, then: () => {} },
            ...rest("after the spam", () => {
                test.marked("after spam")
                test.rows.contentY -= 2500
            }),
            ...rest("much older messages", () => test.openMessage(2)),
            { what: "a thread far up", until: () => test.beside, then: () => {
                const other = test.chat("groups", "Dana Fikri, Lina Haddad, Omar Farouk").key
                test.shell.openChat(other)
            } },
            { what: "another chat closes the thread", until: () => test.closed && test.shell.chatKey !== test.lina && test.shell.currentThread < 0,
              then: () => test.shell.navigateBack() },
            { what: "Back brings the chat and its thread", until: () => test.beside && test.shell.chatKey === test.lina, then: () => {} },
            ...rest("the chat is back", () => {
                check(test.onScreen(), "with its message on the screen")
                test.window.width = 1000
            }),

            // One page at a time.
            { what: "a medium window", until: () => test.shell.chatNarrow, then: () => test.shell.readerPaged ? test.key(Qt.Key_Escape) : undefined },
            { what: "the messages", until: () => test.shell.page === 1 && test.shell.listPane.visible, then: () => {} },
            ...rest("the messages in a medium window", () => { test.note(); test.openMessage(1) }),
            { what: "the thread takes their place", until: () => test.shell.readerPaged && test.shown && !test.shell.listPane.visible,
              then: () => test.click(test.tool("Back to chat"), "Back to chat") },
            { what: "back to the messages", until: () => test.shell.page === 1 && test.shell.listPane.visible, then: () => {} },
            ...rest("the medium window", () => { test.still("a medium window"); test.window.width = 700 }),
            { what: "a narrow window", until: () => test.shell.compact && test.shell.page === 1, then: () => {} },
            ...rest("the messages in a narrow window", () => { test.note(); test.openMessage(1) }),
            { what: "a thread is a page", until: () => test.shell.readerPaged && test.shown, then: () => {
                  test.click(test.tool("Back to chat"), "Back to chat")
              } },
            { what: "a page back", until: () => test.shell.page === 1 && test.shell.listPane.visible, then: () => {} },
            ...rest("the narrow window", () => { test.still("a narrow window"); test.marked("narrow"); test.openMessage(2) }),
            { what: "a thread to delete in a narrow window", until: () => test.shell.readerPaged && test.shown, then: () => test.key(Qt.Key_Delete) },
            { what: "it goes back to the messages", until: () => test.shell.page === 1 && test.shell.listPane.visible && test.shell.threads.rowOf(test.opened) < 0,
              then: () => test.click(test.find(test.pane, c => c.objectName === "chatBack"), "the way to the chats") },
            { what: "the chats", until: () => test.shell.page === 0 && test.chats.visible,
              then: () => {
                  test.shell.navigateForward()
                  test.window.width = 1440
              } },

            // Classic with a thread open, and its own full view.
            { what: "a wide window", until: () => !test.shell.paged && test.rows.visible && test.whole().length > 0, then: () => test.openMessage(1) },
            { what: "a thread before Classic", until: () => test.beside, then: () => test.shell.toggleFullView() },
            { what: "in full view", until: () => test.shell.readerPaged, then: () => test.shell.chatMode = false },
            { what: "Classic", until: () => test.pane === null && test.shell.listPane.visible && test.shell.thread !== null,
              then: () => {
                  check(!test.shell.fullView && test.shell.paneOpen, "Classic keeps its own full view and pane")
                  check(test.shell.listPane.listView.currentIndex === 0, "at its newest thread")
                  test.key(Qt.Key_J)
                  check(test.shell.listPane.listView.currentIndex === 1, "J goes down the list in Classic")
                  test.shell.chatMode = true
              } },
            { what: "Chat again", until: () => test.closed && test.shell.chatKey === test.lina && test.rows?.count > 0,
              then: () => {
                  check(test.shell.currentThread < 0, "with no thread open")
                  look.setValue("mailView", undefined)
              } }
        ]
    }
}
