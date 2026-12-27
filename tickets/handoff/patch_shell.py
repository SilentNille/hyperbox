from pathlib import Path
def sub(p, pairs):
    p=Path(p); s=p.read_text()
    for a,b in pairs:
        assert s.count(a)==1, (str(p), s.count(a), a[:110])
        s=s.replace(a,b)
    p.write_text(s)
A="crates/app/qml/AppShell.qml"
sub(A,[
# properties
('''    readonly property ChatList chatList: chatListLoader.item
''','''    readonly property ChatList chatList: chatListLoader.item
    // A search covers all mail: its field and results take the chat's place.
    readonly property bool chatActive: chatsShown && chat !== null && !inbox.searching && query === "" && !list.search.input.activeFocus
    readonly property ChatPane chatPane: chatPaneLoader.item
    readonly property Item listFocus: chatActive && chatPane ? chatPane.listView : list.listView
'''),
('''        list.currentIndex = -1
        paneOpen = false
    }
''','''        list.currentIndex = -1
        paneOpen = false
        chatPane?.showNewest()
    }
'''),
# selection has no rows to check in a chat
('enabled: root.mailKeys && !root.draftsView && list.currentIndex >= 0; onActivated: inbox.toggleChecked(list.currentIndex)','enabled: root.mailKeys && !root.draftsView && !root.chatActive && list.currentIndex >= 0; onActivated: inbox.toggleChecked(list.currentIndex)'),
('enabled: root.mailKeys && !root.draftsView && list.currentIndex >= 0; onActivated: root.extendSelection(1)','enabled: root.mailKeys && !root.draftsView && !root.chatActive && list.currentIndex >= 0; onActivated: root.extendSelection(1)'),
('enabled: root.mailKeys && !root.draftsView && list.currentIndex >= 0; onActivated: root.extendSelection(-1)','enabled: root.mailKeys && !root.draftsView && !root.chatActive && list.currentIndex >= 0; onActivated: root.extendSelection(-1)'),
('enabled: root.mailKeys && !root.draftsView && root.inside(root.Window.activeFocusItem, list); onActivated: inbox.checkAll()','enabled: root.mailKeys && !root.draftsView && !root.chatActive && root.inside(root.Window.activeFocusItem, list); onActivated: inbox.checkAll()'),
('readonly property bool canSelectAll: !draftsView && !outboxView &&','readonly property bool canSelectAll: !draftsView && !outboxView && !chatActive &&'),
# focus
('if (next === list) list.listView.forceActiveFocus(Qt.TabFocusReason)','if (next === list) listFocus.forceActiveFocus(Qt.TabFocusReason)'),
('        else list.listView.forceActiveFocus(reason)\n','        else listFocus.forceActiveFocus(reason)\n'),
('''        else inbox.clearChecked()
        list.listView.forceActiveFocus()
    }''','''        else inbox.clearChecked()
        root.listFocus.forceActiveFocus()
    }'''),
# the pane's motion draws the list's rows, not a chat's
('return paneMotion.run(() => { paneOpen = true; then() }, moving)','return paneMotion.run(() => { paneOpen = true; then() }, moving && !chatActive)'),
('''            paneOpen = false
            Qt.callLater(keepFocus)
        })
''','''            paneOpen = false
            Qt.callLater(keepFocus)
        }, !chatActive)
'''),
# the chat is wider than the list
('Layout.maximumWidth: readerBeside ? list.chosenWidth : Number.POSITIVE_INFINITY','Layout.maximumWidth: !readerBeside ? Number.POSITIVE_INFINITY\n            : root.chatActive ? Math.max(list.chosenWidth, (root.width - navColumn.width) / 2) : list.chosenWidth'),
('        resizable: readerBeside || readerBelow\n','        resizable: (readerBeside && !root.chatActive) || readerBelow\n'),
('''    // The header of a thread from its list row: { subject, tone, account, address }, or null.
''','''    // One chat over the list, which keeps its model, cursor and place for the search and the reader.
    Loader {
        id: chatPaneLoader
        parent: list
        anchors.fill: parent
        z: 1
        active: root.chatMode
        visible: root.chatActive
        sourceComponent: ChatPane {
            chat: root.chat
            name: chat ? root.chatList.nameOf(chat) : ""
            account: root.chatAccount
            markAccount: !root.singleAccount
            model: inbox
            currentIndex: list.currentIndex
            loading: root.chatKey !== "" && (root.chatList?.book.loading ?? true)
            back: root.compact ? qsTr("Chats") : ""
            cornerRoom: list.cornerRoom
            photoResolver: list.photoResolver
            sendRows: root.sendRows
            onBackClicked: navigation.back()
            onSearchRequested: list.search.input.forceActiveFocus(Qt.ShortcutFocusReason)
            onNearEnd: inbox.loadMore()
            onMarkReadRequested: {
                for (const id of JSON.parse(root.chatList.book.unreadIn(root.chatKey))) MailService.setUnread(id, false)
            }
            onMenuRequested: (thread, anchor, x, y) => actions.showThread(thread, anchor, x, y, false)
            onCursorRequested: index => {
                list.currentIndex = index
                root.cursorMoved()
            }
            onThreadOpened: index => {
                const previous = list.currentIndex
                Analytics.count("thread_open", "list")
                list.currentIndex = index
                root.openPage(index, previous)
                root.choose(inbox.threadId(index))
            }
        }
    }
    // The header of a thread from its list row: { subject, tone, account, address }, or null.
'''),
])
P="crates/app/qml/ChatPane.qml"
sub(P,[
('qsTr("%n replies", "", entry.replies).replace(/^1 replies$/, qsTr("1 reply"))','entry.replies === 1 ? qsTr("1 reply") : qsTr("%1 replies").arg(entry.replies)'),
('    // The current entry\'s replies show in the thread pane.\n    property bool threadOpen: false\n',''),
('readonly property bool open: root.threadOpen && ListView.isCurrentItem','readonly property bool current: ListView.isCurrentItem'),
('bubble.hovered || entry.open ?','bubble.hovered || entry.current ?'),
('border.color: entry.open ?','border.color: entry.current ?'),
('    signal threadOpened(int index)\n','    signal threadOpened(int index)\n    // The arrows: the cursor moves, and an open thread pane follows it.\n    signal cursorRequested(int index)\n    signal searchRequested()\n'),
('''        threadOpened(to)
''','''        cursorRequested(to)
'''),
('''            IconButton {
                objectName: "chatMarkRead"
''','''            IconButton {
                objectName: "chatSearch"
                size: "sm"
                icon.name: "search"
                text: qsTr("Search mail")
                onClicked: root.searchRequested()
            }
            IconButton {
                objectName: "chatMarkRead"
'''),
])
print("shell patched")
