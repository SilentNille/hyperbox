// env: HYPERBOX_DEMO_STATE=send-copy
import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. A sender writes their own name, so chat mode (docs/adr/0031) never
// lets a name hide the address that a mail goes to: a name that reads as another address, one with
// marks that turn the text around or with line breaks, a very long one, and two people with one name.
// In the box under the chat, all of its people, the head, the list, and the chips of a reply.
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
    readonly property var pane: shell?.chatPane ?? null

    readonly property string blanks: "\u00A0".repeat(60)
    readonly property string mallory: "mallory@evil.example.net"
    readonly property string twin: "twin@evil.example.net"
    readonly property string longest: "a.very.long.address.that.does.not.fit.in.a.narrow.box@mail.department.of.a.long.company.example.net"
    // Each mail starts a chat: its people as the mail names them, and what the box may say.
    readonly property var chats: [
        { to: [{ name: "Lina <lina.haddad@example.com>" + blanks, email: mallory }], name: "" },
        { to: [{ name: "\u202E\u2067Lina\u200B\r\nKarim\u2028Omar" + blanks, email: "turned@evil.example.net" }], name: "Lina Karim Omar" },
        { to: [{ name: "Lina Haddad, " + "Lina ".repeat(80), email: longest }], name: ("Lina Haddad, " + "Lina ".repeat(80)).trim() },
        { to: [{ name: "Lina Haddad", email: "lina.haddad@example.com" }, { name: "lina  haddad\u200E", email: twin }], names: [] },
        { to: [{ name: "Zoe, Karim " + "Zoe ".repeat(80), email: "zoe@example.org" }, { name: "lina.haddad@example.com" + blanks, email: mallory }],
          names: [("Zoe Karim " + "Zoe ".repeat(80)).trim()] },
        { to: [{ name: "\u0644\u064A\u0646\u0627", email: "arabic@example.org" }, { name: "Omar", email: "7@example.org" }],
          names: ["Omar", "\u2068\u0644\u064A\u0646\u0627\u2069"] },
    ]
    function keyOf(chat) { return "1/p/" + chat.to.map(p => p.email).sort().join(",") }

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function key(k, modifiers = Qt.NoModifier) { input.keyClick(k, modifiers, -1) }
    function type(text) { for (const c of text) input.keyClickChar(c, Qt.NoModifier, -1) }
    function all(item, match, found = []) {
        if (!item) return found
        for (const c of item.children) {
            if (!c.visible) continue
            if (match(c)) found.push(c)
            all(c, match, found)
        }
        return found
    }
    function named(name, item = box) { return all(item, c => c.objectName === name) }
    // The text is on screen from its first to its last letter.
    function whole(label, inside, what) {
        const at = label.mapToItem(inside, 0, 0)
        check(!label.truncated && label.contentWidth <= label.width + 1 && label.contentHeight <= label.height + 1, what + ": not cut off, got " + label.text)
        check(at.x >= 0 && at.x + label.width <= inside.width + 1, what + ": inside, got " + at.x + " and " + label.width + " in " + inside.width)
    }
    function plain(text) { return !/[\u0000-\u001F\u00A0\u200B-\u200F\u2028-\u202E\u2060-\u2067]/.test(text) }
    function chipsOf(item) { return all(item, c => c instanceof RecipientChip).map(c => c.name).sort() }
    function start(chat) {
        flow.show({ key: flow.nextKey++, draftId: Composer.newDraftId(), thread: -1, kind: "new", message: -1,
                    account: 1, from: "sam@example.com", replies: { reply: [], replyAll: [] },
                    recipients: chat.to.map(p => Object.assign({ field: "to", invalid: false }, p)), subject: "To " + chats.indexOf(chat), text: "First mail." })
    }
    function shows(chat) { return !!shell.chatActive && shell.chat.key === keyOf(chat) && box.chat.key === keyOf(chat) }

    // What the box, the head and the list say about `chat`, in a window of `width`.
    function look1(chat, width) {
        const what = keyOf(chat).slice(4, 40) + " at " + width
        const emails = chat.to.map(p => p.email).sort()
        const head = named("chatSubtitle", pane)[0]
        const title = shell.chatList.nameOf(shell.chat)
        check(plain(title), what + ": the head's name, got " + JSON.stringify(title))
        if (chat.to.length === 1) {
            const address = named("chatAddress")
            check(address.length === 1 && address[0].text === "To " + emails[0], what + ": the address first, got " + address[0]?.text)
            whole(address[0], box, what + ": the address")
            const name = named("chatName")[0]
            check((name?.text ?? "") === chat.name, what + ": the name, got " + JSON.stringify(name?.text))
            check(head.text.endsWith(emails[0]), what + ": the head has the address, got " + head.text)
            whole(head, pane, what + ": the head")
            check(title === (chat.name || emails[0]), what + ": the title, got " + title)
            return
        }
        const line = named("chatToText")[0]
        const hidden = emails.filter(e => chat.names.length < emails.length && !(e === "zoe@example.org"))
        const text = "To 2 people: " + hidden.concat(chat.names).join(", ")
        check(line.text === text, what + ": the line, got " + JSON.stringify(line.text) + ", not " + text)
        if (hidden.length < 1 || chat.names.length === 0) whole(line, box, what + ": the line")
        // Every address, on a line of its own.
        box.allPeople = true
    }
    function look2(chat, width) {
        if (chat.to.length === 1) return
        const what = keyOf(chat).slice(4, 40) + " at " + width
        const rows = named("chatAddress")
        check(JSON.stringify(rows.map(r => r.text).sort()) === JSON.stringify(chat.to.map(p => p.email).sort()), what + ": everyone, got " + rows.map(r => r.text))
        rows.forEach(r => whole(r, box, what + ": a row"))
        check(named("chatName").every(n => plain(n.text)), what + ": the names of the rows")
        box.allPeople = false
    }
    function sendSteps(chat) {
        return [
            { what: "a mail", then: () => test.start(chat) },
            { what: "in the sheet", until: () => test.flow.sheet.opened, then: () => {
                test.flow.sheet.bodyEditor.forceActiveFocus()
                test.key(Qt.Key_Return, Qt.ControlModifier)
            } },
            { what: "it left", until: () => !test.flow.sheet.visible && test.flow.sends.records.length > 0 && test.flow.sends.records.every(r => r.phase === "sent") },
        ]
    }
    function lookSteps(chat) {
        return [].concat(...[1440, 700, 480].map(width => [
            { what: "a width", then: () => {
                test.window.width = width
                test.shell.openChat(test.keyOf(chat))
            } },
            { what: "the chat", until: () => test.shows(chat) && test.window.width === width, then: () => {
                test.box.focusText()
                if (test.box.textArea.text === "") test.type("Hello")
            } },
            { what: "its people", until: () => test.box.open && test.box.width > 0, then: () => test.look1(chat, width) },
            { what: "all of them", until: () => test.box.allPeople === (chat.to.length > 1), then: () => test.look2(chat, width) },
        ]))
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.shell?.chatList?.sections.groups.total > 1 && test.flow.accounts.length === 3 },
            ...[].concat(...test.chats.map(c => test.sendSteps(c))),
            { what: "the server's copies", then: () => MailService.retry() },
            { what: "their chats", until: () => test.chats.every(c => test.shell.chatList.book.has(test.keyOf(c))) },
            ...[].concat(...test.chats.map(c => test.lookSteps(c))),

            // The reply to everyone names two people with one name by their addresses.
            { what: "two people with one name", then: () => {
                test.window.width = 1440
                test.shell.openChat(test.keyOf(test.chats[3]))
            } },
            { what: "their chat", until: () => test.shows(test.chats[3]) && test.pane.listView.count > 0, then: () => test.pane.threadOpened(0) },
            { what: "the thread", until: () => test.shell.thread !== null && test.flow.message >= 0, then: () => {
                test.shell.focusList()
                test.key(Qt.Key_R)
            } },
            { what: "R", until: () => test.flow.replying, then: () => {
                const chips = test.chipsOf(test.flow.replyEditor)
                test.check(JSON.stringify(chips) === JSON.stringify(["lina.haddad@example.com", test.twin]), "the chips, got " + chips)
                test.type("Hello")
                test.flow.closeReply()
                test.check(JSON.stringify(test.flow.replyLine.to.slice().sort()) === JSON.stringify(["lina.haddad@example.com", test.twin]), "its line, got " + test.flow.replyLine.to)
                test.key(Qt.Key_R)
            } },
            { what: "again", until: () => test.flow.replying, then: () => {
                test.flow.discardReply()
                test.shell.openChat(test.keyOf(test.chats[0]))
            } },
            { what: "a name that reads as an address", until: () => test.shows(test.chats[0]) && test.pane.listView.count > 0, then: () => test.pane.threadOpened(0) },
            { what: "its thread", until: () => test.shell.thread !== null && test.shell.thread.subject === "To 0" && test.flow.message >= 0, then: () => {
                test.shell.focusList()
                test.key(Qt.Key_R)
            } },
            // Classic shows the names, as it always did.
            { what: "R there", until: () => test.flow.replying, then: () => {
                const chips = test.chipsOf(test.flow.replyEditor)
                test.check(chips.length === 1 && chips[0] === test.mallory, "the chip, got " + chips)
                test.shell.chatMode = false
            } },
            { what: "Classic", until: () => !test.shell.chatsShown, then: () => {
                const chips = test.flow.replyEditor.recipientEditor.recipients.map(r => r.name)
                test.check(!test.flow.replyEditor.recipientEditor.tellApart && !test.flow.sheet.recipientEditor.tellApart, "chips with names, got " + chips)
                look.setValue("mailView", undefined)
                composeFile.setValue("undoSend", undefined)
            } },
        ]
    }
}
