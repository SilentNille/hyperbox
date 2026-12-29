import QtQuick
import Hyperbox
import Hyperbox.Ui

// "Merge with…" of a chat (docs/adr/0031): the other chats with one person, newest first: those
// of its account, and with `accounts` those of the other ones too. Each shows its address before the name, which is the sender's own word.
// "Move to another chat…" of a thread has all the chats of the account that do not hold it.
//     ChatMerge { id: picker; onChosen: (chat, other) => … }    picker.start(chat)
//     onThreadChosen: (chat, thread, other) => …                picker.start(chat, thread)
CommandPalette {
    id: root

    // The chat to merge.
    property var chat: null
    // The accounts ({ id, name }) whose chats show too, each with the name of its account.
    property var accounts: []
    // The person chose the chat with the key `other`.
    signal chosen(var chat, string other)
    // The thread of the chat to move; -1 to merge the chat.
    property real thread: -1
    readonly property bool moving: thread >= 0
    signal threadChosen(var chat, real thread, string other)

    // One person who reads mail: the chats that can be merged.
    function fits(chat) { return chat !== null && chat.section === "people" && chat.people.length === 1 && chat.closed === "" }
    // A key says who the chat is with, but not with an address in quotes: it can have a comma.
    function takes(chat) { return chat.people.length > 0 && !chat.key.includes('"') && !reader.item.holds(chat.key, thread) }
    function start(chat, thread = -1) {
        root.chat = chat
        root.thread = thread
        query = ""
        open()
        input.forceActiveFocus()
    }
    // A long address keeps its end: the domain says whose it is.
    function whole(email) { return email.length > 56 ? email.slice(0, 20) + "…" + email.slice(-35) : email }

    objectName: "mergePicker"
    title: moving ? qsTr("Move the thread to another chat") : qsTr("Merge with another chat")
    prefix: moving ? qsTr("Move to") : qsTr("Merge with")
    placeholder: qsTr("Name or address")
    readonly property var all: reader.item ? JSON.parse(reader.item.json) : null
    readonly property var found: all?.people.chats ?? []
    loading: reader.item?.loading ?? false
    groups: {
        if (moving) {
            const part = (title, chats) => ({ title, items: chats.filter(takes).map(c => ({
                label: c.people.map(p => whole(p.email)).join(", "), icon: c.section === "automated" ? "bot" : c.people.length > 1 ? "users" : "user", other: c.key,
                // The addresses of a group take the whole line.
                hint: c.people.length > 1 ? "" : c.people[0].name })) })
            return all ? [part(qsTr("People"), found), part(qsTr("Groups"), all.groups.chats), part(qsTr("Automated"), all.automated.chats)].filter(g => g.items.length) : []
        }
        const items = found.filter(c => fits(c) && c.key !== chat?.key).map(c => {
            const inOther = accounts.find(a => a.id === c.account && a.id !== chat?.account)
            const others = c.addresses.map(w => w.email).filter(email => email !== c.people[0].email)
            return { label: whole(c.people[0].email), icon: "user", other: c.key,
                     hint: [inOther ? qsTr("in %1").arg(inOther.name) : "", c.people[0].name].concat(others.map(whole)).filter(text => text !== "").join(", ") }
        })
        return items.length ? [{ title: qsTr("People"), items }] : []
    }
    onActivated: item => moving ? threadChosen(chat, thread, item.other) : chosen(chat, item.other)

    // Only while it is open: each ChatBook groups the chats again after every change.
    readonly property Loader reader: Loader {
        active: root.visible && root.chat !== null
        sourceComponent: ChatBook {
            readonly property string query: root.query
            onQueryChanged: look()
            function look() { setView(root.accounts.length && !root.moving ? -1 : root.chat.account, query, 50) }
            Component.onCompleted: look()
        }
    }
}
