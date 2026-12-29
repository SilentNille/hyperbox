import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Hyperbox
import Hyperbox.Ui

// The chats in the sidebar's place (docs/adr/0031): the pinned ones, the person's own sections, then
// People, Groups and Automated, each newest first, with a filter. A chat's row has its face, name,
// newest line, time and unread threads.
//     ChatList { account: -1; current: "1/p/lina@example.com"; onChatActivated: key => … }
Item {
    id: root

    // One account's chats, or every account's (-1).
    property real account: -1
    // The accounts of the shell: [{ id, name, tone, address }].
    property var accounts: []
    // The key of the chat on show; empty without one.
    property string current
    // An account is in its first sync: chats are on their way.
    property bool syncing: false
    // The narrow window's first page: the list fills the space beside the rail.
    property bool fill: false
    // Settings › Appearance: less space, and the section Automated. A filter finds its chats also
    // while it is hidden.
    property bool compact: false
    property bool automated: true
    // The chats that the person merged, as the settings have them (hyperbox_core::merges).
    property string merges: "{}"
    onMergesChanged: book.setMerges(merges)
    // The person's pins, names and sections, as the settings have them (hyperbox_core::arrange).
    property string arrangement: "{}"
    onArrangementChanged: book.setArrangement(arrangement)
    signal arrangementRequested(string arrangement)
    // The person deleted the section `name`; `before` brings it back.
    signal sectionRemoved(string name, string before)
    readonly property alias arrange: arrange
    // Settings › Appearance › Grouping: the further choices.
    property bool tools: false
    signal markRequested(var chat, bool automated)
    readonly property bool automatedShown: automated || filtered
    property Component photoResolver: null
    readonly property int islandGap: Theme.islands ? 6 : 0
    readonly property alias listView: rows
    readonly property alias search: search
    readonly property alias book: book

    signal chatActivated(string key)
    signal composeRequested()

    // The chat on show (`Chat` of hyperbox_core::chats), also while the list does not hold it; null
    // without one. The list has a chat that was just clicked before the book has read it.
    readonly property var currentChat: {
        if (current === "") return null
        const read = book.currentJson ? JSON.parse(book.currentJson) : null
        if (read?.key === current) return read
        return chatWith(current)
    }
    // The sections in the order of the list, each with its `key`: Captures give only the last three.
    readonly property var parts: {
        const kind = (key, name) => Object.assign({ key, name, own: 0, open: !closed[key] }, sections[key] ?? { total: 0, unread: 0, chats: [] })
        const own = (sections.own ?? []).map(s => Object.assign({}, s, { key: "own:" + s.id, own: s.id, open: !s.closed }))
        return [kind("pinned", qsTr("Pinned")), ...own, kind("people", qsTr("People")), kind("groups", qsTr("Groups")), kind("automated", qsTr("Automated"))]
    }
    function chatWith(key) {
        for (const part of parts) {
            const found = part.chats.find(c => c.key === key)
            if (found) return found
        }
        return null
    }
    function namesOf(chat) { return Format.whoLabels(chat.people) }
    // The name of a chat: the person's own one, else every person in full.
    function nameOf(chat) { return chat.title || namesOf(chat).join(", ") || qsTr("Notes to yourself") }
    // In the list a group has first names, so more of its people show.
    function shortNameOf(chat) { return !chat.title && chat.people.length > 1 ? namesOf(chat).map(firstName).join(", ") : nameOf(chat) }
    // An own name does not say who the chat is with: the addresses do.
    function wholeName(chat) { return chat.title && chat.people.length ? chat.title + " (" + arrange.addresses(chat) + ")" : nameOf(chat) }
    function firstName(name) { return name.split(" ")[0].replace(/,$/, "") }
    function line(chat) {
        const words = chat.snippet || qsTr("No text")
        if (chat.own) return qsTr("You: %1").arg(words)
        return chat.section === "groups" ? firstName(chat.last) + ": " + words : words
    }
    // The keyboard goes to the chat on show, else to the first one.
    function focusCurrent(reason = Qt.TabFocusReason) {
        aim()
        // Set first: a list that waits for its chats takes the focus later.
        rows.quiet = reason === Qt.OtherFocusReason || reason === Qt.MouseFocusReason
        rows.forceActiveFocus(reason)
        rows.keyed = !rows.quiet
    }
    function aim() {
        let at = -1
        for (let i = chatRows.count - 1; i >= 0; --i) {
            const row = chatRows.get(i)
            if (row.kind !== "chat") continue
            at = i
            if (row.chat === root.current) break
        }
        if (at >= 0) rows.currentIndex = at
    }

    function reveal(section) {
        for (let i = 0; i < chatRows.count; ++i) {
            if (chatRows.get(i).entryKey !== "section:" + section) continue
            rows.positionViewAtIndex(Math.min(i + 4, chatRows.count - 1), ListView.Contain)
            rows.positionViewAtIndex(i, ListView.Contain)
        }
    }

    // The newest chats of each section, so that Groups and Automated stay near; "Show more" adds.
    readonly property int firstLimit: 20
    property int limit: firstLimit
    // People and groups start open, automated mail does not. A filter opens all.
    property var closed: ({ automated: true })
    // Captures give their own.
    property var sections: JSON.parse(book.json)
    // A section of the person's own that opens: its chats come from the book a moment later.
    property string opening: ""
    onSectionsChanged: {
        if (opening !== "") Qt.callLater(reveal, opening)
        opening = ""
    }
    readonly property bool nothing: !parts.some(p => p.total > 0 && (p.key !== "automated" || automatedShown))
    // The chats on show answer a filter: the book reads on another thread, after the typing.
    property bool filtered: false

    ChatBook {
        id: book
        onJsonChanged: root.filtered = search.text.trim() !== ""
    }
    ChatArrange {
        id: arrange
        book: book
        own: root.sections.own ?? []
        arrangement: root.arrangement
        tools: root.tools
        onRequested: arrangement => root.arrangementRequested(arrangement)
        onMarkRequested: (chat, automated) => root.markRequested(chat, automated)
        onRemoved: (name, before) => root.sectionRemoved(name, before)
        onFinished: if (!rows.activeFocus && root.visible) rows.forceActiveFocus(rows.quiet ? Qt.MouseFocusReason : Qt.TabFocusReason)
    }
    function applyView() { book.setView(account, search.text, limit) }
    onAccountChanged: {
        limit = firstLimit
        applyView()
        rows.positionViewAtBeginning()
    }
    onLimitChanged: applyView()
    onCurrentChanged: {
        book.setCurrent(current)
        aim()
    }
    Component.onCompleted: {
        book.setMerges(merges)
        book.setArrangement(arrangement)
        applyView()
        book.setCurrent(current)
    }
    // Esc in the empty filter: to the chats.
    Keys.onEscapePressed: event => {
        event.accepted = search.input.activeFocus
        if (event.accepted) focusCurrent()
    }

    KeyedListModel {
        id: chatRows
        entries: {
            const made = []
            const row = (key, kind, section, more) => Object.assign({ entryKey: key, kind, section, own: 0, chat: "", open: true, name: "", fullName: "",
                line: "", date: 0, unread: 0, accountId: -1, people: 0, face: "", email: "", otherFace: "", otherEmail: "" }, more)
            for (const part of root.parts) {
                const section = part.key
                // An empty section of the person's own stays, so that they can rename and delete it.
                if (part.total === 0 && (!part.own || root.filtered) || section === "automated" && !root.automatedShown) continue
                const open = root.filtered || part.open
                made.push(row("section:" + section, "section", section, { open, name: part.name, unread: part.unread, own: part.own }))
                if (!open) continue
                for (const chat of part.chats)
                    made.push(row(chat.key, "chat", section, {
                        chat: chat.key, name: root.shortNameOf(chat), fullName: root.wholeName(chat), line: root.line(chat),
                        date: chat.date, unread: chat.unread, accountId: chat.account, people: chat.people.length,
                        face: chat.people.length === 1 && chat.title || chat.people[0]?.name || (chat.people[0]?.email ?? ""), email: chat.people[0]?.email ?? "",
                        otherFace: chat.people[1]?.name || (chat.people[1]?.email ?? ""), otherEmail: chat.people[1]?.email ?? "" }))
                if (part.total > part.chats.length)
                    made.push(row("more:" + section, "more", section, { name: qsTr("Show more") }))
            }
            return made
        }
    }

    // A person's photo, else the initials.
    component Face: Avatar {
        id: face
        property real accountId: -1
        property string email
        photoSource: photo.item?.source ?? ""
        Loader {
            id: photo
            active: face.visible && face.email !== "" && root.photoResolver !== null
            sourceComponent: root.photoResolver
            onLoaded: {
                item.accountId = Qt.binding(() => face.accountId)
                item.email = Qt.binding(() => face.email)
            }
        }
    }

    // The sidebar's ground (Sidebar.qml).
    Rectangle {
        anchors { fill: parent; topMargin: root.islandGap; bottomMargin: root.islandGap; rightMargin: root.islandGap }
        radius: Theme.islands ? Theme.radiusMd : 0
        color: Theme.islands ? Theme.island : Theme.navGround
    }
    Separator {
        visible: !Theme.islands && !root.fill
        vertical: true
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
    }
    ColumnLayout {
        anchors { fill: parent; topMargin: root.islandGap; bottomMargin: root.islandGap; rightMargin: root.islandGap }
        opacity: Theme.islands ? 1 : Theme.navOpacity
        spacing: 0

        // As the sidebar's header: what the panel shows, and of which accounts.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 18
            Layout.rightMargin: 12
            Layout.topMargin: 14
            Layout.bottomMargin: 10
            spacing: 8
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Label {
                    Layout.fillWidth: true
                    style: Theme.text.subtitle
                    elide: Text.ElideRight
                    text: qsTr("Chats")
                    Accessible.role: Accessible.Heading
                }
                Label {
                    objectName: "chatsScope"
                    visible: root.accounts.length > 1
                    Layout.fillWidth: true
                    style: Theme.text.caption
                    color: Theme.fgSubtle
                    elide: Text.ElideRight
                    text: root.accounts.find(a => a.id === root.account)?.name ?? qsTr("All accounts")
                }
            }
            // What a right-click on the open chat has, where it is easy to find.
            IconButton {
                id: grouping
                objectName: "chatGrouping"
                visible: root.tools
                enabled: root.currentChat !== null
                onNav: true
                icon.name: "layers"
                text: qsTr("Group this chat")
                onClicked: arrange.showChat(root.currentChat, grouping, 0, grouping.height + Theme.space1, visualFocus)
            }
            IconButton {
                objectName: "chatCompose"
                onNav: true
                icon.name: "pencil"
                text: qsTr("Compose")
                kbd: Keymap.hint("mail.compose")
                onClicked: root.composeRequested()
            }
        }
        SearchField {
            id: search
            objectName: "chatFilter"
            // Nothing to filter before the first chat.
            visible: !root.nothing || root.filtered || text !== "" || root.sections.automated.total > 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.bottomMargin: 8
            clearable: true
            placeholderText: qsTr("Find a chat")
            onTextChanged: {
                root.applyView()
                rows.positionViewAtBeginning()
            }
            input.Keys.onDownPressed: root.focusCurrent()
            // Enter opens the first chat found.
            input.onAccepted: {
                for (let i = 0; i < chatRows.count; ++i)
                    if (chatRows.get(i).kind === "chat") return root.chatActivated(chatRows.get(i).chat)
            }
        }
        ListView {
            id: rows
            // The keys move the cursor, so its ring shows; not after a click.
            property bool keyed: false
            // The app or a click moved the focus here, not a key. It holds while another window is in front.
            property bool quiet: false
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !root.nothing
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            // The wheel and the touchpad scroll it, a drag of the mouse does not (ListPane).
            acceptedButtons: Qt.NoButton
            leftMargin: 8
            rightMargin: 8
            bottomMargin: 8
            spacing: 2
            model: chatRows
            reuseItems: true
            highlightMoveDuration: 0
            keyNavigationEnabled: true
            activeFocusOnTab: true
            Accessible.role: Accessible.List
            Accessible.name: qsTr("Chats")
            onActiveFocusChanged: {
                keyed = activeFocus && !quiet
                if (!activeFocus && Window.active) quiet = false
            }
            Keys.onPressed: event => {
                keyed = true
                quiet = false
                if (event.key === Qt.Key_Home) currentIndex = 0
                else if (event.key === Qt.Key_End) currentIndex = count - 1
                else if ([Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key)) currentItem?.activate()
                else if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers & Qt.ShiftModifier)) currentItem?.askMenu(0, 0, true)
                else return
                event.accepted = true
            }
            WheelScroller { flickable: rows }
            T.ScrollBar.vertical: ScrollBar {}

            delegate: T.ItemDelegate {
                id: row
                required property int index
                required property string kind
                required property string chat
                required property string section
                required property int own
                required property bool open
                required property string name
                required property string fullName
                required property string line
                required property double date
                required property int unread
                required property double accountId
                required property int people
                required property string face
                required property string email
                required property string otherFace
                required property string otherEmail
                readonly property bool isChat: kind === "chat"
                readonly property bool shown: isChat && chat === root.current
                readonly property var owner: root.account < 0 && root.accounts.length > 1 ? root.accounts.find(a => a.id === accountId) ?? null : null
                readonly property bool menuOpen: arrange.opened && (isChat ? arrange.chat?.key === chat : own > 0 && arrange.section?.id === own)
                function askMenu(x, y, keyboard) {
                    const about = isChat ? root.chatWith(chat) : null
                    if (about) arrange.showChat(about, row, x, y, keyboard)
                    else if (kind === "section" && own > 0) arrange.showSection({ id: own, name }, row, x, y, keyboard)
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: eventPoint => {
                        rows.quiet = true
                        rows.keyed = false
                        rows.forceActiveFocus(Qt.MouseFocusReason)
                        rows.currentIndex = row.index
                        row.askMenu(eventPoint.position.x, eventPoint.position.y, false)
                    }
                }
                function activate() {
                    if (isChat) root.chatActivated(chat)
                    else if (kind === "more") root.limit += 50
                    // A filter shows every section open.
                    else if (root.filtered) return
                    else if (own > 0) {
                        root.arrangementRequested(book.arranged("", JSON.stringify({ fold: [own, open] })))
                        root.opening = open ? "" : section
                    } else {
                        root.closed = Object.assign({}, root.closed, { [section]: open })
                        // A section at the foot of the list opens into view.
                        if (!root.closed[section]) Qt.callLater(root.reveal, section)
                    }
                }
                objectName: isChat ? "chatRow" : kind === "more" ? "chatMore" : "chatSection"
                width: ListView.view.width - 16
                height: isChat ? (root.compact ? 48 : 60) : 32
                padding: 0
                hoverEnabled: true
                focusPolicy: Qt.NoFocus
                onClicked: {
                    rows.quiet = true
                    rows.keyed = false
                    rows.forceActiveFocus(Qt.MouseFocusReason)
                    rows.currentIndex = index
                    activate()
                }
                Accessible.role: isChat ? Accessible.ListItem : Accessible.Button
                Accessible.name: !isChat ? name : (unread > 0 ? qsTr("%1 unread").arg(unread) + ", " : "") + fullName
                    + (owner ? ", " + owner.name : "") + ", " + line
                Accessible.selected: shown

                readonly property color fillColor: down ? (Theme.islands ? Theme.surfacePressed : Theme.navPressed)
                    : shown ? (Theme.islands ? Theme.surfaceSelected : Theme.navSelected)
                    : menuOpen || hovered && (isChat || !root.filtered) ? (Theme.islands ? Theme.surfaceHover : Theme.navHover) : "transparent"
                background: Rectangle {
                    radius: Theme.radiusMd
                    color: row.fillColor
                    StateFade on color { instant: () => row.hovered || row.down || row.shown }
                    FocusRing {
                        // A section's head can be the first row: its ring stays in the row, or the list cuts it.
                        anchors.margins: row.isChat ? 0 : 4
                        visible: rows.activeFocus && rows.keyed && row.ListView.isCurrentItem
                        radius: parent.radius
                    }
                }
                contentItem: Item {
                    // A section's head, or the way to its older chats.
                    RowLayout {
                        visible: !row.isChat
                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                        spacing: 6
                        Label {
                            Layout.fillWidth: true
                            style: Theme.text.labelSm
                            color: row.kind === "more" ? Theme.fgMuted : Theme.fgSubtle
                            elide: Text.ElideRight
                            text: row.name
                        }
                        Label {
                            objectName: "sectionUnread"
                            visible: row.kind === "section" && !row.open && row.unread > 0
                            style: Theme.text.caption
                            color: Theme.fgSubtle
                            text: qsTr("%1 unread").arg(Format.count(row.unread))
                        }
                        Icon {
                            visible: row.kind === "more" || !root.filtered
                            name: row.kind === "section" && !row.open ? "chevron-right" : "chevron-down"
                            size: 14
                            color: Theme.fgSubtle
                        }
                    }
                    RowLayout {
                        visible: row.isChat
                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                        spacing: 12
                        Item {
                            id: faces
                            readonly property int size: root.compact ? 32 : 40
                            // Of each of the two people of a group.
                            readonly property int small: root.compact ? 20 : 24
                            implicitWidth: size
                            implicitHeight: size
                            Face {
                                visible: row.people === 1
                                size: faces.size
                                name: row.face
                                email: row.email
                                accountId: row.accountId
                            }
                            // A group: its first two people, one over the other.
                            Face {
                                visible: row.people > 1
                                size: faces.small
                                name: row.face
                                email: row.email
                                accountId: row.accountId
                            }
                            Rectangle {
                                visible: row.people > 1
                                anchors { right: parent.right; bottom: parent.bottom; margins: -2 }
                                width: faces.small + 4
                                height: width
                                radius: width / 2
                                color: row.fillColor.a > 0 ? row.fillColor : Theme.islands ? Theme.island : Theme.navGround
                                Face {
                                    anchors.centerIn: parent
                                    size: faces.small
                                    name: row.otherFace
                                    email: row.otherEmail
                                    accountId: row.accountId
                                }
                            }
                            // Mail to oneself.
                            Rectangle {
                                visible: row.isChat && row.people === 0
                                anchors.fill: parent
                                radius: width / 2
                                color: Theme.surfacePressed
                                border.width: 1
                                border.color: Theme.line
                                Icon { anchors.centerIn: parent; name: "notebook"; size: 18; color: Theme.fgMuted }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: root.compact ? 0 : 2
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Label {
                                    id: nameLabel
                                    objectName: "chatName"
                                    Layout.fillWidth: true
                                    style: Theme.text.heading
                                    font.weight: row.unread > 0 ? 600 : 500
                                    elide: Text.ElideRight
                                    text: row.name
                                }
                                AccountMark {
                                    objectName: "chatAccount"
                                    visible: row.owner !== null
                                    dotSize: 6
                                    tone: row.owner?.tone ?? 1
                                }
                                Label {
                                    style: Theme.text.caption
                                    color: row.unread > 0 ? Theme.fg : Theme.fgSubtle
                                    text: row.isChat ? Format.displayTime(row.date) : ""
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                // The count is taller than the line: a new mail never moves the row's text.
                                Layout.preferredHeight: 18
                                spacing: 8
                                Label {
                                    objectName: "chatLine"
                                    Layout.fillWidth: true
                                    style: Theme.text.row
                                    color: row.unread > 0 ? Theme.fgMuted : Theme.fgSubtle
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    text: row.line
                                }
                                // As the count on the app rail (AppRail).
                                Rectangle {
                                    objectName: "chatUnread"
                                    visible: row.unread > 0
                                    implicitWidth: Math.max(18, Math.ceil(figure.implicitWidth) + 10)
                                    implicitHeight: 18
                                    radius: 9
                                    color: Theme.fg
                                    Label {
                                        id: figure
                                        anchors.centerIn: parent
                                        style: Theme.text.micro
                                        color: Theme.navGround
                                        text: Format.count(row.unread)
                                    }
                                }
                            }
                        }
                    }
                    // The whole name, where the row has no room for it.
                    Loader {
                        active: row.isChat && row.hovered && (nameLabel.truncated || row.fullName !== row.name)
                        sourceComponent: Tooltip {
                            parent: row
                            x: row.width + Theme.space2
                            y: Math.round((row.height - height) / 2)
                            visible: true
                            text: row.fullName
                        }
                    }
                }
            }
        }
        // No chat to show: the first read, a failure, no match, or no mail.
        Item {
            id: blank
            visible: root.nothing
            readonly property bool waiting: book.error === "" && !root.filtered && (book.loading || root.syncing)
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            ColumnLayout {
                objectName: "chatsLoading"
                visible: blank.waiting
                anchors { top: parent.top; left: parent.left; right: parent.right; topMargin: 10; leftMargin: 18; rightMargin: 18 }
                spacing: 22
                Repeater {
                    model: [[52, 88], [64, 72], [46, 92], [58, 64], [70, 80], [50, 74]]
                    RowLayout {
                        id: ghost
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        spacing: 12
                        Rectangle {
                            implicitWidth: 40
                            implicitHeight: 40
                            radius: 20
                            color: Theme.surfaceSelected
                            opacity: bars.opacity
                        }
                        Skeleton {
                            id: bars
                            Layout.fillWidth: true
                            // The bars are a share of this width, so they do not limit it.
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            label: qsTr("Loading chats")
                            pending: blank.waiting
                            lines: ghost.modelData
                        }
                    }
                }
            }
            EmptyState {
                objectName: "chatsEmpty"
                visible: !blank.waiting
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                icon: book.error !== "" ? "alert" : root.filtered ? "search" : "inbox"
                title: book.error !== "" ? qsTr("The chats did not load") : root.filtered ? qsTr("No chat found") : qsTr("No chats yet")
                body: book.error !== "" ? qsTr("Your mail is safe. Open Folders, or start Hyperbox again.")
                    : root.filtered ? qsTr("Try a part of a name or an address.")
                    : root.sections.automated.total > 0 ? qsTr("Automated mail is hidden. Settings › Appearance shows it.") : qsTr("A chat shows here when mail arrives.")
                actions: root.filtered && book.error === "" ? [{ label: qsTr("Clear filter"), icon: "x", kbd: "Esc" }] : []
                onActionClicked: {
                    search.clearQuery()
                    search.input.forceActiveFocus()
                }
            }
        }
    }
}
