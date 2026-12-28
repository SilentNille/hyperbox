import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. The text in the box under a chat (docs/adr/0031) never changes its
// people, on the real window: each chat keeps its own text, also in the undo of the text field; a
// switch of chats before the ack, a double Send, Undo in another chat or over a new text; a draft
// that opens in the sheet leaves its box; a new window finds the texts again; people that become
// own addresses; a refused send; an account that goes. A group's reply goes to everyone, in a chat only.
Item {
    id: test
    readonly property bool busy: driver.busy
    property int timeout: 80000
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
    readonly property var drafts: JSON.parse(Composer.draftsJson || "[]")
    readonly property var outbox: JSON.parse(Composer.outboxJson || "[]")
    readonly property string lina: "1/p/lina.haddad@example.com"
    readonly property string omar: "2/p/omar.farouk@example.org"
    readonly property string pair: "1/p/karim.mansour@example.org,lina.haddad@example.com"
    property string kept
    property int refusals: 0
    Connections { target: Composer; function onRefused() { test.refusals++ } }

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function same(a, b) { return JSON.stringify(a) === JSON.stringify(b) }
    function key(k, modifiers = Qt.NoModifier) { input.keyClick(k, modifiers, -1) }
    function type(text) { for (const c of text) input.keyClickChar(c, Qt.NoModifier, -1) }
    function find(item, match) {
        if (!item) return null
        for (const c of item.children) {
            if (!c.visible) continue
            const found = match(c) ? c : find(c, match)
            if (found) return found
        }
        return null
    }
    function click(name) {
        const item = find(box, c => c.objectName === name)
        check(!!item, name + " shows")
        if (item) input.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, -1)
    }
    function shows(chat) { return !!shell?.chatActive && shell.chat.key === chat && box.chat.key === chat }
    function text(chat) { return chats.states[chat]?.text ?? "" }
    // The box on show has `words`, and goes to the people of its chat only.
    function holds(chat, words, what) {
        check(shows(chat) && box.textArea.text === words, what + ": the text, got " + box.textArea.text)
        const people = chat.split("/")[2].split(",")
        check(same(box.people.map(p => p.email), people), what + ": the people, got " + JSON.stringify(box.people))
        check(String(box.message.account) === chat.split("/")[0], what + ": the account, got " + box.message.account)
    }
    // Types in both fields and deletes it all by hand.
    function eraseAll(words) {
        for (const field of [box.textArea, box.subjectField]) {
            field.forceActiveFocus()
            type(words)
            field.selectAll()
            key(Qt.Key_Backspace)
        }
        check(chats.states[shell.chat.key] === undefined, "nothing is held")
    }
    // Undo and redo in both fields bring nothing back.
    function noUndo(words, subject, what) {
        for (const field of [box.textArea, box.subjectField]) {
            field.forceActiveFocus()
            for (const modifiers of [Qt.ControlModifier, Qt.ControlModifier, Qt.ControlModifier | Qt.ShiftModifier]) {
                key(Qt.Key_Z, modifiers)
                check(box.textArea.text === words && box.subjectField.text === subject,
                      what + ": undo brings nothing, got " + box.textArea.text + " | " + box.subjectField.text)
            }
        }
    }
    function settled() { return flow.sends.records.length === 0 && outbox.length === 0 }
    function sheetText() { return sheet.bodyEditor.getText(0, sheet.bodyEditor.length) }
    function emails(state) { return state.recipients.map(r => r.email).sort().join() }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.shell?.chatList?.sections.groups.total > 1, then: () => test.shell.openChat(test.lina) },

            // Each chat has its own text.
            { what: "a chat", until: () => test.shows(test.lina), then: () => {
                test.check(!test.box.focused, "the keys stay with the messages")
                test.click("chatText")
                test.type("Ede")
                test.holds(test.lina, "Ede", "typed")
                test.check(test.shell.threads.threadCount > 0 && test.flow.toast.visible === false, "the letters are no shortcuts")
                test.shell.openChat(test.omar)
                test.type("x")
            } },
            { what: "another chat", until: () => test.shows(test.omar), then: () => {
                test.box.focusText()
                test.check(!test.box.textArea.text.includes("Ede"), "an own text, got " + test.box.textArea.text)
                test.box.textArea.clear()
                test.key(Qt.Key_Z, Qt.ControlModifier)
                test.key(Qt.Key_Z, Qt.ControlModifier)
                test.check(!test.box.textArea.text.includes("E"), "undo never brings the other chat's text, got " + test.box.textArea.text)
                test.box.textArea.clear()
                test.check(test.chats.states[test.omar] === undefined, "an empty box holds nothing")
                test.type("For Omar")
                test.holds(test.omar, "For Omar", "typed")
                test.shell.openChat(test.lina)
            } },
            { what: "back", until: () => test.shows(test.lina), then: () => {
                test.check(test.text(test.lina).startsWith("Ede"), "the first text stays, got " + test.text(test.lina))
                test.chats.write(test.shell.chat, { text: "For Lina", subject: "" })
                test.holds(test.lina, "For Lina", "back")
                test.box.focusText()
                test.key(Qt.Key_Escape)
                test.check(!test.box.focused && test.shell.chatPane.listView.activeFocus && test.box.textArea.text === "For Lina",
                           "Esc goes to the messages, the text stays")
            } },

            // The undo of the fields never crosses chats: both empty, both with a text, and after a send.
            { what: "a text that is deleted again", then: () => {
                test.eraseAll("Only for Lina")
                test.shell.openChat(test.omar)
            } },
            { what: "a text after an empty chat", until: () => test.shows(test.omar), then: () => {
                test.noUndo("For Omar", "", "after an empty chat")
                test.eraseAll("Only for Omar")
                test.shell.openChat(test.lina)
            } },
            { what: "an empty chat after an empty chat", until: () => test.shows(test.lina), then: () => {
                test.noUndo("", "", "both are empty")
                test.shell.openChat(test.omar)
            } },
            { what: "a text in one", until: () => test.shows(test.omar), then: () => {
                test.noUndo("", "", "both are empty again")
                test.box.focusText()
                test.type("For Omar")
                test.box.subjectField.forceActiveFocus()
                test.type("Omar")
                test.shell.openChat(test.lina)
            } },
            { what: "an empty chat after a text", until: () => test.shows(test.lina), then: () => {
                test.noUndo("", "", "after a text")
                test.box.focusText()
                test.type("For Lina")
                test.shell.openChat(test.omar)
            } },
            { what: "a text after a text", until: () => test.shows(test.omar), then: () => {
                test.noUndo("For Omar", "Omar", "both have a text")
                // In one chat the undo works.
                test.box.focusText()
                test.type("!")
                test.box.textArea.undo()
                test.check(test.box.textArea.text === "For Omar", "undo in the chat, got " + test.box.textArea.text)
                test.box.subjectField.clear()
                test.shell.openChat(test.lina)
            } },
            { what: "and back", until: () => test.shows(test.lina), then: () => test.noUndo("For Lina", "", "back") },

            // A switch before the ack, a double Send, and Undo from the other chat.
            { what: "sent, and another chat in the same turn", then: () => {
                test.box.focusText()
                test.box.send()
                test.box.send()
                test.check(test.flow.sends.records.length === 1 && test.box.textArea.readOnly, "one send, and the box waits")
                test.chats.write(test.shell.chat, { text: "Too late", subject: "" })
                test.check(test.text(test.lina) === "For Lina", "a text on its way does not change")
                test.shell.openChat(test.omar)
            } },
            { what: "the Outbox has it", until: () => test.shows(test.omar) && test.outbox.length === 1 && test.chats.states[test.lina] === undefined, then: () => {
                test.holds(test.omar, "For Omar", "the other chat")
                test.noUndo("For Omar", "", "after a send")
                test.check(test.outbox[0].account === 1 && test.same(test.outbox[0].to, ["Lina Haddad"]) && test.outbox[0].subject === "For Lina",
                           "to Lina, got " + JSON.stringify(test.outbox[0]))
                test.flow.undo(test.outbox[0].id)
            } },
            { what: "Undo goes back to its chat", until: () => test.shows(test.lina) && test.settled() && test.box.focused, then: () => {
                test.holds(test.lina, "For Lina", "undone")
                test.check(test.box.subjectField.text === "", "no subject of its own, got " + test.box.subjectField.text)
                test.check(test.text(test.omar) === "For Omar", "the other text stays")
                test.box.subjectField.forceActiveFocus()
                test.type("Old")
                test.box.subjectField.selectAll()
                test.key(Qt.Key_Backspace)
                test.box.focusText()
                // Ctrl Enter twice.
                test.key(Qt.Key_Return, Qt.ControlModifier)
                test.key(Qt.Key_Return, Qt.ControlModifier)
            } },
            { what: "one mail", until: () => test.outbox.length === 1 && test.chats.states[test.lina] === undefined && test.flow.toast.visible, then: () => {
                test.check(test.flow.sends.records.length === 1, "one send, got " + test.flow.sends.records.length)
                test.check(test.flow.toast.action === "Undo", "the pill has Undo")
                const pill = test.flow.toast.contentItem
                test.check(pill.mapToItem(test.box, 0, pill.height).y <= 0, "and hides no part of the box")
                test.check(test.shell.chatPane.listView.activeFocus, "the keys are with the messages")
                test.noUndo("", "", "after Send")
                test.box.focusText()
                test.type("Newer")
                test.flow.undo(test.outbox[0].id)
            } },
            { what: "over a newer text, Undo opens the sheet", until: () => test.sheet.opened && test.settled(), then: () => {
                test.check(test.sheetText() === "For Lina" && test.emails(test.flow.sheetState) === "lina.haddad@example.com", "the sent text, got " + test.sheetText())
                test.check(test.text(test.lina) === "Newer", "the newer text stays in its box")
                test.sheet.discardClicked()
            } },

            // A draft is in one place.
            { what: "the sheet is gone", until: () => !test.sheet.visible, then: () => {
                test.flow.toast.close()
                test.chats.save()
            } },
            { what: "the texts are saved", until: () => test.drafts.length === 2 && test.drafts.some(d => d.snippet === "Newer"), then: () => {
                test.check(test.same(test.drafts.map(d => d.chat).sort(), [test.lina, test.omar]), "each draft names its chat")
                test.kept = test.drafts.find(d => d.chat === test.lina).id
                test.box.focusText()
                test.type(", now")
                test.flow.resumeDraft(test.kept)
            } },
            { what: "it opens in the sheet", until: () => test.sheet.opened, then: () => {
                test.check(test.sheetText() === "Newer, now", "with its last words, got " + test.sheetText())
                test.check(test.flow.sheetState.draftId === test.kept && test.chats.states[test.lina] === undefined, "and left the box")
                test.check(test.box.textArea.text === "" && !test.box.canSend, "which is empty, got " + test.box.textArea.text)
                test.sheet.close()
            } },
            { what: "it is no chat's any more", until: () => !test.sheet.visible && test.drafts.some(d => d.id === test.kept && d.chat === ""), then: () => {
                test.check(test.chats.savedId === "" && test.box.textArea.text === "", "the box stays empty")
                test.flow.discardSaved(test.kept)
            } },
            { what: "discarded", until: () => test.drafts.length === 1 && test.flow.toast.visible, then: () => {
                test.flow.toast.close()
                test.box.focusText()
                test.type("Bigger")
                test.key(Qt.Key_Return, Qt.ControlModifier | Qt.ShiftModifier)
            } },
            { what: "the full composer", until: () => test.sheet.opened, then: () => {
                test.check(test.sheetText() === "Bigger" && test.emails(test.flow.sheetState) === "lina.haddad@example.com"
                           && test.sheet.fromAddress === "sam@example.com", "takes the text, the people and the account")
                test.check(test.chats.states[test.lina] === undefined, "from the box")
                test.sheet.discardClicked()
            } },
            { what: "discarded there", until: () => !test.sheet.visible && test.drafts.length === 1, then: () => {
                test.flow.toast.close()
                // Discard in Drafts, of a text in a box.
                test.box.focusText()
                test.type("Away")
                test.chats.save()
            } },
            { what: "saved", until: () => test.drafts.length === 2, then: () => test.flow.discardSaved(test.chats.states[test.lina].draftId) },
            { what: "a discarded draft leaves its box", until: () => test.drafts.length === 1, then: () => {
                test.check(test.box.textArea.text === "" && test.chats.states[test.lina] === undefined, "empty, got " + test.box.textArea.text)
                test.flow.toast.close()
                test.box.focusText()
                test.type("a")
                test.chats.save()
                test.key(Qt.Key_Backspace)
                test.check(test.chats.states[test.lina] === undefined, "nothing is held")
            } },
            { what: "a text deleted by hand leaves no draft", until: () => test.drafts.length === 1 && Object.keys(test.flow.writes).length === 0, then: () => {
                test.box.focusText()
                test.type("Sent on the phone")
                test.chats.save()
            } },

            // A draft that an agent discarded: the store loses it with no word from here.
            { what: "saved, then lost", until: () => test.drafts.length === 2 && Object.keys(test.flow.writes).length === 0, then: () => {
                const state = test.chats.states[test.lina]
                Composer.discardDraft(state.draftId, test.flow.revision(state) + 1)
            } },
            { what: "it leaves its box", until: () => test.chats.states[test.lina] === undefined, then: () => {
                test.check(test.box.textArea.text === "" && !test.box.canSend && test.flow.toast.message.includes("elsewhere"), "empty, got " + test.box.textArea.text)
                test.flow.toast.close()
                test.box.focusText()
                test.type("One")
                test.chats.save()
            } },
            { what: "saved again", until: () => test.drafts.length === 2 && Object.keys(test.flow.writes).length === 0, then: () => {
                const state = test.chats.states[test.lina]
                test.kept = state.draftId
                Composer.discardDraft(state.draftId, test.flow.revision(state) + 1)
                test.type(" more")
            } },
            { what: "newer words stay, as another draft", until: () => test.text(test.lina) === "One more" && test.chats.states[test.lina].draftId !== test.kept, then: () => {
                test.holds(test.lina, "One more", "kept")
                test.box.textArea.clear()
                test.shell.openChat(test.pair)
            } },

            // A group: everyone is named, and a reply is for everyone.
            { what: "a group", until: () => test.shows(test.pair), then: () => {
                test.check(test.flow.defaultReplyAll, "a reply in a group's chat goes to all")
                test.box.focusText()
                test.type("Both of you")
                test.holds(test.pair, "Both of you", "a group")
                test.click("chatTo")
                test.check(test.find(test.box, c => c.objectName === "chatEveryone") !== null, "the whole list opens")
                // Karim's address becomes one of the other account's: the chat stays, the next mail would skip him.
                MailService.saveIdentity(2, "karim.mansour@example.org", "")
            } },
            { what: "a person who is not in the chat's mail any more", until: () => test.shell.chat?.to.length === 1, then: () => {
                test.holds(test.pair, "Both of you", "the text keeps its people")
                test.check(test.find(test.box, c => c.objectName === "chatDiffers") !== null, "and the box says so")
                test.box.focusText()
                test.type("!")
                test.holds(test.pair, "Both of you!", "more letters change no people")
                test.box.send()
            } },
            { what: "it goes to those the box named", until: () => test.outbox.length === 1 && test.chats.states[test.pair] === undefined, then: () => {
                test.check(test.same(test.outbox[0].to, ["Karim Mansour", "Lina Haddad"]), "both, got " + JSON.stringify(test.outbox[0].to))
                test.check(test.same(test.box.people.map(p => p.email), ["lina.haddad@example.com"]), "the next one goes to Lina only")
                test.flow.undo(test.outbox[0].id)
            } },
            { what: "undone", until: () => test.settled() && test.text(test.pair) !== "", then: () => {
                test.holds(test.pair, "Both of you!", "undone")
                MailService.removeIdentity(2, "karim.mansour@example.org")
                MailService.saveIdentity(1, "karim.mansour@example.org", "")
            } },
            { what: "a chat that is gone leaves its text in Drafts", until: () => test.shell.chat === null && test.flow.toast.visible, then: () => {
                test.check(test.flow.toast.action === "Open" && test.chats.states[test.pair] === undefined, "the toast, got " + test.flow.toast.message)
                test.flow.toast.actionClicked()
            } },
            { what: "Open shows it", until: () => test.sheet.opened, then: () => {
                test.check(test.sheetText() === "Both of you!" && test.emails(test.flow.sheetState) === "karim.mansour@example.org,lina.haddad@example.com",
                           "with its people, got " + test.emails(test.flow.sheetState))
                test.sheet.discardClicked()
                MailService.removeIdentity(1, "karim.mansour@example.org")
            } },

            // An alias that goes while a text is from it: the box names the address that sends.
            { what: "a text from an alias", until: () => !test.sheet.visible, then: () => {
                test.flow.toast.close()
                MailService.saveIdentity(1, "sales@example.com", "")
                test.shell.openChat(test.lina)
            } },
            { what: "the alias", until: () => test.shows(test.lina) && test.flow.senderAt("sales@example.com") !== null, then: () => {
                test.chats.write(Object.assign({}, test.shell.chat, { from: "sales@example.com" }), { text: "From sales", subject: "" })
                test.check(test.box.from === "sales@example.com" && test.find(test.box, c => c.objectName === "chatDiffers") === null, "from the alias, got " + test.box.from)
                MailService.removeIdentity(1, "sales@example.com")
            } },
            { what: "the alias is gone", until: () => test.flow.senderAt("sales@example.com") === null, then: () => {
                test.check(test.box.from === "sam@example.com" && test.find(test.box, c => c.objectName === "chatDiffers") !== null, "the box says so, got " + test.box.from)
                test.box.textArea.clear()
            } },

            // The reply of a group, by R, and of a person.
            { what: "the group again", until: () => !test.sheet.visible && test.shell.chatList.book.has(test.pair), then: () => {
                test.flow.toast.close()
                test.shell.openChat(test.pair)
            } },
            { what: "its messages", until: () => test.shows(test.pair) && test.shell.chatPane.listView.count > 0, then: () => test.shell.chatPane.threadOpened(0) },
            { what: "a thread of the group", until: () => test.shell.thread !== null && test.flow.message >= 0, then: () => {
                test.shell.focusList()
                test.key(Qt.Key_R)
            } },
            { what: "R answers everyone", until: () => test.flow.replying, then: () => {
                test.check(test.flow.replyState.kind === "replyAll", "reply all, got " + test.flow.replyState.kind)
                test.check(test.emails(test.flow.replyState) === "karim.mansour@example.org,lina.haddad@example.com", "got " + test.emails(test.flow.replyState))
                test.check(test.flow.replyEditor.recipients.length === 2, "the reply names both")
                test.flow.discardReply()
                test.shell.showFolders(true)
                test.check(!test.flow.defaultReplyAll, "the folders keep the setting")
                test.shell.showFolders(false)
                test.shell.openChat(test.lina)
            } },
            { what: "a person's chat", until: () => test.shows(test.lina), then: () => {
                test.check(!test.flow.defaultReplyAll, "a person's chat keeps the setting")
                // An address that no mail goes to: the send is refused before the Outbox.
                test.chats.write(Object.assign({}, test.shell.chat, { to: [{ name: "Bad", email: "bad@localhost" }] }), { text: "Not lost", subject: "" })
                test.box.send()
            } },
            { what: "a refused text stays", until: () => test.refusals === 1, then: () => {
                test.check(test.box.textArea.text === "Not lost" && test.box.canSend && test.flow.toast.error, "it can be sent again, got " + test.box.textArea.text)
                test.flow.toast.close()
                test.box.textArea.clear()
                test.box.focusText()
                test.type("After a restart")
                test.check(test.flow.mayQuit(), "the quit saves it")
                test.window.destroy()
                test.window = null
            } },

            // A new window finds the texts in the drafts.
            { what: "the window is gone", until: () => test.drafts.some(d => d.snippet === "After a restart"), then: () => test.window = appWindow.createObject(test) },
            { what: "the text is in its box", until: () => test.shows(test.lina) && test.box.textArea.text !== "", then: () => {
                test.holds(test.lina, "After a restart", "a new window")
                test.shell.openChat(test.omar)
            } },
            { what: "so is the other one", until: () => test.shows(test.omar) && test.box.textArea.text !== "", then: () => {
                test.holds(test.omar, "For Omar", "a new window")
                test.box.textArea.insert(test.box.textArea.length, "!")
                MailService.removeAccount(2)
            } },

            // Its account goes: the text waits in the sheet for another From.
            { what: "the account is gone", until: () => test.sheet.opened && test.flow.accounts.length === 2, then: () => {
                test.check(test.sheetText() === "For Omar!" && test.flow.sheetState.account === -1, "the text without an account, got " + test.sheetText())
                test.sheet.send()
                test.check(test.flow.sends.records.length === 0, "it is not sent from another one")
                test.sheet.discardClicked()
            } },
            { what: "the end", until: () => !test.sheet.visible, then: () => {
                look.setValue("mailView", undefined)
                composeFile.setValue("undoSend", undefined)
                test.flow.toast.close()
            } },
            { what: "at rest", until: () => !test.flow.toast.visible },
        ]
    }
}
