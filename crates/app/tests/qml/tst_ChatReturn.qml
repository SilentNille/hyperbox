// env: HYPERBOX_DEMO_LONG_CHAT=1
import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. The ways out of a chat and back (docs/adr/0031) on the real
// window: a chat chosen during a search shows, the same one too; no message looks chosen then; and
// the keyboard goes with the person to a folder, also from the filter and from a chat that went away.
Item {
    id: test
    readonly property bool busy: driver.busy
    property int timeout: 40000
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

    function check(ok, what) {
        if (!ok) console.error("FAIL: " + what)
    }
    function find(item, match) {
        for (const c of item.children) {
            if (!c.visible) continue
            const found = match(c) ? c : find(c, match)
            if (found) return found
        }
        return null
    }
    function clickChat(name) {
        const row = find(chats.listView, c => c.objectName === "chatRow" && c.fullName === name)
        check(!!row, "the chat " + name)
        if (row) input.mouseClick(row, row.width / 2, row.height / 2, Qt.LeftButton, Qt.NoModifier, -1)
    }
    function key(k) { input.keyClick(k, Qt.NoModifier, -1) }
    function searchFor(text) {
        shell.focusSearch()
        shell.listPane.search.text = text
    }
    function shows(name) { return shell.chatActive && pane.name === name && pane.listView.count === shell.threads.rowCount() && pane.listView.count > 0 }
    // The item with the focus is on the screen and in `place`.
    function focusIn(place) {
        const f = window.activeFocusItem
        return !!f && f.visible && shell.inside(f, place)
    }
    function unmarked(what) {
        check(shell.currentThread < 0 && pane.listView.currentIndex < 0, what + ": no message is chosen, got " + pane.listView.currentIndex)
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        steps: [
            { what: "the chats", until: () => test.chats?.sections.people.total > 0 && test.chats.listView.count > 3, then: () => test.clickChat("Lina Haddad") },
            { what: "a chat", until: () => test.shows("Lina Haddad"), then: () => test.searchFor("plan") },
            { what: "a search from it", until: () => test.shell.threads.searching && !test.shell.chatActive, then: () => test.clickChat("Omar Farouk") },
            { what: "another chat ends the search and shows", until: () => test.shows("Omar Farouk") && !test.shell.threads.searching,
              then: () => {
                  test.unmarked("another chat")
                  test.searchFor("plan")
              } },
            { what: "a second search", until: () => test.shell.threads.searching, then: () => test.clickChat("Omar Farouk") },
            { what: "the same chat ends it too", until: () => test.shows("Omar Farouk") && !test.shell.threads.searching,
              then: () => {
                  test.unmarked("the same chat")
                  test.shell.focusList()
                  test.key(Qt.Key_G)
                  test.key(Qt.Key_S)
              } },
            { what: "Starred has the keyboard", until: () => !test.shell.chatsShown && test.focusIn(test.shell.listPane), then: () => test.shell.showFolders(false) },
            { what: "the chat again", until: () => test.shows("Omar Farouk"), then: () => {
                  test.chats.search.input.forceActiveFocus()
                  test.shell.go(-1, "sent", "")
              } },
            { what: "Sent takes it from the filter", until: () => !test.shell.chatsShown && test.focusIn(test.shell.listPane) && test.shell.mailKeys,
              then: () => test.shell.showFolders(false) },
            { what: "the chat with one thread", until: () => test.shows("Omar Farouk"), then: () => {
                  check(test.shell.threads.rowCount() === 1, "one thread")
                  test.key(Qt.Key_Return)
                  test.key(Qt.Key_Up)
                  test.key(Qt.Key_Delete)
              } },
            { what: "it went away, and the list has the keyboard", until: () => test.shell.chat === null && test.focusIn(test.shell.listPane),
              then: () => {
                  test.chats.search.input.forceActiveFocus()
                  test.shell.go(-1, "sent", "")
              } },
            { what: "Sent takes it from the filter without a chat too", until: () => !test.shell.chatsShown && test.focusIn(test.shell.listPane) && test.shell.mailKeys,
              then: () => look.setValue("mailView", undefined) }
        ]
    }
}
