import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. Chat mode (docs/adr/0031) on the real window in the demo: Mail
// view changes what the open window shows, both ways; the chats have sections, a filter, keys and
// states; a click shows a chat's threads; the folders and back; one account; a medium and a narrow
// window; Back; and the choice of Classic's pane comes back.
Item {
    id: test
    readonly property bool busy: driver.busy
    property var window: null
    Settings { id: look; location: AppInfo.settingsFile; category: "appearance" }
    Component { id: appWindow; Main { width: 1440; height: 900 } }
    Component.onCompleted: window = appWindow.createObject(test)
    TestEvent { id: input }

    readonly property var parts: window?.contentItem.children[0].children ?? []
    readonly property var shell: parts.find(c => c.item && c.item.compose)?.item ?? null
    readonly property var settings: parts.find(c => c.item && c.item.removeDialog)?.item ?? null
    readonly property var chats: shell?.chatList ?? null
    readonly property var list: shell?.listPane.listView ?? null
    property string kept
    property int inbox
    property real noted
    property var saved: null

    function check(ok, what) {
        if (!ok) console.error("FAIL: " + what)
    }
    function find(item, match) {
        for (const c of item.children) {
            if (!c.visible) continue
            const found = match(c) ? c : find(c, match)
            if (found) return found
        }
        return null
    }
    function click(item, what) {
        check(!!item, what)
        if (item) input.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, -1)
    }
    function key(k) { input.keyClick(k, Qt.NoModifier, -1) }
    function named(name) { return find(window.contentItem, c => c.objectName === name) }
    // By index: the view keeps rows it no longer shows, for reuse.
    function item(match) { return chats.visible ? chats.listView.itemAtIndex(rows().findIndex(match)) : null }
    function row(name) { return item(r => r.kind === "chat" && r.fullName === name) }
    function head(section) { return item(r => r.kind === "section" && r.section === section) }
    // The rows as the list has them: "section:people", then each chat's key.
    function rows() { return Array.from({ length: chats.listView.count }, (_, i) => chats.listView.model.get(i)) }
    function threads() { return Array.from({ length: shell.threads.threadCount }, (_, i) => shell.threads.threadId(i)) }
    function showsChat(key) { return threads().length > 0 && threads().every(id => chats.book.chatOf(id) === key) }
    function choose(name) {
        const control = find(settings.pages, c => c.objectName === "mailViewControl")
        click(find(control, c => c.clicked !== undefined && c.text === name), "the choice " + name)
    }

    StepDriver {
        id: driver
        windows: test.window ? [test.window] : []
        timeout: 6000
        steps: [
            { what: "Classic has no chats", until: () => test.shell?.threads.threadCount >= 16,
              then: () => {
                  check(test.chats === null && test.find(test.window.contentItem, c => c.objectName === "chatFolders") === null, "Classic makes no chat list")
                  check(test.shell.paneOpen && test.list.currentIndex === 0, "Classic opens its newest thread")
                  test.inbox = test.shell.threads.threadCount
                  test.shell.closePane()
              } },
            { what: "Classic with its pane closed", until: () => !test.shell.paneOpen,
              then: () => test.window.openSettingsSection("Appearance") },
            { what: "Settings", until: () => !!test.settings?.pages.themeControl.visible && !test.settings.pages.stack.busy,
              then: () => test.choose("Chat") },
            { what: "the open window has the chats at once", until: () => test.chats?.sections.people.total > 0 && test.chats.sections.automated.total > 0,
              then: () => test.window.closeSettings() },
            { what: "the chats show", until: () => test.shell.visible && !test.settings.visible && test.row("Lina Haddad") !== null && test.shell.threads.threadCount === 0,
              then: () => {
                  const kinds = test.rows().filter(r => r.kind === "section").map(r => r.section + ":" + r.open)
                  check(kinds.join() === "people:true,groups:true,automated:false", "the sections, got " + kinds)
                  check(!test.rows().some(r => r.kind === "chat" && r.section === "automated"), "Automated starts closed")
                  check(!test.shell.paneOpen && test.shell.currentThread < 0, "no chat is chosen, so no thread is open")
                  const omar = test.row("Omar Farouk")
                  const text = name => test.find(omar, c => c.objectName === name)
                  check(text("chatName").text === "Omar Farouk" && text("chatLine").text.startsWith("Attached the corrected PDF"), "name and last line")
                  check(omar.date > 0 && omar.face === "Omar Farouk" && text("chatUnread") !== null, "face, time and unread count")
                  check(text("chatAccount") !== null && text("chatAccount").tone === test.shell.accounts.find(a => a.id === omar.accountId).tone, "the account's mark")
                  check(test.find(test.row("Lina Haddad"), c => c.objectName === "chatUnread") === null, "no count on a chat that is read")
                  test.click(test.row("Lina Haddad"), "Lina's chat")
              } },
            { what: "a click shows the chat's threads", until: () => test.shell.chat?.people[0].email === "lina.haddad@example.com" && test.showsChat(test.shell.chatKey),
              then: () => {
                  test.kept = test.shell.chatKey
                  check(test.named("chatTitle").text === "Lina Haddad" && test.shell.windowTitle.startsWith("Lina Haddad"), "the title names the chat")
                  check(test.row("Lina Haddad").shown && !test.chats.listView.keyed, "the chat is selected, with no focus ring after a click")
                  check(test.shell.currentThread < 0 && !test.shell.paneOpen, "no thread opens by itself")
                  test.click(test.find(test.shell.chatPane.listView.itemAtIndex(0), c => c.objectName === "chatEntry"), "its thread")
              } },
            { what: "a click on a thread opens it", until: () => test.shell.thread !== null && test.shell.paneOpen,
              then: () => test.click(test.row("Omar Farouk"), "Omar's chat") },
            { what: "another chat closes the thread", until: () => test.shell.chatKey !== test.kept && test.showsChat(test.shell.chatKey),
              then: () => {
                  check(!test.shell.paneOpen && test.shell.currentThread < 0, "the last chat's thread is closed")
                  test.shell.navigateBack()
              } },
            { what: "Back brings the chat and its thread", until: () => test.shell.chatKey === test.kept && test.shell.thread !== null && test.shell.paneOpen,
              then: () => {
                  test.chats.focusCurrent()
                  check(test.chats.listView.keyed && test.chats.listView.currentItem.shown, "the keyboard starts at the chat on show")
                  test.key(Qt.Key_Home)
                  check(test.chats.listView.currentIndex === 0, "Home")
                  test.key(Qt.Key_End)
                  check(test.chats.listView.currentIndex === test.chats.listView.count - 1, "End")
                  test.key(Qt.Key_Up)
                  check(test.chats.listView.currentIndex === test.chats.listView.count - 2, "Up")
                  test.key(Qt.Key_Down)
                  test.key(Qt.Key_Return)
              } },
            { what: "Enter opens the section Automated", until: () => test.rows().some(r => r.kind === "chat" && r.section === "automated"),
              then: () => test.click(test.head("automated"), "Automated's head") },
            { what: "a click closes it", until: () => !test.rows().some(r => r.kind === "chat" && r.section === "automated"),
              then: () => test.click(test.head("groups"), "the head of Groups") },
            { what: "a click on a head closes its chats", until: () => test.rows().filter(r => r.kind === "section" && !r.open).length === 2,
              then: () => {
                  check(!test.rows().some(r => r.kind === "chat" && r.section === "groups"), "Groups is closed")
                  test.chats.closed = { automated: true }
                  test.click(test.chats.search, "the filter")
                  for (const k of [Qt.Key_T, Qt.Key_A, Qt.Key_S, Qt.Key_K]) test.key(k)
              } },
            { what: "the filter finds a chat of a closed section", until: () => test.chats.filtered && test.rows().filter(r => r.kind === "chat").every(r => r.fullName.includes("Taskline")),
              then: () => {
                  check(test.chats.search.text === "task" && test.rows().length === 2, "the section and its chat, got " + test.rows().length)
                  check(test.shell.threads.threadCount > 0 && test.shell.chatKey === test.kept, "typing in the filter runs no key of the mail")
                  test.key(Qt.Key_Return)
              } },
            { what: "Enter in the filter opens the first chat", until: () => test.shell.chat?.section === "automated" && test.showsChat(test.shell.chatKey),
              then: () => test.chats.search.text = "nobody@" },
            { what: "no match", until: () => test.named("chatsEmpty")?.title === "No chat found",
              then: () => {
                  test.chats.search.input.forceActiveFocus()
                  test.key(Qt.Key_Escape)
              } },
            { what: "Esc clears the filter", until: () => test.chats.search.text === "" && !test.chats.filtered && test.row("Lina Haddad") !== null,
              then: () => {
                  test.key(Qt.Key_Escape)
                  check(test.chats.listView.activeFocus, "Esc in the empty filter goes to the chats")
                  test.click(test.named("chatFolders"), "Folders")
              } },
            { what: "the folders show as in Classic", until: () => !test.shell.chatsShown && test.shell.threads.threadCount === test.inbox && test.list.currentIndex === 0,
              then: () => {
                  check(!test.shell.paneOpen, "the pane is closed, as Classic had it")
                  check(test.shell.listPane.title === "Unified Inbox", "the Inbox, got " + test.shell.listPane.title)
                  test.click(test.find(test.window.contentItem, c => c.text === "Drafts" && c.count !== undefined), "Drafts")
              } },
            { what: "a folder opens", until: () => test.shell.mailbox === "drafts",
              then: () => test.click(test.named("chatFolders"), "Chats") },
            { what: "back to the chat", until: () => test.shell.chatsShown && test.shell.mailbox === "inbox" && test.showsChat(test.shell.chatKey),
              then: () => test.shell.goHere("starred") },
            { what: "a key that goes to a mailbox leaves the chats", until: () => !test.shell.chatsShown && test.shell.mailbox === "starred",
              then: () => test.shell.navigateBack() },
            { what: "Back returns to the chat", until: () => test.shell.chatsShown && test.showsChat(test.shell.chatKey),
              then: () => {
                  test.noted = test.threads()[0]
                  test.click(test.row("Lina Haddad"), "Lina's chat")
              } },
            { what: "a chat before the notification", until: () => test.showsChat(test.kept),
              then: () => test.shell.openInboxNotification(test.shell.chat.account, test.noted, true) },
            { what: "a notification opens the thread in its chat", until: () => test.shell.chatsShown && test.shell.paneOpen && test.shell.thread !== null
                  && test.shell.currentThread === test.noted && test.showsChat(test.chats.book.chatOf(test.noted)),
              then: () => {
                  test.shell.closePane()
                  test.list.currentIndex = -1
                  test.shell.openInboxNotification(test.shell.chat.account, test.noted, true)
                  // The rows are there: it does not wait for a new read.
                  Qt.callLater(() => check(test.list.currentIndex >= 0, "the thread is chosen at once"))
              } },
            { what: "also when its chat shows already", until: () => test.shell.paneOpen && test.shell.thread !== null && test.shell.currentThread === test.noted,
              then: () => {
                  const other = test.shell.nav.accounts.findIndex(a => a.id !== test.shell.chat.account)
                  test.shell.chooseAccount(other)
              } },
            { what: "one account has only its chats", until: () => {
                  const own = test.rows().filter(r => r.kind === "chat")
                  return test.shell.scope >= 0 && own.length > 0 && own.every(r => r.accountId === test.shell.scope)
              }, then: () => {
                  check(test.shell.chatKey === "" && test.shell.threads.threadCount === 0, "the chat of the other account is closed")
                  check(test.find(test.chats, c => c.objectName === "chatAccount") === null, "no marks in one account")
                  test.shell.chooseAccount(-1)
              } },
            { what: "all accounts again", until: () => test.row("Lina Haddad") !== null,
              then: () => {
                  // What the demo does not have: more chats than a section shows, and an empty mailbox.
                  test.saved = test.chats.sections
                  test.chats.sections = Object.assign({}, test.saved, { groups: Object.assign({}, test.saved.groups, { total: 90 }) })
              } },
            { what: "the older chats", until: () => test.rows().some(r => r.kind === "more"),
              then: () => {
                  const before = test.chats.limit
                  test.chats.focusCurrent()
                  test.chats.listView.currentIndex = test.rows().findIndex(r => r.kind === "more")
                  test.key(Qt.Key_Return)
                  check(test.chats.limit > before, "Show more asks for more chats")
                  const none = { total: 0, unread: 0, chats: [] }
                  test.chats.sections = { people: none, groups: none, automated: none }
                  check(test.named("chatsEmpty")?.title === "No chats yet" && !test.chats.search.visible, "no mail")
                  test.chats.syncing = true
                  check(test.find(test.window.contentItem, c => c.title === "Choose a chat") === null, "no chat to choose")
                  check(test.named("chatsEmpty") === null && test.named("chatsLoading") !== null, "loading")
                  test.chats.syncing = false
                  test.chats.sections = test.saved
                  test.window.width = 1000
              } },
            { what: "a medium window keeps the chats", until: () => test.shell.widthClass === "medium" && test.row("Lina Haddad") !== null,
              then: () => test.click(test.row("Lina Haddad"), "Lina's chat") },
            { what: "beside the chat", until: () => test.showsChat(test.kept) && test.shell.listPane.visible,
              then: () => test.click(test.find(test.shell.chatPane.listView.itemAtIndex(0), c => c.objectName === "chatEntry"), "its thread") },
            { what: "the thread takes the chat's place", until: () => test.shell.readerPaged && test.shell.thread !== null,
              then: () => {
                  check(!test.shell.listPane.visible && test.row("Lina Haddad") !== null, "the chats stay")
                  test.window.width = 700
              } },
            { what: "a narrow window", until: () => test.shell.compact, then: () => test.shell.navigateBack() },
            { what: "from the thread to the chat", until: () => test.shell.page === 1 && test.shell.listPane.visible,
              then: () => {
                  check(test.named("chatBack")?.text === "Chats", "the way back names the chats")
                  test.click(test.named("chatBack"), "the way back")
              } },
            { what: "to the chats", until: () => test.shell.page === 0 && test.row("Omar Farouk") !== null,
              then: () => test.click(test.row("Omar Farouk"), "Omar's chat") },
            { what: "a chat opens as a page", until: () => test.shell.page === 1 && test.shell.chatKey !== test.kept && test.showsChat(test.shell.chatKey),
              then: () => {
                  test.window.width = 1440
                  test.window.openSettingsSection("Appearance")
              } },
            { what: "Settings again", until: () => !!test.settings?.pages.themeControl.visible && !test.settings.pages.stack.busy,
              then: () => test.choose("Classic") },
            { what: "Classic is back at once", until: () => !test.shell.chatMode && test.chats === null && test.shell.threads.threadCount === test.inbox,
              then: () => test.window.closeSettings() },
            { what: "the open window is Classic again", until: () => test.shell.visible && !test.settings.visible && test.list.currentIndex === 0,
              then: () => {
                  check(!test.shell.paneOpen && test.shell.listPane.title === "Unified Inbox", "the Inbox, its pane closed")
                  check(test.find(test.window.contentItem, c => c.objectName === "panelTitle")?.text === "All accounts", "the sidebar")
                  look.setValue("mailView", undefined)
              } }
        ]
    }
}
