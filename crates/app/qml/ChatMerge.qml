import QtQuick
import Hyperbox
import Hyperbox.Ui

// "Merge with…" of a chat (docs/adr/0031): the other chats with one person, newest first: those
// of its account, and with `accounts` those of the other ones too. Each shows its address before the name, which is the sender's own word.
//     ChatMerge { id: picker; onChosen: (chat, other) => … }    picker.start(chat)
CommandPalette {
    id: root

    // The chat to merge.
    property var chat: null
    // The accounts ({ id, name }) whose chats show too, each with the name of its account.
    property var accounts: []
    // The person chose the chat with the key `other`.
    signal chosen(var chat, string other)

    // One person who reads mail: the chats that can be merged.
    function fits(chat) { return chat !== null && chat.section === "people" && chat.people.length === 1 && chat.closed === "" }
    function start(chat) {
        root.chat = chat
        query = ""
        open()
        input.forceActiveFocus()
    }
    // A long address keeps its end: the domain says whose it is.
    function whole(email) { return email.length > 56 ? email.slice(0, 20) + "…" + email.slice(-35) : email }

    objectName: "mergePicker"
    title: qsTr("Merge with another chat")
    prefix: qsTr("Merge with")
    placeholder: qsTr("Name or address")
    readonly property var found: reader.item ? JSON.parse(reader.item.json).people.chats : []
    loading: reader.item?.loading ?? false
    groups: {
        const items = found.filter(c => fits(c) && c.key !== chat?.key).map(c => {
            const inOther = accounts.find(a => a.id === c.account && a.id !== chat?.account)
            const others = c.addresses.map(w => w.email).filter(email => email !== c.people[0].email)
            return { label: whole(c.people[0].email), icon: "user", other: c.key,
                     hint: [inOther ? qsTr("in %1").arg(inOther.name) : "", c.people[0].name].concat(others.map(whole)).filter(text => text !== "").join(", ") }
        })
        return items.length ? [{ title: qsTr("People"), items }] : []
    }
    onActivated: item => chosen(chat, item.other)

    // Only while it is open: each ChatBook groups the chats again after every change.
    readonly property Loader reader: Loader {
        active: root.visible && root.chat !== null
        sourceComponent: ChatBook {
            readonly property string query: root.query
            onQueryChanged: look()
            function look() { setView(root.accounts.length ? -1 : root.chat.account, query, 50) }
            Component.onCompleted: look()
        }
    }
}
