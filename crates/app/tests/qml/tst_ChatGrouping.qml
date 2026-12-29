import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"
import "../../../ui/tests/support/reveal.js" as Scroll

// Run by crates/app/tests/qml.rs. The closed part Grouping of Settings › Appearance (docs/adr/0031), with
// real clicks: its switch shows the grouping button over the chats, the button has the menu of the open
// chat, and a rule or a mark made there is in Settings, which takes it back.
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
    readonly property var settings: parts.find(c => c.item && c.item.removeDialog)?.item ?? null
    readonly property var chats: shell?.chatList ?? null
    readonly property var arrange: chats?.arrange ?? null
    readonly property string email: "lina.haddad@example.com"
    readonly property string lina: "1/p/" + email
    readonly property string linaMachine: "1/a/" + email

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    function key(k) { input.keyClick(k, Qt.NoModifier, -1) }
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
    function set(name) {
        const item = find(settings.pages, name)
        if (item) Scroll.reveal(item)
        click(item, name)
    }
    function items() { return Array.from({ length: arrange.chatMenu.count }, (_, i) => arrange.chatMenu.itemAt(i)).filter(i => i.visible && i.text) }
    function choose(label) { click(items().find(i => i.text === label), label) }
    function shows(key) { return shell.chatActive && shell.chat.key === key && shell.chatRowsIn && shell.chat.unread === 0 && !arrange.opened }
    readonly property var button: find(chats, "chatGrouping")
    function settingsSteps() {
        return [
            { what: "Settings", then: () => test.window.openSettingsSection("Appearance") },
            { what: "Appearance", until: () => !!test.settings?.pages.themeControl.visible && !test.settings.pages.stack.busy, then: () => {
                if (!test.find(test.settings.pages, "chatToolsSwitch")) test.set("chatGroupingToggle")
            } },
            { what: "the part is open", until: () => test.find(test.settings.pages, "chatToolsSwitch") !== null },
        ]
    }
    function closeSteps() {
        return [
            { what: "leave Settings", then: () => test.window.closeSettings() },
            { what: "the chats again", until: () => test.shell.visible && !test.settings.visible },
        ]
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 8000
        steps: [
            { what: "the chats", until: () => test.chats?.sections.people.total > 0 && test.chats.book.has(test.lina), then: () => {
                test.check(test.button === null, "no button at first")
                test.shell.openChat(test.lina)
                test.window.openSettingsSection("Appearance")
            } },
            { what: "the closed part", until: () => !!test.settings?.pages.themeControl.visible && !test.settings.pages.stack.busy, then: () => {
                test.check(test.find(test.settings.pages, "chatToolsSwitch") === null, "it is closed at first")
            } },
            ...test.settingsSteps(),
            { what: "the switch", then: () => {
                test.check(!test.find(test.settings.pages, "chatToolsSwitch").checked, "it is off at first")
                test.check(!test.find(test.settings.pages, "chatRuleRemove") && !test.find(test.settings.pages, "chatMarkRemove"), "nothing to take back")
                test.set("chatToolsSwitch")
            } },
            { what: "it is on, in the file too", until: () => test.shell.chatTools && String(look.value("chatTools")) === "true" },
            ...test.closeSteps(),

            { what: "the button", until: () => test.shows(test.lina) && test.button !== null && test.button.enabled, then: () => test.click(test.button, "the button") },
            { what: "its menu", until: () => test.arrange.chatMenu.opened, then: () => {
                const all = test.items().map(i => i.text).join()
                test.check(all === "Pin,Rename…,Move to section…,Everyone from example.com…,Mark as automated", "all of the choices, got " + all)
                test.check(test.arrange.chat.key === test.lina, "for the open chat")
                test.choose("Everyone from example.com…")
            } },
            { what: "the sections", until: () => test.arrange.picker.opened, then: () => {
                test.type("Work")
                test.key(Qt.Key_Return)
            } },
            { what: "the rule", until: () => test.shows(test.lina) && test.chats.sections.own[0]?.total > 0, then: () => test.click(test.button, "the button") },
            { what: "its menu again", until: () => test.arrange.chatMenu.opened, then: () => test.choose("Mark as automated") },
            { what: "the mark", until: () => test.shows(test.linaMachine) },

            ...test.settingsSteps(),
            { what: "the lists", until: () => test.find(test.settings.pages, "chatRuleRemove") && test.find(test.settings.pages, "chatMarkRemove"), then: () => {
                test.check(test.find(test.settings.pages, "chatRuleRemove").text === "Remove the rule for example.com", "the rule")
                test.check(test.find(test.settings.pages, "chatMarkRemove").text === "Remove the mark of " + test.email, "the mark")
                test.set("chatMarkRemove")
            } },
            { what: "she is a person again", until: () => !test.find(test.settings.pages, "chatMarkRemove") && test.chats.book.has(test.lina), then: () => {
                test.check(test.chats.sections.own[0].total > 0, "the rule is still there")
                test.set("chatRuleRemove")
            } },
            { what: "no rule", until: () => !test.find(test.settings.pages, "chatRuleRemove") && test.chats.sections.own[0].total === 0, then: () => {
                test.check(!test.shell.chatMerges.includes(test.email), "no mark")
                test.set("chatToolsSwitch")
            } },
            ...test.closeSteps(),
            { what: "the button is gone", until: () => !test.shell.chatTools && test.button === null, then: () => {
                test.settings.appearance.mailView = "classic"
                test.window.openSettingsSection("Appearance")
            } },
            { what: "Classic", until: () => !test.shell.chatMode && !!test.settings?.pages.themeControl.visible && !test.settings.pages.stack.busy, then: () => {
                test.check(test.find(test.settings.pages, "chatGroupingToggle") === null, "the part shows only in Chat")
                for (const name of ["mailView", "chatTools", "chatArrangement", "chatMerges"]) look.setValue(name, undefined)
            } },
        ]
    }
}
