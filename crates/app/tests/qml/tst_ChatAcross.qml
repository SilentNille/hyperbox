// env: HYPERBOX_DEMO_STATE=send-copy
import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. One person in two accounts in one chat (docs/adr/0031), on the real
// window: Merge with…, the account that each mail is from, before the text and in the middle of it, a
// reply, a restart and Separate. Who got each mail, and from which account, is read back from the
// server's copy.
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
        composeFile.setValue("undoSend", 0)
        composeFile.sync()
        window = appWindow.createObject(test)
    }
    TestEvent { id: input }

    readonly property var parts: window?.contentItem.children[0].children ?? []
    readonly property var shell: parts.find(c => c.item && c.item.compose)?.item ?? null
    readonly property var flow: shell?.compose ?? null
    readonly property var box: shell?.chatBox ?? null
    readonly property var book: shell?.chatList?.book ?? null
    readonly property string lina: "lina.haddad@example.com"
    readonly property string one: "1/p/" + lina
    readonly property string two: "2/p/" + lina
    readonly property var picker: shell?.mergePicker ?? null
    readonly property var addresses: box?.addressMenu ?? null
    // The own address and the name of an account.
    function own(account) { return flow.accounts.find(a => a.id === account).address }
    function nameOf(account) { return flow.accounts.find(a => a.id === account).name }

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function key(k, modifiers = Qt.NoModifier) { input.keyClick(k, modifiers, -1) }
    function type(text) { for (const c of text) input.keyClickChar(c, Qt.NoModifier, -1) }
    function find(item, name) {
        for (const c of item?.children ?? []) {
            const found = !c.visible ? null : c.objectName === name ? c : find(c, name)
            if (found) return found
        }
        return null
    }
    function click(item, what) {
        check(!!item, what + " shows")
        if (item) input.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, -1)
    }
    function choose(menu, match, what) {
        for (let i = 0; i < menu.count; ++i) if (match(menu.itemAt(i))) return click(menu.itemAt(i), what)
        check(false, "the menu has " + what)
    }
    function shows(key) { return !!shell?.chatActive && shell.chat.key === key && box.chat.key === key && shell.chatRowsIn }
    function mergedNow() { return shows(one) && shell.chat.addresses.length === 2 }
    function gone() { return flow.sends.records.every(r => r.phase === "sent") && !box.sending }
    // The box shows and holds her address alone, and the account that the mail is from.
    function goesFrom(account, what, merged = true) {
        const m = box.message
        check(m.recipients.length === 1 && m.recipients[0].email === lina, what + ": to her alone, got " + JSON.stringify(m.recipients))
        check(m.account === account && box.from === own(account), what + ": from account " + account + ", got " + m.account + " " + box.from)
        const from = find(box, "chatFromText")
        check(!!from && (!merged || !from.truncated) && from.text.includes(own(account)) && (!merged || from.text.includes("(" + nameOf(account) + ")")),
              what + ": the box shows it, got " + from?.text)
        check(!find(box, "chatDiffers"), what + ": and no warning")
    }
    function chooseSteps(account) {
        return [
            { what: "the address line", until: () => test.find(test.box, "chatTo") !== null && !test.addresses.visible, then: () => test.click(test.find(test.box, "chatTo"), "To") },
            { what: "the accounts", until: () => test.addresses.opened, then: () => {
                test.check(test.addresses.count === 2, "both, got " + test.addresses.count)
                test.choose(test.addresses, i => i.hint === "from " + test.nameOf(account), "account " + account)
            } },
            { what: "chosen", until: () => !test.addresses.visible && test.box.textArea.activeFocus, then: () => test.goesFrom(account, "chosen") },
        ]
    }
    function sendSteps(text) {
        return [
            { what: text, until: () => test.box.textArea.activeFocus, then: () => {
                test.type(text)
                test.key(Qt.Key_Return, Qt.ControlModifier)
            } },
            { what: text + ": it left", until: () => test.gone() && test.box.state === null, then: () => MailService.retry() },
        ]
    }
    // The server's copy of the mail `subject` is from `account`, to her alone.
    function copySteps(subject, account) {
        return [
            { what: subject + ": the server's copy", until: () => {
                for (let row = 0; row < test.shell.threads.threadCount; ++row)
                    if (test.shell.threads.data(test.shell.threads.index(row, 0), 0x0100 + 2) === subject) {
                        test.shell.chatPane.threadOpened(row)
                        return true
                    }
                return false
            } },
            { what: subject + ": its thread", until: () => test.shell.thread?.subject === subject && test.shell.allMessages.length === 1, then: () => {
                const m = test.shell.allMessages[0]
                test.check(m.to.length === 1 && m.to[0].email === test.lina && m.cc.length === 0 && m.bcc.length === 0,
                           subject + ": to her alone, got " + JSON.stringify([m.to, m.cc, m.bcc]))
                test.check(test.shell.thread.account.id === account && m.sender.email === test.own(account),
                           subject + ": from account " + account + ", got " + test.shell.thread.account.id + " " + m.sender.email)
            } },
        ]
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.shell?.chatList?.sections.groups.total > 1 && test.flow.accounts.length === 3, then: () => {
                test.flow.show({ key: test.flow.nextKey++, draftId: Composer.newDraftId(), thread: -1, kind: "new", message: -1,
                    account: 2, from: test.own(2), replies: { reply: [], replyAll: [] },
                    recipients: [{ name: "Lina Haddad", email: test.lina, field: "to", invalid: false }], subject: "Second account", text: "From the sheet." })
            } },
            { what: "the sheet", until: () => test.flow.sheet.opened, then: () => {
                test.flow.sheet.bodyEditor.forceActiveFocus()
                test.key(Qt.Key_Return, Qt.ControlModifier)
            } },
            { what: "it left", until: () => !test.flow.sheet.visible && test.gone(), then: () => MailService.retry() },
            { what: "she is in both accounts", until: () => test.book.has(test.two) && test.book.has(test.one), then: () => test.shell.openChat(test.one) },
            { what: "her first chat", until: () => test.shows(test.one), then: () => {
                test.box.focusText()
                test.goesFrom(1, "not merged", false)
                test.shell.mergePicker.start(test.shell.chat)
                test.type("lina.h")
            } },
            { what: "the picker", until: () => test.picker.opened && !test.picker.loading && test.picker.query === "lina.h", then: () => {
                test.check(!test.picker.items.some(i => i.other === test.two), "not without the further choices")
                test.picker.close()
            } },
            { what: "the further choices", until: () => !test.picker.visible, then: () => {
                test.shell.chatTools = true
                test.shell.mergePicker.start(test.shell.chat)
                test.type("lina.h")
            } },
            { what: "her other account", until: () => test.picker.opened && test.picker.items.length === 1 && test.picker.items[0].other === test.two, then: () => {
                test.check(test.picker.items[0].hint.startsWith("in " + test.nameOf(2)), "it says which account, got " + test.picker.items[0].hint)
                test.key(Qt.Key_Return)
            } },

            // The newest mail is from the second account: the box follows, and says so.
            { what: "one chat", until: () => test.mergedNow() && !test.picker.visible, then: () => {
                test.box.focusText()
                test.goesFrom(2, "the newest one")
                test.check(test.find(test.shell.chatPane, "chatSubtitle").text === test.lina, "her address once")
            } },
            ...test.sendSteps("Of the newest"),
            ...test.copySteps("Of the newest", 2),
            { what: "the box again", then: () => test.box.focusText() },
            ...test.chooseSteps(1),
            { what: "a text", then: () => test.type("Of the ") },
            ...test.chooseSteps(2),
            ...test.chooseSteps(1),
            ...test.sendSteps("first"),
            ...test.copySteps("Of the first", 1),

            // A reply is from the account of its mail, whatever the box has.
            { what: "a reply", then: () => {
                test.shell.focusList()
                test.key(Qt.Key_R)
            } },
            { what: "of the first account", until: () => test.flow.replying, then: () => {
                test.check(test.flow.replyState.account === 1 && test.flow.replyState.recipients.map(r => r.email).join() === test.lina,
                           "from the account of the mail, got " + JSON.stringify([test.flow.replyState.account, test.flow.replyState.recipients]))
                test.flow.replyEditor.editor.forceActiveFocus()
                test.key(Qt.Key_Escape)
            } },

            // The list of one account has the chat too.
            { what: "the second account", until: () => !test.flow.replying, then: () => test.shell.go(2, "inbox", "") },
            { what: "her chat there", until: () => test.mergedNow() && test.shell.scope === 2 && test.shell.chatList.sections.people.chats.some(c => c.key === test.one), then: () => {
                test.shell.go(-1, "inbox", "")
            } },

            // A text for one account outlives a restart and Separate.
            { what: "the box for a draft", until: () => test.mergedNow() && test.shell.scope === -1, then: () => test.box.focusText() },
            ...test.chooseSteps(2),
            { what: "a draft", then: () => {
                test.type("Kept")
                test.check(test.flow.mayQuit(), "the quit saves it")
            } },
            { what: "saved", until: () => Object.keys(test.flow.writes).length === 0, then: () => {
                test.window.destroy()
                test.window = null
            } },
            { what: "a new window", until: () => test.window === null, then: () => {
                test.window = appWindow.createObject(test)
                test.window.requestActivate()
            } },
            { what: "its chats", until: () => test.window.active && test.shell?.chat, then: () => test.shell.openChat(test.shell.chatKey) },
            { what: "it is still merged", until: () => test.mergedNow() && test.box.textArea.text === "Kept", then: () => {
                test.goesFrom(2, "after the restart")
                test.shell.separateChat(test.shell.chat)
            } },
            { what: "the chat of the draft", until: () => test.shows(test.two) && test.shell.chat.addresses.length === 0, then: () => {
                test.check(test.box.textArea.text === "Kept", "its text, got " + test.box.textArea.text)
                test.goesFrom(2, "after Separate", false)
                test.box.focusText()
            } },
            ...test.sendSteps(" text"),
            { what: "the other chat", then: () => test.shell.openChat(test.one) },
            { what: "has its own account", until: () => test.shows(test.one) && test.shell.chat.addresses.length === 0, then: () => {
                test.box.focusText()
                test.goesFrom(1, "the first chat", false)
            } },
            ...test.sendSteps("Alone"),
            ...test.copySteps("Alone", 1),
            { what: "the end", then: () => {
                for (const name of ["mailView", "chatMerges"]) look.setValue(name, undefined)
                composeFile.setValue("undoSend", undefined)
            } },
        ]
    }
}
