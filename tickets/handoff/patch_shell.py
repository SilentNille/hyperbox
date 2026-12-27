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
('''    signal readingPaneRequested(string value)
''','''    signal readingPaneRequested(string value)
    // Chat mode (docs/adr/0031): the chats take the sidebar's place and one chat the thread list's;
    // the thread pane shows the replies. false: Classic.
    property bool chatMode: false
    // In chat mode, the person went to the folders: they show as in Classic.
    property bool chatFolders: false
    property string chatKey: ""
    readonly property bool chatsShown: chatMode && !chatFolders
    // A search covers all mail: its field and results take the chat's place.
    readonly property bool chatActive: chatsShown && !inbox.searching && query === "" && !list.search.input.activeFocus
    readonly property ChatList chatList: chatListLoader.item
    readonly property ChatPane chatPane: chatPaneLoader.item
    // The chat on show (`Chat` of hyperbox_core::chats), or null.
    readonly property var chat: chatKey !== "" && chatList?.book.currentJson ? JSON.parse(chatList.book.currentJson) : null
    readonly property Item listFocus: chatActive && chatPane ? chatPane.listView : list.listView
    onChatsShownChanged: Qt.callLater(applyChats)
    function applyChats() {
        if (chatsShown) {
            setMailbox(scope, "inbox", "", false)
            showChat(chatKey || windowSettings.lastChat)
            if (compact && chatKey === "") showPage(0)
        } else {
            inbox.setChat("")
            list.currentIndex = -1
            pickFirst = true
            paneOpen = true
        }
    }
    // A chat the person chose, or that holds a thread to open.
    function openChat(key, thread = -1) {
        navigation.leaving()
        showChat(key)
        pendingThread = thread
        showPage(1)
    }
    // The list's model takes the chat's threads, with none of them open.
    function showChat(key) {
        actions.dismiss()
        inbox.clearChecked()
        searchReturn = null
        list.search.text = ""
        list.search.chips = []
        pendingThread = -1
        chosenThread = -1
        openedThread = -1
        pickFirst = false
        chatKey = key
        windowSettings.lastChat = key
        inbox.setChat(key)
        list.currentIndex = -1
        if (!paged) paneOpen = false
        chatPane?.showNewest()
    }
'''),
('!root.searchReturn && list.currentIndex < 0 && threadCount > 0 &&','!root.searchReturn && !root.chatsShown && list.currentIndex < 0 && threadCount > 0 &&'),
# selection has no rows to check in a chat
('enabled: root.mailKeys && !root.draftsView && list.currentIndex >= 0; onActivated: inbox.toggleChecked(list.currentIndex)','enabled: root.mailKeys && !root.draftsView && !root.chatActive && list.currentIndex >= 0; onActivated: inbox.toggleChecked(list.currentIndex)'),
('enabled: root.mailKeys && !root.draftsView && list.currentIndex >= 0; onActivated: root.extendSelection(1)','enabled: root.mailKeys && !root.draftsView && !root.chatActive && list.currentIndex >= 0; onActivated: root.extendSelection(1)'),
('enabled: root.mailKeys && !root.draftsView && list.currentIndex >= 0; onActivated: root.extendSelection(-1)','enabled: root.mailKeys && !root.draftsView && !root.chatActive && list.currentIndex >= 0; onActivated: root.extendSelection(-1)'),
('enabled: root.mailKeys && !root.draftsView && root.inside(root.Window.activeFocusItem, list); onActivated: inbox.checkAll()','enabled: root.mailKeys && !root.draftsView && !root.chatActive && root.inside(root.Window.activeFocusItem, list); onActivated: inbox.checkAll()'),
('readonly property bool canSelectAll: !draftsView && !outboxView &&','readonly property bool canSelectAll: !draftsView && !outboxView && !chatActive &&'),
# title
('readonly property string windowTitle: [inbox.searching ? qsTr("Search") : mailboxTitle]','readonly property string windowTitle: [inbox.searching ? qsTr("Search") : chatsShown && chat ? chatList.nameOf(chat) : mailboxTitle]'),
# mailbox
('''        if (singleAccount && account < 0) account = nav.accounts[0].id
        // The mailbox on screen again: back to its newest mail.
''','''        if (singleAccount && account < 0) account = nav.accounts[0].id
        // Only the folders show another mailbox than the inbox.
        if (chatsShown && (key !== "inbox" || folderName !== "")) chatFolders = true
        // The mailbox on screen again: back to its newest mail.
'''),
('''        pendingThread = -1
        draftReaderThread = -1
        if (singleAccount && account < 0) account = nav.accounts[0].id
''','''        pendingThread = -1
        draftReaderThread = -1
        if (singleAccount && account < 0) account = nav.accounts[0].id
        if (chatsShown) {
            key = "inbox"
            folderName = ""
            // Another account than the chat's: none of its chats is chosen yet.
            if (account >= 0 && chatKey !== "" && !chatKey.startsWith(account + "/")) showChat("")
        }
'''),
('if (!draftsView && restoringMailbox && inbox.threadCount > 0','if (!draftsView && !chatsShown && restoringMailbox && inbox.threadCount > 0'),
('''        chosenThread = -1
        pickFirst = true
        mailboxChosen = true
''','''        chosenThread = -1
        pickFirst = !chatsShown
        mailboxChosen = true
'''),
('''    function openInboxNotification(account, thread, chosen) {
        go(account, "inbox", "")
''','''    function openInboxNotification(account, thread, chosen) {
        const key = chatsShown && thread >= 0 ? chatList.book.chatOf(thread) : ""
        if (key !== "") {
            openChat(key, thread)
            if (chosen) choose(thread)
            openReader(false)
            return
        }
        // The chats do not have the thread yet: the inbox does.
        if (chatsShown && thread >= 0) chatFolders = true
        go(account, "inbox", "")
'''),
# widths
('''        : frameWidth >= Theme.widthMedium ? "medium" : "compact"
    readonly property bool compact: widthClass === "compact"
''','''        : frameWidth >= Theme.widthMedium ? "medium" : "compact"
    readonly property bool compact: widthClass === "compact"
    // The chats stay beside the chat in a medium window, so the chat and its thread take turns.
    readonly property bool chatNarrow: chatMode && widthClass === "medium"
'''),
('readonly property bool paged: compact || fullView || tooLow\n','readonly property bool paged: compact || fullView || tooLow || chatNarrow\n'),
('readonly property bool fullViewAvailable: !compact && !tooLow\n','readonly property bool fullViewAvailable: !compact && !tooLow && !chatNarrow\n'),
('readonly property bool docked: widthClass === "expanded"\n','readonly property bool docked: widthClass === "expanded" || chatNarrow\n'),
# focus
('const nav = docked && sidebarExpanded ? sidebar : appRail','const nav = docked && sidebarExpanded ? (chatsShown ? chatList : sidebar) : appRail'),
('if (next === list) list.listView.forceActiveFocus(Qt.TabFocusReason)','if (next === list) listFocus.forceActiveFocus(Qt.TabFocusReason)'),
('''        if (page === 0 && compact) sidebar.focusDestination(reason)
        else if (readerPaged) pane.flickable.forceActiveFocus(reason)
        else list.listView.forceActiveFocus(reason)
''','''        if (page === 0 && compact) chatsShown ? chatList.focusCurrent(reason) : sidebar.focusDestination(reason)
        else if (readerPaged) pane.flickable.forceActiveFocus(reason)
        else listFocus.forceActiveFocus(reason)
'''),
# the pane's motion draws the list's rows, not a chat's
('return paneMotion.run(() => { paneOpen = true; then() }, moving)','return paneMotion.run(() => { paneOpen = true; then() }, moving && !chatActive)'),
('''            paneOpen = false
            Qt.callLater(keepFocus)
        })
''','''            paneOpen = false
            Qt.callLater(keepFocus)
        }, !chatActive)
'''),
# history
('return { account: scope, key: mailbox, folder, thread, page: destination,\n','return { account: scope, key: mailbox, folder, thread, page: destination, chat: chatsShown ? chatKey : null,\n'),
('''        const same = scope === target.account && mailbox === target.key && folder === target.folder
''','''        if (chatMode) chatFolders = target.chat === null
        const same = scope === target.account && mailbox === target.key && folder === target.folder
            && (!chatsShown || chatKey === target.chat)
'''),
('''        setMailbox(target.account, target.key, target.folder)
        list.search.text = target.text
''','''        setMailbox(target.account, target.key, target.folder)
        if (chatsShown) showChat(target.chat)
        list.search.text = target.text
'''),
('        property string openAccounts: "{}"\n','        property string openAccounts: "{}"\n        property string lastChat\n'),
# the chat list
('''                visible: root.compact || dockMotion.visualWidth > 0
                accounts: root.sidebarAccounts
''','''                visible: (root.compact || dockMotion.visualWidth > 0) && !root.chatsShown
                anchors.topMargin: backToChats.visible ? backToChats.height : 0
                accounts: root.sidebarAccounts
'''),
('''                onAccountToggled: (index, open) => root.setOpen(root.nav.accounts[index].id, open)
            }
        }
        // The docked panel's handle''','''                onAccountToggled: (index, open) => root.setOpen(root.nav.accounts[index].id, open)
            }
            // Chat mode: the way back from the folders.
            Item {
                id: backToChats
                visible: root.chatMode && root.chatFolders
                anchors { top: parent.top; left: parent.left; right: parent.right }
                height: chatsButton.implicitHeight + 16
                Button {
                    id: chatsButton
                    objectName: "backToChats"
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 10; rightMargin: 10 + sidebar.islandGap }
                    icon.name: "chevron-left"
                    text: qsTr("Chats")
                    onClicked: root.chatFolders = false
                }
            }
            Loader {
                id: chatListLoader
                anchors { top: parent.top; bottom: parent.bottom; left: parent.left }
                width: sidebar.width
                transform: Translate { x: root.compact ? 0 : dockMotion.panelShift }
                enabled: sidebar.enabled
                visible: root.chatsShown && (root.compact || dockMotion.visualWidth > 0)
                active: root.chatMode
                sourceComponent: ChatList {
                    fill: root.compact
                    account: root.singleAccount ? -1 : root.scope
                    accounts: root.accounts
                    current: root.chatKey
                    photoResolver: list.photoResolver
                    onChatActivated: key => root.openChat(key)
                    onFoldersRequested: root.chatFolders = true
                    onComposeRequested: root.compose.newMessage("sidebar")
                }
            }
        }
        // The docked panel's handle'''),
