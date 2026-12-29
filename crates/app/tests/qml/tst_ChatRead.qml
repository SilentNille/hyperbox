// env: HYPERBOX_DEMO_SHARED_THREAD=1
import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. When a chat is read (docs/adr/0031), in the demo: not when it
// opens by itself at the start or an agent opens it, but when the person clicks it; the dots stay
// until they leave it; mail that gets unread while it shows; Mark as unread wins; the setting for
// each message; and another chat with mail of the same thread stays unread.
Item {
    id: test
    readonly property bool busy: driver.busy
    property int timeout: 60000
    property var window: null
    Settings { id: look; location: AppInfo.settingsFile; category: "appearance" }
    Settings { id: place; location: AppInfo.settingsFile; category: "window" }
    Component { id: appWindow; Main { width: 1440; height: 900 } }
    Component.onCompleted: {
        look.setValue("mailView", "chat")
        look.sync()
        place.setValue("lastChat", nora)
        place.sync()
        window = appWindow.createObject(test)
    }
    TestEvent { id: input }

    readonly property var parts: window?.contentItem.children[0].children ?? []
    readonly property var shell: parts.find(c => c.item && c.item.compose)?.item ?? null
    readonly property var settings: parts.find(c => c.item && c.item.removeDialog)?.item ?? null
    readonly property var book: shell?.chatList?.book ?? null
    readonly property var pane: shell?.chatPane ?? null
    readonly property string nora: "1/p/nora@customer.example.net"
    readonly property string ben: "1/p/ben@example.org"
    readonly property string lina: "1/p/lina.haddad@example.com"
    property real thread: -1
    property real since: 0

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function rested(ms) { return Date.now() - since > ms }
    function find(item, match) {
        for (const c of item?.children ?? []) {
            if (!c.visible) continue
            const found = match(c) ? c : find(c, match)
            if (found) return found
        }
        return null
    }
    function shows(chat) { return !!shell?.chatActive && shell.chat.key === chat && shell.chatRowsIn && shell.threads.rowCount() > 0 }
    function unread(chat) { return JSON.parse(book.unreadIn(chat)).length }
    function dot() { return find(pane.listView.itemAtIndex(0), c => c.objectName === "chatEntryUnread") !== null }
    function click(chat) {
        const row = find(shell.chatList.listView, c => c.objectName === "chatRow" && c.chat === chat)
        check(row !== null, "the row of " + chat)
        if (row) input.mouseClick(row, row.width / 2, row.height / 2, Qt.LeftButton, Qt.NoModifier, -1)
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the last chat opens at the start", until: () => test.shows(test.nora), then: () => {
                test.thread = test.shell.threads.threadId(0)
                test.since = Date.now()
            } },
            { what: "a while", until: () => test.rested(1500), then: () => {
                test.check(test.unread(test.nora) === 1 && test.dot(), "nobody opened it: it stays unread")
                test.shell.openChat(test.ben, -1, false)
            } },
            { what: "an agent opens a chat", until: () => test.shows(test.ben), then: () => test.since = Date.now() },
            { what: "a while", until: () => test.rested(1500), then: () => {
                test.check(test.unread(test.ben) === 1, "the person did not open it")
                test.click(test.nora)
            } },
            { what: "a click reads it", until: () => test.shows(test.nora) && test.shell.chat.unread === 0, then: () => {
                test.check(test.shell.currentThread < 0, "no message is open")
                test.check(test.dot(), "its dot stays")
                test.check(test.unread(test.ben) === 1, "the other person's mail of the same thread is not read")
                // As new mail does: unread, and not by the person.
                MailService.setUnread(test.thread, true, test.nora)
            } },
            { what: "unread mail while it shows", until: () => test.shell.chat.unread === 1 },
            { what: "is read too", until: () => test.shell.chat.unread === 0, then: () => {
                test.check(test.dot(), "with its dot")
                test.shell.readerActions.runOpen(test.thread, "unread")
                test.since = Date.now()
            } },
            { what: "Mark as unread", until: () => test.rested(1500) && test.shell.chat.unread === 1, then: () => test.click(test.lina) },
            { what: "another chat", until: () => test.shows(test.lina), then: () => {
                test.check(test.unread(test.nora) === 1, "it stays unread")
                test.click(test.nora)
            } },
            { what: "opened again", until: () => test.shows(test.nora) && test.unread(test.nora) === 0, then: () => test.click(test.lina) },
            { what: "leave it", until: () => test.shows(test.lina), then: () => test.click(test.nora) },
            { what: "come back", until: () => test.shows(test.nora), then: () => {
                test.check(!test.dot(), "the dot is gone")
                test.window.openSettingsSection("Appearance")
            } },
            { what: "Settings", until: () => !!test.settings?.visible, then: () => {
                test.settings.appearance.chatRead = "message"
                test.window.closeSettings()
            } },
            { what: "the chats again", until: () => test.shell.visible && !test.settings.visible && !test.shell.chatReads, then: () => {
                test.click(test.ben)
            } },
            { what: "each message", until: () => test.shows(test.ben), then: () => test.since = Date.now() },
            { what: "a while more", until: () => test.rested(1500), then: () => {
                test.check(test.unread(test.ben) === 1, "the chat opened, its message did not")
                test.pane.threadOpened(0)
            } },
            { what: "the message opens", until: () => test.unread(test.ben) === 0 && !test.dot(),
              then: () => test.shell.readerActions.runOpen(test.thread, "unread") },
            { what: "marked as unread", until: () => test.unread(test.ben) === 1 && test.dot(), then: () => {
                for (const name of ["mailView", "chatRead"]) look.setValue(name, undefined)
                place.setValue("lastChat", undefined)
            } }
        ]
    }
}
