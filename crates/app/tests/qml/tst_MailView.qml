import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"
import "../../../ui/tests/support/reveal.js" as Scroll

// Run by crates/app/tests/qml.rs. Settings › Appearance › Mail view on the real window in the demo:
// Classic is the default; a click on Chat and on Classic reaches the open mail at once and the
// settings file; a chat still opens a thread in Chat; and a window made again starts with the
// choice.
Item {
    id: test
    readonly property bool busy: driver.busy
    property var window: null
    Settings { id: look; location: AppInfo.settingsFile; category: "appearance" }
    Component { id: appWindow; Main { width: 1280; height: 800 } }
    Component.onCompleted: window = appWindow.createObject(test)
    TestEvent { id: input }

    readonly property var parts: window?.contentItem.children[0].children ?? []
    readonly property var shell: parts.find(c => c.item && c.item.compose)?.item ?? null
    readonly property var settings: parts.find(c => c.item && c.item.removeDialog)?.item ?? null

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
    // Found once in a step, never a binding (tst_Settings).
    function control() {
        return find(settings.pages, c => c.objectName === "mailViewControl")
    }
    function choose(name) {
        const option = find(control(), c => c.clicked !== undefined && c.text === name)
        check(option !== null, "the choice " + name)
        if (!option) return
        Scroll.reveal(option)
        input.mouseClick(option, option.width / 2, option.height / 2, Qt.LeftButton, Qt.NoModifier, -1)
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 5000
        steps: [
            { what: "the mail loads", until: () => test.shell?.threads.threadCount > 4,
              then: () => {
                  check(!test.shell.chatMode, "Classic is the default")
                  test.window.openSettingsSection("Appearance")
              } },
            { what: "the choice shows", until: () => !!test.settings?.pages.themeControl.visible && !test.settings.pages.stack.busy,
              then: () => {
                  check(test.control().value === "classic", "the control shows Classic")
                  // A value from another version.
                  test.settings.appearance.mailView = "other"
                  check(test.control().value === "classic" && !test.shell.chatMode, "an unknown value is Classic")
                  test.choose("Chat")
              } },
            { what: "Chat reaches the open mail and the file at once",
              until: () => test.shell.chatMode && look.value("mailView", "") === "chat",
              then: () => {
                  check(test.control().value === "chat", "the control shows Chat")
                  test.choose("Classic")
              } },
            { what: "Classic comes back at once",
              until: () => !test.shell.chatMode && look.value("mailView", "") === "classic",
              then: () => test.choose("Chat") },
            { what: "Chat again", until: () => test.shell.chatMode && look.value("mailView", "") === "chat",
              then: () => test.window.closeSettings() },
            { what: "the mail is back", until: () => test.shell.visible && !test.settings.visible,
              then: () => test.shell.openChat(test.shell.chatList.sections.people.chats[0].key) },
            { what: "a chat", until: () => test.shell.threads.threadCount > 0 && !!test.shell.chatPane.listView.itemAtIndex(0),
              then: () => {
                  const row = test.find(test.shell.chatPane.listView.itemAtIndex(0), c => c.objectName === "chatEntry")
                  input.mouseClick(row, row.width / 2, row.height / 2, Qt.LeftButton, Qt.NoModifier, -1)
              } },
            { what: "a thread opens in Chat", until: () => test.shell.thread !== null && test.shell.chosenThread === test.shell.threads.threadId(0),
              then: () => {
                  test.window.close()
                  test.window.destroy()
              } },
            { what: "the window is gone", until: () => !test.window,
              then: () => test.window = appWindow.createObject(test) },
            { what: "a new window starts in Chat, with the last chat", until: () => test.shell?.threads.threadCount > 0 && test.shell.chat !== null,
              then: () => {
                  check(test.shell.chatMode && !test.shell.paneOpen && test.shell.chatKey === test.shell.chatList.sections.people.chats[0].key, "the choice is kept")
                  // Back to the default, for the next test in the same settings folder.
                  look.setValue("mailView", undefined)
              } }
        ]
    }
}
