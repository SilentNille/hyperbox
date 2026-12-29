import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"
import "../../../ui/tests/support/reveal.js" as Scroll

// Captures of chat mode (docs/adr/0031) on the real window (Main.qml) in the demo. The out file's
// name picks the state, the theme, the style and the window size:
//   hb capture crates/app/tests/capture/ChatsApp.qml <dir>/chat-dark-classic-1440x900.png 1440 900 dark
// With HYPERBOX_DEMO_LONG_CHAT=1 the chat with Lina has more than 100 threads, and there is a
// group of four people.
// States: list (no chat chosen), chat (one open), flat (flat rows, compact), group, thread (a thread of it open), below (one
// under the messages), full (one in full view), up (older messages), machine (an automated sender's
// chat), entry (the pointer on a message), keys (a message chosen with the arrows), opening (the
// messages load), empty, offline, hover, pressed, focus, automated (the section open), account (one
// account's chats), filter, nomatch, folders, loading, nomail, long (long names and lines), many
// (hundreds of chats, at the end of People). The box under the messages: box (the keyboard in it), write
// (a text), tall (a long one), both (a group), crowd (many people), everyone (all of them open), changed
// (the chat has other people now), lost (another app took the draft's server copy), sent (the undo window), after (no undo
// window; HYPERBOX_DEMO_STATE=send-offline or send-reject: what comes of it). With
// HYPERBOX_DEMO_STATE=send-copy, names that hide an address: disguise (one person), twins (two people
// with one name), twinsopen (all of them open), twinsreply (the reply to both). merged (two addresses
// in one chat, with the choice of the address open). With HYPERBOX_DEMO_SHARED_THREAD=1: shared (a reply to
// one of two unrelated people whose mail is in one thread). event (a new event with a group).
// The person's own order: arranged (a pin, sections and a group with an own name, open), pinmenu (the
// menu of a chat), naming (its name), sectionpick (Move to section), sectionmenu (the menu of a section).
// The further choices: toolmenu (the grouping button and its menu), domain (Everyone from a domain),
// across (a chat of two accounts, with the choice of the address open), acrosspick (Merge with… of all
// accounts), moved (threads of another chat), movepick (Move to another chat…), grouping (Settings).
Item {
    id: test
    readonly property bool busy: true
    property int timeout: 30000
    readonly property var args: Qt.application.arguments.filter(a => !a.startsWith("-qmljsdebugger="))
    readonly property string out: args[2]
    readonly property var parts: out.split("/").pop().match(/^(\w+)-(dark|light)-(classic|islands|inverted)-(\d+)x(\d+)\.png$/)
    readonly property string state: parts[1]
    readonly property var main: mainLoader.item

    Settings { id: look; location: AppInfo.settingsFile; category: "appearance" }
    Settings { id: place; location: AppInfo.settingsFile; category: "window" }
    Settings { id: undo; location: AppInfo.settingsFile; category: "compose" }
    Component.onCompleted: {
        look.setValue("mode", parts[2])
        look.setValue("theme", "hyperbox")
        look.setValue("layout", parts[3])
        look.setValue("readingPane", state === "below" ? "bottom" : "right")
        look.setValue("mailView", "chat")
        look.setValue("chatStyle", state === "flat" ? "flat" : "bubbles")
        look.setValue("chatMerges", state === "merged" ? JSON.stringify({ '[1,"sam@example.com"]': [["lina.haddad@example.com", "karim.mansour@example.org"]] }) : undefined)
        look.setValue("chatTools", further)
        look.setValue("chatSpacing", state === "flat" ? "compact" : "comfortable")
        look.setValue("chatArrangement", ordered ? JSON.stringify({
            sections: [{ id: 1, name: "Family" }, { id: 2, name: "Work" }, { id: 3, name: "Club", closed: true }],
            chats: { '[1,"sam@example.com"]': { "p/lina.haddad@example.com": { pinned: true, name: "Sister" }, "p/karim.mansour@example.org": { section: 1 } } } }) : undefined)
        place.setValue("lastChat", "")
        place.setValue("lastMailbox", undefined)
        place.setValue("fullView", false)
        look.sync()
        place.sync()
        undo.setValue("undoSend", state === "after" || disguised ? 0 : 30)
        undo.sync()
        mainLoader.active = true
    }
    Loader {
        id: mainLoader
        active: false
        sourceComponent: Main { width: Number(test.parts[4]); height: Number(test.parts[5]) }
    }
    LayoutAudit { id: audit }
    TestEvent { id: input }

    readonly property var mallory: ({ name: "Lina Haddad <lina.haddad@example.com>" + "\u00A0".repeat(60), email: "mallory@evil.example.net" })
    readonly property var twins: [{ name: "Lina Haddad", email: "lina.haddad@example.com" }, { name: "Lina Haddad", email: mallory.email }]
    // Who the mail that starts the chat goes to.
    readonly property var disguised: state === "disguise" ? [mallory] : state.startsWith("twins") ? twins : null
    readonly property string disguisedKey: disguised ? "1/p/" + disguised.map(p => p.email).join(",") : ""

    readonly property bool ordered: ["arranged", "pinmenu", "naming", "sectionpick", "sectionmenu"].includes(state)

    readonly property bool further: ["toolmenu", "domain", "across", "acrosspick", "moved", "movepick", "grouping"].includes(state)

    property var shell: null
    readonly property var chats: shell?.chatList ?? null
    function find(item, match) {
        if (!item || !item.visible) return null
        if (match(item)) return item
        for (const child of item.children) {
            const found = find(child, match)
            if (found) return found
        }
        return null
    }
    function row(name) { return find(chats.listView, c => c.objectName === "chatRow" && c.fullName.startsWith(name)) }
    function entry(index) { return find(shell.chatPane.listView.itemAtIndex(index), c => c.objectName === "chatEntry") }
    function click(item) { input.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, -1) }
    function fake(section, names, more = {}) {
        const now = Format.now / 1000
        return names.map((n, i) => Object.assign({ key: "1/p/" + section + i, account: shell.accounts[i % shell.accounts.length].id, section,
            people: n.split("+").map(p => ({ name: p, email: p.toLowerCase().replace(/ /g, ".") + "@example.com" })), date: now - i * i * 2400,
            unread: [0, 3, 0, 0, 1240][i % 5], snippet: "Can we move the review to Thursday? The room is free after lunch and everyone can come.", own: i % 4 === 2, last: n.split("+")[0] }, more))
    }
    function part(chats, total = chats.length) { return { total, unread: 4, chats } }
    function open() {
        const none = part([])
        if (["chat", "flat", "thread", "below", "full", "up", "entry", "keys", "opening", "empty", "offline", "hover", "pressed", "focus",
             "box", "write", "tall", "crowd", "everyone", "changed", "lost", "sent", "after"].includes(state)) click(row("Lina"))
        else if (ordered) {
            const key = chats.sections.groups.chats[0].key
            chats.arrangementRequested(chats.book.arranged(key, JSON.stringify({ name: "Project team" })))
            chats.arrangementRequested(chats.book.arranged(key, JSON.stringify({ place: 2 })))
            shell.openChat(key)
        } else if (state === "merged") shell.openChat("1/p/karim.mansour@example.org")
        else if (state === "shared") shell.openChat("1/p/nora@customer.example.net")
        else if (state === "across") shell.mergeChats({ key: "1/p/karim.mansour@example.org" }, "2/p/omar.farouk@example.org")
        else if (further) shell.openChat("1/p/karim.mansour@example.org")
        else if (state === "event") shell.openChat(chats.sections.groups.chats[0].key)
        else if (state === "group" || state === "both") click(find(chats.listView, c => c.objectName === "chatRow" && c.people > 1))
        else if (state === "automated") click(find(chats.listView, c => c.objectName === "chatSection" && c.section === "automated"))
        else if (state === "account") shell.chooseAccount(1)
        else if (state === "filter") { chats.search.input.forceActiveFocus(); chats.search.text = "li" }
        else if (state === "nomatch") { chats.search.input.forceActiveFocus(); chats.search.text = "zzz" }
        else if (state === "folders") shell.showFolders(true)
        else if (state === "loading" || state === "nomail") {
            chats.syncing = state === "loading"
            chats.sections = { people: none, groups: none, automated: none }
        } else if (state === "long") {
            const long = ["Prof. Dr. Maximiliane Katharina von Hohenberg-Lichtenstein", "averylongmailboxnamewithnospaces.and.more", "Li"]
            chats.sections = { people: part(fake("people", long)), groups: part(fake("groups", ["Alexandria Montgomery+Bartholomew Featherstonehaugh+Constantine Papadopoulos+Dorothea Winterbottom", "Al+Bo"])), automated: none }
        } else if (state === "many") {
            const names = Array.from({ length: 60 }, (_, i) => "Person Number" + (i + 1))
            chats.sections = { people: part(fake("people", names), 480), groups: part(fake("groups", names.slice(0, 20).map(n => n + "+Omar Said")), 90), automated: none }
        }
    }
    readonly property string note: "Lunch on Thursday?\nThe new place by the river is open. I can book a table for one o'clock."
    readonly property int pause: state === "after" ? 4000 : 1600
    function write() {
        const box = shell.chatBox
        const many = Array.from({ length: 24 }, (_, i) => ({ name: ["Lina Haddad", "Prof. Dr. Maximiliane Katharina von Hohenberg", "Al"][i % 3] + " " + (i + 1), email: "person." + (i + 1) + "@example.com" }))
        if (state === "crowd" || state === "everyone") box.chat = Object.assign({}, box.chat, { to: many })
        if (state === "changed") shell.compose.chats.write(Object.assign({}, box.chat, { to: many.slice(0, 2) }), { text: note, subject: "" })
        box.focusText()
        if (state === "box") return
        if (state !== "changed") box.textArea.text = state === "tall" ? Array.from({ length: 40 }, (_, i) => "Line " + (i + 1) + " of a long mail.").join("\n") : note
        box.focusText()
        if (["merged", "across"].includes(state)) find(box, c => c.objectName === "chatTo").clicked()
        if (state === "everyone" || state === "twinsopen") box.allPeople = true
        if (state === "lost") {
            const chats = shell.compose.chats
            chats.put(box.chat.key, Object.assign({}, chats.states[box.chat.key], { lost: true }))
        }
        if (state === "sent" || state === "after") box.send()
    }
    function group() {
        const arrange = chats.arrange
        if (state === "toolmenu") click(find(chats, c => c.objectName === "chatGrouping"))
        else if (state === "domain") {
            shell.openChat("1/p/karim.mansour@example.org")
            arrange.chat = shell.chat
            arrange.pick("example.org")
            arrange.picker.query = "Work"
        } else if (state === "acrosspick") shell.mergePicker.start(shell.chat)
        else if (state === "movepick") shell.mergePicker.start(shell.chat, shell.chatPane.listView.itemAtIndex(0).threadId)
        else if (state === "moved") {
            shell.moveThread(shell.chat, shell.chatPane.listView.itemAtIndex(0).threadId, "1/p/lina.haddad@example.com")
            shell.openChat("1/p/lina.haddad@example.com")
        } else {
            const key = shell.chat.key
            shell.chatArrangementRequested(chats.book.arranged(key, JSON.stringify({ rule: ["example.org", "Work"] })))
            shell.chatMergesRequested(chats.book.marked(key, true))
            main.openSettingsSection("Appearance")
            Qt.callLater(openPart)
        }
    }
    function openPart() {
        const toggle = find(main.contentItem, c => c.objectName === "chatGroupingToggle")
        if (!toggle) return Qt.callLater(openPart)
        toggle.clicked()
        Qt.callLater(() => Scroll.reveal(find(main.contentItem, c => c.objectName === "chatMarkRemove") ?? toggle))
    }
    property real since: 0
    function rested(ms) { return Date.now() - since > ms }
    StepDriver {
        windows: test.main ? [test.main] : []
        interval: 100
        timeout: 12000
        steps: [
            { what: "the chats", until: () => {
                  test.shell = test.main ? test.find(test.main.contentItem, i => i.compose !== undefined && i.openGlobalMore !== undefined) : null
                  return !!test.chats && ["people", "groups", "automated"].every(s => test.chats.sections[s].total > 0)
              }, then: () => test.since = Date.now() },
            { what: "all mail is in", until: () => test.rested(1200), then: () => {
                  test.since = Date.now()
                  if (!test.disguised) return test.open()
                  const compose = test.shell.compose
                  compose.show({ key: compose.nextKey++, draftId: Composer.newDraftId(), thread: -1, kind: "new", message: -1,
                                 account: 1, from: "sam@example.com", replies: { reply: [], replyAll: [] }, subject: "Lunch", text: "Are you there?",
                                 recipients: test.disguised.map(p => Object.assign({ field: "to", invalid: false }, p)) })
              } },
            { what: "a mail to them", until: () => !test.disguised || test.shell.compose.sheet.opened, then: () => { if (test.disguised) test.shell.compose.sheet.send() } },
            { what: "it left", until: () => !test.disguised || !test.shell.compose.sheet.visible && test.shell.compose.sends.records.every(r => r.phase === "sent"),
              then: () => { if (test.disguised) MailService.retry() } },
            { what: "their chat", until: () => !test.disguised || test.chats.book.has(test.disguisedKey), then: () => {
                  test.since = Date.now()
                  if (test.disguised) test.shell.openChat(test.disguisedKey)
              } },
            { what: "the state", until: () => test.rested(700), then: () => {
                  test.since = Date.now()
                  const messages = test.shell.chatPane?.listView
                  if (test.state === "thread") test.click(test.entry(0))
                  else if (test.state === "below") test.click(test.entry(2))
                  else if (test.state === "full") {
                      test.shell.toggleFullView()
                      test.click(test.entry(2))
                  }
                  else if (test.state === "up") messages.contentY -= 700
                  else if (test.state === "machine") test.shell.openChat(test.chats.sections.automated.chats[0].key)
                  else if (test.state === "entry") input.mouseMove(test.entry(0), 60, 20, -1, Qt.NoButton, Qt.NoModifier)
                  else if (test.state === "keys") {
                      test.shell.focusList(Qt.TabFocusReason)
                      input.keyClick(Qt.Key_Up, Qt.NoModifier, -1)
                      input.keyClick(Qt.Key_Up, Qt.NoModifier, -1)
                  } else if (test.state === "opening" || test.state === "empty") {
                      test.shell.chatPane.loading = test.state === "opening"
                      test.shell.chatPane.model = null
                  }
                  else if (test.state === "offline") {
                      test.shell.banner.text = "No connection. Hyperbox shows the mail on this device."
                      test.shell.banner.shown = true
                  }
                  else if (test.state === "hover") input.mouseMove(test.row("Omar"), 90, 20, -1, Qt.NoButton, Qt.NoModifier)
                  else if (test.state === "pressed") input.mousePress(test.row("Omar"), 90, 20, Qt.LeftButton, Qt.NoModifier, -1)
                  else if (test.state === "focus") {
                      test.chats.focusCurrent()
                      input.keyClick(Qt.Key_Down, Qt.NoModifier, -1)
                  } else if (["box", "write", "tall", "both", "crowd", "everyone", "changed", "lost", "sent", "after", "disguise", "twins", "twinsopen", "merged", "across"].includes(test.state)) test.write()
                  else if (test.further) test.group()
                  else if (test.state === "twinsreply" || test.state === "shared") {
                      test.shell.chatPane.threadOpened(0)
                      Qt.callLater(() => test.shell.compose.reply(true))
                  }
                  else if (test.state === "event") test.click(test.find(test.shell.chatPane, c => c.objectName === "chatEvent"))
                  else if (test.ordered && test.state !== "arranged") {
                      const about = test.state === "sectionmenu" ? test.find(test.chats.listView, c => c.objectName === "chatSection" && c.name === "Work") : test.row("Sister")
                      input.mouseClick(about, 120, 16, Qt.RightButton, Qt.NoModifier, -1)
                      if (test.state === "naming") test.chats.arrange.chatMenu.itemAt(1).click()
                      if (test.state === "sectionpick") test.chats.arrange.chatMenu.itemAt(2).click()
                  }
                  else if (test.state === "many") test.chats.listView.contentY = 3300
              } },
            { what: "at rest", until: () => test.rested(test.pause), then: () => {
                  audit.run(test.main, null)
                  test.main.contentItem.grabToImage(image => { image.saveToFile(test.out); Qt.exit(0) })
              } }
        ]
    }
}
