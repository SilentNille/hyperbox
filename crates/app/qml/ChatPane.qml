import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Hyperbox
import Hyperbox.Ui

// One chat over the thread list (docs/adr/0031): its threads as chat messages, the newest at the
// bottom. Each entry is the thread's first message; its replies show in the thread pane.
// The rows are the shell's ThreadListModel (`setChat`), newest first, drawn from the bottom up.
//     ChatPane { chat: { people, … }; name: "Lina Haddad"; model: inbox; currentIndex: list.currentIndex
//                onThreadOpened: index => … }
Item {
    id: root

    // The chat's `Chat` (hyperbox_core::chats), or null while none is chosen.
    property var chat: null
    property string name
    // Its account: { name, tone, address }.
    property var account: null
    property bool markAccount: false
    // The names of its other accounts: a merged chat can have mail of more than one.
    property var otherAccounts: []
    property var model: null
    // Another model drops the pool: Qt gives its rows the old rows' roles (ListPane).
    onModelChanged: {
        rows.reuseItems = false
        rows.model = model
        rows.reuseItems = true
        // A ListView without a current row takes the first one of a new model: nobody chose it.
        rows.currentIndex = Qt.binding(() => root.currentIndex)
    }
    // The row of the thread the actions and the thread pane are about.
    property int currentIndex: -1
    property bool loading: false
    // Why the messages did not load; empty when they did.
    property string error
    // An older page is on its way, or there is no older mail.
    property bool loadingOlder: false
    property bool ended: false
    // The list's banner: an account that cannot sync, why, and its action.
    property Banner notice: null
    // The label of the way back on a narrow window; empty without one.
    property string back
    // The window's own buttons sit over the head's right end.
    property real cornerRoom: 0
    readonly property real actionsCenter: head.y + head.height / 2
    property Component photoResolver: null
    // By thread: a reply on its way ({ status }).
    property var sendRows: ({})
    // By thread: read since the chat opened, and still marked as new.
    property var dots: ({})
    // The mails of this chat on their way (ChatSends.shown), under the messages. `shownSends`
    // follows with the messages held in their places.
    property var sends: []
    property var shownSends: []
    onSendsChanged: {
        if (JSON.stringify(sends) === JSON.stringify(shownSends)) return
        hold()
        shownSends = sends
    }
    readonly property alias listView: rows
    // What sits under the messages: the box that sends to the chat.
    property alias footer: footerSlot.data

    signal threadOpened(int index)
    // The arrows: the cursor moves, and an open thread pane follows it.
    signal cursorRequested(int index)
    signal backClicked()
    signal searchRequested()
    signal readAllRequested()
    signal eventRequested()
    signal mergeRequested()
    signal separateRequested()
    signal nearEnd()
    signal menuRequested(real thread, Item anchor, real x, real y, bool keyboard)

    readonly property bool group: (chat?.people.length ?? 0) > 1
    // The chat can share its place with another one, or it has the mail of more than one address.
    property bool mergeable: false
    readonly property bool merged: (chat?.keys ?? []).filter(k => /^\d+\/p\//.test(k)).length > 1
    readonly property alias menu: menu

    // Settings › Appearance: rows in place of bubbles, all from the left, and less space.
    property bool flat: false
    property bool compact: false
    // Who writes from this chat ({ name, address }), for the face of a mail on its way.
    property var writer: null
    onFlatChanged: hold()
    onCompactChanged: hold()
    readonly property int faceSize: compact ? 28 : 36
    readonly property int entryMargin: compact ? 2 : 6
    readonly property int entrySpacing: compact ? 1 : 4
    readonly property int sidePadding: flat ? 0 : compact ? 12 : 14
    readonly property int topPadding: flat ? 0 : compact ? 6 : 10
    readonly property int bottomPadding: flat ? 0 : compact ? 7 : 11
    // The free part of a row that shows the two sides, and the widest bubble.
    readonly property real sideRoom: flat ? 0 : Math.min(96, rows.width * 0.12)
    readonly property real widest: flat ? Number.POSITIVE_INFINITY : 620

    Rectangle {
        anchors.fill: parent
        color: Theme.islands ? Theme.island : Theme.surface
        radius: Theme.islands ? Theme.radiusMd : 0
        Separator {
            visible: !Theme.islands
            vertical: true
            anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        }
    }

    // The line before the first message of a day.
    component DayLine: RowLayout {
        property alias text: dayName.text
        readonly property real lineHeight: dayName.implicitHeight
        height: lineHeight
        spacing: 12
        Separator { Layout.fillWidth: true }
        Label {
            id: dayName
            objectName: "chatDayName"
            style: Theme.text.labelSm
            color: Theme.fgSubtle
        }
        Separator { Layout.fillWidth: true }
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

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RowLayout {
            id: head
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.leftMargin: root.back !== "" ? 10 : 20
            Layout.rightMargin: 12 + root.cornerRoom
            Layout.topMargin: 12
            Layout.bottomMargin: 12
            spacing: 10
            IconButton {
                objectName: "chatBack"
                visible: root.back !== ""
                size: "sm"
                icon.name: "chevron-left"
                text: root.back || qsTr("Back")
                kbd: "Esc"
                onClicked: root.backClicked()
            }
            Face {
                visible: root.chat?.people.length === 1
                size: 32
                name: root.name
                accountId: root.chat?.account ?? -1
                email: root.chat?.people[0]?.email ?? ""
            }
            // Many people, or none but the person.
            Rectangle {
                visible: root.chat?.people.length !== 1
                implicitWidth: 32
                implicitHeight: 32
                radius: 16
                color: Theme.surfacePressed
                border.width: 1
                border.color: Theme.line
                Icon { anchors.centerIn: parent; name: root.group ? "users" : "notebook"; size: 16; color: Theme.fgMuted }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Label {
                    objectName: "chatTitle"
                    Layout.fillWidth: true
                    style: Theme.text.subtitle
                    elide: Text.ElideRight
                    text: root.name
                    Accessible.role: Accessible.Heading
                }
                RowLayout {
                    id: under
                    Layout.fillWidth: true
                    spacing: 6
                    AccountMark {
                        visible: root.markAccount
                        dotSize: 6
                        tone: root.account?.tone ?? 1
                    }
                    Label {
                        visible: root.markAccount && root.account !== null
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.maximumWidth: Math.ceil(implicitWidth)
                        style: Theme.text.caption
                        color: Theme.fgSubtle
                        elide: Text.ElideRight
                        text: [root.account?.name ?? ""].concat(root.otherAccounts).join(", ") + " ·"
                    }
                    // The address of a person shows in full: a name can be anyone's.
                    Label {
                        objectName: "chatSubtitle"
                        Layout.fillWidth: true
                        Layout.leftMargin: root.markAccount ? -2 : 0
                        Layout.minimumWidth: Math.min(Math.ceil(implicitWidth), under.width - (root.markAccount ? 18 : 0))
                        style: Theme.text.caption
                        color: Theme.fgSubtle
                        wrapMode: Text.WrapAnywhere
                        // An own name does not say who is in a group: the addresses do.
                        maximumLineCount: root.group ? 2 : 100
                        elide: root.group ? Text.ElideRight : Text.ElideNone
                        text: root.group ? qsTr("%1 people").arg(root.chat.people.length + 1) + (root.chat.title ? ": " + root.chat.people.map(p => p.email).join(", ") : "") : [...new Set(root.chat?.addresses?.map(w => w.email))].join(", ")
                            || (root.chat?.people[0]?.email ?? root.account?.address ?? "")
                    }
                }
            }
            IconButton {
                objectName: "chatReadAll"
                visible: (root.chat?.unread ?? 0) > 0
                size: "sm"
                icon.name: "mark-read"
                text: qsTr("Mark all as read")
                onClicked: {
                    root.readAllRequested()
                    // The button goes, and the keys with it.
                    root.focusMessages(Qt.MouseFocusReason)
                }
            }
            IconButton {
                objectName: "chatEvent"
                // Somebody who reads mail can be a guest.
                visible: root.chat !== null && root.chat.section !== "automated" && !root.chat.closed
                size: "sm"
                icon.name: "calendar"
                text: qsTr("New event with this chat")
                onClicked: root.eventRequested()
            }
            IconButton {
                objectName: "chatSearch"
                size: "sm"
                icon.name: "search"
                text: qsTr("Search mail")
                kbd: Keymap.hint("workspace.search")
                onClicked: root.searchRequested()
            }
            IconButton {
                id: more
                objectName: "chatMore"
                visible: root.mergeable || root.merged
                size: "sm"
                icon.name: "more"
                text: qsTr("More")
                onClicked: visualFocus ? menu.popupFromKeyboard(more) : menu.popup(more, more.width - menu.width, more.height + Theme.space1)
                Menu {
                    id: menu
                    objectName: "chatMenu"
                    MenuItem {
                        objectName: "chatMergeWith"
                        enabled: root.mergeable
                        icon.name: "link"
                        text: qsTr("Merge with…")
                        onTriggered: root.mergeRequested()
                    }
                    MenuItem {
                        objectName: "chatSeparate"
                        enabled: root.merged
                        reason: qsTr("This chat has one address.")
                        icon.name: "unlink"
                        text: qsTr("Separate")
                        onTriggered: root.separateRequested()
                    }
                }
            }
        }
        Banner {
            objectName: "chatNotice"
            shown: root.notice?.shown ?? false
            // The banner is made while the pane is hidden: without a binding its state puts back
            // that hidden value when it shows.
            visible: shown
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.bottomMargin: shown ? 10 : 0
            tone: root.notice?.tone ?? ""
            primary: root.notice?.primary ?? false
            text: root.notice?.text ?? ""
            action: root.notice?.action ?? ""
            onActionClicked: root.notice.actionClicked()
        }
        Separator { Layout.fillWidth: true }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ListView {
                id: rows
                // The keys move the cursor, so its ring shows; not after a click.
                property bool keyed: false
                // The app or a click moved the focus here, not a key.
                property bool quiet: false
                // How far the newest message's end is under the view; without an entry it is far away.
                readonly property real above: {
                    const newest = contentHeight > 0 && count > 0 ? itemAtIndex(0) : null
                    return count === 0 ? 0 : newest ? newest.y + newest.height + foot - contentY - height : Infinity
                }
                readonly property bool atNewest: above < 1
                // The date of the newest message the person saw, and whether mail came after it.
                property real seen: 0
                readonly property real newestDate: root.dateAt(0, root.changes)
                readonly property bool fresh: newestDate > seen && root.unreadAt(0, root.changes)
                function see() { if (atNewest) seen = newestDate }
                onAtNewestChanged: see()
                onNewestDateChanged: Qt.callLater(see)
                anchors.fill: parent
                clip: true
                verticalLayoutDirection: ListView.BottomToTop
                boundsBehavior: Flickable.StopAtBounds
                // The wheel and the touchpad scroll it, a drag of the mouse does not (ListPane).
                acceptedButtons: Qt.NoButton
                reuseItems: true
                currentIndex: root.currentIndex
                highlightFollowsCurrentItem: false
                activeFocusOnTab: true
                Accessible.role: Accessible.List
                Accessible.name: qsTr("Messages")
                onContentYChanged: {
                    if (height === placedHeight) edge = contentY + height
                    root.checkEnd()
                }
                onContentHeightChanged: root.checkEnd()
                onWidthChanged: {
                    moved = null
                    root.hold(true)
                }
                // A view that gets lower (the reader opens under it, a banner shows) hides the oldest
                // messages, not the newest. Qt moves contentY for it, but still with the limits of
                // the old height, so at the newest message nothing moves.
                property real placedHeight: 0
                property real edge: 0
                // The edge before a lower view moved to show the chosen message, and after it: when
                // the reader under it closes and nobody scrolled, the messages go back there.
                property var moved: null
                function shows(item, edge, height) { return item !== null && item.y < edge && item.y + item.height > edge - height }
                onHeightChanged: {
                    const chosen = shows(currentItem, edge, placedHeight)
                    const from = moved && Math.abs(moved.to - edge) < 1 ? moved.from : edge
                    const back = from !== edge && height > placedHeight && shows(currentItem, from, height)
                    if (back) {
                        edge = from
                        moved = null
                    }
                    placedHeight = height
                    contentY = edge - height
                    if (chosen && !back) Qt.callLater(showChosen, from, edge)
                }
                function showChosen(from, at) {
                    // Another width placed the messages anew since then: `from` is no place of theirs.
                    const same = Math.abs(edge - at) < 1
                    root.reveal(currentIndex)
                    moved = same && from !== edge ? { from, to: edge } : null
                }
                onActiveFocusChanged: {
                    keyed = activeFocus && !quiet
                    if (!activeFocus && Window.active) quiet = false
                }
                Keys.onPressed: event => {
                    if ([Qt.Key_PageUp, Qt.Key_PageDown, Qt.Key_Space].includes(event.key)) return scroller.key(event)
                    if (event.key === Qt.Key_Up) root.step(1)
                    else if (event.key === Qt.Key_Down) root.step(-1)
                    else if (event.key === Qt.Key_Home) scroller.scrollToStart()
                    else if (event.key === Qt.Key_End) root.showNewest()
                    else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && currentIndex >= 0) root.threadOpened(currentIndex)
                    else if ((event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers & Qt.ShiftModifier)) && currentItem) currentItem.askMenu(0, 0, true)
                    else return
                    event.accepted = true
                    quiet = false
                    keyed = true
                }
                WheelScroller { id: scroller; flickable: rows }
                T.ScrollBar.vertical: ScrollBar {}

                // The list does not use its own margins from the bottom up.
                readonly property real foot: headerItem?.height ?? 0
                // The end: the mails on their way, as the messages they become.
                header: Item {
                    width: rows.width
                    // The pill sits over the end, with Undo or with why the mail waits: the mail stands above it.
                    readonly property bool pill: root.shownSends.some(m => m.status !== "sent")
                    height: 12 + (pill ? 56 : 0) + (root.shownSends.length ? sent.implicitHeight : 0)
                    function settle() {
                        for (let i = 0; i < 3; ++i) {
                            for (const mail of sent.children) if (mail.settle) mail.settle()
                            sent.ensurePolished()
                        }
                    }
                    ColumnLayout {
                        id: sent
                        visible: root.shownSends.length > 0
                        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 20; rightMargin: 20 }
                        spacing: 0
                        DayLine {
                            readonly property real date: root.shownSends[0]?.date ?? 0
                            visible: root.dayOf(root.dateAt(0, root.changes)) !== root.dayOf(date)
                            Layout.fillWidth: true
                            Layout.topMargin: 14
                            Layout.bottomMargin: 6
                            text: root.dayName(date)
                        }
                        Repeater {
                            model: root.shownSends
                            SentMail {}
                        }
                    }
                }
                // The top: the older page, or that there is none.
                footer: Item {
                    width: rows.width
                    height: rows.count > 0 ? 40 : 0
                    Spinner {
                        anchors.centerIn: parent
                        size: 16
                        visible: root.loadingOlder && rows.count > 0
                    }
                    Label {
                        objectName: "chatStart"
                        anchors.centerIn: parent
                        visible: root.ended && !root.loadingOlder && rows.count > 0
                        style: Theme.text.caption
                        color: Theme.fgSubtle
                        text: qsTr("No older mail.")
                    }
                }

                delegate: Item {
                    id: entry
                    required property int index
                    required property var model
                    readonly property real threadId: model.threadId ?? -1
                    property bool pooled: false
                    readonly property bool own: model.openerOwn ?? false
                    readonly property bool atRight: own && !root.flat
                    readonly property bool current: ListView.isCurrentItem
                    readonly property bool unread: (model.unread ?? false) || root.dots[threadId] === true
                    readonly property int replies: Math.max(0, (model.count ?? 1) - 1)
                    readonly property var files: model.openerFiles ? JSON.parse(model.openerFiles) : []
                    readonly property var send: root.sendRows[model.threadId] ?? null
                    readonly property string subject: (model.subject ?? "").trim()
                    // The entry above is from another day, or there is none.
                    readonly property bool newDay: root.dayOf(root.dateAt(index + 1, root.changes)) !== root.dayOf(model.date ?? 0)
                    // The people of a thread that the person put here from another chat.
                    readonly property string elsewhere: (root.chat?.moved ?? []).find(m => m.thread === threadId)?.people.join(", ") ?? ""
                    function askMenu(x, y, keyboard) { root.menuRequested(model.threadId, bubble, x, y, keyboard) }
                    width: ListView.view.width
                    height: column.implicitHeight + (newDay ? day.lineHeight + 20 : 0)
                    // The height is right before the list places the entry: else the entries on
                    // screen move when one of them gets its lines.
                    function settle() {
                        for (let i = 0; i < 3; ++i) {
                            files.forceLayout()
                            body.ensurePolished()
                            message.ensurePolished()
                            line.ensurePolished()
                            column.ensurePolished()
                        }
                    }
                    Component.onCompleted: settle()
                    ListView.onPooled: pooled = true
                    ListView.onReused: {
                        pooled = false
                        settle()
                    }

                    DayLine {
                        id: day
                        objectName: "chatDay"
                        visible: entry.newDay
                        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 20; rightMargin: 20; topMargin: 14 }
                        text: root.dayName(entry.model.date ?? 0)
                    }
                    ColumnLayout {
                        id: column
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 20; rightMargin: 20 }
                        spacing: 0

                        RowLayout {
                            id: line
                            Layout.fillWidth: true
                            Layout.topMargin: root.entryMargin
                            Layout.bottomMargin: root.entryMargin
                            layoutDirection: entry.atRight ? Qt.RightToLeft : Qt.LeftToRight
                            spacing: 10
                            Face {
                                visible: !entry.atRight
                                Layout.alignment: Qt.AlignTop
                                size: root.faceSize
                                name: entry.model.openerFrom ?? ""
                                accountId: entry.model.accountId ?? -1
                                email: entry.model.openerEmail ?? ""
                            }
                            ColumnLayout {
                                id: message
                                Layout.fillWidth: true
                                Layout.maximumWidth: root.flat ? root.widest : Math.min(Math.max(Math.ceil(meta.implicitWidth), Math.ceil(bubble.implicitWidth), movedNote.visible ? Math.ceil(movedNote.implicitWidth) : 0), root.widest)
                                // A part of the row stays free, so the two sides show.
                                Layout.leftMargin: entry.atRight ? root.sideRoom : 0
                                Layout.rightMargin: entry.atRight ? 0 : root.sideRoom
                                spacing: root.entrySpacing
                                RowLayout {
                                    id: meta
                                    Layout.alignment: entry.atRight ? Qt.AlignRight : Qt.AlignLeft
                                    Layout.fillWidth: true
                                    Layout.maximumWidth: Math.ceil(implicitWidth)
                                    spacing: 6
                                    Label {
                                        objectName: "chatFrom"
                                        Layout.fillWidth: true
                                        style: Theme.text.heading
                                        elide: Text.ElideRight
                                        text: entry.own ? qsTr("You") : entry.model.openerFrom ?? ""
                                    }
                                    Label {
                                        objectName: "chatTime"
                                        style: Theme.text.caption
                                        color: Theme.fgSubtle
                                        text: root.timeOf(entry.model.openerDate ?? entry.model.date ?? 0, entry.model.date ?? 0)
                                    }
                                    Icon { visible: entry.model.starred ?? false; name: "star-fill"; size: 12 }
                                    Rectangle {
                                        objectName: "chatEntryUnread"
                                        visible: entry.unread
                                        implicitWidth: 8
                                        implicitHeight: 8
                                        radius: 4
                                        color: Theme.accentSolid
                                    }
                                }
                                // A reply goes to them, not to the people of this chat.
                                Label {
                                    id: movedNote
                                    objectName: "chatMoved"
                                    visible: entry.elsewhere !== ""
                                    Layout.fillWidth: true
                                    horizontalAlignment: entry.atRight ? Text.AlignRight : Text.AlignLeft
                                    style: Theme.text.caption
                                    color: Theme.fgSubtle
                                    wrapMode: Text.Wrap
                                    text: qsTr("Moved here from the chat with %1").arg(entry.elsewhere)
                                }
                                T.AbstractButton {
                                    id: bubble
                                    objectName: "chatEntry"
                                    Layout.fillWidth: true
                                    Layout.maximumWidth: root.flat ? root.widest : Math.ceil(implicitWidth)
                                    Layout.alignment: entry.atRight ? Qt.AlignRight : Qt.AlignLeft
                                    hoverEnabled: true
                                    focusPolicy: Qt.NoFocus
                                    leftPadding: root.sidePadding
                                    rightPadding: root.sidePadding
                                    topPadding: root.topPadding
                                    bottomPadding: root.bottomPadding
                                    // The ground of a flat row reaches past its text, which starts under the name.
                                    leftInset: root.flat ? -8 : 0
                                    rightInset: leftInset
                                    topInset: root.flat ? -root.entrySpacing : 0
                                    bottomInset: root.flat ? -root.entryMargin : 0
                                    implicitWidth: implicitContentWidth + leftPadding + rightPadding
                                    implicitHeight: implicitContentHeight + topPadding + bottomPadding
                                    Accessible.name: [entry.unread ? qsTr("Unread") : "", entry.own ? qsTr("You") : entry.model.openerFrom ?? "", movedNote.visible ? movedNote.text : "", entry.subject,
                                        entry.model.openerText ?? "", replyCount.visible ? replyCount.text : ""].filter(part => part !== "").join(", ")
                                    onClicked: {
                                        root.focusMessages(Qt.MouseFocusReason)
                                        root.threadOpened(entry.index)
                                    }
                                    background: Rectangle {
                                        radius: Theme.radiusLg
                                        color: root.flat ? (bubble.down ? Theme.surfacePressed : bubble.hovered ? Theme.surfaceHover : "transparent")
                                            : bubble.down ? Theme.surfaceCardPressed : bubble.hovered ? Theme.surfaceCardHover : entry.own ? Theme.accentSoft : Theme.surfaceCard
                                        border.width: 1
                                        border.color: entry.current ? Theme.accent : entry.own || root.flat ? "transparent" : Theme.line
                                        FocusRing {
                                            visible: rows.activeFocus && rows.keyed && entry.current
                                            radius: parent.radius
                                        }
                                    }
                                    contentItem: ColumnLayout {
                                        id: body
                                        spacing: root.compact ? 2 : 4
                                        Label {
                                            objectName: "chatSubject"
                                            Layout.fillWidth: true
                                            style: Theme.text.heading
                                            font.weight: 600
                                            color: entry.subject !== "" ? Theme.fg : Theme.fgSubtle
                                            wrapMode: Text.WordWrap
                                            maximumLineCount: 2
                                            elide: Text.ElideRight
                                            text: entry.subject || qsTr("(No subject)")
                                        }
                                        Label {
                                            objectName: "chatText"
                                            visible: text !== ""
                                            Layout.fillWidth: true
                                            style: Theme.text.body
                                            color: Theme.fgMuted
                                            wrapMode: Text.Wrap
                                            text: root.preview(entry.model.openerText ?? "")
                                        }
                                        Flow {
                                            id: files
                                            // Three names say what it is; the thread pane has them all.
                                            readonly property int shown: entry.files.length > 4 ? 3 : entry.files.length
                                            visible: entry.files.length > 0
                                            Layout.fillWidth: true
                                            // All names in one line. A Flow's own implicit width follows its
                                            // width, so the bubble would keep the width of an earlier entry.
                                            Layout.preferredWidth: children.reduce((sum, c) => sum + (c.visible && c.implicitWidth > 0 ? c.implicitWidth + spacing : 0), -spacing)
                                            Layout.topMargin: 4
                                            spacing: 6
                                            Repeater {
                                                model: files.shown
                                                FileChip {
                                                    required property int index
                                                    readonly property var file: entry.files[index]
                                                    room: files.width
                                                    icon: /\.(png|jpe?g|gif|webp|heic|svg)$/i.test(file?.name ?? "") ? "image" : "paperclip"
                                                    name: Format.fileName(file?.name)
                                                    detail: Format.size(file?.size ?? 0)
                                                }
                                            }
                                            FileChip {
                                                visible: entry.files.length > files.shown
                                                room: files.width
                                                name: qsTr("+%1 files").arg(entry.files.length - files.shown)
                                            }
                                        }
                                        RowLayout {
                                            id: replyLine
                                            visible: entry.replies > 0 || entry.send !== null
                                            Layout.fillWidth: true
                                            Layout.maximumWidth: root.flat ? Math.ceil(implicitWidth) : Number.POSITIVE_INFINITY
                                            Layout.topMargin: 4
                                            spacing: 6
                                            Icon { name: "reply"; size: 14; color: Theme.accent }
                                            Label {
                                                id: replyCount
                                                objectName: "chatReplies"
                                                visible: entry.replies > 0
                                                style: Theme.text.labelSm
                                                font.weight: 600
                                                color: Theme.accent
                                                text: entry.replies === 1 ? qsTr("1 reply") : qsTr("%1 replies").arg(entry.replies)
                                            }
                                            Label {
                                                objectName: "chatLast"
                                                Layout.fillWidth: true
                                                style: Theme.text.caption
                                                color: Theme.fgSubtle
                                                elide: Text.ElideRight
                                                text: entry.send ? root.sendText(entry.send) : Format.displayTime(entry.model.date ?? 0)
                                            }
                                            // A file that came with a reply.
                                            Icon { visible: (entry.model.attachment ?? false) && entry.files.length === 0; name: "paperclip"; size: 13; color: Theme.fgSubtle }
                                            Icon { name: "chevron-right"; size: 14; color: Theme.fgSubtle }
                                        }
                                    }
                                    TapHandler {
                                        acceptedButtons: Qt.RightButton
                                        onTapped: point => entry.askMenu(point.position.x, point.position.y, false)
                                    }
                                }
                            }
                            Item { visible: !root.flat; Layout.fillWidth: true }
                        }
                    }
                }
            }
            // The keyboard is here and no message is chosen yet.
            FocusRing {
                anchors.margins: 4
                visible: rows.activeFocus && rows.keyed && root.currentIndex < 0
            }
            // The way back down, for a person who reads older mail.
            Surface {
                objectName: "chatNewest"
                visible: rows.count > 0 && rows.above > rows.height / 2
                anchors { right: parent.right; bottom: parent.bottom; margins: 16 }
                width: newest.implicitWidth
                height: newest.implicitHeight
                level: Theme.shadow.popover
                radius: Theme.radiusMd
                Button {
                    id: newest
                    anchors.fill: parent
                    variant: "ghost"
                    onCard: true
                    icon.name: "chevron-down"
                    text: rows.fresh ? qsTr("New mail") : qsTr("Newest")
                    onClicked: {
                        root.showNewest()
                        root.focusMessages(Qt.MouseFocusReason)
                    }
                }
            }
            // The first rows are on their way.
            ColumnLayout {
                objectName: "chatLoading"
                visible: root.loading && rows.count === 0
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20 }
                spacing: 26
                Repeater {
                    model: [[70, 90, 40], [80, 60], [60, 90, 75], [85, 50]]
                    Skeleton {
                        required property var modelData
                        required property int index
                        Layout.preferredWidth: Math.min(360, rows.width * 0.6)
                        Layout.maximumWidth: Layout.preferredWidth
                        readonly property bool atRight: index === 2 && !root.flat
                        Layout.leftMargin: atRight ? 0 : root.faceSize + 10
                        Layout.alignment: atRight ? Qt.AlignRight : Qt.AlignLeft
                        label: qsTr("Loading messages")
                        pending: root.loading && rows.count === 0
                        lines: modelData
                    }
                }
            }
            EmptyState {
                objectName: "chatEmpty"
                visible: rows.count === 0 && !root.loading
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                icon: root.error !== "" ? "alert" : "inbox"
                title: root.error !== "" ? qsTr("The messages did not load") : qsTr("No messages here")
                body: root.error !== "" ? qsTr("Your mail is safe. Open the chat again.") : qsTr("New mail in this chat shows here.")
            }
        }
        Item {
            id: footerSlot
            Layout.fillWidth: true
            implicitHeight: childrenRect.height
        }
    }

    // A mail on its way ({ subject, text, date, status }): the look of an own message, with how far
    // it is beside its time.
    component SentMail: RowLayout {
        id: mail
        required property var modelData
        readonly property bool failed: modelData.status === "notSent"
        function settle() {
            words.ensurePolished()
            told.ensurePolished()
            ensurePolished()
        }
        objectName: "chatSent"
        Layout.fillWidth: true
        Layout.topMargin: root.entryMargin
        Layout.bottomMargin: root.entryMargin
        layoutDirection: root.flat ? Qt.LeftToRight : Qt.RightToLeft
        spacing: 10
        Face {
            visible: root.flat
            Layout.alignment: Qt.AlignTop
            size: root.faceSize
            name: root.writer?.name || (root.writer?.address ?? "")
            accountId: root.chat?.account ?? -1
            email: root.writer?.address ?? ""
        }
        ColumnLayout {
            id: told
            Layout.fillWidth: true
            Layout.maximumWidth: root.flat ? root.widest : Math.min(Math.max(Math.ceil(about.implicitWidth), Math.ceil(paper.implicitWidth)), root.widest)
            Layout.leftMargin: root.sideRoom
            spacing: root.entrySpacing
            RowLayout {
                id: about
                Layout.alignment: root.flat ? Qt.AlignLeft : Qt.AlignRight
                spacing: 6
                Label { style: Theme.text.heading; text: qsTr("You") }
                Label {
                    style: Theme.text.caption
                    color: Theme.fgSubtle
                    text: root.timeOf(mail.modelData.date, mail.modelData.date)
                }
                Icon {
                    name: ({ sending: "send", sent: "check", notSent: "alert" })[mail.modelData.status] ?? "clock"
                    size: 12
                    color: mail.failed ? Theme.danger : Theme.fgSubtle
                }
                Label {
                    objectName: "chatSentState"
                    style: Theme.text.caption
                    color: mail.failed ? Theme.danger : Theme.fgSubtle
                    text: root.sendText(mail.modelData)
                }
            }
            Rectangle {
                id: paper
                Layout.fillWidth: true
                Layout.maximumWidth: root.flat ? root.widest : Math.ceil(implicitWidth)
                Layout.alignment: root.flat ? Qt.AlignLeft : Qt.AlignRight
                implicitWidth: words.implicitWidth + 2 * root.sidePadding
                implicitHeight: words.implicitHeight + root.topPadding + root.bottomPadding
                radius: Theme.radiusLg
                color: root.flat ? "transparent" : Theme.accentSoft
                Accessible.role: Accessible.StaticText
                Accessible.name: [root.sendText(mail.modelData), mail.modelData.subject, mail.modelData.text].join(", ")
                ColumnLayout {
                    id: words
                    anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: root.sidePadding; rightMargin: root.sidePadding; topMargin: root.topPadding }
                    spacing: root.compact ? 2 : 4
                    Label {
                        objectName: "chatSentSubject"
                        Layout.fillWidth: true
                        style: Theme.text.heading
                        font.weight: 600
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        text: mail.modelData.subject
                    }
                    Label {
                        Layout.fillWidth: true
                        style: Theme.text.body
                        color: Theme.fgMuted
                        wrapMode: Text.Wrap
                        text: root.preview(mail.modelData.text)
                    }
                }
            }
        }
        Item { visible: !root.flat; Layout.fillWidth: true }
    }

    // A file's name, in a message.
    component FileChip: Rectangle {
        id: chip
        property real room: Infinity
        property string icon
        property string name
        property string detail
        objectName: "chatFile"
        implicitWidth: Math.ceil(chipRow.implicitWidth) + 18
        width: Math.min(implicitWidth, room)
        implicitHeight: 28
        radius: Theme.radiusMd
        color: Theme.surfaceSelected
        RowLayout {
            id: chipRow
            anchors { fill: parent; leftMargin: 9; rightMargin: 9 }
            spacing: 6
            Icon { visible: chip.icon !== ""; name: chip.icon; size: 13; color: Theme.fgMuted }
            Label {
                Layout.fillWidth: true
                style: Theme.text.labelSm
                elide: Text.ElideMiddle
                text: chip.name
            }
            Label {
                visible: text !== ""
                style: Theme.text.caption
                color: Theme.fgSubtle
                text: chip.detail
            }
        }
    }

    // Older mail loads a screen before its place shows.
    function checkEnd() {
        if (visible && rows.height > 0 && rows.contentY - rows.originY < rows.height) nearEnd()
    }
    // The first arrow takes the newest message.
    function step(by) {
        if (rows.count === 0) return
        const to = currentIndex < 0 ? 0 : Math.max(0, Math.min(rows.count - 1, currentIndex + by))
        cursorRequested(to)
        reveal(to)
    }
    function focusMessages(reason) {
        rows.quiet = [Qt.OtherFocusReason, Qt.MouseFocusReason].includes(reason)
        rows.forceActiveFocus(reason)
        rows.keyed = !rows.quiet
    }
    function reveal(index) {
        rows.positionViewAtIndex(index, ListView.Contain)
        // Rows that just changed still go to their places: the message shows after that too.
        if (held) held.revealed = true
    }
    // A chat opens at its newest message.
    function showNewest() {
        scroller.halt()
        rows.positionViewAtBeginning()
    }

    // The person sent a mail: it shows, wherever the messages were.
    function showSent() {
        scroller.halt()
        hold()
        held.newest = true
    }

    // Counts the changes of the rows: the entry above an entry can be another one then.
    property int changes: 0
    Connections {
        target: root.model
        function onRowsAboutToBeInserted() { root.hold() }
        function onRowsAboutToBeRemoved() { root.hold() }
        function onRowsAboutToBeMoved() { root.hold() }
        function onRowsInserted() { ++root.changes }
        function onRowsRemoved() { ++root.changes }
        function onRowsMoved() { ++root.changes }
        function onDataChanged() {
            root.hold()
            ++root.changes
        }
    }
    // The messages on screen keep their place while others come, go, move or get another height:
    // the ListView alone moves them in some of these cases. At the newest message the pane stays
    // there. A place is counted from the view's bottom. `chosen`: the chosen message keeps its place first (the thread pane opens beside it).
    property var held: null
    // Classic takes the pane away; a release that still waits then has nothing to do.
    Component.onDestruction: held = null
    function entries() { return Array.from(rows.contentItem.children).filter(c => c.threadId !== undefined && c.visible && !c.pooled) }
    function hold(chosen = false) {
        if (held) return
        const shown = entries().filter(e => e.y + e.height > rows.edge - rows.placedHeight && e.y < rows.edge)
            .map(e => ({ thread: e.threadId, index: e.index, under: rows.edge - e.y - e.height })).sort((a, b) => a.index - b.index)
        const current = chosen ? shown.find(e => e.index === currentIndex) : undefined
        held = { newest: rows.above + rows.contentY + rows.height - rows.edge < 1 && !current, shown: current ? [current] : shown, current: current !== undefined }
        Qt.callLater(release)
    }
    function release() {
        const was = held
        held = null
        if (!was || rows.count === 0) return
        // The entries get their new rows first, then the day lines and the heights that follow.
        rows.headerItem?.settle()
        rows.forceLayout()
        for (const entry of entries()) entry.settle()
        rows.forceLayout()
        if (was.newest) {
            rows.positionViewAtBeginning()
            if (was.revealed) reveal(currentIndex)
            return
        }
        // A thread that a reply moved went another way than the rest, so the usual way is the one
        // that keeps its place. The model tells one row that goes up as many that go down.
        const left = was.shown.map(e => ({ row: model.rowOf(e.thread), by: model.rowOf(e.thread) - e.index, under: e.under })).filter(e => e.row >= 0)
        const usual = left.map(e => e.by).sort((a, b) => a - b)[left.length >> 1]
        const place = left.find(e => e.by === usual)
        if (!place) return
        // A place far away has no entry yet.
        if (!rows.itemAtIndex(place.row)) rows.positionViewAtIndex(place.row, ListView.End)
        const entry = rows.itemAtIndex(place.row)
        if (entry) rows.contentY = entry.y + entry.height + place.under - rows.height
        if (was.current) reveal(place.row)
    }
    // The date of a row, -1 without one; `changes` makes a binding read it again. ListView's own
    // `nextSection` comes only after the entry has its place, which moved the others.
    // Roles from Qt.UserRole in ThreadListModel's order: date 4, unread 7.
    function valueAt(index, role, changes) { return root.model?.data(root.model.index(index, 0), 0x0100 + role) }
    function dateAt(index, changes) { return valueAt(index, 4, changes) ?? -1 }
    function unreadAt(index, changes) { return valueAt(index, 7, changes) === true }
    function dayOf(seconds) { return Format.startOfDay(new Date(seconds * 1000)) }
    function dayName(seconds) {
        const day = dayOf(seconds)
        const now = new Date(Format.now ?? Format.clockMs)
        const days = Math.round((Format.startOfDay(now) - day) / 86400000)
        if (days === 0) return qsTr("Today")
        if (days === 1) return qsTr("Yesterday")
        const date = new Date(day)
        const name = Format.monthDay(date, date.getFullYear() !== now.getFullYear())
        return days > 1 && days < 7 ? Format.locale.dayName(date.getDay(), Locale.LongFormat) + ", " + name : name
    }
    // The first message's time; with its day when a later reply moved the thread to another day.
    function timeOf(first, newest) {
        const at = new Date(first * 1000)
        const time = at.toLocaleTimeString(Format.locale, Locale.ShortFormat)
        return dayOf(first) === dayOf(newest) ? time : Format.monthDay(at, false) + ", " + time
    }
    // The store keeps the first 200 characters (MessageMeta.snippet): a longer text ends in a whole word.
    function preview(text) { return text.length < 200 ? text : text.replace(/\s+\S*$/, "") + "…" }
    function sendText(send) {
        return ({ countdown: qsTr("Sending soon"), sending: qsTr("Sending…"), queued: qsTr("Queued"), notSent: qsTr("Not sent"), sent: qsTr("Sent") })[send.status] ?? ""
    }
}
