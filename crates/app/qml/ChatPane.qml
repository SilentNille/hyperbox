import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Hyperbox
import Hyperbox.Ui

// One chat in the thread list's place (docs/adr/0031): its threads as chat messages, the newest at
// the bottom. Each entry is the thread's first message; the replies show in the thread pane.
// The rows are the shell's ThreadListModel (`setChat`), newest first, drawn from the bottom up.
//     ChatPane { chat: { name, people, … }; model: inbox; currentIndex: list.currentIndex
//                onThreadOpened: index => … }
Item {
    id: root

    // The chat's `Chat` (hyperbox_core::chats), or null while none is chosen.
    property var chat: null
    property string name
    // Its account: { name, tone, address }.
    property var account: null
    property bool markAccount: false
    property var model: null
    property int currentIndex: -1
    // The current entry's replies show in the thread pane.
    property bool threadOpen: false
    property bool loading: false
    // The label of the way back on a narrow window; empty without one.
    property string back
    property real cornerRoom: 0
    property Component photoResolver: null
    property var sendRows: ({})
    readonly property alias listView: rows
    // What sits under the messages: the box that sends to the chat.
    property alias footer: footerSlot.data

    signal threadOpened(int index)
    signal backClicked()
    signal nearEnd()
    signal markReadRequested()
    signal menuRequested(real thread, Item anchor, real x, real y)

    readonly property bool group: (chat?.people.length ?? 0) > 1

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
    // The list under this pane never takes its input.
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: {} }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        visible: root.chat !== null

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 12 + root.cornerRoom
            Layout.topMargin: 10
            Layout.bottomMargin: 10
            spacing: 10
            IconButton {
                objectName: "chatBack"
                visible: root.back !== ""
                size: "sm"
                icon.name: "chevron-left"
                text: root.back
                onClicked: root.backClicked()
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Label {
                    objectName: "chatTitle"
                    Layout.fillWidth: true
                    style: Theme.text.subtitle
                    color: Theme.fg
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: root.name
                    Accessible.role: Accessible.Heading
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    AccountMark {
                        visible: root.markAccount
                        dotSize: 6
                        tone: root.account?.tone ?? 1
                    }
                    Label {
                        Layout.fillWidth: true
                        style: Theme.text.caption
                        color: Theme.fgSubtle
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: (root.markAccount && root.account ? root.account.name + " · " : "")
                            + (root.chat?.people.length ? root.chat.people.map(p => p.email).join(", ") : root.account?.address ?? "")
                    }
                }
            }
            IconButton {
                objectName: "chatMarkRead"
                visible: (root.chat?.unread ?? 0) > 0
                size: "sm"
                icon.name: "mark-read"
                text: qsTr("Mark all as read")
                onClicked: root.markReadRequested()
            }
        }
        Separator { Layout.fillWidth: true }

        ListView {
            id: rows
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            verticalLayoutDirection: ListView.BottomToTop
            boundsBehavior: Flickable.StopAtBounds
            topMargin: 12
            bottomMargin: 12
            spacing: 0
            model: root.visible ? root.model : null
            currentIndex: root.currentIndex
            highlightFollowsCurrentItem: false
            focusPolicy: Qt.TabFocus
            Accessible.role: Accessible.List
            Accessible.name: qsTr("Messages")
            // The older mail is above.
            onContentYChanged: root.checkEnd()
            onContentHeightChanged: root.checkEnd()
            Keys.onUpPressed: root.step(1)
            Keys.onDownPressed: root.step(-1)
            Keys.onReturnPressed: if (currentIndex >= 0) root.threadOpened(currentIndex)
            WheelScroller { flickable: rows }
            T.ScrollBar.vertical: ScrollBar {}

            delegate: Item {
                id: entry
                required property int index
                required property var model
                readonly property bool own: model.openerOwn ?? false
                readonly property bool open: root.threadOpen && ListView.isCurrentItem
                readonly property int replies: Math.max(0, (model.count ?? 1) - 1)
                readonly property var send: root.sendRows[model.threadId] ?? null
                // The entry above is from another day, or there is none.
                readonly property bool newDay: {
                    const count = rows.count // read: an older page changes the entry above
                    if (index + 1 >= count) return true
                    const above = root.model.data(root.model.index(index + 1, 0), 0x0100 + 4)
                    return new Date(above * 1000).toDateString() !== new Date((model.date ?? 0) * 1000).toDateString()
                }
                width: ListView.view.width
                height: column.implicitHeight + 10

                ColumnLayout {
                    id: column
                    anchors { left: parent.left; right: parent.right; leftMargin: 16; rightMargin: 16 }
                    spacing: 6

                    RowLayout {
                        visible: entry.newDay
                        Layout.fillWidth: true
                        Layout.topMargin: 10
                        Layout.bottomMargin: 4
                        spacing: 12
                        Separator { Layout.fillWidth: true }
                        Label {
                            style: Theme.text.caption
                            color: Theme.fgSubtle
                            text: root.dayName(entry.model.date ?? 0)
                        }
                        Separator { Layout.fillWidth: true }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        layoutDirection: entry.own ? Qt.RightToLeft : Qt.LeftToRight
                        spacing: 10
                        Avatar {
                            Layout.alignment: Qt.AlignTop
                            size: 32
                            name: entry.model.openerFrom ?? ""
                            photoSource: photo.item?.source ?? ""
                            Loader {
                                id: photo
                                active: root.photoResolver !== null && !!entry.model.openerEmail
                                sourceComponent: root.photoResolver
                                onLoaded: {
                                    item.accountId = Qt.binding(() => entry.model.accountId ?? -1)
                                    item.email = Qt.binding(() => entry.model.openerEmail ?? "")
                                }
                            }
                        }
                        T.AbstractButton {
                            id: bubble
                            objectName: "chatEntry"
                            Layout.maximumWidth: Math.min(640, rows.width - 120)
                            Layout.fillWidth: true
                            hoverEnabled: true
                            focusPolicy: Qt.NoFocus
                            leftPadding: 12
                            rightPadding: 12
                            topPadding: 8
                            bottomPadding: 9
                            implicitWidth: implicitContentWidth + leftPadding + rightPadding
                            implicitHeight: implicitContentHeight + topPadding + bottomPadding
                            Accessible.name: (entry.model.unread ? qsTr("Unread. ") : "") + (entry.model.openerFrom ?? "") + ", " + (entry.model.subject ?? "")
                            onClicked: root.threadOpened(entry.index)
                            background: Rectangle {
                                radius: Theme.radiusLg
                                color: bubble.down ? Theme.surfaceCardPressed : bubble.hovered || entry.open ? Theme.surfaceCardHover : entry.own ? Theme.accentSoft : Theme.surfaceCard
                                border.width: 1
                                border.color: entry.open ? Theme.accent : entry.own ? "transparent" : Theme.line
                            }
                            contentItem: ColumnLayout {
                                spacing: 3
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Rectangle {
                                        visible: entry.model.unread ?? false
                                        implicitWidth: 7
                                        implicitHeight: 7
                                        radius: 4
                                        color: Theme.accentSolid
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        style: Theme.text.label
                                        color: Theme.fg
                                        elide: Text.ElideRight
                                        textFormat: Text.PlainText
                                        text: entry.model.openerFrom ?? ""
                                    }
                                    Icon { visible: entry.model.starred ?? false; name: "star-fill"; size: 12 }
                                    Icon { visible: entry.model.attachment ?? false; name: "paperclip"; size: 13; color: Theme.fgSubtle }
                                    Label {
                                        style: Theme.text.caption
                                        color: Theme.fgSubtle
                                        text: root.timeOf(entry.model.openerDate ?? 0, entry.model.date ?? 0)
                                    }
                                }
                                Label {
                                    visible: text !== ""
                                    Layout.fillWidth: true
                                    style: Theme.text.heading
                                    color: Theme.fg
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                    text: entry.model.subject ?? ""
                                }
                                Label {
                                    visible: text !== ""
                                    Layout.fillWidth: true
                                    style: Theme.text.body
                                    color: Theme.fgMuted
                                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                    maximumLineCount: 8
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                    text: entry.model.openerText ?? ""
                                }
                                RowLayout {
                                    visible: entry.replies > 0 || entry.send !== null
                                    Layout.topMargin: 3
                                    spacing: 6
                                    Icon { visible: entry.replies > 0; name: "reply"; size: 13; color: Theme.accent }
                                    Label {
                                        objectName: "chatReplies"
                                        visible: entry.replies > 0
                                        style: Theme.text.labelSm
                                        color: Theme.accent
                                        text: qsTr("%n replies", "", entry.replies).replace(/^1 replies$/, qsTr("1 reply"))
                                    }
                                    Label {
                                        style: Theme.text.caption
                                        color: Theme.fgSubtle
                                        text: entry.send ? root.sendText(entry.send) : qsTr("last %1").arg(Format.displayTime(entry.model.date ?? 0))
                                    }
                                }
                            }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: point => root.menuRequested(entry.model.threadId, bubble, point.position.x, point.position.y)
                            }
                        }
                        Item { Layout.fillWidth: true; Layout.horizontalStretchFactor: 1 }
                    }
                }
            }
        }
        Item {
            id: footerSlot
            Layout.fillWidth: true
            implicitHeight: childrenRect.height
        }
    }
    Spinner { anchors.centerIn: parent; visible: root.loading && rows.count === 0 }
    EmptyState {
        objectName: "chatEmpty"
        visible: root.chat === null && !root.loading
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
        icon: "inbox"
        title: qsTr("Choose a chat")
        body: qsTr("Its messages show here. A click on a message opens its replies.")
    }

    function checkEnd() {
        if (visible && rows.height > 0 && rows.contentY - rows.originY < 200) nearEnd()
    }
    function step(by) {
        const to = Math.max(0, Math.min(rows.count - 1, currentIndex + by))
        if (rows.count === 0) return
        threadOpened(to)
        rows.positionViewAtIndex(to, ListView.Contain)
    }
    // A chat opens at its newest message.
    function showNewest() { rows.positionViewAtBeginning() }

    function dayName(seconds) {
        const day = Format.startOfDay(new Date(seconds * 1000))
        const today = Format.startOfDay(new Date(Format.now ?? Format.clockMs))
        const days = Math.round((today - day) / 86400000)
        if (days === 0) return qsTr("Today")
        if (days === 1) return qsTr("Yesterday")
        return new Date(day).toLocaleDateString(Format.locale, Locale.LongFormat)
    }
    // The first message's time; with its day when a later reply moved the thread to another day.
    function timeOf(first, newest) {
        const at = new Date(first * 1000)
        const time = at.toLocaleTimeString(Format.locale, Locale.ShortFormat)
        return at.toDateString() === new Date(newest * 1000).toDateString() ? time : Format.monthDay(at, false) + ", " + time
    }
    function sendText(send) {
        return ({ countdown: qsTr("Sending soon"), sending: qsTr("Sending…"), queued: qsTr("Queued"), notSent: qsTr("Not sent") })[send.status] ?? ""
    }
}
