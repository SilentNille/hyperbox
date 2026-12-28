import QtQuick
import Hyperbox

// Run by crates/app/tests/qml.rs. ChatSends when the server gave the copy of a mail another
// Message-ID, so nothing names it: the copy is found by its subject and date, each copy stands for
// one mail, and a mail that did not leave stays.
Item {
    id: test
    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }

    Item {
        id: tracker
        property var records: []
        function target(r) { return r.now }
    }
    Item {
        id: model
        // Newest first: { id, subject, date, own }.
        property var rows: []
        signal rowsInserted()
        signal loaded()
        function rowCount() { return rows.length }
        function threadId(row) { return rows[row].id }
        function rowOf(thread) { return rows.findIndex(r => r.id === thread) }
        function index(row, column) { return row }
        function data(row, role) { return ({ 2: rows[row].subject, 19: rows[row].date, 21: rows[row].own })[role - 0x0100] }
        function add(row) {
            rows = [row].concat(rows)
            rowsInserted()
        }
    }
    ChatSends { id: mails; sends: tracker; inbox: model; chat: "1/p/a"; rowsIn: true }
    function record(key, now, sentDate) {
        return { key, origin: "chat", mode: "now", outbox: 900000 + key, undoing: "", detached: true, now, sentDate,
                 state: { chat: "1/p/a", subject: "Lunch  today", text: "Hi" } }
    }
    function keys() { return mails.shown.map(m => m.key).join() }

    Component.onCompleted: {
        model.rows = [{ id: 1, subject: "Lunch today", date: 990, own: true }]
        tracker.records = [record(1, "delivered", 1000), record(2, "delivered", 1001), record(3, "failed", 1002)]
        check(keys() === "1,2,3", "an older mail with the same subject is no copy, got " + keys())
        model.add({ id: 2, subject: "Lunch today", date: 1000, own: false })
        model.add({ id: 3, subject: "Lunch today", date: 5000, own: true })
        check(keys() === "1,2,3", "nor is another person's, or a much later one, got " + keys())
        model.add({ id: 4, subject: "Lunch today", date: 1000, own: true })
        check(keys() === "2,3", "one copy is one mail, got " + keys())
        tracker.records = []
        check(keys() === "2", "a mail that left stays until its copy comes, got " + keys())
        model.add({ id: 5, subject: "Lunch today", date: 1001, own: true })
        check(keys() === "" && mails.kept.length === 0, "none is left, got " + keys())
    }
}
