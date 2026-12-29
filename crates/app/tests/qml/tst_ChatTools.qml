import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. The further choices of the grouping (docs/adr/0031), on the real
// window: a sender marked as automated or as a person, and a restart. Each choice moves mail on the
// screen only: the box shows who a new mail goes to after each of them.
Item {
    id: test
    readonly property bool busy: driver.busy
    property int timeout: 60000
    property var window: null
    Settings { id: look; location: AppInfo.settingsFile; category: "appearance" }
    Component { id: appWindow; Main { width: 1440; height: 900 } }
    Component.onCompleted: {
        look.setValue("mailView", "chat")
        look.setValue("chatAutomated", true)
        look.sync()
        window = appWindow.createObject(test)
    }
    TestEvent { id: input }

    readonly property var parts: window?.contentItem.children[0].children ?? []
    readonly property var shell: parts.find(c => c.item && c.item.compose)?.item ?? null
    readonly property var chats: shell?.chatList ?? null
    readonly property var arrange: chats?.arrange ?? null
    readonly property string lina: "1/p/lina.haddad@example.com"
    property string machine
    readonly property string linaMachine: lina.replace("/p/", "/a/")
    readonly property string asPerson: machine.replace("/a/", "/p/")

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
        return String(look.value("chatMerges"))
    }

    // The box shows and holds exactly these addresses.
    function goesTo(emails, what) {
        const people = shell.chatBox.people.map(p => p.email)
        check(people.join() === emails.join(), what + ": to " + emails + ", got " + people)
        check(!find(shell.chatBox, "chatDiffers"), what + ": and no warning")
    }
    function items() { return Array.from({ length: arrange.chatMenu.count }, (_, i) => arrange.chatMenu.itemAt(i)).filter(i => i.visible && i.text).map(i => i.text).join() }
    function shows(key) { return shell.chatActive && shell.chat.key === key && shell.chatRowsIn }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.chats?.sections.groups.total > 1 && test.chats.sections.automated.total > 0 && test.row(test.lina) !== null, then: () => {
                test.machine = test.chats.sections.automated.chats.find(c => !c.closed)?.key ?? test.chats.sections.automated.chats[0].key
                test.click(test.row(test.lina), "Lina", Qt.RightButton)
            } },
            { what: "the menu", until: () => test.arrange.chatMenu.opened, then: () => {
                test.check(test.items() === "Pin,Rename…,Move to section…", "no further choice at first, got " + test.items())
                test.key(Qt.Key_Escape)
            } },

            // A person is a machine, and a person again.
            { what: "the further choices", until: () => test.closed(), then: () => {
                test.shell.chatTools = true
                test.shell.openChat(test.lina)
            } },
            { what: "her chat", until: () => test.shows(test.lina), then: () => {
                test.goesTo(["lina.haddad@example.com"], "at first")
                test.click(test.row(test.lina), "Lina", Qt.RightButton)
            } },
            { what: "the longer menu", until: () => test.arrange.chatMenu.opened, then: () => test.choose(test.arrange.chatMenu, "Mark as automated") },
            { what: "she is in Automated", until: () => test.shows(test.linaMachine) && test.placeOf(test.linaMachine) === "" && test.placeOf(test.lina) === "", then: () => {
                test.check(test.chats.sections.automated.chats.some(c => c.key === test.linaMachine), "the section has her")
                test.goesTo(["lina.haddad@example.com"], "as a machine")
            } },
            { what: "the settings have it", until: () => test.saved().includes("automated"), then: () => test.click(test.head("Automated"), "Automated") },
            { what: "Automated is open", until: () => test.placeOf(test.linaMachine) === "Automated", then: () => test.askByKeys(r => r.chat === test.linaMachine) },
            { what: "her menu", until: () => test.arrange.chatMenu.opened, then: () => test.choose(test.arrange.chatMenu, "Mark as a person") },
            { what: "a person again", until: () => test.shows(test.lina) && test.placeOf(test.lina) === "People", then: () => {
                test.goesTo(["lina.haddad@example.com"], "as a person")
                test.check(test.find(test.shell.chatPane, "chatMore") !== null && !test.shell.chatPane.merged, "it is no merged chat")
            } },
            { what: "at rest", until: () => test.shell.chat.unread === 0 && test.closed(), then: () => test.askByKeys(r => r.chat === test.machine) },
            { what: "the menu of a machine", until: () => test.arrange.chatMenu.opened, then: () => test.choose(test.arrange.chatMenu, "Mark as a person") },
            { what: "it is in People", until: () => test.placeOf(test.asPerson) === "People" && test.closed(), then: () => {
                test.check(!test.chats.book.has(test.machine) || test.chats.book.resolve(test.machine) === test.asPerson, "one chat for both kinds")
                test.window.destroy()
                test.window = null
            } },

            // All of it is there after a restart.
            { what: "a new window", until: () => test.window === null, then: () => {
                test.window = appWindow.createObject(test)
                test.window.requestActivate()
            } },
            { what: "its chats", until: () => test.window.active && test.placeOf(test.asPerson) === "People" && test.placeOf(test.lina) === "People", then: () => {} },

            // Everyone from a domain, but not who was put somewhere by hand.
            { what: "the menu for a rule", until: () => test.closed() || test.window.active, then: () => {
                test.shell.chatTools = true
                test.askByKeys(r => r.chat === test.lina)
            } },
            { what: "a rule", until: () => test.arrange.chatMenu.opened, then: () => test.choose(test.arrange.chatMenu, "Everyone from example.com…") },
            { what: "the sections", until: () => test.arrange.picker.opened, then: () => {
                test.check(test.arrange.picker.items.find(i => i.label === "No section")?.current, "no rule yet")
                test.type("Work")
                test.key(Qt.Key_Return)
            } },
            { what: "everyone is there", until: () => test.closed() && test.placeOf(test.lina) === "Work", then: () => {
                const work = test.chats.sections.own[0].chats
                test.check(work.length > 1 && work.every(c => c.people.every(p => p.email.endsWith("@example.com"))), "everyone from there, got " + work.map(c => c.key))
                test.askByKeys(r => r.chat === test.lina)
            } },
            { what: "her menu again", until: () => test.arrange.chatMenu.opened, then: () => test.choose(test.arrange.chatMenu, "Move to section…") },
            { what: "by hand", until: () => test.arrange.picker.opened, then: () => {
                test.check(test.arrange.picker.items.find(i => i.label === "Work")?.current, "she is in Work")
                test.type("People")
                test.key(Qt.Key_Return)
            } },
            { what: "the hand wins", until: () => test.closed() && test.placeOf(test.lina) === "People", then: () => {
                test.check(test.chats.sections.own[0].total > 0, "the others stay")
                test.askByKeys(r => r.chat === test.lina)
            } },
            { what: "her menu for the rule", until: () => test.arrange.chatMenu.opened, then: () => test.choose(test.arrange.chatMenu, "Everyone from example.com…") },
            { what: "the end of the rule", until: () => test.arrange.picker.opened, then: () => {
                test.check(test.arrange.picker.items.find(i => i.label === "Work")?.current, "the rule is known")
                test.type("No sec")
                test.key(Qt.Key_Return)
            } },
            { what: "Work is empty", until: () => test.closed() && test.chats.sections.own[0].total === 0, then: () => {} },
            { what: "the end", then: () => {
                for (const name of ["mailView", "chatAutomated", "chatTools", "chatArrangement", "chatMerges"]) look.setValue(name, undefined)
            } },
        ]
    }
}
