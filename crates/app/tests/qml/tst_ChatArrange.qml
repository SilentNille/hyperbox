import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. The person's own order of the chats (docs/adr/0031), on the real
// window: pin, rename and Move to section from the menu of a chat, with the mouse and the keys; the
// menu of a section; Undo; an address beside each own name; a merged chat; a chat whose mail is
// gone; Automated while it is hidden; and a restart.
Item {
    id: test
    readonly property bool busy: driver.busy
    property int timeout: 60000
    property var window: null
    Settings { id: look; location: AppInfo.settingsFile; category: "appearance" }
    Component { id: appWindow; Main { width: 1440; height: 900 } }
    Component.onCompleted: {
        look.setValue("mailView", "chat")
        look.sync()
        window = appWindow.createObject(test)
    }
    TestEvent { id: input }

    readonly property var parts: window?.contentItem.children[0].children ?? []
    readonly property var shell: parts.find(c => c.item && c.item.compose)?.item ?? null
    readonly property var chats: shell?.chatList ?? null
    readonly property var arrange: chats?.arrange ?? null
    readonly property string lina: "1/p/lina.haddad@example.com"
    property string omar
    property string group
    property string other
    property string machine
    property var omarThreads: []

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
    function click(item, what, button = Qt.LeftButton) {
        check(!!item, what + " shows")
        if (item) input.mouseClick(item, item.width / 2, item.height / 2, button, Qt.NoModifier, -1)
    }
    function choose(menu, label) {
        for (let i = 0; i < menu.count; ++i) if (menu.itemAt(i).text === label) return click(menu.itemAt(i), label)
        check(false, "the menu has " + label)
    }
    function rows() { return Array.from({ length: chats?.listView.count ?? 0 }, (_, i) => chats.listView.model.get(i)) }
    function at(match) {
        const i = rows().findIndex(match)
        chats.listView.positionViewAtIndex(i, ListView.Contain)
        return chats.listView.itemAtIndex(i)
    }
    function row(key) { return at(r => r.chat === key) }
    function head(name) { return at(r => r.kind === "section" && r.name === name) }
    // The name of the section whose chats have this one; empty when the list does not show it.
    function placeOf(key) {
        const all = rows()
        const i = all.findIndex(r => r.chat === key)
        return i < 0 ? "" : all.slice(0, i).reverse().find(r => r.kind === "section").name
    }
    function heads() { return rows().filter(r => r.kind === "section").map(r => r.name).join() }
    // The keyboard is on this row, and asks for its menu.
    function askByKeys(match) {
        chats.focusCurrent()
        chats.listView.currentIndex = rows().findIndex(match)
        key(Qt.Key_F10, Qt.ShiftModifier)
    }
    function closed() { return !arrange.opened && chats.listView.activeFocus }
    function saved() {
        look.sync()
        return String(look.value("chatArrangement"))
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.chats?.sections.groups.total > 1 && test.chats.sections.automated.total > 0 && test.row(test.lina) !== null
                  && test.chats.sections.people.chats.filter(c => c.account === 1 && c.people.length === 1).length > 1, then: () => {
                const people = test.chats.sections.people.chats
                test.omar = people.find(c => c.people[0]?.name === "Omar Farouk").key
                test.other = people.find(c => c.account === 1 && c.people.length === 1 && c.key !== test.lina && c.key !== test.omar && c.closed === "").key
                test.group = test.chats.sections.groups.chats[0].key
                test.machine = test.chats.sections.automated.chats[0].key
                test.check(test.heads() === "People,Groups,Automated", "no other section at first, got " + test.heads())
                test.click(test.row(test.omar), "Omar", Qt.RightButton)
            } },

            // Pin, with the mouse.
            { what: "the menu of a chat", until: () => test.arrange.chatMenu.opened, then: () => {
                test.check(test.shell.chatKey !== test.omar, "a right click opens no chat")
                test.check(test.row(test.omar).menuOpen, "its row stays marked")
                test.choose(test.arrange.chatMenu, "Pin")
            } },
            { what: "pinned", until: () => test.placeOf(test.omar) === "Pinned" && test.closed(), then: () => {
                test.check(test.rows()[1].chat === test.omar, "on top")
                test.check(test.rows().filter(r => r.chat === test.omar).length === 1, "and only there")
            } },
            { what: "the settings have it", until: () => test.saved().includes("pinned"), then: () => test.askByKeys(r => r.chat === test.lina) },

            // An own name, with the keys.
            { what: "the menu by keyboard", until: () => test.arrange.chatMenu.opened && test.arrange.chat.key === test.lina, then: () => {
                test.key(Qt.Key_Down)
                test.key(Qt.Key_Return)
            } },
            { what: "Rename", until: () => test.arrange.naming.opened && test.arrange.naming.title === "Rename this chat", then: () => {
                test.check(test.arrange.naming.body.includes("lina.haddad@example.com"), "it says who the chat is with")
                test.type("omar@example.org")
                test.key(Qt.Key_Return)
            } },
            { what: "an address is no name", until: () => test.arrange.naming.wrong, then: () => {
                test.check(test.arrange.naming.opened && !test.saved().includes("omar@"), "nothing is changed")
                test.key(Qt.Key_A, Qt.ControlModifier)
                test.type("Sister")
                test.key(Qt.Key_Return)
            } },
            { what: "her row", until: () => test.closed() && test.row(test.lina)?.name === "Sister", then: () => {
                test.check(test.row(test.lina).fullName === "Sister (lina.haddad@example.com)", "with the address, got " + test.row(test.lina).fullName)
                test.check(test.chats.listView.currentItem.chat === test.lina, "the keyboard is still on it")
                test.key(Qt.Key_Return)
            } },
            { what: "her chat", until: () => test.shell.chatActive && test.shell.chat.key === test.lina && test.shell.chatRowsIn, then: () => {
                test.check(test.find(test.shell.chatPane, "chatTitle").text === "Sister", "the head has the name")
                const address = test.find(test.shell.chatPane, "chatSubtitle")
                test.check(address.text === "lina.haddad@example.com" && !address.truncated, "and the address, got " + address.text)
                test.shell.chatBox.focusText()
                const to = test.find(test.shell.chatBox, "chatAddress")
                test.check(to?.text === "To lina.haddad@example.com", "the box has it too, got " + to?.text)
                test.chats.search.text = "sist"
            } },
            { what: "the filter finds the own name", until: () => test.chats.filtered && test.rows().filter(r => r.kind === "chat").length === 1 && test.placeOf(test.lina) === "People",
              then: () => test.chats.search.text = "" },
            { what: "a group with a name", until: () => !test.chats.filtered && test.row(test.group) !== null, then: () => {
                test.chats.arrangementRequested(test.chats.book.arranged(test.group, JSON.stringify({ name: "The team" })))
                test.shell.openChat(test.group)
            } },
            { what: "its head", until: () => test.shell.chatActive && test.shell.chat.key === test.group && test.find(test.shell.chatPane, "chatTitle").text === "The team", then: () => {
                const under = test.find(test.shell.chatPane, "chatSubtitle").text
                test.check(test.shell.chat.people.every(p => under.includes(p.email)), "has every address, got " + under)
                test.askByKeys(r => r.chat === test.lina)
            } },

            // A new section from the picker's field, by keyboard.
            { what: "the menu for a section", until: () => test.arrange.chatMenu.opened, then: () => {
                test.key(Qt.Key_End)
                test.key(Qt.Key_Return)
            } },
            { what: "the picker", until: () => test.arrange.picker.opened, then: () => {
                test.check(test.arrange.picker.items.map(i => i.label).join() === "People,New section…" && test.arrange.picker.items[0].current, "People has it, got " + JSON.stringify(test.arrange.picker.items))
                test.type("Family")
            } },
            { what: "its name", until: () => test.arrange.picker.items.length === 1 && test.arrange.picker.items[0].add === "Family", then: () => test.key(Qt.Key_Return) },
            { what: "in the section", until: () => test.closed() && test.placeOf(test.lina) === "Family", then: () => {
                test.check(test.heads() === "Pinned,Family,People,Groups,Automated", "the order, got " + test.heads())
                test.click(test.row(test.group), "the group", Qt.RightButton)
            } },
            // Another one from the dialog, with the mouse.
            { what: "the menu of the group", until: () => test.arrange.chatMenu.opened, then: () => test.choose(test.arrange.chatMenu, "Move to section…") },
            { what: "New section…", until: () => test.arrange.picker.opened, then: () => {
                const items = test.arrange.picker.items
                test.arrange.picker.activate(items.findIndex(i => i.add === ""))
            } },
            { what: "the dialog", until: () => test.arrange.naming.opened && test.arrange.naming.title === "New section", then: () => {
                test.type("Work")
                test.key(Qt.Key_Return)
            } },
            { what: "the second section", until: () => test.closed() && test.placeOf(test.group) === "Work", then: () => test.click(test.row(test.omar), "Omar", Qt.RightButton) },
            { what: "the menu of the pinned chat", until: () => test.arrange.chatMenu.opened, then: () => test.choose(test.arrange.chatMenu, "Move to section…") },
            { what: "a section that is there", until: () => test.arrange.picker.opened, then: () => {
                test.type("wor")
                test.key(Qt.Key_Return)
            } },
            { what: "the move shows: no pin holds it", until: () => test.closed() && test.placeOf(test.omar) === "Work", then: () => {
                test.check(test.heads() === "Family,Work,People,Groups,Automated", "Pinned is gone, got " + test.heads())
                test.click(test.head("Work"), "Work", Qt.RightButton)
            } },

            // The menu of a section.
            { what: "the menu of a section", until: () => test.arrange.sectionMenu.opened, then: () => test.choose(test.arrange.sectionMenu, "Move up") },
            { what: "moved", until: () => test.closed() && test.heads().startsWith("Work,Family,"), then: () => test.askByKeys(r => r.name === "Work") },
            { what: "its menu by keyboard", until: () => test.arrange.sectionMenu.opened, then: () => {
                test.check(!test.arrange.sectionMenu.itemAt(1).enabled && test.arrange.sectionMenu.itemAt(2).enabled, "the first one cannot go up")
                test.key(Qt.Key_Return)
            } },
            { what: "rename the section", until: () => test.arrange.naming.opened && test.arrange.naming.title === "Rename this section", then: () => {
                test.type("Office")
                test.key(Qt.Key_Return)
            } },
            { what: "renamed", until: () => test.closed() && test.placeOf(test.group) === "Office", then: () => test.click(test.head("Office"), "Office") },
            { what: "folded", until: () => test.placeOf(test.group) === "" && test.placeOf(test.lina) === "Family", then: () => {
                test.askByKeys(r => r.name === "People")
                test.check(!test.arrange.opened, "People has no menu")
                // A second address joins her chat.
                test.shell.mergeChats(test.chats.chatWith(test.lina), test.other)
            } },

            // A merged chat has the choices, and Separate gives them back.
            { what: "the merged chat", until: () => test.shell.chat?.addresses.length === 2 && test.chats.chatWith(test.shell.chat.key) !== null, then: () => {
                const both = test.shell.chat
                test.check(both.title === "Sister" && test.placeOf(both.key) === "Family", "keeps name and section, got " + both.title + " in " + test.placeOf(both.key))
                test.check(both.addresses.every(w => test.row(both.key).fullName.includes(w.email)), "and names both addresses")
                test.chats.arrangementRequested(test.chats.book.arranged(both.key, JSON.stringify({ pin: true })))
            } },
            { what: "pinned as one", until: () => test.placeOf(test.shell.chat.key) === "Pinned", then: () => {
                const one = test.chats.chatWith(test.shell.chat.key)
                test.chats.arrangementRequested(test.chats.book.arranged(one.key, JSON.stringify({ pin: false })))
                test.shell.separateChat(one)
            } },
            { what: "separate", until: () => test.placeOf(test.lina) === "Family" && test.placeOf(test.other) === "People", then: () => {
                test.check(test.chats.chatWith(test.lina).title === "Sister" && test.chats.chatWith(test.other).title === "", "one name, for one of them")
                // Mail that goes takes its chat along, and mail that comes back has the choices.
                test.chats.arrangementRequested(test.chats.book.arranged(test.other, JSON.stringify({ pin: true })))
                test.shell.openChat(test.other)
            } },
            { what: "a chat to lose", until: () => test.placeOf(test.other) === "Pinned" && test.shell.chatKey === test.other && test.shell.chatRowsIn && test.shell.threads.threadCount > 0, then: () => {
                const all = Array.from({ length: test.shell.threads.threadCount }, (_, i) => test.shell.threads.threadId(i))
                test.shell.removeTogether(all.map(id => ({ id })), "delete")
            } },
            { what: "its mail is gone", until: () => !test.chats.book.has(test.other) && test.placeOf(test.other) === "", then: () => {
                test.check(!test.heads().includes("Pinned"), "no empty Pinned, got " + test.heads())
                test.check(test.saved().includes(test.other.slice(2)), "the choice stays")
                test.shell.toast.actionClicked()
            } },
            { what: "it is back", until: () => test.placeOf(test.other) === "Pinned", then: () => {
                // A pinned chat of a machine shows also while Automated is hidden.
                test.chats.arrangementRequested(test.chats.book.arranged(test.machine, JSON.stringify({ pin: true })))
                test.shell.openChat(test.machine)
            } },
            { what: "a machine's chat", until: () => test.placeOf(test.machine) === "Pinned" && test.shell.chat?.key === test.machine, then: () => test.shell.chatAutomated = false },
            { what: "Automated is hidden", until: () => !test.heads().includes("Automated"), then: () => {
                test.check(test.placeOf(test.machine) === "Pinned" && test.shell.chatKey === test.machine, "the pinned one stays, open")
                test.window.destroy()
                test.window = null
            } },

            // All of it is there after a restart.
            { what: "a new window", until: () => test.window === null, then: () => {
                test.window = appWindow.createObject(test)
                test.window.requestActivate()
            } },
            { what: "its chats", until: () => test.window.active && test.placeOf(test.lina) === "Family", then: () => {
                test.check(test.heads().startsWith("Pinned,Office,Family,People"), "the sections, got " + test.heads())
                test.check(test.row(test.lina).name === "Sister" && test.placeOf(test.other) === "Pinned", "the name and the pin")
                test.check(!test.head("Office").open && test.placeOf(test.omar) === "", "Office is folded")
                test.click(test.head("Family"), "Family", Qt.RightButton)
            } },

            // A deleted section gives its chats back; Undo brings it again.
            { what: "delete the section", until: () => test.arrange.sectionMenu.opened, then: () => test.choose(test.arrange.sectionMenu, "Delete section") },
            { what: "she is in People", until: () => test.closed() && test.placeOf(test.lina) === "People", then: () => {
                test.check(!test.heads().includes("Family") && test.row(test.lina).name === "Sister", "the section goes, her name stays")
                test.shell.toast.actionClicked()
            } },
            { what: "Undo", until: () => test.placeOf(test.lina) === "Family", then: () => test.askByKeys(r => r.name === "Office") },
            { what: "the other section", until: () => test.arrange.sectionMenu.opened, then: () => test.choose(test.arrange.sectionMenu, "Delete section") },
            { what: "a group goes to Groups", until: () => test.closed() && test.placeOf(test.group) === "Groups" && test.placeOf(test.omar) === "People", then: () => {
                for (const name of ["mailView", "chatArrangement", "chatMerges"]) look.setValue(name, undefined)
            } },
        ]
    }
}
