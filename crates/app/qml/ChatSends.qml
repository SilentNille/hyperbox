import QtQuick
import Hyperbox
import Hyperbox.Ui

// The mails that left the box of a chat (docs/adr/0031), until the server's copy is a message of the
// chat: `shown` is what the chat on show has of them. It only watches: sending, Undo and the Outbox
// are ComposeFlow's. It lives as long as the window; after a restart the Outbox alone shows a mail
// that still waits.
Item {
    id: root
    // Nothing to see: the shell's layout leaves it out.
    visible: false

    // The SendTracker and the shell's ThreadListModel.
    required property var sends
    required property var inbox
    // The ChatBook.
    property var book: null
    // The key of the chat on show, and whether the model has its rows.
    property string chat
    property bool rowsIn: false

    // Oldest first: { key, subject, text, date, status: countdown | sending | queued | notSent | sent }.
    property var shown: []
    // The box let a mail go: it shows from now on.
    signal added()

    // Every such mail: what `shown` has, and { chat, outbox, sentDate, base (the threads of the chat
    // at Send), arrived (its copy is in the chat's threads), over (its copy shows) }.
    property var kept: []
    // Threads that are the copy of a mail, by id: no other mail takes them for its own.
    property var claimed: ({})

    onChatChanged: sync()
    onRowsInChanged: sync()
    Connections { target: root.sends; function onRecordsChanged() { root.sync() } }
    Connections { target: Composer; function onOutboxDoneJsonChanged() { root.sync() } }
    Connections { target: root.book; function onJsonChanged() { root.sync() } }
    Connections {
        target: root.inbox
        // In the same turn as the row: a mail never shows twice.
        function onRowsInserted() { root.sync() }
        function onLoaded() { root.sync() }
    }

    // Roles from Qt.UserRole in ThreadListModel's order: subject 2, openerDate 19, openerOwn 21.
    function valueAt(row, role) { return inbox.data(inbox.index(row, 0), 0x0100 + role) }
    function plain(text) { return text.replace(/\s+/g, " ").trim() }

    function begin(r) {
        const base = []
        if (rowsIn) for (let row = 0; row < inbox.rowCount(); ++row) base.push(inbox.threadId(row))
        return { key: r.key, chat: r.state.chat, outbox: -1, subject: plain(r.state.subject), text: plain(r.state.text).slice(0, 200),
                 date: Math.floor((Format.now ?? Date.now()) / 1000), status: "", sentDate: 0, base, arrived: false, over: false }
    }
    // The key of the chat that has the mails of `m`'s chat now: chats can be merged and separated.
    function home(m) { return book?.resolve(m.chat) ?? m.chat }
    // How far the mail is; empty while its box has it, or when it goes back there.
    function statusOf(r) {
        if (r.undoing || !r.detached) return ""
        return ({ pending: "countdown", sending: "sending", queued: "queued", failed: "notSent", delivered: "sent" })[sends.target(r)] ?? ""
    }
    // The server's copy of `m` shows in its place.
    function lands(m, copy) {
        const here = rowsIn && home(m) === chat
        if (copy) {
            claimed[copy.thread] = true
            if (here && inbox.rowOf(copy.thread) >= 0) return true
            const at = book?.holds(home(m), copy.thread) ? home(m) : book?.chatOf(copy.thread) ?? ""
            // It was there and is deleted.
            if (at === "") return m.arrived
            m.arrived = true
            // The model of the chat on show reads the copy a moment after the book.
            return at !== home(m) || at !== chat
        }
        // A server can give the copy another Message-ID: then it is a new thread of the person's own
        // with the same subject, dated near the Date that left (as crates/sync/src/outcomes.rs).
        if (!here || !["sending", "sent"].includes(m.status) || !m.sentDate) return false
        for (let row = 0; row < inbox.rowCount(); ++row) {
            const thread = inbox.threadId(row)
            if (claimed[thread] || m.base.includes(thread) || valueAt(row, 21) !== true || plain(valueAt(row, 2) ?? "") !== m.subject
                || Math.abs(valueAt(row, 19) - m.sentDate) > 300) continue
            claimed[thread] = true
            return true
        }
        return false
    }

    function sync() {
        const live = (sends?.records ?? []).filter(r => r.origin === "chat" && r.mode === "now")
        if (!live.length && !kept.length) return
        const done = JSON.parse(Composer.outboxDoneJson)
        const next = []
        let fresh = false
        for (const old of kept.concat(live.filter(r => !kept.some(m => m.key === r.key)).map(begin))) {
            const m = Object.assign({}, old)
            const r = live.find(r => r.key === m.key) ?? null
            if (r) m.outbox = r.outbox
            const outcome = m.outbox >= 0 ? done.find(o => o.id === m.outbox) ?? null : null
            // Its send is over: it left, or it is a draft again.
            if (!r && (m.over || (outcome ? outcome.how !== "sent" : m.status !== "sent"))) continue
            m.status = r ? statusOf(r) : "sent"
            m.sentDate = outcome?.date || r?.sentDate || m.sentDate
            m.over = m.over || lands(m, outcome?.copy ?? null)
            if (m.status !== "" && old.status === "" && !m.over && home(m) === chat) fresh = true
            if (r || !m.over) next.push(m)
        }
        kept = next
        const list = kept.filter(m => home(m) === chat && m.status !== "" && !m.over)
            .map(m => ({ key: m.key, subject: m.subject, text: m.text, date: m.date, status: m.status }))
        if (JSON.stringify(list) !== JSON.stringify(shown)) shown = list
        if (fresh) added()
    }
}
