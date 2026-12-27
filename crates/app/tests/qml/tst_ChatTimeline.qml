// env: HYPERBOX_DEMO_LONG_CHAT=1
import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. The messages of a chat (docs/adr/0031) on the real window, in a
// chat of more than 100 threads: what a message shows, the newest at the bottom, older mail that
// loads without a jump, and new mail that leaves the person where they read.
Item {
    id: test
    readonly property bool busy: driver.busy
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
    property var before: ({})
    property real moved: 0
    property int count: 0
    property real newest: -1
    property real read: -1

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
    function part(entry, name) { return find(entry, c => c.objectName === name) }
    function click(item, what, button = Qt.LeftButton) {
        check(!!item, what)
        if (item) input.mouseClick(item, item.width / 2, item.height / 2, button, Qt.NoModifier, -1)
    }
    function key(k) { input.keyClick(k, Qt.NoModifier, -1) }
    function chat(section, name) { return chats.sections[section].chats.find(c => chats.nameOf(c) === name) }
    function entry(subject) {
        for (let i = 0; i < rows.count; ++i)
            if (rows.itemAtIndex(i)?.subject === subject) return rows.itemAtIndex(i)
        return null
    }
    // The bottom edge in the view of each message on screen, by thread.
    function places() {
        const at = {}
        for (let i = 0; i < rows.count; ++i) {
            const item = rows.itemAtIndex(i)
            const y = item ? item.y + item.height - rows.contentY : -1
            if (item && y > 0 && item.y - rows.contentY < rows.height) at[item.model.threadId] = y
        }
        return at
    }
    // Each message that was on screen and still is has moved by `by`, not more and not less.
    function still(by, what) {
        const now = places()
        const both = Object.keys(now).filter(id => id in before)
        check(both.length > 0, what + ": a message stays on screen")
        for (const id of both)
            if (Math.abs(now[id] - before[id] - by) > 0.5) check(false, what + ": a message jumped by " + (now[id] - before[id] - by))
    }
    function atBottom() { return Math.abs(rows.itemAtIndex(0)?.y + rows.itemAtIndex(0)?.height + 12 - rows.contentY - rows.height) < 1 }
    function scroll(by) {
        before = places()
        const from = rows.contentY
        rows.contentY = Math.max(rows.originY, Math.min(12 - rows.height, from + by))
        moved = from - rows.contentY
    }

    readonly property var opening: [
        { what: "the chats", until: () => test.chats?.sections.people.total > 0 && !!test.chat("people", "Lina Haddad") && !!test.chat("groups", "Dana Fikri, Lina Haddad, Omar Farouk"),
          then: () => test.shell.openChat(test.chat("people", "Lina Haddad").key) },
        { what: "the chat opens", until: () => test.shell.chatActive && test.rows.count === 50 && test.rows.itemAtIndex(0) !== null,
          then: () => {
              check(test.atBottom(), "it opens at its newest message")
              check(!test.shell.listPane.contentItem.visible, "the thread list is not under it")
              const flight = test.entry("Flight change for Friday")
              check(flight.index === 0 && test.part(flight, "chatFrom").text === "Lina Haddad", "the newest message is last, with its sender")
              check(test.part(flight, "chatReplies").text === "2 replies" && test.part(flight, "chatText").text.startsWith("Booked the 6pm"), "the first message and its replies")
              check(test.part(flight, "chatTime").text.startsWith("Nov 3, "), "a message of an earlier day says the day, got " + test.part(flight, "chatTime").text)
              const own = test.entry("Hotel for the Lisbon trip")
              const bubble = item => test.part(item, "chatEntry").mapToItem(test.rows, 0, 0).x
              check(own.own && test.part(own, "chatFrom").text === "You" && bubble(own) > bubble(flight) + 100, "your own mail is on the right")
              check(test.part(own, "chatReplies") === null, "no replies, no count")
              const right = test.part(own, "chatEntry")
              check(Math.abs(right.mapToItem(test.rows, right.width, 0).x - test.rows.width + 20) < 1, "at the right edge")
              const passes = test.entry("Boarding passes")
              check(test.part(passes, "chatDayName")?.text === "Today" && test.part(own, "chatDay") === null, "a line before the first message of a day only")
              check(test.part(passes, "chatFile").name === "boarding-pass-sam.pdf", "the files")
              const none = test.entry("")
              check(test.part(none, "chatSubject").text === "(No subject)" && test.part(none, "chatEntryUnread") !== null, "a mail without a subject, not read")
          } }
    ]
    readonly property var older: [].concat(...Array.from({ length: 90 }, (_, i) => [
        { what: "up " + i, then: () => test.scroll(-430) },
        { what: "up " + i + " is at rest", then: () => { test.still(test.moved, "up " + i); test.count = Math.max(test.count, test.rows.count) } }
    ]))
    readonly property var newer: [].concat(...Array.from({ length: 90 }, (_, i) => [
        { what: "down " + i, then: () => test.scroll(430) },
        { what: "down " + i + " is at rest", then: () => test.still(test.moved, "down " + i) }
    ]))

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 6000
        steps: test.opening.concat(test.older).concat([
            { what: "all mail is there", until: () => test.part(test.rows.contentItem, "chatStart") !== null,
              then: () => check(test.count === test.shell.threads.threadCount && test.count > 100, "every thread loaded, got " + test.count) }
        ]).concat(test.newer).concat([
            { what: "back at the newest", then: () => { check(test.atBottom(), "the newest message again"); test.scroll(-700) } },
            { what: "the person reads older mail", then: () => {
                  test.newest = test.shell.threads.threadId(0)
                  test.before = test.places()
                  test.shell.threads.trash(test.newest)
              } },
            { what: "a message under the view leaves", until: () => test.shell.threads.rowOf(test.newest) < 0,
              then: () => {} },
            { what: "nothing moves", then: () => {
                  test.still(0, "a deleted message")
                  MailService.undoTrash(test.newest)
              } },
            { what: "new mail arrives", until: () => test.shell.threads.rowOf(test.newest) === 0, then: () => {} },
            { what: "it does not pull the person down", then: () => {
                  test.still(0, "new mail")
                  test.read = test.shell.threads.threadId(30)
                  test.shell.threads.setSending(JSON.stringify([{ thread: test.read, account: test.shell.chat.account, date: Math.floor(Format.now / 1000), snippet: "Yes.", files: false, messageId: "a@example.com", draftKey: "k" }]))
              } },
            { what: "an older thread gets a reply", until: () => test.shell.threads.rowOf(test.read) === 0, then: () => {} },
            { what: "it moves to the newest, and nothing on screen moves", then: () => {
                  test.still(0, "a reply")
                  test.shell.threads.setSending("[]")
              } },
            { what: "the thread goes back", until: () => test.shell.threads.rowOf(test.read) > 0, then: () => {} },
            { what: "nothing moves again", then: () => {
                  test.still(0, "a reply that is taken back")
                  test.window.width = 1300
              } },
            { what: "narrower", then: () => {} },
            { what: "narrower at rest", then: () => { test.still(0, "narrower"); test.window.width = 1440 } },
            { what: "wider", then: () => {} },
            { what: "wider at rest", then: () => { test.still(0, "wider"); test.pane.showNewest() } },
            { what: "at the newest", then: () => {
                  check(test.atBottom(), "at the newest message")
                  test.window.height = 700
              } },
            { what: "a lower window", then: () => {} },
            { what: "it hides the oldest messages, not the newest", then: () => {
                  check(test.atBottom(), "the newest message in a lower window")
                  test.scroll(-700)
              } },
            { what: "up in a lower window", then: () => {
                  test.before = test.places()
                  test.window.height = 900
              } },
            { what: "a higher window", then: () => {} },
            { what: "it shows older messages above", then: () => {
                  test.still(200, "a higher window")
                  test.pane.showNewest()
                  test.shell.threads.trash(test.newest)
              } },
            { what: "it leaves", until: () => test.shell.threads.rowOf(test.newest) < 0, then: () => {} },
            { what: "the next one is the newest", then: () => {
                  check(test.atBottom(), "the next message takes its place")
                  MailService.undoTrash(test.newest)
              } },
            { what: "new mail at the newest", until: () => test.shell.threads.rowOf(test.newest) === 0, then: () => {} },
            { what: "it shows at once", then: () => {
                  check(test.atBottom(), "new mail shows while the newest message does")
                  // The oldest message on screen is the chosen one.
                  test.shell.listPane.listView.currentIndex = Object.keys(test.places()).length - 1
                  test.window.height = 600
              } },
            { what: "a much lower window", then: () => {} },
            { what: "the chosen message stays on screen", then: () => {
                  const item = test.rows.currentItem
                  check(!!item && item.y >= test.rows.contentY - 1 && item.y + item.height <= test.rows.contentY + test.rows.height + 1, "the chosen message in a lower window")
              } }
        ])
    }
}
