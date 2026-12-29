import QtQuick
import Hyperbox

// What the person writes in the box under each chat (docs/adr/0031): one composition per chat, by
// the chat's key. Its people and its account are the chat's at the first letter, and they stay: no
// sync, renamed chat or switch of chats sends a written text to anyone else. In a merged chat a text
// goes to one address, and has the key that this address has on its own: it stays with the address
// when the chats are separated or merged again. ComposeFlow saves it as a
// draft, sends it and takes it back, as the composition of any other composer. A draft is in one
// place: when the sheet or a window opens it, it leaves its box (`moveOut`).
Item {
    id: root

    // The ComposeFlow.
    required property var flow
    // The chat on show (hyperbox_core::chats::Chat), null without one, and the key of the one the
    // person chose: that chat can be gone.
    property var chat: null
    property string chosen
    // Chat mode is on, and its ChatBook.
    property bool on: false
    property var book: null
    // The keyboard is in the box.
    property bool editing: false
    // By chat key: { key, draftId, kind: "new", account, from, recipients, subject, text, chat, … }.
    property var states: ({})
    // By draft id: the chat that waits for its saved draft.
    property var loading: ({})
    // The box of the chat `key` has a text back: it shows, with the keyboard in it.
    signal wanted(string key)

    // The keys of the texts that belong in the box of `chat`.
    function keysOf(chat) { return chat.keys?.length ? chat.keys : [chat.key] }
    // The text that a box with these keys shows: always the one that was there first.
    function textIn(keys) {
        return keys.map(k => states[k]).filter(s => !!s).sort((a, b) => a.key - b.key)[0] ?? null
    }
    function textOf(chat) { return textIn(keysOf(chat)) }

    // The address of a merged chat that the next text goes to, before its first letter: { chat, key,
    // why }. The person chose it (`chosen`), the keyboard is in the box and nothing may change under
    // it (`focus`), or the last mail from the box went there (`sent`). Else the last one used.
    property var picked: null
    function pick(chat, key, why) { picked = { chat: chat.key, key, why } }
    // Null for a chat that is not merged.
    function wayOf(chat) {
        if (!chat.addresses?.length) return null
        return (picked?.chat === chat.key ? chat.addresses.find(w => w.key === picked.key) : null) ?? chat.addresses[0]
    }
    // The keyboard came to the box of `chat`, or left it.
    function hold(chat, held) {
        if (held && picked?.chat !== chat?.key) {
            const way = chat ? wayOf(chat) : null
            if (way) pick(chat, way.key, "focus")
        } else if (!held && picked?.why === "focus") picked = null
    }
    function personOf(p) { return { name: p.name || p.email, email: p.email, field: "to", invalid: false } }
    // The person chose the address `way` of a merged chat. A text goes there from now on.
    function choose(chat, way) {
        const old = textOf(chat)
        if (waits(chat) || (old && flow.sends.submitting(old.key))) return
        pick(chat, way.key, "chosen")
        if (!old || old.chat === way.key && !differs(old, { to: [way] })) return
        setAside(chat, old)
        const next = Object.assign({}, states)
        delete next[old.chat]
        delete dirty[old.chat]
        const moved = Object.assign({}, old, { chat: way.key, recipients: [personOf(way)] })
        // An address in another account: the mail is from that account, with its signature.
        if (way.account !== old.account) {
            Object.assign(moved, { account: way.account, from: flow.senderOf(way)?.address ?? "" })
            if (!moved.signatureOff) moved.signature = flow.signatureFor(moved)
        }
        next[way.key] = moved
        states = next
        edited(way.key)
    }
    // The other texts of a chat (of a merged one, or of one that was) do not come to its box in the
    // place of `state`, which is done: the next letters would go in them. They stay drafts, and show
    // when the chat opens again.
    property var aside: ({})
    function setAside(chat, state) {
        const next = Object.assign({}, aside)
        for (const key of keysOf(chat)) {
            const other = states[key]
            if (!other || other.key === state.key) continue
            next[other.draftId] = true
            if (dirty[key]) flow.submit(other, false)
            put(key, null)
        }
        for (const d of flow.drafts) if (keysOf(chat).includes(d.chat) && d.id !== state.draftId) next[d.id] = true
        aside = next
    }

    // The composition that the first letter in `chat` starts. What the box shows before it, too.
    function fresh(chat) {
        const way = wayOf(chat)
        const { key, account, from } = way ?? chat
        return { kind: "new", message: -1, thread: -1, chat: key, account,
                 from: flow.senderOf({ account, from })?.address ?? "",
                 recipients: (way ? [way] : chat.to).map(personOf),
                 subject: "", text: "" }
    }
    function start(chat) {
        return flow.withSignature(null, Object.assign(fresh(chat), { key: flow.nextKey++, draftId: Composer.newDraftId(),
            replies: { reply: [], replyAll: [] }, html: "", plain: flow.plainByDefault() }))
    }
    function put(key, state) {
        const next = Object.assign({}, states)
        if (state) next[key] = state
        else {
            delete next[key]
            delete dirty[key]
        }
        states = next
    }
    // The person wrote `fields` ({ text, subject }) in the box of `chat`.
    function write(chat, fields) {
        const old = textOf(chat)
        if (waits(chat) || (old && flow.sends.submitting(old.key))) return
        if (fields.text === "" && fields.subject === "") {
            if (!old) return
            // The address stays for the next text.
            if (chat.addresses?.some(w => w.key === old.chat)) pick(chat, old.chat, "chosen")
            setAside(chat, old)
            if (flow.revision(old)) flow.submit(old, true)
            put(old.chat, null)
            return
        }
        const state = Object.assign({}, old ?? start(chat), fields)
        put(state.chat, state)
        edited(state.chat)
    }
    // The people of the chat are not those its text goes to any more.
    function differs(state, chat) {
        const emails = list => list.map(p => p.email.toLowerCase()).sort().join()
        if (chat.addresses?.length) return !chat.addresses.some(w => emails([w]) === emails(state.recipients))
        return emails(state.recipients) !== emails(chat.to)
    }

    // The subject of a mail with none: the first line of its text.
    function subjectOf(state) {
        if (state.subject.trim() !== "") return state.subject.trim()
        const line = Array.from(state.text.split(/[\r\n\u2028\u2029]/).map(l => l.trim()).find(l => l !== "") ?? "")
        return line.length > 78 ? line.slice(0, 77).join("").trim() + "…" : line.join("")
    }
    // Sends the text of the chat `key` as its box shows it. `typedSubject` is what Undo puts back.
    function send(key) {
        const state = states[key]
        if (!state || state.text.trim() === "") return
        flow.send(Object.assign({}, state, { subject: subjectOf(state), typedSubject: state.subject }))
    }
    // A composition as the box holds it, from one as it was sent.
    function unsent(state) {
        const back = Object.assign({}, state, { subject: state.typedSubject ?? state.subject })
        delete back.typedSubject
        return back
    }
    function holds(stateKey) { return Object.values(states).some(s => s.key === stateKey) }
    // The Outbox has the composition `stateKey`: its box is empty again, whatever chat shows.
    function sent(stateKey) {
        const key = Object.keys(states).find(k => states[k].key === stateKey)
        if (key === undefined) return
        if (chat && keysOf(chat).includes(key)) {
            if (chat.addresses?.some(w => w.key === key)) pick(chat, key, "sent")
            setAside(chat, states[key])
        }
        put(key, null)
    }
    // Undo and Edit put a sent text back in the box of its chat. False when that is no place for
    // it: another text is there, the chat is gone, or Classic shows.
    function takeBack(state) {
        const key = state.chat ?? ""
        if (!on || key === "" || !fits(state, key) || !flow.account(state.account) || !book?.has(key)) return false
        // A merged chat has one box for all of its keys.
        const same = k => book.resolve(k) === book.resolve(key)
        if (Object.keys(states).some(same) || Object.values(loading).some(same)) return false
        put(key, Object.assign(unsent(state), { key: flow.nextKey++ }))
        edited(key)
        wanted(key)
        return true
    }
    // The box shows all of the composition: only text, a subject and people in To.
    function fits(state, key) {
        return key.startsWith(state.account + "/") && state.kind === "new" && !state.html
            && state.recipients.length > 0 && state.recipients.every(r => r.field === "to")
            && !(state.attachments ?? []).length && !(state.inlineFiles ?? []).length
            && !Object.values(state.pendingInputs ?? {}).some(text => text.trim() !== "")
    }

    // The composition of the draft `id` leaves its box, or null. One that is on its way from the
    // store does not go to the box then.
    function take(id) {
        if (loading[id] !== undefined) {
            loading = without(loading, id)
            return null
        }
        const key = Object.keys(states).find(k => states[k].draftId === id)
        if (key === undefined) return null
        const state = states[key]
        put(key, null)
        return state
    }
    // `state` for the sheet or a window: it is no chat's any more, and its saved draft neither.
    function moveOut(state) {
        take(state.draftId)
        if (!state.chat) return state
        const free = Object.assign({}, state, { chat: "" })
        delete free.typedSubject
        if (flow.revision(free)) flow.submit(free, false)
        return free
    }
    // The draft `id` is on its way from its box to the Outbox: nothing opens or discards it.
    function sending(id) { return Object.values(states).some(s => s.draftId === id && flow.sends.submitting(s.key)) }
    // The chat's text in the full composer, with what the box shows.
    function openFull(chat) {
        const state = textOf(chat)
        if (waits(chat) || (state && flow.sends.submitting(state.key))) return
        flow.show(state ?? start(chat), true)
    }
    function without(map, id) {
        const next = Object.assign({}, map)
        delete next[id]
        return next
    }

    // Saves. The first edit sets the time, as in ComposeFlow's DraftWriter.
    property var dirty: ({})
    function edited(key) {
        dirty[key] = true
        if (!writer.running) writer.start()
    }
    function save() {
        writer.stop()
        for (const key of Object.keys(dirty)) {
            delete dirty[key]
            const state = states[key]
            if (state && !flow.sends.submitting(state.key)) flow.submit(state, false)
        }
    }
    Timer { id: writer; interval: 750; onTriggered: root.save() }
    onChatChanged: {
        save()
        settle.restart()
        if (!chat) return
        last = keysOf(chat)
        // The chat has the mail that went there: its newest address is the last one used again.
        if (picked?.why === "sent" && picked.chat === chat.key && chat.addresses?.[0]?.key === picked.key)
            picked = editing ? Object.assign({}, picked, { why: "focus" }) : null
    }
    onChosenChanged: {
        picked = null
        aside = {}
    }
    // The keys of the last chat on show.
    property var last: []

    // The chat's saved draft, from an earlier run: it goes in the box. Not one that another
    // composer holds, or that a send does.
    readonly property string savedId: {
        if (!chat || textOf(chat)) return ""
        const keys = keysOf(chat)
        return flow.drafts.find(d => keys.includes(d.chat) && !unfit[d.id] && !aside[d.id] && !flow.sends.records.some(r => r.draftId === d.id)
            && !flow.hostWhere(s => s.draftId === d.id))?.id ?? ""
    }
    // Saved drafts that the box cannot show: they stay in Drafts.
    property var unfit: ({})
    onSavedIdChanged: Qt.callLater(load)
    function load() {
        if (savedId === "" || loading[savedId] !== undefined || flow.writes[savedId]) return
        loading = Object.assign({}, loading, { [savedId]: flow.drafts.find(d => d.id === savedId).chat })
        Composer.openDraft(savedId)
    }
    function waits(chat) { return Object.values(loading).some(key => keysOf(chat).includes(key)) }
    // Composer answered for the draft `asked` (`state`: null when it did not open). False when no
    // box waits for it.
    function opened(state, asked) {
        const key = loading[asked]
        if (key === undefined) return false
        loading = without(loading, asked)
        if (state && !states[key] && fits(state, key)) put(key, Object.assign(unsent(state), { key: flow.nextKey++ }))
        else unfit = Object.assign({}, unfit, { [asked]: true })
        return true
    }

    // The account went: the text on show goes to the sheet, which asks for another From. The
    // others go with the account's drafts.
    function accountsChanged() {
        const shown = textIn(last)
        for (const key of Object.keys(states)) {
            const state = states[key]
            if (flow.account(state.account)) continue
            put(key, null)
            if (state === shown) flow.show(state, true)
        }
    }
    // Drafts that left the store ({ id: its last revision }).
    property var gone: ({})
    function draftsChanged(before) {
        for (const state of Object.values(states)) {
            const was = before.find(d => d.id === state.draftId)
            if (was && !flow.savedDraft(state.draftId)) gone[state.draftId] = was.revision
        }
        if (Object.keys(gone).length) settle.restart()
    }
    // After the accounts, the drafts and the chats have all told what changed.
    Timer {
        id: settle
        interval: 500
        onTriggered: {
            for (const key of Object.keys(root.states)) root.settleDraft(key)
            root.gone = {}
            root.settleChat()
        }
    }
    // A draft that the store lost with no word from here (an agent discarded it, or another device
    // sent it) goes from its box too. Words written since then stay, as a new draft that asks before
    // it is sent. When only the server's copy is gone, the store and the box keep the draft
    // (`flow.lost`).
    function settleDraft(key) {
        const state = states[key]
        const was = gone[state?.draftId]
        if (was === undefined || flow.savedDraft(state.draftId) || flow.sends.submitting(state.key)) return
        if (dirty[key] || flow.revision(state) > was) {
            put(key, Object.assign({}, state, { draftId: Composer.newDraftId(), revision: 0, lost: true }))
            return edited(key)
        }
        if (chat && keysOf(chat).includes(key)) setAside(chat, state)
        put(key, null)
        flow.showToast({ message: qsTr("The draft in this chat was sent or deleted elsewhere"), icon: "pencil" })
    }
    // The chat on show is gone (its mail was deleted, or one of its people is now you): its text
    // stays in Drafts.
    function settleChat() {
        if (!on || chat !== null || !book || book.has(chosen)) return
        const state = textIn(Object.keys(states).filter(k => book.resolve(k) === book.resolve(chosen)))
        if (!state || flow.sends.submitting(state.key)) return
        edited(state.chat)
        save()
        put(state.chat, null)
        flow.showToast({ message: qsTr("The chat is gone and its text is in Drafts"), icon: "pencil", action: qsTr("Open") },
                       () => flow.resumeDraft(state.draftId))
    }
}
