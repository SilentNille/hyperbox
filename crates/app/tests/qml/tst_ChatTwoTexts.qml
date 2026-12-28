import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. Two saved texts for one address (docs/adr/0031): a merged chat had
// both, and its choice of the address gave them the same one. After Separate, where Enter sends, the
// second text never comes to the box in the place of the first: the person writes on, and the next
// Enter would send it.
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
        look.setValue("chatEnter", "send")
        look.sync()
        composeFile.setValue("undoSend", 0)
        composeFile.sync()
        window = appWindow.createObject(test)
    }
    TestEvent { id: input }

    readonly property var shell: (window?.contentItem.children[0].children ?? []).find(c => c.item && c.item.compose)?.item ?? null
    readonly property var flow: shell?.compose ?? null
    readonly property var box: shell?.chatBox ?? null
    // The merged chat has the key of the first one: Separate goes from it to the other one.
    readonly property string karim: "1/p/karim.mansour@example.org"
    readonly property string lina: "1/p/lina.haddad@example.com"
    property real since: 0

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function type(text) { for (const c of text) input.keyClickChar(c, Qt.NoModifier, -1) }
    function shows(key) { return !!shell?.chatActive && shell.chat.key === key && box.chat.key === key && shell.chatRowsIn }
    function saved() { return JSON.parse(Composer.draftsJson).filter(d => d.chat === lina) }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.shell?.chatList?.book.has(test.lina) && test.shell.chatList.book.has(test.karim), then: () => test.shell.openChat(test.karim) },
            { what: "a text for one", until: () => test.shows(test.karim), then: () => {
                test.box.focusText()
                test.type("First")
                test.shell.openChat(test.lina)
            } },
            { what: "a text for the other", until: () => test.shows(test.lina), then: () => {
                test.box.focusText()
                test.type("Second")
                test.shell.mergeChats(test.shell.chat, test.karim)
            } },
            { what: "one chat", until: () => test.shell.chat?.addresses.length === 2 && test.box.textArea.text === "First",
              then: () => test.flow.chats.choose(test.shell.chat, test.shell.chat.addresses.find(w => w.key === test.lina)) },
            { what: "both are saved for one address", until: () => test.saved().length === 2 && Object.keys(test.flow.writes).length === 0, then: () => test.shell.separateChat(test.shell.chat) },
            { what: "her chat", until: () => test.shows(test.lina) && test.shell.chat.addresses.length === 0, then: () => {
                test.check(test.box.textArea.text === "First", "the text that was there first, got " + test.box.textArea.text)
                test.box.focusText()
                input.keyClick(Qt.Key_Return, Qt.NoModifier, -1)
            } },
            { what: "it left", until: () => !test.box.sending && test.box.textArea.text !== "First", then: () => test.since = Date.now() },
            { what: "the second text does not come", until: () => {
                if (test.box.textArea.text !== "") throw new Error("the box has " + test.box.textArea.text)
                return Date.now() - test.since > 1000
            }, then: () => {
                test.check(test.box.textArea.activeFocus, "the person writes on")
                test.check(test.saved().length === 1, "the second text is in Drafts, got " + JSON.stringify(test.saved()))
                test.shell.openChat(test.karim)
            } },
            { what: "another chat", until: () => test.shows(test.karim), then: () => test.shell.openChat(test.lina) },
            { what: "it shows when the chat opens again", until: () => test.shows(test.lina) && test.box.textArea.text === "Second", then: () => {
                for (const name of ["mailView", "chatEnter", "chatMerges"]) look.setValue(name, undefined)
                composeFile.setValue("undoSend", undefined)
            } },
        ]
    }
}
