import QtQuick
import Hyperbox
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. ChatBook groups the demo mail into chats (docs/adr/0031), and
// ThreadListModel shows the threads of one of them.
Item {
    id: test
    readonly property bool busy: driver.busy
    readonly property var chats: JSON.parse(book.json)
    readonly property var all: [...chats.people.chats, ...chats.groups.chats, ...chats.automated.chats]
    property var lina
    property int inbox
    property real first

    function check(ok, what) {
        if (!ok) console.error("FAIL: " + what)
    }
    function ids() {
        return Array.from({ length: rows.count }, (_, i) => rows.itemAt(i).threadId)
    }

    ChatBook { id: book }
    ThreadListModel { id: threads }

    Repeater {
        id: rows
        model: threads
        delegate: Item {
            required property real threadId
            required property real accountId
            required property real date
            required property var openerEmail
            required property var openerText
            required property var openerOwn
        }
    }

    Component.onCompleted: book.setView(-1, "", 100)

    StepDriver {
        id: driver
        steps: [
            { what: "the first sync fills the chats", timeout: 4000,
              until: () => threads.threadCount >= 16 && !book.loading && chats.people.total && chats.groups.total && chats.automated.total,
              then: () => {
                  test.inbox = threads.threadCount
                  check(book.error === "", "no error, got " + book.error)
                  check(new Set(all.map(c => c.key)).size === all.length, "each chat is there once")
                  check(chats.people.chats.every(c => c.people.length < 2), "a chat in People has one person")
                  check(chats.groups.chats.every(c => c.people.length > 1), "a chat in Groups has two or more")
                  check(chats.automated.chats.every(c => c.people.length < 2), "an automated chat is its sender's")
                  const dates = chats.people.chats.map(c => c.date)
                  check(dates.every((d, i) => i === 0 || d <= dates[i - 1]), "the newest chat is first")
                  const own = JSON.parse(MailService.accountsJson)
                  check(all.every(c => !c.people.some(p => p.email === own.find(a => a.id === c.account).address)), "the account itself is not one of its people")
                  test.lina = chats.people.chats.find(c => c.people[0]?.email === "lina.haddad@example.com")
                  check(!!lina && lina.people[0].name === "Lina Haddad", "Lina's chat has her name")
                  book.setCurrent(lina.key)
                  threads.setChat(lina.key)
              } },
            { what: "the list shows the threads of the chat", until: () => threads.threadCount > 0 && threads.threadCount < test.inbox && rows.count === threads.threadCount,
              then: () => {
                  check(ids().every(id => book.chatOf(id) === lina.key), "each row is a thread of the chat")
                  check(rows.itemAt(0).accountId === lina.account && rows.itemAt(0).date === lina.date, "the newest thread gives the chat its time")
                  check(ids().every((_, i) => rows.itemAt(i).openerText !== "" && [true, false].includes(rows.itemAt(i).openerOwn)), "each row has its first message")
                  check(ids().every((_, i) => rows.itemAt(i).openerOwn || rows.itemAt(i).openerEmail === "lina.haddad@example.com"), "Lina or the person wrote it")
                  check(JSON.parse(book.currentJson).key === lina.key, "the book gives the chosen chat")
                  test.first = threads.threadId(0)
                  MailService.setUnread(test.first, !lina.unread, "")
              } },
            { what: "a change of the mail changes the chat", until: () => JSON.parse(book.currentJson).unread !== lina.unread,
              then: () => threads.archive(test.first) },
            // The archive is one more change of the store: the flag of the next step comes after it.
            { what: "an archived thread stays in its chat", then: () => MailService.setUnread(test.first, !!lina.unread, "") },
            { what: "the chat after the archive", until: () => JSON.parse(book.currentJson).unread === lina.unread,
              then: () => {
                  check(threads.rowOf(test.first) >= 0, "the archived thread is in the list")
                  threads.trash(test.first)
              } },
            { what: "a deleted thread leaves its chat", until: () => book.chatOf(test.first) === "" && threads.rowOf(test.first) < 0,
              then: () => {
                  book.setView(lina.account, "LINA.haddad@", 100)
                  threads.setChat("")
              } },
            { what: "no chat: the mailbox again, without the deleted thread", until: () => threads.threadCount === test.inbox - 1,
              then: () => check(rows.itemAt(0).openerText === undefined, "a mailbox row has no first message") },
            { what: "the filter and the account", until: () => all.length > 0 && all.every(c => c.account === lina.account && c.people.some(p => p.email.includes("lina.haddad"))) },
        ]
    }
}
