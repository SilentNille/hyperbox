import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. A calendar event from a chat (docs/adr/0031), on the real window
// in the demo: the chat's people are the guests and its account has the calendar, a merged chat
// gives the one address of its box, nothing is saved before Save, and an account with no calendar
// to write in says so and takes no other one.
Item {
    id: test
    readonly property bool busy: driver.busy
    property int timeout: 60000
    property var window: null
    Settings { id: look; location: AppInfo.settingsFile; category: "appearance" }
    Component { id: appWindow; Main { width: 1440; height: 900 } }
    Component.onCompleted: {
        look.setValue("mailView", "chat")
        look.setValue("chatMerges", JSON.stringify({ '[1,"sam@example.com"]': [[lina, karim]] }))
        look.sync()
        window = appWindow.createObject(test)
    }
    TestEvent { id: input }

    readonly property string lina: "lina.haddad@example.com"
    readonly property string karim: "karim.mansour@example.org"
    readonly property var parts: window?.contentItem.children[0].children ?? []
    readonly property var shell: parts.find(c => c.item && c.item.compose)?.item ?? null
    readonly property var page: parts.find(c => c.objectName === "calendarLoader")?.item ?? null
    readonly property var sections: shell?.chatList?.sections ?? null
    property int events: -1

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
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
    function button() { return find(shell.chatPane, "chatEvent") }
    function editor() { return Array.from(page?.children ?? []).concat(Array.from(page?.data ?? [])).find(c => c.item?.objectName === "calendarQuickCreate")?.item ?? null }
    function opened() { return window.displayingCalendar && !!editor()?.opened }
    function guests() { return JSON.stringify(editor().guests.map(g => g.email)) }
    function saved() { return page.events.length }
    // The editor has these guests, and a calendar of `account` that the person can change.
    function filled(account, emails) {
        check(guests() === JSON.stringify(emails), "guests " + emails + ", got " + guests())
        const calendar = page.accounts.find(a => a.key === "a:" + account).calendars.find(c => c.key === editor().calendarKey)
        check(calendar?.writable === true, "a calendar of account " + account + ", got " + editor().calendarKey)
    }
    function backSteps() {
        return [
            { what: "close the editor", then: () => input.keyClick(Qt.Key_Escape, Qt.NoModifier, -1) },
            { what: "back to the chat", until: () => !test.editor().visible, then: () => {
                test.check(test.saved() === test.events, "closing saves nothing")
                test.window.requestWorkspace(false)
            } },
            { what: "the mail", until: () => !test.window.calendarOpen && test.shell.chatActive, then: () => {} },
        ]
    }
    property var chat: null
    // A click on the button in the chat `pick` gives.
    function startSteps(what, pick) {
        return [
            { what, then: () => {
                test.chat = pick()
                test.check(!!test.chat, what + " is there")
                test.shell.openChat(test.chat.key)
            } },
            { what: what + ": its button", until: () => test.shell.chat?.key === test.chat.key && test.button() !== null, then: () => test.click(test.button(), "New event") },
        ]
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => ["people", "groups", "automated"].every(s => test.sections?.[s].total > 0) && test.shell.accounts.length === 3, then: () => {} },

            // At once, so that Calendar can still load.
            ...test.startSteps("a group", () => test.sections.groups.chats[0]),
            { what: "its event", until: () => test.opened(), then: () => {
                const own = test.shell.accounts.map(a => a.address)
                const emails = test.chat.to.map(p => p.email)
                test.filled(test.chat.account, emails)
                test.check(emails.length > 1 && !emails.some((e, i) => own.includes(e) || emails.indexOf(e) !== i), "other people, each one once, got " + emails)
                test.events = test.saved()
            } },
            ...test.backSteps(),

            ...test.startSteps("a chat of another account", () => test.sections.people.chats.concat(test.sections.groups.chats).find(c => c.account !== 1 && !c.closed)),
            { what: "its calendar", until: () => test.opened(), then: () => test.filled(test.chat.account, test.chat.to.map(p => p.email)) },
            ...test.backSteps(),

            // An event left half-written opens again, and says that it is not the new chat's.
            ...test.startSteps("the group once more", () => test.sections.groups.chats[0]),
            { what: "leave it open", until: () => test.opened(), then: () => test.window.requestWorkspace(false) },
            { what: "the mail again", until: () => !test.window.calendarOpen && test.shell.chatActive, then: () => {} },
            ...test.startSteps("one person", () => test.sections.people.chats.find(c => c.key === "1/p/" + test.lina || c.addresses.length > 0)),
            { what: "the first event", until: () => test.opened(), then: () => {
                test.filled(test.sections.groups.chats[0].account, test.sections.groups.chats[0].to.map(p => p.email))
                test.check(Array.from(test.page.data).some(c => String(c.message ?? "").startsWith("Save or close this event first") && c.visible), "it says so")
            } },
            ...test.backSteps(),

            // The address that the person chose in the box, not the one with the newest mail.
            { what: "the merged chat", then: () => test.shell.openChat("1/p/" + test.lina) },
            { what: "its second address", until: () => test.shell.chat?.addresses.length === 2 && test.button() !== null, then: () => {
                test.chat = test.shell.chat
                test.shell.compose.chats.choose(test.chat, test.chat.addresses[1])
                test.check(test.shell.chatBox.people[0].email === test.chat.addresses[1].email, "the box shows it")
                test.click(test.button(), "New event")
            } },
            { what: "one guest", until: () => test.opened(), then: () => {
                test.filled(1, [test.chat.addresses[1].email])
                test.editor().title = "Lunch from a chat"
                test.check(test.saved() === test.events && !test.page.events.some(e => e.title === "Lunch from a chat"), "nothing is saved before Save")
                test.editor().submit()
            } },
            { what: "saved", until: () => !test.editor().visible && test.page.events.some(e => e.title === "Lunch from a chat"), then: () => {
                const event = test.page.events.find(e => e.title === "Lunch from a chat")
                const emails = event.guests.map(g => g.email).filter(e => !!e)
                test.check(JSON.stringify(emails) === JSON.stringify([test.chat.addresses[1].email]), "Save invites the guests of the editor, got " + emails)
                test.check(test.saved() === test.events + 1, "one event")
                test.check(test.shell.compose.sends.records.length === 0, "no mail from Hyperbox")
                test.window.requestWorkspace(false)
            } },

            { what: "an automated chat", until: () => !test.window.calendarOpen && test.shell.chatActive, then: () => test.shell.openChat(test.sections.automated.chats[0].key) },
            { what: "no button", until: () => test.shell.chat?.section === "automated", then: () => test.check(test.button() === null, "no event with a machine") },

            // Only calendars that the person cannot change.
            { what: "an account without a calendar", then: () => {
                test.page.accounts = test.page.accounts.map(a => a.key !== "a:1" ? a
                    : Object.assign({}, a, { calendars: a.calendars.map(c => Object.assign({}, c, { writable: false })) }))
            } },
            ...test.startSteps("a group again", () => test.sections.groups.chats.find(c => c.account === 1)),
            { what: "the reason", until: () => test.shell.compose.toast.visible, then: () => {
                const toast = test.shell.compose.toast
                test.check(toast.message.includes("has no calendar for new events") && toast.action === "Open Calendar", "it says why, got " + toast.message)
                test.check(!test.window.calendarOpen && !test.editor().visible, "no event in another calendar")
                look.setValue("mailView", undefined)
                look.setValue("chatMerges", undefined)
            } },
        ]
    }
}
