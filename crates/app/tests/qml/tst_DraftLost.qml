import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. A draft whose server copy another app sent or deleted, in the box
// of a chat and in the sheet: it says so, Send asks first, Enter goes back with the text in its place,
// and Send anyway sends it. A saved draft still says so when it opens again. The engine finds the
// loss (crates/sync/tests/draft_lost.rs); here the draft has its mark from the start.
Item {
    id: test
    readonly property bool busy: driver.busy
    property int timeout: 40000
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
    readonly property var chats: flow?.chats ?? null
    readonly property var sheet: flow?.sheet ?? null
    readonly property var box: shell?.chatBox ?? null
    readonly property var dialog: flow?.sendCheck ?? null
    readonly property var outbox: JSON.parse(Composer.outboxJson || "[]")
    readonly property string lina: "1/p/lina.haddad@example.com"
    property string saved

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function key(k, modifiers = Qt.NoModifier) { input.keyClick(k, modifiers, -1) }
    function find(item, match) {
        for (const c of item?.children ?? []) {
            if (!c.visible) continue
            const found = match(c) ? c : find(c, match)
            if (found) return found
        }
        return null
    }
    function named(item, name) { return find(item, c => c.objectName === name) }
    function click(item, what) {
        check(!!item, what + " shows")
        if (item) input.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, -1)
    }
    function button(label) { return find(dialog.contentItem, i => i.text === label && i.clicked !== undefined) }
    function asks(what) {
        check(dialog.details[0] === flow.lostText, what + ": the question, got " + JSON.stringify(dialog.details))
        check(button("Go back")?.activeFocus, what + ": Go back has the focus")
        check(outbox.length === 0, what + ": nothing is sent")
    }
    function banner() { return named(sheet.contentItem, "editorNotice") }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.shell?.chatList?.sections.people.total > 0, then: () => test.shell.openChat(test.lina) },
            { what: "a chat", until: () => test.shell.chatActive && test.box.chat?.key === test.lina, then: () => {
                test.chats.write(test.shell.chat, { text: "Meet at noon.", subject: "" })
                test.check(!test.named(test.box, "chatLost"), "a draft with its copy says nothing")
                test.chats.put(test.lina, Object.assign({}, test.chats.states[test.lina], { lost: true }))
            } },
            { what: "the box says it", until: () => test.named(test.box, "chatLost")?.text === test.flow.lostText,
              then: () => test.click(test.named(test.box, "chatSend"), "Send") },
            { what: "Send asks", until: () => test.dialog.opened, then: () => {
                test.asks("the box")
                test.key(Qt.Key_Return)
            } },
            { what: "Enter goes back", until: () => !test.dialog.visible, then: () => {
                test.check(test.box.textArea.text === "Meet at noon." && test.outbox.length === 0, "the text stays and is not sent")
                test.click(test.named(test.box, "chatSend"), "Send")
            } },
            { what: "Send asks again", until: () => test.dialog.opened, then: () => test.click(test.button("Send anyway"), "Send anyway") },
            { what: "Send anyway sends it", until: () => !test.dialog.visible && test.outbox.length === 1 && test.box.textArea.text === "",
              then: () => test.flow.undo(test.outbox[0].id) },
            { what: "Undo brings it back, and it still says so", until: () => test.box.textArea.text === "Meet at noon." && test.outbox.length === 0
                  && !!test.named(test.box, "chatLost"),
              then: () => {
                  test.chats.write(test.shell.chat, { text: "", subject: "" })
                  test.flow.newMessage()
              } },

            { what: "the sheet", until: () => test.sheet.opened, then: () => {
                test.flow.editRecipients(false, [{ name: "Jo", email: "jo@example.com", invalid: false }], "to")
                test.sheet.subject = "Travel plans"
                test.sheet.bodyEditor.insert(0, "Meet at noon.")
                test.check(!test.banner(), "a draft with its copy says nothing")
                test.flow.sheetState = Object.assign({}, test.flow.sheetState, { lost: true })
                test.saved = test.flow.sheetState.draftId
            } },
            { what: "the sheet says it", until: () => test.banner()?.text === test.flow.lostText, then: () => {
                test.check(test.banner().action === "" && test.banner().tone === "warning", "a warning with no action")
                test.sheet.close()
            } },
            { what: "the saved draft", until: () => !test.sheet.visible && test.flow.savedDraft(test.saved), then: () => {
                test.flow.toast.close()
                test.flow.resumeDraft(test.saved)
            } },
            { what: "it says it when it opens again", until: () => test.sheet.opened && test.banner()?.text === test.flow.lostText,
              then: () => {
                  test.sheet.bodyEditor.forceActiveFocus()
                  test.key(Qt.Key_Return, Qt.ControlModifier)
              } },
            { what: "the sheet asks", until: () => test.dialog.opened, then: () => {
                test.asks("the sheet")
                test.click(test.button("Go back"), "Go back")
            } },
            { what: "Go back keeps the sheet", until: () => !test.dialog.visible, then: () => {
                test.check(test.sheet.opened && test.outbox.length === 0 && test.sheet.bodyEditor.content().text === "Meet at noon.",
                           "the text stays")
                test.sheet.discardClicked()
            } },
            { what: "discarded", until: () => !test.sheet.visible && !test.flow.savedDraft(test.saved) },
        ]
    }
}