('readonly property bool scopeFlightNeeded: list.scopeName !== ""\n','readonly property bool scopeFlightNeeded: list.scopeName !== "" && !chatsShown\n'),
# Esc and an empty click
('''        else inbox.clearChecked()
        list.listView.forceActiveFocus()
    }''','''        else inbox.clearChecked()
        root.listFocus.forceActiveFocus()
    }'''),
# the list
('Layout.maximumWidth: readerBeside ? list.chosenWidth : Number.POSITIVE_INFINITY','Layout.maximumWidth: !readerBeside ? Number.POSITIVE_INFINITY\n            : root.chatsShown ? Math.max(list.chosenWidth, (root.width - navColumn.width) / 2) : list.chosenWidth\n        Layout.preferredWidth: root.chatsShown && readerBeside ? Layout.maximumWidth : list.chosenWidth'),
('        resizable: readerBeside || readerBelow\n        title: inbox.searching ? qsTr("Search") : root.mailboxTitle\n','        resizable: (readerBeside && !root.chatsShown) || readerBelow\n        title: inbox.searching ? qsTr("Search") : root.chatsShown && root.chat ? root.chatList.nameOf(root.chat) : root.mailboxTitle\n'),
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
            account: root.accounts.find(a => a.id === chat?.account) ?? null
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
            onMarkReadRequested: for (const id of JSON.parse(root.chatList.book.unreadIn(root.chatKey))) MailService.setUnread(id, false)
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
sub("crates/app/qml/Main.qml",[
('        property string readingPane: "right"\n','        property string readingPane: "right"\n        // classic (threads in folders) | chat (one entry for each contact, docs/adr/0031)\n        property string mailView: "classic"\n'),
('                readingPane: appearanceSettings.readingPane\n','                readingPane: appearanceSettings.readingPane\n                chatMode: appearanceSettings.mailView === "chat"\n'),
])
sub("crates/app/qml/SettingsPages.qml",[
('''        // Where the thread pane sits, and the look of the panes (artboard LayoutSettings).
''','''        SettingGroup {
            title: qsTr("Mail view")
            SettingCard {
                SettingRow {
                    title: qsTr("Show mail as")
                    description: qsTr("Classic lists threads in folders. Chat has one entry for each contact, with the replies as threads.")
                    Segmented {
                        objectName: "mailViewControl"
                        Layout.preferredWidth: Theme.px(200)
                        label: qsTr("Mail view")
                        options: [
                            { value: "classic", label: qsTr("Classic") },
                            { value: "chat", label: qsTr("Chat") }
                        ]
                        value: root.appearance.mailView
                        onActivated: v => root.appearance.mailView = v
                    }
                }
            }
        }
        // Where the thread pane sits, and the look of the panes (artboard LayoutSettings).
'''),
])
sub("crates/app/src/migrate/file/settings.rs",[('    ("appearance/readingPane", Choice(&["right", "bottom"])),\n','    ("appearance/mailView", Choice(&["classic", "chat"])),\n    ("appearance/readingPane", Choice(&["right", "bottom"])),\n')])
sub("crates/mcp/src/settings.rs",[('''    Key {
        name: "reading_pane",
''','''    Key {
        name: "mail_view",
        needs: Action::Appearance,
        category: "appearance",
        stored: "mailView",
        kind: Kind::Choice(&[("classic", "classic"), ("chat", "chat")]),
        default: r#""classic""#,
        about: "Classic lists threads in folders; chat has one entry for each contact.",
    },
    Key {
        name: "reading_pane",
''')])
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
L="crates/app/qml/ChatList.qml"
sub(L,[
('    property string current\n','    property string current\n    // The narrow window\'s first page: the list fills the space beside the rail.\n    property bool fill: false\n    readonly property int islandGap: Theme.islands ? 6 : 0\n'),
('    ColumnLayout {\n        anchors.fill: parent\n        spacing: 0\n\n        RowLayout {\n            Layout.fillWidth: true\n            Layout.leftMargin: 16','''    // The ground of the sidebar (Sidebar.qml).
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
        anchors { fill: parent; topMargin: root.islandGap; bottomMargin: root.islandGap; rightMargin: root.islandGap + 1 }
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 16'''),
])
B="crates/app/src/chat_book.rs"
sub(B,[
('''        fn chat_of(self: &ChatBook, thread: f64) -> QString;
''','''        fn chat_of(self: &ChatBook, thread: f64) -> QString;

        /// The ids of the chat's unread Threads, as a JSON list.
        #[qinvokable]
        #[cxx_name = "unreadIn"]
        fn unread_in(self: &ChatBook, key: &QString) -> QString;
'''),
('''        QString::from(key.as_str())
    }
}
''','''        QString::from(key.as_str())
    }

    fn unread_in(&self, key: &QString) -> QString {
        let ids: Vec<i64> = book().unread(&key.to_string()).iter().map(|t| t.0).collect();
        QString::from(json!(ids).to_string().as_str())
    }
}
'''),
])
print("shell patched")
