// env: HYPERBOX_DEMO_STATE=send-copy
import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. Two addresses of one person in one chat (docs/adr/0031), on the
// real window: Merge with… and Separate in the chat's menu, the address that a new mail goes to and
// its choice, new mail while a text is written, a reply, a restart and a text that outlives Separate.
// Who got each mail is read back from the server's copy.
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
    readonly property string work: "lina.haddad@example.com"
    readonly property string home: "lina@home.example"
    readonly property string workKey: "1/p/" + work
    readonly property string homeKey: "1/p/" + home
    property var before: []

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
    // An item of an open menu.
    function choose(menu, label) {
        for (let i = 0; i < menu.count; ++i) if (menu.itemAt(i).text === label) return click(menu.itemAt(i), label)
        check(false, "the menu has " + label)
    }
    readonly property var chatMenu: shell?.chatPane?.menu ?? null
    readonly property var addresses: box?.addressMenu ?? null

    function shows(key) { return !!shell?.chatActive && shell.chat.key === key && box.chat.key === key && shell.chatRowsIn }
    function mergedNow() { return shows(workKey) && shell.chat.addresses.length === 2 }
    function gone() { return flow.sends.records.every(r => r.phase === "sent") && !box.sending }
    // The box shows and holds exactly one address.
    function goesTo(email, what) {
        check(box.people.length === 1 && box.people[0].email === email, what + ": to " + email + ", got " + JSON.stringify(box.people))
        const shown = find(box, "chatAddress")
        check(!!shown && shown.text === "To " + email && !shown.truncated, what + ": the box shows it, got " + shown?.text)
        check(!find(box, "chatDiffers"), what + ": and no warning")
    }
    function mail(email, subject) {
        flow.show({ key: flow.nextKey++, draftId: Composer.newDraftId(), thread: -1, kind: "new", message: -1,
                    account: 1, from: "sam@example.com", replies: { reply: [], replyAll: [] },
                    recipients: [{ name: "Lina Haddad", email, field: "to", invalid: false }], subject, text: "From the sheet." })
    }
    function mailSteps(email, subject) {
        return [
            { what: subject, then: () => test.mail(email, subject) },
            { what: subject + ": the sheet", until: () => test.flow.sheet.opened, then: () => {
                test.flow.sheet.bodyEditor.forceActiveFocus()
                test.key(Qt.Key_Return, Qt.ControlModifier)
            } },
            { what: subject + ": it left", until: () => !test.flow.sheet.visible && test.gone(), then: () => MailService.retry() },
        ]
    }
    function mergeSteps() {
        return [
            { what: "the chat's menu", until: () => test.shell.chat !== null && test.find(test.shell.chatPane, "chatMore") !== null,
              then: () => test.click(test.find(test.shell.chatPane, "chatMore"), "More") },
            { what: "Merge with…", until: () => test.chatMenu?.opened, then: () => test.choose(test.chatMenu, "Merge with…") },
            { what: "the picker", until: () => test.picker?.opened && test.picker.items.length > 1, then: () => {
                test.check(test.picker.items.every(i => i.label.includes("@")), "each chat shows its address")
                test.check(!test.picker.items.some(i => i.other === test.shell.chat.key || !i.other.startsWith("1/p/") || i.other.includes(",")),
                           "one person and this account only, got " + test.picker.items.map(i => i.other))
                test.type(test.shell.chatKey === test.workKey ? "home.ex" : "lina.haddad")
            } },
            { what: "the other address", until: () => test.picker.items.length === 1, then: () => test.key(Qt.Key_Return) },
            { what: "one chat", until: () => test.mergedNow() && !test.picker.visible, then: () => {} },
        ]
    }
    readonly property var picker: shell?.mergePicker ?? null
    // The server's copy of the mail `subject` went to `email` alone.
    function copySteps(subject, email) {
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
                test.check(m.to.length === 1 && m.to[0].email === email && m.cc.length === 0 && m.bcc.length === 0,
                           subject + ": to " + email + " alone, got " + JSON.stringify([m.to, m.cc, m.bcc]))
            } },
        ]
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.shell?.chatList?.sections.groups.total > 1 && test.flow.accounts.length === 3, then: () => {} },
            ...test.mailSteps(test.home, "Private"),
            { what: "her other address has a chat", until: () => test.book.has(test.homeKey), then: () => test.shell.openChat(test.workKey) },
            { what: "her chat", until: () => test.shows(test.workKey) && test.shell.threads.threadCount > 0, then: () => {
                for (let row = 0; row < test.shell.threads.threadCount; ++row) test.before.push(test.shell.threads.threadId(row))
                test.check(test.shell.chat.addresses.length === 0, "not merged")
            } },
            ...test.mergeSteps(),
            { what: "its mail", until: () => test.shell.threads.threadCount === test.before.length + 1, then: () => {
                const dates = Array.from({ length: test.shell.threads.threadCount }, (_, row) => test.shell.chatPane.dateAt(row, 0))
                test.check(dates.every((d, i) => i === 0 || d <= dates[i - 1]), "newest first, got " + dates)
                test.check(!test.book.has("2/p/" + test.work) || test.book.resolve("2/p/" + test.work) === "2/p/" + test.work, "the other account is not merged")
                test.check(!test.shell.replyAllFirst, "it is no group")
                test.box.focusText()
                test.goesTo(test.home, "the last one used")
                test.type("To home")
                test.goesTo(test.home, "written")
            } },

            // New mail to the other address while the text is written.
            ...test.mailSteps(test.work, "Newer"),
            { what: "the other address is the newest", until: () => test.shell.chat?.addresses[0]?.email === test.work, then: () => {
                test.check(test.box.textArea.text === "To home", "the text stays, got " + test.box.textArea.text)
                test.goesTo(test.home, "new mail")
                test.box.focusText()
                test.key(Qt.Key_Return, Qt.ControlModifier)
            } },
            { what: "sent", until: () => test.gone() && test.box.state === null, then: () => MailService.retry() },
            ...test.copySteps("To home", test.home),

            // The person chooses the address, before the text and in the middle of it.
            { what: "the box again", then: () => test.box.focusText() },
            { what: "the address", until: () => test.find(test.box, "chatTo") !== null, then: () => test.click(test.find(test.box, "chatTo"), "To") },
            { what: "the addresses", until: () => test.addresses?.opened, then: () => {
                test.check(test.addresses.count === 2, "both, got " + test.addresses.count)
                test.choose(test.addresses, test.work)
            } },
            { what: "chosen", until: () => !test.addresses.visible && test.box.textArea.activeFocus, then: () => {
                test.goesTo(test.work, "chosen")
                test.type("To w")
                test.click(test.find(test.box, "chatTo"), "To")
            } },
            { what: "again", until: () => test.addresses.opened, then: () => test.choose(test.addresses, test.home) },
            { what: "to the other one", until: () => !test.addresses.visible && test.box.textArea.activeFocus, then: () => {
                test.goesTo(test.home, "changed in the text")
                test.click(test.find(test.box, "chatTo"), "To")
            } },
            { what: "and back", until: () => test.addresses.opened, then: () => test.choose(test.addresses, test.work) },
            { what: "to the first one", until: () => !test.addresses.visible && test.box.textArea.activeFocus, then: () => {
                test.goesTo(test.work, "changed back")
                test.check(test.box.textArea.text === "To w", "the text stays, got " + test.box.textArea.text)
                test.type("ork")
                test.key(Qt.Key_Return, Qt.ControlModifier)
            } },
            { what: "it left", until: () => test.gone() && test.box.state === null, then: () => MailService.retry() },
            ...test.copySteps("To work", test.work),

            // A reply answers the people of its mail, whatever address the box has.
            { what: "a mail she wrote", then: () => {
                const rows = Array.from({ length: test.shell.threads.threadCount }, (_, row) => row)
                const hers = rows.find(row => test.shell.threads.data(test.shell.threads.index(row, 0), 0x0100 + 21) !== true)
                test.check(hers !== undefined, "there is one")
                test.shell.chatPane.threadOpened(hers)
            } },
            { what: "its reply", until: () => test.shell.allMessages.length > 0 && test.shell.allMessages[0].sender.email === test.work && test.flow.message >= 0,
              then: () => {
                  test.shell.focusList()
                  test.key(Qt.Key_R)
              } },
            { what: "to her", until: () => test.flow.replying, then: () => {
                const people = test.flow.replyState.recipients.map(r => r.field + " " + r.email)
                test.check(JSON.stringify(people) === JSON.stringify(["to " + test.work]), "the address of the mail alone, got " + people)
                test.flow.replyEditor.editor.forceActiveFocus()
                test.key(Qt.Key_Escape)
            } },

            // A text for one address outlives a restart and Separate.
            { what: "the box for a draft", until: () => !test.flow.replying, then: () => test.box.focusText() },
            { what: "the address of the draft", until: () => test.find(test.box, "chatTo") !== null, then: () => test.click(test.find(test.box, "chatTo"), "To") },
            { what: "home", until: () => test.addresses.opened, then: () => test.choose(test.addresses, test.home) },
            { what: "a draft", until: () => !test.addresses.visible && test.box.textArea.activeFocus, then: () => {
                test.type("Kept")
                test.goesTo(test.home, "the draft")
                test.check(test.flow.mayQuit(), "the quit saves it")
            } },
            ...test.mailSteps(test.work, "Newest"),
            { what: "saved", until: () => Object.keys(test.flow.writes).length === 0 && test.shell.chat?.addresses[0]?.email === test.work, then: () => {
                test.window.destroy()
                test.window = null
            } },
            { what: "a new window", until: () => test.window === null, then: () => {
                test.window = appWindow.createObject(test)
                test.window.requestActivate()
            } },
            // The window comes back small, with the list of chats as its page.
            { what: "its chats", until: () => test.window.active && test.shell?.chat, then: () => test.shell.openChat(test.shell.chatKey) },
            { what: "it is still merged", until: () => test.mergedNow() && test.box.textArea.text === "Kept" && test.find(test.shell.chatPane, "chatMore") !== null, then: () => {
                test.goesTo(test.home, "after the restart")
                look.sync()
                test.check(String(look.value("chatMerges")).includes(test.home), "the settings have it, got " + look.value("chatMerges"))
                test.click(test.find(test.shell.chatPane, "chatMore"), "More")
            } },
            { what: "Separate", until: () => test.chatMenu?.opened, then: () => test.choose(test.chatMenu, "Separate") },
            { what: "the chat of the draft", until: () => test.shows(test.homeKey) && test.shell.chat.addresses.length === 0 && !test.chatMenu.visible, then: () => {
                test.check(test.box.textArea.text === "Kept", "its text, got " + test.box.textArea.text)
                test.goesTo(test.home, "after Separate")
                test.box.focusText()
            } },
            { what: "the keys are in its box", until: () => test.box.textArea.activeFocus && test.box.canSend, then: () => test.key(Qt.Key_Return, Qt.ControlModifier) },
            { what: "the draft left", until: () => test.gone() && test.box.state === null, then: () => MailService.retry() },
            ...test.copySteps("Kept", test.home),
            { what: "the first chat", then: () => test.shell.openChat(test.workKey) },
            { what: "has its own mail again", until: () => test.shows(test.workKey) && test.shell.chat.addresses.length === 0
                  && test.shell.threads.threadCount === test.before.length + 3, then: () => {
                const now = Array.from({ length: test.shell.threads.threadCount }, (_, row) => test.shell.threads.threadId(row))
                test.check(test.before.every(id => now.includes(id)), "every thread from before")
                test.check(test.box.textArea.text === "", "no text of the other chat, got " + test.box.textArea.text)
                test.box.focusText()
                test.goesTo(test.work, "its own address")
                test.type("Older")
                test.shell.openChat(test.homeKey)
            } },

            // Two texts in one box: the second one never takes the place of the first under the hands.
            { what: "a text in each chat", until: () => test.shows(test.homeKey), then: () => {
                test.box.focusText()
                test.type("Later")
                test.goesTo(test.home, "each has its own")
            } },
            ...test.mergeSteps(),
            { what: "the older text", until: () => test.box.textArea.text === "Older" && !test.box.waits, then: () => {
                test.goesTo(test.work, "of two texts")
                test.box.focusText()
            } },
            { what: "its box", until: () => test.box.textArea.activeFocus && test.box.canSend, then: () => test.key(Qt.Key_Return, Qt.ControlModifier) },
            { what: "it is sent", until: () => test.gone() && test.box.state === null && Object.keys(test.flow.writes).length === 0, then: () => {
                test.check(test.box.textArea.text === "", "the other text does not come, got " + test.box.textArea.text)
                const kept = JSON.parse(Composer.draftsJson).filter(d => d.chat === test.homeKey)
                test.check(kept.length === 1, "it is in Drafts, got " + JSON.stringify(kept))
                test.box.focusText()
                test.goesTo(test.work, "the next mail")
                MailService.retry()
            } },
            ...test.copySteps("Older", test.work),
            { what: "the end", then: () => {
                look.setValue("mailView", undefined)
                look.setValue("chatMerges", undefined)
                composeFile.setValue("undoSend", undefined)
            } },
        ]
    }
}
