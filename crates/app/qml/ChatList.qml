import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Hyperbox
import Hyperbox.Ui

// The chats in the sidebar's place (docs/adr/0031): People, Groups and Automated, newest first,
// with a filter. A chat's row has its face, name, newest line, time and unread threads.
//     ChatList { account: -1; current: "1/p/lina@example.com"; onChatActivated: key => … }
Item {
    id: root

    // One account's chats, or every account's (-1).
    property real account: -1
    // The accounts of the shell: [{ id, name, tone, address }].
    property var accounts: []
    property string current
    property Component photoResolver: null
    property bool showAutomated: true
    readonly property alias listView: rows
    readonly property alias search: search
    readonly property alias book: book

    signal chatActivated(string key)
    signal foldersRequested()
    signal composeRequested()

    function focusCurrent(reason = Qt.TabFocusReason) { rows.forceActiveFocus(reason) }
    // The name of a chat (`Chat` of hyperbox_core::chats).
    function nameOf(chat) {
        const names = chat.people.map(p => p.name || p.email)
        if (names.length > 0) return names.join(", ")
        return qsTr("Notes to yourself")
    }

    property int limit: 100
    // People and groups start open, automated mail does not. A filter opens all.
    property var closed: ({ automated: true })
    readonly property var sections: JSON.parse(book.json)
    readonly property bool nothing: !sections.people.total && !sections.groups.total && !(showAutomated && sections.automated.total)

    ChatBook { id: book }
    function applyView() { book.setView(account, search.text, limit) }
    onAccountChanged: { limit = 100; applyView() }
    onLimitChanged: applyView()
    onCurrentChanged: book.setCurrent(current)
    Component.onCompleted: { applyView(); book.setCurrent(current) }

    function toggle(section) { closed = Object.assign({}, closed, { [section]: !closed[section] }) }
    function line(chat) {
        if (chat.own) return qsTr("You: %1").arg(chat.snippet)
        return chat.section === "groups" ? chat.last.split(" ")[0] + ": " + chat.snippet : chat.snippet
    }
    KeyedListModel {
        id: chatRows
        entries: {
            const made = []
            const labels = { people: qsTr("People"), groups: qsTr("Groups"), automated: qsTr("Automated") }
            for (const section of ["people", "groups"].concat(root.showAutomated ? ["automated"] : [])) {
                const part = root.sections[section]
                if (part.total === 0) continue
                const open = search.text !== "" || !root.closed[section]
                const row = { entryKey: "section:" + section, chat: "", section, open, name: labels[section], line: "",
                              date: 0, unread: part.unread, email: "", accountId: -1, group: false }
                made.push(row)
                if (!open) continue
                for (const chat of part.chats)
                    made.push({ entryKey: chat.key, chat: chat.key, section, open: true, name: root.nameOf(chat), line: root.line(chat),
                                date: chat.date, unread: chat.unread, email: chat.people[0]?.email ?? "", accountId: chat.account,
                                group: section === "groups" })
            }
            return made
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 10
            Layout.topMargin: 12
            Layout.bottomMargin: 8
            spacing: 2
            Label {
                Layout.fillWidth: true
                style: Theme.text.subtitle
                color: Theme.fg
                elide: Text.ElideRight
                text: qsTr("Chats")
                Accessible.role: Accessible.Heading
            }
            IconButton {
                objectName: "chatFolders"
                size: "sm"
                onNav: true
                icon.name: "folder"
                text: qsTr("Show folders")
                onClicked: root.foldersRequested()
            }
            IconButton {
                objectName: "chatCompose"
                size: "sm"
                onNav: true
                icon.name: "pencil"
                text: qsTr("New message")
                onClicked: root.composeRequested()
            }
        }
        SearchField {
            id: search
            objectName: "chatFilter"
            Layout.fillWidth: true
            Layout.leftMargin: 10
            Layout.rightMargin: 10
            Layout.bottomMargin: 8
            placeholderText: qsTr("Find a chat")
            onTextChanged: root.applyView()
            input.Keys.onDownPressed: root.focusCurrent()
        }
        ListView {
            id: rows
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !root.nothing
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            leftMargin: 6
            rightMargin: 6
            bottomMargin: 8
            spacing: 1
            model: chatRows
            reuseItems: true
            keyNavigationEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.role: Accessible.List
            Accessible.name: qsTr("Chats")
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Home) currentIndex = 0
                else if (event.key === Qt.Key_End) currentIndex = count - 1
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) currentItem?.activate()
                else return
                event.accepted = true
            }
            // Within 200 px of the end: more chats of each section.
            onContentYChanged: {
                const more = Object.values(root.sections).some(part => part.total > part.chats.length)
                if (more && height > 0 && contentY + height > contentHeight - 200) root.limit += 100
            }
            WheelScroller { flickable: rows }
            T.ScrollBar.vertical: ScrollBar {}

            delegate: T.ItemDelegate {
                id: row
                required property int index
                required property string chat
                required property string section
                required property bool open
                required property string name
                required property string line
                required property double date
                required property int unread
                required property string email
                required property double accountId
                required property bool group
                readonly property bool head: chat === ""
                readonly property bool shown: !head && chat === root.current
                readonly property var owner: root.accounts.find(a => a.id === accountId) ?? null
                function activate() {
                    if (head) root.toggle(section)
                    else root.chatActivated(chat)
                }
                objectName: head ? "chatSection" : "chatRow"
                width: ListView.view.width - 12
                height: head ? 32 : 54
                hoverEnabled: true
                focusPolicy: Qt.NoFocus
                onClicked: {
                    rows.currentIndex = index
                    activate()
                }
                Accessible.role: head ? Accessible.Button : Accessible.ListItem
                Accessible.name: head ? name : (unread > 0 ? qsTr("%n unread. ", "", unread) : "") + name + ", " + line
                Accessible.selected: shown
                background: Rectangle {
                    radius: Theme.radiusMd
                    color: row.down ? Theme.navPressed : row.shown ? Theme.navSelected : row.hovered ? Theme.navHover : "transparent"
                    FocusRing { visible: rows.activeFocus && row.ListView.isCurrentItem; radius: parent.radius }
                }
                contentItem: Item {
                    RowLayout {
                        visible: row.head
                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                        spacing: 6
                        Label {
                            Layout.fillWidth: true
                            style: Theme.text.labelSm
                            color: Theme.fgSubtle
                            text: row.name
                        }
                        Label {
                            visible: !row.open && row.unread > 0
                            style: Theme.text.caption
                            color: Theme.fgSubtle
                            text: Format.count(row.unread)
                        }
                        Icon {
                            name: row.open ? "chevron-down" : "chevron-right"
                            size: 14
                            color: Theme.fgSubtle
                        }
                    }
                    RowLayout {
                        visible: !row.head
                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                        spacing: 10
                        Avatar {
                            size: 34
                            name: row.name
                            photoSource: photo.item?.source ?? ""
                            Loader {
                                id: photo
                                active: !row.head && !row.group && row.email !== "" && root.photoResolver !== null
                                sourceComponent: root.photoResolver
                                onLoaded: {
                                    item.accountId = Qt.binding(() => row.accountId)
                                    item.email = Qt.binding(() => row.email)
                                }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Label {
                                    Layout.fillWidth: true
                                    style: row.unread > 0 ? Theme.text.heading : Theme.text.label
                                    color: Theme.fg
                                    elide: Text.ElideRight
                                    text: row.name
                                }
                                AccountMark {
                                    visible: root.account < 0 && root.accounts.length > 1
                                    dotSize: 6
                                    tone: row.owner?.tone ?? 1
                                }
                                Label {
                                    style: Theme.text.caption
                                    color: Theme.fgSubtle
                                    text: row.head ? "" : Format.displayTime(row.date)
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Label {
                                    Layout.fillWidth: true
                                    style: Theme.text.caption
                                    color: row.unread > 0 ? Theme.fg : Theme.fgSubtle
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    textFormat: Text.PlainText
                                    text: row.line
                                }
                                Badge {
                                    visible: row.unread > 0
                                    tone: "accent"
                                    text: Format.count(row.unread)
                                }
                            }
                        }
                    }
                }
            }
        }
        // No chat to show: the first read, a failure, no match, or no mail.
        Item {
            visible: root.nothing
            Layout.fillWidth: true
            Layout.fillHeight: true
            Spinner {
                anchors.centerIn: parent
                visible: book.loading && book.error === ""
            }
            EmptyState {
                objectName: "chatsEmpty"
                visible: !book.loading || book.error !== ""
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                icon: book.error !== "" ? "alert" : search.text !== "" ? "search" : "inbox"
                title: book.error !== "" ? qsTr("The chats did not load") : search.text !== "" ? qsTr("No chat found") : qsTr("No chats yet")
                body: book.error !== "" ? qsTr("Your mail is safe. Show the folders, or start Hyperbox again.")
                    : search.text !== "" ? qsTr("Try a part of a name or an address.") : qsTr("Your chats show here when mail arrives.")
            }
        }
    }
}
