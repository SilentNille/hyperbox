// env: HYPERBOX_DEMO_LONG_CHAT=1
import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. What a person does in a chat (docs/adr/0031), on the real window:
// a click on a message and the keys open its thread in the reader, its menu, the search and back,
// the button to the newest message, a group, an automated sender, the states, and a narrow window.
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
    property real newest: -1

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
    function named(name) { return find(window.contentItem, c => c.objectName === name) }
    function part(index, name) { return find(rows.itemAtIndex(index), c => c.objectName === name) }
    function click(item, what, button = Qt.LeftButton) {
        check(!!item, what)
        if (item) input.mouseClick(item, item.width / 2, item.height / 2, button, Qt.NoModifier, -1)
    }
    function key(k) { input.keyClick(k, Qt.NoModifier, -1) }
    function chat(section, name) { return chats.sections[section].chats.find(c => chats.nameOf(c) === name) }
    function shows(count) { return shell.chatActive && !pane.loading && rows.count === count && rows.itemAtIndex(0) !== null }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 6000
        steps: [
            { what: "the chats", until: () => test.chats?.sections.automated.total > 0 && !!test.chat("people", "Lina Haddad") && !!test.chat("groups", "Dana Fikri, Lina Haddad, Omar Farouk"),
              then: () => test.shell.openChat(test.chat("people", "Lina Haddad").key) },
            { what: "a chat", until: () => test.shows(50), then: () => test.click(test.part(1, "chatEntry"), "a message") },
            { what: "a click opens its thread in the reader", until: () => test.shell.paneOpen && test.shell.thread !== null && test.shell.currentThread === test.shell.threads.threadId(1),
              then: () => {
                  check(test.shell.listPane.visible && test.rows.visible && test.shell.readerPane.visible, "the reader is beside the chat")
                  check(test.rows.itemAtIndex(1).current && !test.rows.itemAtIndex(0).current, "the message is marked")
                  check(test.rows.activeFocus && !test.rows.keyed, "the messages have the focus, with no ring after a click")
                  test.key(Qt.Key_Down)
              } },
            { what: "Down goes to the newer message, and the reader follows", until: () => test.shell.thread !== null && test.shell.currentThread === test.shell.threads.threadId(0),
              then: () => {
                  check(test.rows.keyed, "the ring shows with the keys")
                  test.shell.closePane()
              } },
            { what: "the pane closes", until: () => !test.shell.paneOpen,
              then: () => {
                  test.shell.focusRegion(1)
                  test.shell.focusRegion(-1)
                  check(test.rows.activeFocus, "F6 goes to the messages, got " + test.window.activeFocusItem)
                  test.key(Qt.Key_Up)
                  test.key(Qt.Key_Up)
                  check(test.rows.currentIndex === 2 && !test.shell.paneOpen, "Up goes to older messages and opens nothing")
                  test.key(Qt.Key_Return)
              } },
            { what: "Enter opens the thread", until: () => test.shell.paneOpen && test.shell.thread !== null && test.shell.currentThread === test.shell.threads.threadId(2),
              then: () => {
                  test.shell.closePane()
                  test.click(test.part(0, "chatEntry"), "its menu", Qt.RightButton)
              } },
            { what: "a right click shows the message's menu", until: () => test.shell.readerActions.menu.visible,
              then: () => {
                  check(test.shell.readerActions.menuThread === test.shell.threads.threadId(0), "for its thread")
                  check(!test.shell.paneOpen, "and opens nothing")
                  test.shell.readerActions.dismiss()
              } },
            { what: "the menu closes", until: () => !test.shell.readerActions.menu.visible,
              then: () => test.click(test.named("chatSearch"), "Search mail") },
            { what: "the search takes the pane's place", until: () => !test.shell.chatActive && test.shell.listPane.search.input.activeFocus && test.shell.listPane.contentItem.visible,
              then: () => {
                  // The first closes the suggestions, as in Classic.
                  test.key(Qt.Key_Escape)
                  test.key(Qt.Key_Escape)
              } },
            { what: "Esc brings the chat back", until: () => test.shows(50) && test.rows.activeFocus,
              then: () => {
                  check(test.named("chatNewest") === null, "no way to the newest message where it shows")
                  test.newest = test.shell.threads.threadId(0)
                  MailService.setUnread(test.newest, true, "")
                  test.shell.threads.trash(test.newest)
              } },
            { what: "the newest leaves", until: () => test.shell.threads.rowOf(test.newest) < 0, then: () => {} },
            { what: "the person reads older mail", then: () => test.rows.contentY -= 900 },
            { what: "the way to the newest", until: () => test.named("chatNewest") !== null,
              then: () => {
                  check(test.find(test.named("chatNewest"), c => c.text === "Newest") !== null, "nothing new")
                  MailService.undoTrash(test.newest)
              } },
            { what: "new mail says so", until: () => test.shell.threads.rowOf(test.newest) === 0 && test.find(test.named("chatNewest"), c => c.text === "New mail") !== null,
              then: () => test.click(test.find(test.named("chatNewest"), c => c.text === "New mail"), "New mail") },
            { what: "it goes there", until: () => test.named("chatNewest") === null && test.rows.atNewest,
              then: () => {
                  check(test.rows.itemAtIndex(0).threadId === test.newest && test.part(0, "chatEntryUnread") !== null, "the new mail shows")
                  // Farther than the list itself fetches (its cache, 320 px).
                  test.rows.contentY = test.rows.originY + test.rows.height * 0.8
              } },
            { what: "older mail loads before its place shows", until: () => test.rows.count > 50,
              then: () => {
                  check(test.rows.contentY - test.rows.originY > test.rows.height, "above the view")
                  test.shell.openChat(test.chat("groups", "Dana Fikri, Lina Haddad, Omar Farouk").key)
              } },
            { what: "a group", until: () => test.shows(5),
              then: () => {
                  check(test.rows.atNewest, "at its newest message, wherever the chat before was")
                  check(test.named("chatTitle").text === "Dana Fikri, Lina Haddad, Omar Farouk", "its names")
                  check(test.named("chatSubtitle").text === "4 people" && test.find(test.pane, c => c.text === "Gmail ·") !== null, "how many people")
                  const names = [0, 1, 2, 3, 4].map(i => test.part(i, "chatFrom")?.text)
                  check(names.join() === "Lina Haddad,You,Omar Farouk,Dana Fikri,Lina Haddad", "who wrote each message, got " + names)
                  check(test.named("chatStart") !== null, "all of its mail is here")
                  test.shell.openChat(test.chat("people", "Lina Haddad").key)
              } },
            { what: "the chat before", until: () => test.shows(50),
              then: () => {
                  check(test.rows.atNewest, "at its newest message again")
                  test.shell.openChat(test.chats.sections.automated.chats[0].key)
              } },
            { what: "an automated sender", until: () => test.shell.chat?.section === "automated" && test.shows(test.shell.threads.threadCount) && test.rows.count > 0,
              then: () => {
                  check(test.part(0, "chatSubject").text !== "" && test.part(0, "chatFrom").text === test.named("chatTitle").text, "its mail")
                  // States that the demo cannot make in a chat.
                  check(test.pane.notice === test.shell.banner && test.named("chatNotice") === null, "the account has no problem")
                  test.shell.banner.text = "No connection."
                  test.shell.banner.shown = true
              } },
            { what: "an account that is offline", until: () => test.named("chatNotice")?.height >= 40,
              then: () => {
                  check(test.named("chatNotice").text === "No connection.", "the banner says why")
                  test.shell.banner.shown = false
                  test.pane.model = null
                  test.pane.loading = true
              } },
            { what: "loading", until: () => test.named("chatLoading") !== null && test.named("chatNotice") === null,
              then: () => {
                  check(test.named("chatEmpty") === null, "loading is not empty")
                  test.pane.loading = false
                  check(test.named("chatEmpty")?.title === "No messages here" && test.named("chatLoading") === null, "empty")
                  test.pane.error = "The disk is full."
                  check(test.named("chatEmpty").title === "The messages did not load", "an error")
                  test.window.width = 700
                  test.shell.navigateBack()
              } },
            { what: "a narrow window", until: () => test.shell.compact && test.shell.chat?.section === "people", then: () => test.shell.showPage(0) },
            { what: "the chats are a page", until: () => test.shell.page === 0, then: () => test.shell.openChat(test.chat("people", "Lina Haddad").key) },
            { what: "a chat is a page", until: () => test.shell.page === 1 && test.shell.chatActive && test.named("chatBack") !== null,
              then: () => {
                  check(test.rows.activeFocus && !test.rows.keyed, "the messages have the focus, with no ring after a click")
                  look.setValue("mailView", undefined)
              } }
        ]
    }
}
