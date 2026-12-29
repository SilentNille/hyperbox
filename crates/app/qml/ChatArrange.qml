import QtQuick
import QtQuick.Layouts
import Hyperbox
import Hyperbox.Ui

// The menus of the list of chats (docs/adr/0031, "Pins, names and sections"): pin, rename and move
// a chat; rename, order and delete a section of the person's own. It changes nothing itself:
// `requested` has the settings' new text (hyperbox_core::arrange).
//     ChatArrange { id: arrange; book: book; own: sections.own }    arrange.showChat(chat, row, x, y, false)
Item {
    id: root

    property ChatBook book: null
    // The person's sections, in their order: [{ id, name }].
    property var own: []
    // The settings' text now, for Undo.
    property string arrangement

    // The further choices show too.
    property bool tools: false

    // What the open menu, picker or dialog is about: a chat, or a section.
    property var chat: null
    property var section: null
    // The picker and the name dialog are about everyone from this domain; empty for the chat alone.
    property string domain
    // The domain of everyone in the chat; empty when they have more than one.
    readonly property string sharedDomain: {
        const all = new Set((chat ? chat.addresses.length ? chat.addresses : chat.people : []).map(p => p.email.split("@").pop().toLowerCase()))
        return all.size === 1 ? [...all][0] : ""
    }
    // The section that the rule for `domain` names; 0 without a rule.
    readonly property int ruled: (JSON.parse(arrangement).rules ?? []).find(r => r.domain === domain)?.section ?? 0
    // The name dialog makes a new section.
    property bool adding: false
    readonly property bool opened: chatMenu.visible || sectionMenu.visible || picker.visible || naming.visible
    onOpenedChanged: if (!opened) Qt.callLater(() => { if (!root.opened) root.finished() })
    readonly property alias chatMenu: chatMenu
    readonly property alias sectionMenu: sectionMenu
    readonly property alias picker: picker
    readonly property alias naming: naming

    // The chat is with one sender, by one address.
    readonly property bool single: chat !== null && chat.people.length === 1 && chat.addresses.length === 0
    signal requested(string arrangement)
    // The section `name` is gone; `before` is the settings' text that has it.
    signal removed(string name, string before)
    // The one sender of `chat` is a machine, or a person.
    signal markRequested(var chat, bool automated)
    // All of it closed: the keyboard goes back to the list.
    signal finished()

    function showChat(chat, item, x, y, keyboard) {
        root.chat = chat
        root.section = null
        show(chatMenu, item, x, y, keyboard)
    }
    function showSection(section, item, x, y, keyboard) {
        root.section = section
        root.chat = null
        show(sectionMenu, item, x, y, keyboard)
    }
    function show(menu, item, x, y, keyboard) { keyboard ? menu.popupFromKeyboard(item) : menu.popup(item, x, y) }
    function change(what) { requested(book.arranged(chat?.key ?? "", JSON.stringify(what))) }
    function pick(domain) {
        root.domain = domain
        picker.query = ""
        picker.open()
        picker.input.forceActiveFocus()
    }
    // The chat, or everyone from its domain, goes to the section: its id, or the name of a new one.
    function place(to) {
        change(domain !== "" ? { rule: [domain, to] } : typeof to === "string" ? { add: to } : { place: to })
    }
    function name(adding) {
        root.adding = adding
        nameField.text = adding ? "" : section ? section.name : chat.title
        naming.open()
    }
    // Everyone a mail to the chat can go to, by address.
    function addresses(chat) {
        const all = chat.addresses.length ? chat.addresses : chat.people
        return all.map(p => p.email).join(", ")
    }

    Menu {
        id: chatMenu
        objectName: "chatRowMenu"
        MenuItem {
            icon.name: "pin"
            text: root.chat?.pinned ? qsTr("Unpin") : qsTr("Pin")
            onTriggered: root.change({ pin: !root.chat.pinned })
        }
        MenuItem { icon.name: "pencil"; text: qsTr("Rename…"); onTriggered: root.name(false) }
        MenuItem {
            icon.name: "list"
            text: qsTr("Move to section…")
            onTriggered: root.pick("")
        }
        MenuSeparator { visible: root.tools && (root.single || root.sharedDomain !== "") }
        MenuItem {
            visible: root.tools && root.sharedDomain !== ""
            icon.name: "globe"
            text: qsTr("Everyone from %1…").arg(root.sharedDomain)
            onTriggered: root.pick(root.sharedDomain)
        }
        MenuItem {
            readonly property bool automated: root.chat?.section === "automated"
            visible: root.tools && root.single
            icon.name: automated ? "user" : "bot"
            text: automated ? qsTr("Mark as a person") : qsTr("Mark as automated")
            onTriggered: root.markRequested(root.chat, !automated)
        }
    }
    Menu {
        id: sectionMenu
        objectName: "chatSectionMenu"
        readonly property int at: root.own.findIndex(s => s.id === root.section?.id)
        MenuItem { icon.name: "pencil"; text: qsTr("Rename…"); onTriggered: root.name(false) }
        MenuItem {
            text: qsTr("Move up")
            enabled: sectionMenu.at > 0
            reason: qsTr("This is your first section.")
            onTriggered: root.change({ move: [root.section.id, -1] })
        }
        MenuItem {
            text: qsTr("Move down")
            enabled: sectionMenu.at < root.own.length - 1
            reason: qsTr("This is your last section.")
            onTriggered: root.change({ move: [root.section.id, 1] })
        }
        MenuSeparator {}
        MenuItem {
            icon.name: "trash"
            text: qsTr("Delete section")
            danger: true
            onTriggered: {
                const before = root.arrangement
                root.change({ remove: root.section.id })
                root.removed(root.section.name, before)
            }
        }
    }

    CommandPalette {
        id: picker
        objectName: "sectionPicker"
        title: root.domain !== "" ? qsTr("Everyone from %1").arg(root.domain) : qsTr("Move to section")
        prefix: root.domain !== "" ? qsTr("Everyone from %1 to").arg(root.domain) : qsTr("Move to")
        placeholder: qsTr("Section name")
        readonly property string words: query.trim()
        groups: {
            const chat = root.chat
            if (!chat) return []
            const matches = name => name.toLowerCase().includes(words.toLowerCase())
            const kinds = { people: qsTr("People"), groups: qsTr("Groups"), automated: qsTr("Automated") }
            const place = root.domain !== "" ? root.ruled : chat.pinned ? -1 : chat.place
            const items = root.own.map(s => ({ label: s.name, icon: "list", place: s.id, current: place === s.id }))
                .concat([root.domain !== "" ? { label: qsTr("No section"), icon: "x", place: 0, current: place === 0 } : { label: kinds[chat.section], icon: chat.section === "people" ? "user" : chat.section === "groups" ? "users" : "bot",
                           place: 0, current: place === 0 }])
                .filter(i => matches(i.label))
            const known = root.own.some(s => s.name.toLowerCase() === words.toLowerCase())
            const more = known ? [] : [{ label: words === "" ? qsTr("New section…") : qsTr("New section “%1”").arg(words), icon: "plus", add: words }]
            return [{ title: qsTr("Sections"), items }, { title: qsTr("New"), items: more }].filter(g => g.items.length)
        }
        onActivated: item => {
            if (item.add === undefined) root.place(item.place)
            else if (item.add !== "") root.place(item.add)
            else root.name(true)
        }
    }

    Dialog {
        id: naming
        objectName: "chatNaming"
        readonly property bool ofChat: !root.adding && root.section === null
        // hyperbox_core::names::reads_as_address: the core does not keep such a name.
        readonly property bool wrong: ofChat && /[@\uFE6B\uFF20<>\uFF1C\uFF1E]/.test(nameField.text)
        title: root.adding ? qsTr("New section") : ofChat ? qsTr("Rename this chat") : qsTr("Rename this section")
        // The name is the person's own word: what it stands for shows beside it.
        body: !ofChat || !root.chat ? "" : root.chat.people.length ? qsTr("Only you see this name. The chat is with %1.").arg(root.addresses(root.chat))
            : qsTr("Only you see this name.")
        confirmText: root.adding ? qsTr("Add section") : qsTr("Rename")
        closeOnConfirm: false
        fields: [
            TextField {
                id: nameField
                Layout.fillWidth: true
                label: qsTr("Name")
                hint: naming.ofChat ? qsTr("Leave it empty to show the names from the mail.") : ""
                error: naming.wrong ? qsTr("An address cannot be the name of a chat.") : ""
                input.maximumLength: 80
            }
        ]
        onOpened: {
            nameField.input.forceActiveFocus(Qt.OtherFocusReason)
            nameField.input.selectAll()
        }
        onAccepted: {
            const name = nameField.text.trim()
            if (wrong || !ofChat && name === "") return
            if (root.adding) root.place(name)
            else root.change(root.section ? { rename: [root.section.id, name] } : { name })
            close()
        }
    }
}
