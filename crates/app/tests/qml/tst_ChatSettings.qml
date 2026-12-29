import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"
import "../../../ui/tests/support/reveal.js" as Scroll

// Run by crates/app/tests/qml.rs. The choices of Chat in Settings › Appearance (docs/adr/0031), with
// real clicks and keys in the demo: each one reaches the open chat and the settings file at once, and
// a new window has them again. Enter in the box sends only where the person chose it, and never while
// an input method composes, held down, or with Shift.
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
        look.sync()
        composeFile.setValue("undoSend", 0)
        composeFile.sync()
        window = appWindow.createObject(test)
    }
    TestEvent { id: input }

    readonly property var parts: window?.contentItem.children[0].children ?? []
    readonly property var shell: parts.find(c => c.item && c.item.compose)?.item ?? null
    readonly property var settings: parts.find(c => c.item && c.item.removeDialog)?.item ?? null
    readonly property var flow: shell?.compose ?? null
    readonly property var box: shell?.chatBox ?? null
    readonly property var list: shell?.chatList ?? null
    readonly property string lina: "1/p/lina.haddad@example.com"
    property string machine
    property real machineThread: -1
    property int sent: 0
    property var seen: ({})

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function find(item, match) {
        for (const c of item.children) {
            if (!c.visible) continue
            const found = match(c) ? c : find(c, match)
            if (found) return found
        }
        return null
    }
    function named(item, name) { return find(item, c => c.objectName === name) }
    function click(item, what) {
        check(item !== null, what)
        if (item) input.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, -1)
    }
    function choose(control, option) {
        const found = find(named(settings.pages, control), c => c.clicked !== undefined && c.text === option)
        if (found) Scroll.reveal(found)
        click(found, control + ": " + option)
    }
    function key(k, modifiers = Qt.NoModifier) { input.keyClick(k, modifiers, -1) }
    function type(text) { for (const c of text) input.keyClickChar(c, Qt.NoModifier, -1) }
    function shows(key) { return shell?.chatActive && shell.chat.key === key && box.chat.key === key && shell.threads.threadCount > 0 }
    function entry() { return shell.chatPane.listView.itemAtIndex(0) }
    // From the model: a row that left the list is kept for reuse, and still says that it is visible.
    function section(name) {
        const rows = list.listView.model
        for (let i = 0; i < rows.count; ++i) if (rows.get(i).entryKey === "section:" + name) return rows.get(i)
        return null
    }
    // Every mail that left the box so far.
    Connections {
        target: test.flow?.sends ?? null
        function onRecordsChanged() {
            for (const r of test.flow.sends.records) if (!test.seen[r.key]) {
                test.seen[r.key] = true
                ++test.sent
            }
        }
    }
    function holds(text, what) {
        check(box.textArea.text === text && flow.chats.states[lina]?.text === text, what + ": the box has " + JSON.stringify(box.textArea.text))
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.list?.sections.automated.total > 0, then: () => {
                test.machine = test.list.sections.automated.chats[0].key
                check(!test.shell.chatFlat && !test.shell.chatCompact && !test.shell.chatThreadFull && test.shell.chatAutomated && !test.shell.chatEnterSends && test.shell.chatReads, "the defaults")
                check(test.section("automated") !== null, "Automated is in the list")
                test.shell.openChat(test.machine)
            } },
            { what: "an automated chat", until: () => test.shows(test.machine), then: () => {
                test.machineThread = test.shell.threads.threadId(0)
                test.shell.openChat(test.lina)
            } },

            // Enter adds a line, as before.
            { what: "a chat", until: () => test.shows(test.lina), then: () => {
                check(test.named(test.box, "chatSend").kbd === Keymap.hint("compose.send"), "the button names the shortcut")
                test.box.focusText()
                test.type("one")
                test.key(Qt.Key_Return)
                test.type("two")
                test.key(Qt.Key_Enter, Qt.KeypadModifier)
                test.holds("one\ntwo\n", "Enter adds a line")
                check(test.sent === 0, "Enter sent a mail")
                test.window.openSettingsSection("Appearance")
            } },

            // The settings.
            { what: "Settings", until: () => !!test.settings?.pages.themeControl.visible && !test.settings.pages.stack.busy, then: () => {
                test.choose("chatStyleControl", "Flat rows")
                test.choose("chatSpacingControl", "Compact")
                test.choose("chatThreadControl", "Full width")
                test.choose("chatReadControl", "Message opens")
                test.choose("chatEnterControl", "Sends")
                const automated = test.named(test.settings.pages, "chatAutomatedSwitch")
                Scroll.reveal(automated)
                test.click(automated, "Show Automated")
            } },
            { what: "each choice is in the app and in the file at once", until: () => test.shell.chatFlat && test.shell.chatCompact && test.shell.chatThreadFull
                  && !test.shell.chatAutomated && test.shell.chatEnterSends && look.value("chatStyle") === "flat" && look.value("chatSpacing") === "compact"
                  && !test.shell.chatReads && look.value("chatRead") === "message"
                  && look.value("chatThread") === "full" && look.value("chatEnter") === "send" && String(look.value("chatAutomated")) === "false",
              then: () => test.window.closeSettings() },
            { what: "the chat again", until: () => test.shell.visible && !test.settings.visible && test.shows(test.lina), then: () => {
                const row = test.entry()
                check(test.named(row, "chatEntry").mapToItem(row, 0, 0).x < 70, "a message starts at the left")
                check(test.named(row, "chatEntry").leftPadding === 0, "no bubble")
                check(test.find(test.list.listView, c => c.objectName === "chatRow").height === 48, "the chats are compact")
                check(test.section("automated") === null && test.section("people") !== null, "Automated is not in the list")
                test.list.search.text = "no-reply"
            } },
            { what: "Find a chat still finds it", until: () => test.section("automated") !== null, then: () => test.list.search.text = "" },

            // Enter sends.
            { what: "all chats again", until: () => test.section("people") !== null && test.section("automated") === null, then: () => {
                check(test.named(test.box, "chatSend").kbd === Keymap.hint("compose.sendWithEnter") && Keymap.hint("compose.sendWithEnter") === "Enter", "the button names Enter")
                test.box.focusText()
                test.key(Qt.Key_Return, Qt.ShiftModifier)
                test.type("three")
                test.holds("one\ntwo\n\nthree", "Shift Enter adds a line")
                const press = { key: Qt.Key_Return, modifiers: Qt.NoModifier, isAutoRepeat: false, accepted: false }
                test.box.pressed(press, true)
                check(!press.accepted, "Enter is the input method's while it composes")
                press.isAutoRepeat = true
                test.box.pressed(press, false)
                check(press.accepted, "a key held down adds no line")
                test.box.subjectField.forceActiveFocus()
                test.key(Qt.Key_Return)
                test.holds("one\ntwo\n\nthree", "Enter in the subject")
                check(test.sent === 0 && test.box.textArea.activeFocus, "Enter in the subject goes to the text and sends nothing")
                test.key(Qt.Key_Return)
            } },
            { what: "Enter sends", until: () => test.sent === 1 && test.box.textArea.text === "" && !test.box.sending, then: () => {
                check(test.box.textArea.activeFocus, "the person writes on")
                test.key(Qt.Key_Return)
                check(test.sent === 1 && test.box.textArea.text === "", "Enter in an empty box does nothing")
                test.type("four")
                test.key(Qt.Key_Return, Qt.ControlModifier)
            } },
            { what: "the shortcut sends too", until: () => test.sent === 2 && test.box.textArea.text === "" && !test.box.sending,
              then: () => test.click(test.named(test.entry(), "chatEntry"), "a message") },

            // The thread in place of the chat.
            { what: "a thread in full width", until: () => test.shell.page === 2 && test.shell.paged && test.shell.thread !== null && !test.shell.chatPane.visible,
              then: () => test.shell.leaveReader() },
            { what: "back to the chat", until: () => test.shell.page === 1 && test.shell.chatPane.visible,
              then: () => test.shell.openInboxNotification(1, test.machineThread, true) },
            { what: "a notification opens a hidden chat", until: () => test.shows(test.machine) && test.shell.page === 2 && test.shell.thread !== null, then: () => {
                check(test.section("automated") === null, "the list still leaves it out")
                test.settings.appearance.chatAutomated = true
            } },
            { what: "Automated shows again", until: () => test.section("automated") !== null, then: () => test.settings.appearance.chatAutomated = false },
            { what: "the open automated chat goes with it", until: () => test.shell.chat === null && test.shell.page === 1 && test.section("automated") === null, then: () => {
                test.window.close()
                test.window.destroy()
            } },

            // Read again from the file.
            { what: "the window is gone", until: () => !test.window, then: () => test.window = appWindow.createObject(test) },
            { what: "a new window", until: () => test.list?.sections.people.total > 0, then: () => {
                check(test.shell.chatFlat && test.shell.chatCompact && test.shell.chatThreadFull && !test.shell.chatAutomated && !test.shell.chatReads && test.shell.chatEnterSends, "the choices are kept")
                check(test.section("automated") === null, "Automated is still hidden")
                test.window.openSettingsSection("Appearance")
            } },
            { what: "Settings again", until: () => !!test.settings?.pages.themeControl.visible && !test.settings.pages.stack.busy, then: () => {
                check(test.named(test.settings.pages, "chatEnterControl").value === "send", "the control shows the choice")
                test.choose("chatEnterControl", "Adds a line")
                test.window.closeSettings()
                test.shell.openChat(test.lina)
            } },
            { what: "Enter adds a line again", until: () => test.shell.visible && !test.settings.visible && !test.shell.chatEnterSends && test.shows(test.lina), then: () => {
                // A new window counts its mails from the start.
                test.sent = 0
                test.seen = {}
                test.box.focusText()
                test.type("five")
                test.key(Qt.Key_Return)
                test.holds("five\n", "Enter adds a line at once")
                check(test.sent === 0, "Enter sent a mail")
                test.key(Qt.Key_Return, Qt.ControlModifier)
            } },
            { what: "and the shortcut sends", until: () => test.sent === 1 && test.box.textArea.text === "", then: () => {
                test.settings.appearance.mailView = "classic"
                test.window.openSettingsSection("Appearance")
            } },
            { what: "Classic", until: () => !test.shell.chatMode && !!test.settings?.pages.themeControl.visible && !test.settings.pages.stack.busy, then: () => {
                for (const name of ["chatStyleControl", "chatSpacingControl", "chatThreadControl", "chatAutomatedSwitch", "chatReadControl", "chatEnterControl"])
                    check(test.named(test.settings.pages, name) === null, name + " shows only in Chat")
                check(test.shell.paged === test.shell.compact, "Classic has its pane beside the list")
                for (const name of ["mailView", "chatStyle", "chatSpacing", "chatThread", "chatAutomated", "chatRead", "chatEnter"]) look.setValue(name, undefined)
                composeFile.setValue("undoSend", undefined)
            } }
        ]
    }
}
