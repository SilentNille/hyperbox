// env: HYPERBOX_DEMO_STATE=send-copy
import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. Mail from the box under a chat (docs/adr/0031), as the demo's
// server got it: From, To, Cc, Bcc and subject of each sent mail, read back from its bytes. A
// person, a group, a list, an alias, one person in two accounts, a name with a comma, quotes and
// other letters, a subject with line breaks; and the chats that take no mail.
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
    readonly property var flow: shell?.compose ?? null
    readonly property var box: shell?.chatBox ?? null
    readonly property string lina: "1/p/lina.haddad@example.com"
    readonly property string pair: "1/p/karim.mansour@example.org,lina.haddad@example.com"
    readonly property string team: "1/p/lina.haddad@example.com,offsite@lists.example.com"
    readonly property string zoe: "1/p/zoe@example.org"
    readonly property string atWork: "2/p/lina.haddad@example.com"
    readonly property string mine: "1/p/sam@example.org"
    readonly property string machine: "1/a/no-reply@ledgerly.example.com"
    readonly property string zoesName: "Haddad, Zoë “Zo” O'Neil"

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function key(k, modifiers = Qt.NoModifier) { input.keyClick(k, modifiers, -1) }
    function type(text) { for (const c of text) c === "\n" ? key(Qt.Key_Return) : input.keyClickChar(c, Qt.NoModifier, -1) }
    function shows(chat) { return shell.chatActive && shell.chat.key === chat && box.chat.key === chat }
    function idle() { return flow.sends.records.every(r => r.detached) && !box.sending }
    // A mail from the sheet, which starts a chat of its own.
    function start(to, from, subject) {
        flow.show({ key: flow.nextKey++, draftId: Composer.newDraftId(), thread: -1, kind: "new", message: -1,
                    account: from.account, from: from.address, replies: { reply: [], replyAll: [] },
                    recipients: [Object.assign({ field: "to", invalid: false }, to)], subject, text: "First mail." })
    }
    function sendSheet() {
        flow.sheet.bodyEditor.forceActiveFocus()
        key(Qt.Key_Return, Qt.ControlModifier)
    }

    // What the box showed for each mail, by subject, and what the server must have.
    property var shown: ({})
    readonly property var mails: [
        { chat: lina, text: "Dinner on Friday?\nBring the map.", from: "sam@example.com", to: ["lina.haddad@example.com"], got: "Dinner on Friday?" },
        { chat: pair, subject: "Plan", text: "Ten is fine.", from: "sam@example.com",
          to: ["karim.mansour@example.org", "lina.haddad@example.com"], got: "Plan" },
        // The list is one of the people of the chat, and shows as one.
        { chat: team, text: "Hello all", from: "sam@example.com", to: ["lina.haddad@example.com", "offsite@lists.example.com"], got: "Hello all" },
        // The chat with Zoe was started from the alias.
        { chat: zoe, text: "From my alias", from: "sam.alias@example.com", to: ["zoe@example.org"], got: "From my alias" },
        { chat: atWork, text: "From the other account", from: "sam@example.net", to: ["lina.haddad@example.com"], got: "From the other account" },
        // Lines of a header in the text and in the subject stay text.
        { chat: lina, text: "Bcc: eve@example.com\nCc: eve@example.com", from: "sam@example.com", to: ["lina.haddad@example.com"], got: "Bcc: eve@example.com" },
        { chat: lina, raw: "Lunch\r\nBcc: eve@example.com\r\n\r\nHi", text: "x", from: "sam@example.com",
          to: ["lina.haddad@example.com"], got: "Lunch Bcc: eve@example.com Hi" },
    ]
    function writeSteps(mail) {
        return [
            { what: mail.got + ": the chat", then: () => test.shell.openChat(mail.chat) },
            { what: mail.got + ": its box", until: () => test.shows(mail.chat) && test.idle(), then: () => {
                test.check(test.box.textArea.text === "" && test.box.subjectField.text === "", mail.got + ": the box is empty, got " + test.box.textArea.text)
                test.box.focusText()
                test.type(mail.text)
                if (mail.subject) {
                    test.box.subjectField.forceActiveFocus()
                    test.type(mail.subject)
                }
                if (mail.raw) test.flow.chats.write(test.shell.chat, { text: mail.text, subject: mail.raw })
                test.shown[mail.got] = { from: test.box.from, to: test.box.people.map(p => p.email).sort() }
                test.key(Qt.Key_Return, Qt.ControlModifier)
            } },
            { what: mail.got + ": it left", until: () => test.flow.sends.records.length === 0 || test.flow.sends.records.every(r => r.phase === "sent"),
              then: () => test.check(test.flow.chats.states[mail.chat] === undefined, mail.got + ": the box let it go") },
        ]
    }
    function readSteps(mail) {
        return [
            { what: mail.got + ": the chat again", then: () => test.shell.openChat(mail.chat) },
            { what: mail.got + ": the server's copy", until: () => {
                if (!test.shows(mail.chat)) return false
                for (let row = 0; row < test.shell.threads.threadCount; ++row)
                    if (test.shell.threads.data(test.shell.threads.index(row, 0), 0x0100 + 2) === mail.got) {
                        test.shell.chatPane.threadOpened(row)
                        return true
                    }
                return false
            } },
            { what: mail.got + ": its thread", until: () => test.shell.thread?.subject === mail.got && test.shell.allMessages.length === 1, then: () => {
                const m = test.shell.allMessages[0]
                const emails = list => list.map(a => a.email).sort()
                const same = (a, b) => JSON.stringify(a) === JSON.stringify(b)
                test.check(m.sender.email === mail.from, mail.got + ": From, got " + m.sender.email)
                test.check(same(emails(m.to), mail.to), mail.got + ": To, got " + JSON.stringify(m.to))
                test.check(m.cc.length === 0 && m.bcc.length === 0, mail.got + ": no Cc and no Bcc, got " + JSON.stringify([m.cc, m.bcc]))
                test.check(same(test.shown[mail.got], { from: mail.from, to: mail.to }), mail.got + ": the box showed " + JSON.stringify(test.shown[mail.got]))
                if (mail.chat === test.zoe) test.check(m.to[0].name === test.zoesName, "the name, got " + m.to[0].name)
            } },
        ]
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.shell?.chatList?.sections.groups.total > 1 && test.flow.accounts.length === 3,
              then: () => MailService.saveIdentity(1, "sam.alias@example.com", "Sam Alias") },
            { what: "the alias", until: () => test.flow.senderAt("sam.alias@example.com") !== null,
              then: () => test.start({ name: test.zoesName, email: "zoe@example.org" }, { account: 1, address: "sam.alias@example.com" }, "To Zoe") },
            { what: "a mail from the alias", until: () => test.flow.sheet.opened, then: () => test.sendSheet() },
            { what: "it left", until: () => !test.flow.sheet.visible && test.flow.sends.records.every(r => r.phase === "sent"),
              then: () => test.start({ name: "Lina Haddad", email: "lina.haddad@example.com" }, { account: 2, address: "sam@example.net" }, "To Lina") },
            { what: "a mail from the other account", until: () => test.flow.sheet.opened, then: () => test.sendSheet() },
            { what: "it left too", until: () => !test.flow.sheet.visible && test.flow.sends.records.every(r => r.phase === "sent"),
              then: () => test.start({ name: "Sam", email: "sam@example.org" }, { account: 1, address: "sam@example.com" }, "To myself") },
            { what: "a mail to an own address", until: () => test.flow.sheet.opened, then: () => test.sendSheet() },
            { what: "it left as well", until: () => !test.flow.sheet.visible && test.flow.sends.records.every(r => r.phase === "sent"),
              then: () => MailService.retry() },
            { what: "their chats", until: () => [test.zoe, test.atWork, test.mine].every(k => test.shell.chatList.book.has(k)), then: () => test.shell.openChat(test.mine) },
            { what: "a chat with only own addresses", until: () => test.shell.chat?.key === test.mine, then: () => {
                test.check(test.box.closed === "self" && !test.box.textArea.visible, "its box is off, got " + test.box.closed)
                test.check(test.box.people.length === 0, "it names nobody")
                test.shell.openChat(test.machine)
            } },
            { what: "a sender that reads no mail", until: () => test.shell.chat?.key === test.machine, then: () => {
                test.check(test.box.closed === "noReply" && !test.box.textArea.visible, "its box is off, got " + test.box.closed)
                test.box.send()
                test.check(test.flow.sends.records.every(r => r.phase === "sent"), "nothing is sent")
            } },
            ...[].concat(...test.mails.map(m => test.writeSteps(m))),
            { what: "the server's copies", then: () => MailService.retry() },
            ...[].concat(...test.mails.map(m => test.readSteps(m))),
            { what: "nobody else got mail", then: () => {
                test.check(!test.shell.chatList.book.has("1/p/eve@example.com"), "no mail to eve")
                look.setValue("mailView", undefined)
                composeFile.setValue("undoSend", undefined)
            } },
        ]
    }
}
