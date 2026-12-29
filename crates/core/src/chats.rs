//! Chats: the Threads of an Account grouped by the people on them (docs/adr/0031). Pure data, no
//! store and no Qt: the app reads the Threads, keeps them in a [`Book`] and shows its chats.

use std::borrow::Cow;
use std::collections::{BTreeMap, HashMap, HashSet};

use serde::Serialize;

use crate::contract::model::{
    AccountId, Address, AttachmentInfo, FolderId, MessageId, MessageMeta, ThreadId, ThreadRow,
    Timestamp,
};
use crate::merges::{Moves, is_person};
use crate::names;

/// What the grouping needs of one Thread.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChatThread {
    pub id: ThreadId,
    pub account: AccountId,
    /// The newest Message's date. A draft, a deleted Message and a read receipt do not count.
    pub date: Timestamp,
    /// A Message is unread. A draft, a deleted Message and a read receipt do not count.
    pub unread: bool,
    /// How many of its Messages are read receipts ([`read_receipt`]), which chats leave out.
    pub receipts: u32,
    /// Every Message is automated.
    pub automated: bool,
    /// The snippet and the sender of the same Message.
    pub snippet: String,
    pub last_from: Address,
    /// The first Message that is not a draft: who wrote it, and its To and Cc. Bcc is not here:
    /// a new mail to the chat would show a hidden recipient to the others.
    pub from: Address,
    pub recipients: Vec<Address>,
    /// Its Messages, oldest first, when it has more than one: a header or a provider can put mail
    /// of people who have nothing to do with each other in one Thread ([`Book`] takes it apart).
    pub messages: Vec<ChatMessage>,
}

/// What the grouping needs of one Message of a Thread.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChatMessage {
    pub id: MessageId,
    pub date: Timestamp,
    pub seen: bool,
    pub draft: bool,
    pub automated: bool,
    /// [`read_receipt`].
    pub receipt: bool,
    /// The notice of a mail server that a mail did not arrive: it belongs to that mail.
    pub failure: bool,
    /// In Trash or Spam.
    pub hidden: bool,
    pub snippet: String,
    pub from: Address,
    /// To and Cc.
    pub recipients: Vec<Address>,
}

impl ChatMessage {
    /// `hidden` is the Account's Trash and Spam.
    pub fn of(m: &MessageMeta, hidden: &[FolderId]) -> Self {
        Self {
            id: m.id,
            date: m.date,
            seen: m.flags.seen,
            draft: m.flags.draft,
            automated: m.automated,
            receipt: read_receipt(m),
            failure: m.automated
                && (m.attachments.iter()).any(|a| a.mime_type == "message/delivery-status"),
            hidden: m.folders.iter().any(|f| hidden.contains(f)),
            snippet: m.snippet.clone(),
            from: m.from.clone(),
            recipients: m.to.iter().chain(&m.cc).cloned().collect(),
        }
    }

    /// A mail that was sent or received: not a draft, not a read receipt.
    fn counts(&self) -> bool {
        !self.draft && !self.receipt
    }
}

impl ChatThread {
    /// The Thread, or the part of it, that has these Messages (oldest first). `None` when no chat
    /// holds it. `messages` stays empty.
    pub fn of(id: ThreadId, account: AccountId, messages: &[&ChatMessage]) -> Option<Self> {
        let first = messages.iter().find(|m| m.counts())?;
        let newest = messages.iter().rev().find(|m| m.counts() && !m.hidden)?;
        Some(Self {
            id,
            account,
            date: newest.date,
            unread: messages.iter().any(|m| m.counts() && !m.hidden && !m.seen),
            receipts: messages.iter().filter(|m| m.receipt).count() as u32,
            automated: messages.iter().all(|m| m.automated),
            snippet: newest.snippet.clone(),
            last_from: newest.from.clone(),
            from: first.from.clone(),
            recipients: first.recipients.clone(),
            messages: Vec::new(),
        })
    }
}

/// The Messages (oldest first) that belong together, by index: those that share a person, also
/// through other Messages. `people` gives the people of one, without the Account's owner. A draft
/// and a read receipt join, but never tie two parts together. A Message with nobody else on it
/// stays with the one before it.
fn parts(
    messages: &[ChatMessage],
    people: impl Fn(&ChatMessage) -> HashSet<String>,
) -> Vec<Vec<usize>> {
    let people: Vec<HashSet<String>> = messages.iter().map(people).collect();
    let mut found: Vec<(HashSet<String>, Vec<usize>)> = Vec::new();
    for (i, who) in people.iter().enumerate() {
        if !messages[i].counts() || who.is_empty() {
            continue;
        }
        let (mut one, rest): (Vec<_>, Vec<_>) = found
            .into_iter()
            .partition(|(known, _)| !known.is_disjoint(who));
        found = rest;
        let mut joined = (who.clone(), vec![i]);
        for (known, at) in one.drain(..) {
            joined.0.extend(known);
            joined.1.extend(at);
        }
        found.push(joined);
    }
    // Mail to oneself that starts the Thread is not mail of the people after it.
    let alone = |i: usize| messages[i].counts() && people[i].is_empty();
    if let Some(first) = (0..messages.len()).find(|&i| messages[i].counts())
        && (alone(first) || found.is_empty())
    {
        found.push((HashSet::new(), vec![first]));
    }
    let mut placed: Vec<Option<usize>> = vec![None; messages.len()];
    for (part, (_, at)) in found.iter().enumerate() {
        for &i in at {
            placed[i] = Some(part);
        }
    }
    let mut before = None;
    for i in 0..messages.len() {
        if placed[i].is_none() {
            let theirs = found
                .iter()
                .position(|(known, _)| !known.is_disjoint(&people[i]));
            let next = || placed[i..].iter().flatten().next().copied();
            placed[i] = theirs.or(before).or_else(next);
        }
        before = placed[i].filter(|_| messages[i].counts()).or(before);
    }
    let mut parts = vec![Vec::new(); found.len()];
    for (i, part) in placed.iter().enumerate() {
        if let Some(part) = part {
            parts[*part].push(i);
        }
    }
    parts.sort();
    parts
}

/// An incoming read receipt (RFC 8098): a machine's report whose parts are a
/// `message/disposition-notification` and at most a copy of the mail it is about. Any other part
/// makes it a mail to show, above all the `message/delivery-status` of a delivery failure. A
/// Message without its body has no parts yet, so it shows until the body is there.
pub fn read_receipt(m: &MessageMeta) -> bool {
    const COPY: [&str; 4] = [
        "message/rfc822",
        "message/global",
        "message/global-headers",
        "text/rfc822-headers",
    ];
    let notice = |a: &AttachmentInfo| a.mime_type == "message/disposition-notification";
    m.automated
        && m.attachments.iter().any(notice)
        && (m.attachments.iter()).all(|a| notice(a) || COPY.contains(&a.mime_type.as_str()))
}

/// The first Message of a Thread that is not a draft: what the chat shows for the Thread.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Opener {
    pub thread: ThreadId,
    pub from: Address,
    pub date: Timestamp,
    pub text: String,
    /// Its files, without the images in its text.
    pub files: Vec<AttachmentInfo>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Section {
    People,
    Groups,
    Automated,
}

/// One chat as the list shows it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Chat {
    /// Stable for the same Account, section and people.
    pub key: String,
    /// The Account that a new mail to the chat is from. A merged chat can have mail of more than
    /// one (`keys`).
    pub account: AccountId,
    pub section: Section,
    /// Everyone but the Account itself, by address. Empty for mail to oneself.
    pub people: Vec<Person>,
    /// Who a new mail to the chat goes to: `people` without the addresses of the person's other
    /// Accounts.
    pub to: Vec<Person>,
    /// The Account's address that the newest Thread was sent from, or was sent to: a new mail to
    /// the chat is from it. Empty when no Thread names one (a mail in Bcc, a list).
    pub from: String,
    pub date: Timestamp,
    /// Unread Threads.
    pub unread: u32,
    pub snippet: String,
    /// The newest Message is the person's own.
    pub own: bool,
    /// Who wrote the newest Message, for a group's line.
    pub last: String,
    /// The keys that the chats of a merged chat have on their own, also of one with no mail left,
    /// and the two of a sender that the person marked. Empty for any other chat.
    pub keys: Vec<String>,
    /// The addresses of a merged chat, the one with the newest Thread first, without the person's
    /// own. A new mail goes to one of them. `people` and `to` have the first one only, so nothing
    /// that takes them for the people of a mail writes to two addresses of one person.
    pub addresses: Vec<Way>,
    /// The Threads that the person put here from another chat. They say nothing about who a mail
    /// to this chat goes to: not `people`, `to`, `from` or `addresses`.
    pub moved: Vec<Moved>,
}

/// A Thread that shows in another chat than its own.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Moved {
    pub thread: ThreadId,
    /// The addresses of the people that it is with.
    pub people: Vec<String>,
}

/// One address of a merged chat, with what its own chat has.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Way {
    pub key: String,
    /// A new mail to this address is from this Account.
    pub account: AccountId,
    #[serde(flatten)]
    pub person: Person,
    /// As [`Chat::from`].
    pub from: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Person {
    /// Empty when only the address says who this is: there is no name, it reads as an address, or
    /// another person of the chat has the same one.
    pub name: String,
    pub email: String,
}

/// An address as the grouping compares it.
pub(crate) fn plain(email: &str) -> Cow<'_, str> {
    let email = email.trim();
    // Most are lower case as they are: a book compares some 100,000 of them.
    if email
        .bytes()
        .any(|b| b.is_ascii_uppercase() || !b.is_ascii())
    {
        Cow::Owned(email.to_lowercase())
    } else {
        Cow::Borrowed(email)
    }
}

/// The name as a chat shows it, if it names a person and not an address.
fn shown(name: &str) -> Option<String> {
    let name = names::clean(name);
    (!name.is_empty() && !names::reads_as_address(&name)).then_some(name)
}

/// The people of one chat, where a name that two of them have, or that looks the same, names nobody.
fn apart(people: impl Iterator<Item = Person>) -> Vec<Person> {
    let mut people: Vec<Person> = people.collect();
    let mut seen: HashMap<String, u32> = HashMap::new();
    for p in &people {
        *seen.entry(names::look(&p.name)).or_default() += 1;
    }
    for p in &mut people {
        if seen[&names::look(&p.name)] > 1 {
            p.name.clear();
        }
    }
    people
}

/// The Threads of every Account by chat.
#[derive(Debug, Default)]
pub struct Book {
    /// The Accounts' own addresses and aliases, as [`plain`] gives them.
    own: HashMap<AccountId, HashSet<String>>,
    threads: HashMap<ThreadId, Entry>,
    /// The key of the merged chat by the key that each of its chats has on its own.
    merged: HashMap<String, String>,
    /// Those keys by the key of the merged chat.
    parts: HashMap<String, Vec<String>>,
    /// The Threads that show in another chat.
    moves: Moves,
}

/// A Thread by chat.
#[derive(Debug)]
struct Entry {
    account: AccountId,
    /// Its Messages when it has mail of people who have nothing to do with each other, else empty.
    messages: Vec<ChatMessage>,
    /// Such a Thread has a part for each of them, no two in the same chat; any other has one.
    parts: Vec<Kept>,
}

/// A Thread or a part of it, with the key of its chat, which asks for every address on it.
#[derive(Debug)]
struct Kept {
    thread: ChatThread,
    key: String,
    /// The person put it in this chat: it is with other people.
    moved: bool,
}

/// The people in the key of a chat, as it has them.
pub fn people_in(key: &str) -> &str {
    key.splitn(3, '/').nth(2).unwrap_or_default()
}

/// The Account in the key of a chat.
fn account_in(key: &str) -> Option<AccountId> {
    key.split('/').next()?.parse().ok().map(AccountId)
}

impl Book {
    /// The Accounts with their own addresses. Threads of another Account leave the book.
    pub fn set_accounts(&mut self, accounts: impl IntoIterator<Item = (AccountId, Vec<String>)>) {
        let own = accounts
            .into_iter()
            .map(|(id, own)| (id, own.iter().map(|a| plain(a).into_owned()).collect()))
            .collect();
        if self.own == own {
            return;
        }
        self.own = own;
        self.group_again();
    }

    /// The keys that share a chat (`Merges::groups`). Such a chat has the first key of its group, so
    /// any of them finds the chat before a merge, during it and after it.
    pub fn set_merges(&mut self, groups: impl IntoIterator<Item = Vec<String>>) {
        let mut merged = HashMap::new();
        let mut parts = HashMap::new();
        for keys in groups {
            merged.extend(keys.iter().map(|k| (k.clone(), keys[0].clone())));
            parts.insert(keys[0].clone(), keys);
        }
        if self.merged != merged {
            self.merged = merged;
            self.parts = parts;
            self.group_again();
        }
    }

    /// The Threads that the person put in another chat (`Merges::moves`).
    pub fn set_moves(&mut self, moves: Moves) {
        if self.moves != moves {
            self.moves = moves;
            self.group_again();
        }
    }

    fn group_again(&mut self) {
        let threads = std::mem::take(&mut self.threads);
        self.insert(threads.into_iter().filter_map(|(id, mut entry)| {
            if entry.messages.is_empty() {
                return Some(entry.parts.pop()?.thread);
            }
            let all: Vec<&ChatMessage> = entry.messages.iter().collect();
            let mut thread = ChatThread::of(id, entry.account, &all)?;
            thread.messages = entry.messages;
            Some(thread)
        }));
    }

    /// The key of the chat that has the mail of the chat `key`: another one when it is merged.
    pub fn resolve<'a>(&'a self, key: &'a str) -> &'a str {
        self.merged.get(key).map_or(key, String::as_str)
    }

    /// The keys that the chats in the chat `key` have on their own: its own one when it is not merged.
    pub fn keys_of<'a>(&'a self, key: &'a str) -> Vec<&'a str> {
        let parts = self.parts.get(self.resolve(key));
        parts.map_or_else(
            || vec![key],
            |keys| keys.iter().map(String::as_str).collect(),
        )
    }

    /// The Account's Threads, read again. An Account the book does not know changes nothing.
    pub fn replace(&mut self, account: AccountId, threads: Vec<ChatThread>) {
        self.threads.retain(|_, e| e.account != account);
        self.insert(threads);
    }

    /// The Threads `ids`, read again. One that is not in `threads` is in no chat any more.
    pub fn update(&mut self, ids: &[ThreadId], threads: Vec<ChatThread>) {
        for id in ids {
            self.threads.remove(id);
        }
        self.insert(threads);
    }

    fn insert(&mut self, threads: impl IntoIterator<Item = ChatThread>) {
        for mut thread in threads {
            let account = thread.account;
            if !self.own.contains_key(&account) {
                continue;
            }
            let mut messages = std::mem::take(&mut thread.messages);
            // A merge only ties more together: what is one part without it needs no second look.
            if parts(&messages, |m| self.others(account, m, false)).len() < 2 {
                messages = Vec::new();
            }
            let parts = if messages.is_empty() {
                vec![thread]
            } else {
                parts(&messages, |m| self.others(account, m, true))
                    .iter()
                    .filter_map(|at| {
                        let part: Vec<_> = at.iter().map(|&i| &messages[i]).collect();
                        ChatThread::of(thread.id, account, &part)
                    })
                    .collect()
            };
            let id = parts.first().map(|t| t.id);
            let keys = self.keys_for(&parts);
            let parts = parts.into_iter().zip(keys);
            let parts = parts.map(|(thread, (key, moved))| Kept { thread, key, moved });
            let entry = Entry {
                account,
                messages,
                parts: parts.collect(),
            };
            if let Some(id) = id {
                self.threads.insert(id, entry);
            }
        }
    }

    /// The key that the chat of the Thread, or of the part, has on its own.
    fn own_key(&self, thread: &ChatThread) -> String {
        let (section, people) = self.place(thread);
        key(thread.account, section, people.keys().map(AsRef::as_ref))
    }

    /// The keys of the chats that these parts of one Thread are in, and whether the person put them
    /// there. No two parts share a chat: a move that would do that waits.
    fn keys_for(&self, parts: &[ChatThread]) -> Vec<(String, bool)> {
        let own: Vec<String> = parts.iter().map(|t| self.own_key(t)).collect();
        let mut keys: Vec<(String, bool)> = (own.iter())
            .map(|k| (self.resolve(k).to_owned(), false))
            .collect();
        if self.moves.is_empty() {
            return keys;
        }
        for (i, t) in parts.iter().enumerate() {
            let of = (t.account, t.id, people_in(&own[i]).to_owned());
            if let Some(to) = self.moves.get(&of).map(|to| self.resolve(to))
                && !keys.iter().any(|(key, _)| key == to)
            {
                keys[i] = (to.to_owned(), true);
            }
        }
        keys
    }

    /// The key that the chat of a Thread has on its own, for a Thread that the chat `key` holds.
    pub fn home(&self, key: &str, thread: ThreadId) -> Option<String> {
        Some(self.own_key(&self.kept_in(key, thread)?.thread))
    }

    /// The people of a Message who can tie it to another one: nobody of the person's own Accounts.
    /// With `merged`, the addresses of one person are the same.
    fn others(&self, account: AccountId, m: &ChatMessage, merged: bool) -> HashSet<String> {
        if m.failure {
            return HashSet::new();
        }
        std::iter::once(&m.from)
            .chain(&m.recipients)
            .map(|a| plain(&a.email))
            .filter(|email| !email.is_empty() && !self.is_mine(email))
            .map(|email| {
                if merged && !self.merged.is_empty() {
                    let alone = key(account, Section::People, std::iter::once(email.as_ref()));
                    if let Some(one) = self.merged.get(&alone) {
                        return one.clone();
                    }
                }
                email.into_owned()
            })
            .collect()
    }

    /// The chats that a Thread with these Messages (oldest first) is in, with the Messages that
    /// each of them has. Empty when it is whole, in one chat. It goes by the Messages alone, so it
    /// also knows a mail that no read of the book has yet.
    pub fn split(
        &self,
        account: AccountId,
        thread: ThreadId,
        messages: &[ChatMessage],
    ) -> Vec<(String, Vec<MessageId>)> {
        let found = parts(messages, |m| self.others(account, m, true));
        if !self.own.contains_key(&account) || found.len() < 2 {
            return Vec::new();
        }
        let part = |at: Vec<usize>| {
            // Where a mail is does not say whose it is.
            let of: Vec<ChatMessage> = (at.iter())
                .map(|&i| ChatMessage {
                    hidden: false,
                    ..messages[i].clone()
                })
                .collect();
            let thread = ChatThread::of(thread, account, &of.iter().collect::<Vec<_>>())?;
            Some((thread, of.iter().map(|m| m.id).collect()))
        };
        let (parts, ids): (Vec<ChatThread>, Vec<_>) = found.into_iter().filter_map(part).unzip();
        let keys = self.keys_for(&parts).into_iter().map(|(key, _)| key);
        keys.zip(ids).collect()
    }

    /// The Thread has mail of people who have nothing to do with each other.
    pub fn is_split(&self, thread: ThreadId) -> bool {
        self.threads
            .get(&thread)
            .is_some_and(|e| e.parts.len() > 1 || !e.messages.is_empty())
    }

    fn kept(&self) -> impl Iterator<Item = &Kept> {
        self.threads.values().flat_map(|e| &e.parts)
    }

    /// What the chat `key` has of the Thread.
    fn part(&self, key: &str, thread: ThreadId) -> Option<&ChatThread> {
        self.kept_in(key, thread).map(|k| &k.thread)
    }

    fn kept_in(&self, key: &str, thread: ThreadId) -> Option<&Kept> {
        let key = self.resolve(key);
        let parts = &self.threads.get(&thread)?.parts;
        parts.iter().find(|k| k.key == key)
    }

    /// The chat `key` has mail of the Thread.
    pub fn holds(&self, key: &str, thread: ThreadId) -> bool {
        self.part(key, thread).is_some()
    }

    fn is_own(&self, account: AccountId, email: &str) -> bool {
        self.own
            .get(&account)
            .is_some_and(|own| own.contains(plain(email).as_ref()))
    }

    /// The address of one of the person's Accounts, whichever.
    fn is_mine(&self, email: &str) -> bool {
        let email = plain(email);
        self.own.values().any(|own| own.contains(email.as_ref()))
    }

    /// The people of the Thread's chat by address, and its section.
    fn place<'a>(&self, t: &'a ChatThread) -> (Section, BTreeMap<Cow<'a, str>, &'a Address>) {
        // Machine mail belongs to its sender, whoever else got it.
        let sender_only = t.automated && !self.is_own(t.account, &t.from.email);
        let others: &[Address] = if sender_only { &[] } else { &t.recipients };
        let mut people = BTreeMap::new();
        for a in std::iter::once(&t.from).chain(others) {
            let email = plain(&a.email);
            if !email.is_empty() && !self.is_own(t.account, &email) {
                people.entry(email).or_insert(a);
            }
        }
        let section = match people.len() {
            _ if t.automated => Section::Automated,
            0 | 1 => Section::People,
            _ => Section::Groups,
        };
        (section, people)
    }

    /// Every chat, newest first.
    pub fn chats(&self) -> Vec<Chat> {
        let mut chats: HashMap<&str, Chat> = HashMap::new();
        // The newest name each address gave itself, else the newest name others gave it.
        let mut names: HashMap<(AccountId, Cow<str>), (bool, Timestamp, &str)> = HashMap::new();
        for Kept { thread: t, .. } in self.kept() {
            // Often the same person: one look is enough.
            let first = (t.from != t.last_from).then_some((&t.from, true));
            let written = std::iter::once((&t.last_from, true)).chain(first);
            let given = t.recipients.iter().map(|a| (a, false));
            for (a, own_words) in written.chain(given) {
                let name = a.name.as_deref().map_or("", str::trim);
                if name.is_empty() {
                    continue;
                }
                let rank = (own_words, t.date, name);
                names
                    .entry((t.account, plain(&a.email)))
                    .and_modify(|best| *best = rank.max(*best))
                    .or_insert(rank);
            }
        }
        let person = |account: AccountId, email: &Cow<str>, a: &Address| Person {
            name: names
                .get(&(account, Cow::Borrowed(email.as_ref())))
                .and_then(|(_, _, name)| shown(name))
                .unwrap_or_default(),
            email: a.email.trim().to_owned(),
        };
        // The Account's address that the Thread names.
        let own_address = |t: &ChatThread| {
            let mut addresses = std::iter::once(&t.from).chain(&t.recipients);
            let own = addresses.find(|a| self.is_own(t.account, &a.email));
            own.map_or_else(String::new, |a| a.email.trim().to_owned())
        };
        // Newest first, the id breaks a tie: a chat's first Thread here gives its line.
        // A chat whose people no Thread of its own said yet.
        let mut unknown: HashSet<&str> = HashSet::new();
        for Kept {
            thread: t,
            key,
            moved,
        } in newest_first(self.kept())
        {
            let who = || {
                let (section, people) = self.place(t);
                // The person can say what a sender is: then the key has it, not the mail.
                let section = match section {
                    Section::Automated if is_person(key) => Section::People,
                    Section::People if !is_person(key) => Section::Automated,
                    section => section,
                };
                let people = apart(people.iter().map(|(email, a)| person(t.account, email, a)));
                (section, people)
            };
            let chat = chats.entry(key).or_insert_with(|| {
                unknown.insert(key);
                Chat {
                    key: key.clone(),
                    account: t.account,
                    section: Section::People,
                    people: Vec::new(),
                    to: Vec::new(),
                    from: String::new(),
                    date: t.date,
                    unread: 0,
                    snippet: t.snippet.clone(),
                    own: self.is_own(t.account, &t.last_from.email),
                    last: (t.last_from.name.as_deref().and_then(shown))
                        .unwrap_or_else(|| t.last_from.email.trim().to_owned()),
                    keys: self.parts.get(key).cloned().unwrap_or_default(),
                    addresses: Vec::new(),
                    moved: Vec::new(),
                }
            });
            chat.unread += u32::from(t.unread);
            if *moved {
                // A mail to this chat never goes to the people of a Thread from another one.
                let people = self.place(t).1;
                chat.moved.push(Moved {
                    thread: t.id,
                    people: people.values().map(|a| a.email.trim().to_owned()).collect(),
                });
                continue;
            }
            if unknown.remove(key.as_str()) {
                (chat.section, chat.people) = who();
                chat.account = t.account;
            }
            if chat.from.is_empty() {
                chat.from = own_address(t);
            }
            if chat.keys.iter().filter(|k| is_person(k)).count() < 2 {
                continue;
            }
            let (_, people) = self.place(t);
            for (email, a) in people.iter().filter(|(email, _)| !self.is_mine(email)) {
                let own = self::key(t.account, Section::People, std::iter::once(email.as_ref()));
                let at = chat.addresses.iter().position(|w| w.key == own);
                let at = at.unwrap_or_else(|| {
                    chat.addresses.push(Way {
                        key: own,
                        account: t.account,
                        person: person(t.account, email, a),
                        from: String::new(),
                    });
                    chat.addresses.len() - 1
                });
                let way = &mut chat.addresses[at];
                if way.from.is_empty() {
                    way.from = own_address(t);
                }
            }
        }
        for chat in chats.values_mut() {
            if unknown.contains(chat.key.as_str()) {
                // All of its own mail is gone: its key says who it is with.
                let emails: Vec<&str> = people_in(&chat.key).split(',').collect();
                chat.section = match emails.len() {
                    _ if !is_person(&chat.key) => Section::Automated,
                    1 => Section::People,
                    _ => Section::Groups,
                };
                chat.account = account_in(&chat.key).unwrap_or(chat.account);
                chat.people = apart(emails.into_iter().map(|email| {
                    let a = Address {
                        name: None,
                        email: email.to_owned(),
                    };
                    person(chat.account, &plain(email), &a)
                }));
            }
            chat.to = chat.people.clone();
            chat.to.retain(|p| !self.is_mine(&p.email));
            if let Some(first) = chat.addresses.first() {
                chat.to = vec![first.person.clone()];
                (chat.account, chat.from) = (first.account, first.from.clone());
            }
        }
        let mut chats: Vec<Chat> = chats.into_values().collect();
        chats.sort_by(|a, b| b.date.cmp(&a.date).then_with(|| a.key.cmp(&b.key)));
        chats
    }

    /// The Threads of the chat `key`, newest first.
    pub fn threads(&self, key: &str) -> Vec<ThreadId> {
        let key = self.resolve(key);
        let found = self.kept().filter(|k| k.key == key);
        newest_first(found).iter().map(|k| k.thread.id).collect()
    }

    /// Takes the read receipts out of the rows of the chat `key`: their date and their number. A row is
    /// unread only when the chat counts it as unread. The rows are newest first again.
    pub fn leave_out_receipts(&self, key: &str, rows: &mut [ThreadRow]) {
        for row in rows.iter_mut() {
            let Some(t) = self.part(key, row.id) else {
                continue;
            };
            row.unread = row.unread && t.unread;
            if t.receipts > 0 {
                row.date = t.date;
                row.count = row.count.saturating_sub(t.receipts);
            }
        }
        rows.sort_by_key(|r| std::cmp::Reverse((r.date, r.id)));
    }

    /// The unread Threads of the chat `key`, newest first.
    pub fn unread(&self, key: &str) -> Vec<ThreadId> {
        let mut found = self.threads(key);
        found.retain(|id| self.part(key, *id).is_some_and(|t| t.unread));
        found
    }

    /// The chat that holds the Thread: of more than one, the one with its newest Message.
    pub fn chat_of(&self, thread: ThreadId) -> Option<&str> {
        let parts = &self.threads.get(&thread)?.parts;
        (parts.iter().max_by_key(|k| k.thread.date)).map(|k| k.key.as_str())
    }
}

fn newest_first<'a>(threads: impl Iterator<Item = &'a Kept>) -> Vec<&'a Kept> {
    let mut threads: Vec<&Kept> = threads.collect();
    threads.sort_by_key(|k| std::cmp::Reverse((k.thread.date, k.thread.id)));
    threads
}

/// `1/p/lina@example.com`: the Account, the kind (machine mail or people) and the addresses. An
/// address cannot hold an unquoted comma, and a quoted one only makes a key of its own.
pub(crate) fn key<'a>(
    account: AccountId,
    section: Section,
    people: impl Iterator<Item = &'a str>,
) -> String {
    let kind = if section == Section::Automated {
        "a"
    } else {
        "p"
    };
    let people: Vec<&str> = people.collect();
    format!("{}/{kind}/{}", account.0, people.join(","))
}

#[cfg(test)]
mod tests {
    use super::*;

    const ME: AccountId = AccountId(1);
    const WORK: AccountId = AccountId(2);

    fn a(name: &str, email: &str) -> Address {
        Address {
            name: (!name.is_empty()).then(|| name.into()),
            email: email.into(),
        }
    }

    fn thread(id: i64, from: Address, to: &[Address]) -> ChatThread {
        ChatThread {
            id: ThreadId(id),
            account: ME,
            date: id,
            unread: false,
            receipts: 0,
            automated: false,
            snippet: format!("line {id}"),
            last_from: from.clone(),
            from,
            recipients: to.to_vec(),
            messages: Vec::new(),
        }
    }

    fn book(threads: Vec<ChatThread>) -> Book {
        let mut book = Book::default();
        book.set_accounts([
            (
                ME,
                vec!["me@example.com".into(), "Alias@example.com".into()],
            ),
            (WORK, vec!["me@work.example".into()]),
        ]);
        for account in [ME, WORK] {
            let of = |t: &&ChatThread| t.account == account;
            book.replace(account, threads.iter().filter(of).cloned().collect());
        }
        book
    }

    fn me() -> Address {
        a("Me", "ME@example.com")
    }
    fn lina() -> Address {
        a("Lina", "lina@example.com")
    }
    fn omar() -> Address {
        a("Omar", "omar@example.org")
    }

    fn keys(book: &Book) -> Vec<String> {
        book.chats().into_iter().map(|c| c.key).collect()
    }

    #[test]
    fn mail_from_and_to_one_person_is_one_chat() {
        let b = book(vec![
            thread(1, lina(), &[me()]),
            thread(2, me(), &[a("", "LINA@example.com")]),
            thread(3, a("Me", "alias@example.com"), &[lina()]),
        ]);
        let chats = b.chats();
        assert_eq!(chats.len(), 1);
        assert_eq!(chats[0].section, Section::People);
        assert_eq!(chats[0].people[0].name, "Lina");
        assert!(chats[0].own, "the newest mail is my own, from my alias");
        assert_eq!(
            b.threads(&chats[0].key),
            [ThreadId(3), ThreadId(2), ThreadId(1)]
        );
    }

    #[test]
    fn a_group_is_its_own_chat_in_any_order_of_its_people() {
        let b = book(vec![
            thread(1, lina(), &[me(), omar()]),
            thread(2, omar(), &[lina(), me()]),
            thread(3, me(), &[omar(), lina(), lina()]),
            thread(4, lina(), &[me()]),
        ]);
        assert_eq!(
            keys(&b),
            [
                "1/p/lina@example.com",
                "1/p/lina@example.com,omar@example.org"
            ]
        );
        assert_eq!(b.chats()[1].section, Section::Groups);
    }

    /// The addresses a new mail to each chat goes to, and the address it is from.
    fn mail(book: &Book) -> Vec<(Vec<String>, String)> {
        let to = |c: &Chat| c.to.iter().map(|p| p.email.clone()).collect();
        book.chats().into_iter().map(|c| (to(&c), c.from)).collect()
    }

    #[test]
    fn a_new_mail_goes_to_the_people_of_the_chat_from_the_address_they_wrote_to() {
        let alias = || a("", "alias@example.com");
        let b = book(vec![
            thread(1, lina(), &[me()]),
            thread(2, lina(), &[omar(), alias()]),
            thread(3, alias(), &[omar()]),
            // A list: no own address is in its mail.
            thread(4, a("", "team@lists.example.org"), &[]),
        ]);
        let one = |to: &[&str], from: &str| {
            let to = to.iter().map(|e| (*e).to_owned()).collect::<Vec<_>>();
            (to, from.to_owned())
        };
        assert_eq!(
            mail(&b),
            [
                one(&["team@lists.example.org"], ""),
                one(&["omar@example.org"], "alias@example.com"),
                one(
                    &["lina@example.com", "omar@example.org"],
                    "alias@example.com"
                ),
                one(&["lina@example.com"], "ME@example.com"),
            ]
        );
    }

    #[test]
    fn the_newest_thread_with_an_own_address_says_who_a_new_mail_is_from() {
        let alias = a("", "alias@example.com");
        let b = book(vec![
            thread(1, lina(), &[me()]),
            thread(2, lina(), &[alias]),
            // In Bcc: the thread names no address of the Account.
            thread(3, lina(), &[]),
        ]);
        assert_eq!(b.chats()[0].from, "alias@example.com");
    }

    #[test]
    fn a_new_mail_never_goes_to_an_own_address_of_any_account() {
        let work = || a("Me at work", "Me@Work.example");
        let b = book(vec![
            thread(1, me(), &[work()]),
            thread(2, lina(), &[me(), work()]),
            thread(3, me(), &[me()]),
        ]);
        let chats = b.chats();
        assert!(
            chats[0].people.is_empty() && chats[0].to.is_empty(),
            "me only"
        );
        assert_eq!(
            chats[1].people.len(),
            2,
            "the chat still shows who is on it"
        );
        assert_eq!(chats[1].to.len(), 1);
        assert_eq!(chats[1].to[0].email, "lina@example.com");
        assert_eq!(chats[2].people.len(), 1);
        assert!(chats[2].to.is_empty(), "my other account only");
    }

    #[test]
    fn the_same_person_in_two_accounts_gets_mail_from_the_account_of_the_chat() {
        let at_work = ChatThread {
            account: WORK,
            ..thread(2, lina(), &[a("", "me@work.example")])
        };
        let b = book(vec![thread(1, lina(), &[me()]), at_work]);
        let chats = b.chats();
        assert_eq!((chats[0].account, chats[1].account), (WORK, ME));
        assert_eq!(chats[0].from, "me@work.example");
        assert_eq!(chats[1].from, "ME@example.com");
        assert_eq!(chats[0].to, chats[1].to);
    }

    #[test]
    fn a_chat_names_its_unread_threads() {
        let unread = |id, from: Address| ChatThread {
            unread: true,
            ..thread(id, from, &[me()])
        };
        let b = book(vec![
            unread(1, lina()),
            thread(2, lina(), &[me()]),
            unread(3, lina()),
            unread(4, omar()),
        ]);
        assert_eq!(b.unread("1/p/lina@example.com"), [ThreadId(3), ThreadId(1)]);
        assert!(b.unread("1/p/nobody@example.com").is_empty());
    }

    #[test]
    fn the_same_person_in_two_accounts_is_two_chats() {
        let work = ChatThread {
            account: WORK,
            ..thread(2, lina(), &[a("", "me@work.example")])
        };
        let b = book(vec![thread(1, lina(), &[me()]), work]);
        assert_eq!(keys(&b), ["2/p/lina@example.com", "1/p/lina@example.com"]);
    }

    #[test]
    fn mail_to_oneself_or_to_nobody_is_a_chat_with_no_people() {
        let b = book(vec![thread(1, me(), &[me()]), thread(2, me(), &[])]);
        let chats = b.chats();
        assert_eq!(chats.len(), 1);
        assert!(chats[0].people.is_empty());
        assert_eq!(chats[0].section, Section::People);
    }

    #[test]
    fn a_reply_by_someone_else_does_not_move_a_thread() {
        let mut t = thread(1, lina(), &[me()]);
        let before = book(vec![t.clone()]);
        t.last_from = omar();
        t.date = 9;
        assert_eq!(
            book(vec![t]).chat_of(ThreadId(1)),
            before.chat_of(ThreadId(1))
        );
    }

    #[test]
    fn machine_mail_goes_to_its_sender_apart_from_people() {
        let robot = |id, to: &[Address]| ChatThread {
            automated: true,
            ..thread(id, a("Shop", "lina@example.com"), to)
        };
        let b = book(vec![
            robot(1, &[me()]),
            robot(2, &[me(), omar()]),
            thread(3, lina(), &[me()]),
        ]);
        assert_eq!(keys(&b), ["1/p/lina@example.com", "1/a/lina@example.com"]);
        assert_eq!(b.chats()[1].section, Section::Automated);
        assert_eq!(b.threads("1/a/lina@example.com").len(), 2);
    }

    #[test]
    fn the_name_is_the_newest_one_the_person_uses() {
        let b = book(vec![
            thread(1, a("Lina H", "lina@example.com"), &[me()]),
            thread(2, a("Lina Haddad", "lina@example.com"), &[me()]),
            thread(3, me(), &[a("boss", "lina@example.com")]),
        ]);
        assert_eq!(b.chats()[0].people[0].name, "Lina Haddad");
    }

    #[test]
    fn a_name_never_hides_who_a_mail_goes_to() {
        let named = |names: &[(&str, &str)]| -> Vec<(String, String)> {
            let people: Vec<Address> = names.iter().map(|(name, email)| a(name, email)).collect();
            let b = book(vec![thread(1, me(), &people)]);
            let chat = b.chats().remove(0);
            assert_eq!(chat.people, chat.to);
            chat.to.into_iter().map(|p| (p.name, p.email)).collect()
        };
        let is = |name: &str, email: &str| (name.to_owned(), email.to_owned());
        let mallory = "mallory@evil.example.net";
        assert_eq!(
            named(&[("\u{202E}Li\u{200B}na\r\nKarim\u{A0}\u{A0}", mallory)]),
            [is("Lina Karim", mallory)]
        );
        // A name that reads as another address: the address alone.
        for name in [
            "Lina <lina@example.com>\u{A0}\u{A0}",
            "lina＠example.com",
            "\u{2800}",
        ] {
            assert_eq!(named(&[(name, mallory)]), [is("", mallory)]);
        }
        // Two people with one name, however it is written.
        assert_eq!(
            named(&[
                ("Lina  Haddad", "lina@example.com"),
                ("lina haddad\u{200E}", mallory),
                ("Omar", "omar@example.org"),
            ]),
            [
                is("", "lina@example.com"),
                is("", mallory),
                is("Omar", "omar@example.org"),
            ]
        );
        // Or two names that look the same.
        for twin in [
            "Lina, Haddad",
            "Lina\u{200D} Haddad",
            "Lina Haddad\u{FE0F}",
            "Lina Haddad\u{E0100}",
        ] {
            assert_eq!(
                named(&[("Lina Haddad", "lina@example.com"), (twin, mallory)]),
                [is("", "lina@example.com"), is("", mallory)],
                "{twin:?}"
            );
        }
    }

    #[test]
    fn the_line_of_a_group_names_its_writer_without_a_disguise() {
        let last = |from: Address| {
            book(vec![thread(1, from, &[me(), omar()])])
                .chats()
                .remove(0)
                .last
        };
        assert_eq!(last(a("Li\u{202E}na\nX", "lina@example.com")), "Lina X");
        assert_eq!(
            last(a("Omar <omar@example.org>", "lina@example.com")),
            "lina@example.com"
        );
    }

    #[test]
    fn a_new_mail_is_from_an_address_of_the_account_of_the_chat() {
        // My other account is on the mail too, and stands first.
        let b = book(vec![thread(1, lina(), &[a("", "me@work.example"), me()])]);
        let chat = &b.chats()[0];
        assert_eq!((chat.account, chat.from.as_str()), (ME, "ME@example.com"));
        // Only the other one is: the thread names no address of this account.
        let b = book(vec![thread(1, lina(), &[a("", "me@work.example")])]);
        assert_eq!(b.chats()[0].from, "");
    }

    #[test]
    fn a_person_in_two_accounts_gets_mail_from_the_account_of_the_address() {
        let work = |id, from: Address, to: Address| ChatThread {
            account: WORK,
            ..thread(id, from, &[to])
        };
        let at_work = || a("", "me@work.example");
        let mail = vec![
            thread(1, lina(), &[me()]),
            work(2, lina(), at_work()),
            thread(3, me(), &[omar()]),
        ];
        let mut b = book(mail);
        let (one, two) = ("1/p/lina@example.com", "2/p/lina@example.com");
        let before = b.chats();
        b.set_merges([group(&[one, two])]);
        assert_eq!(keys(&b), ["1/p/omar@example.org", one]);
        assert_eq!(b.threads(two), [ThreadId(2), ThreadId(1)]);
        let from = |c: &Chat| (c.account, c.from.clone(), c.to.len());
        let chat = b.chats().remove(1);
        assert_eq!(from(&chat), (WORK, "me@work.example".to_owned(), 1));
        let ways: Vec<_> = (chat.addresses.iter())
            .map(|w| {
                (
                    w.key.as_str(),
                    w.account,
                    w.person.email.as_str(),
                    w.from.as_str(),
                )
            })
            .collect();
        assert_eq!(
            ways,
            [
                (two, WORK, "lina@example.com", "me@work.example"),
                (one, ME, "lina@example.com", "ME@example.com"),
            ]
        );
        // The newest mail names no address of its account: no address of the other one is used.
        let newer = vec![
            thread(4, lina(), &[me()]),
            ChatThread {
                account: WORK,
                ..thread(5, lina(), &[])
            },
        ];
        b.update(&[ThreadId(4), ThreadId(5)], newer);
        assert_eq!(from(&b.chats()[0]), (WORK, "me@work.example".to_owned(), 1));
        b.set_merges(Vec::new());
        b.update(&[ThreadId(4), ThreadId(5)], Vec::new());
        assert_eq!(b.chats(), before);
    }

    /// The thread shows in the chat `to` of its account.
    fn moves(list: &[(i64, &str, &str)]) -> Moves {
        let one = |(id, from, to): &(i64, &str, &str)| {
            ((ME, ThreadId(*id), (*from).to_owned()), (*to).to_owned())
        };
        list.iter().map(one).collect()
    }

    #[test]
    fn a_moved_thread_brings_nobody_to_the_chat_it_shows_in() {
        let customer = || a("Customer", "customer@example.org");
        let mail = || {
            vec![
                thread(1, lina(), &[me()]),
                ChatThread {
                    unread: true,
                    ..thread(9, customer(), &[a("", "alias@example.com"), omar()])
                },
                thread(3, customer(), &[me()]),
            ]
        };
        let group = "1/p/customer@example.org,omar@example.org";
        let people = "customer@example.org,omar@example.org";
        let mut b = book(mail());
        let before = b.chats();
        b.set_moves(moves(&[(9, people, LINA)]));
        assert_eq!(keys(&b), [LINA, "1/p/customer@example.org"]);
        assert_eq!(b.threads(LINA), [ThreadId(9), ThreadId(1)]);
        assert_eq!(b.chat_of(ThreadId(9)), Some(LINA));
        let who = |c: &Chat| {
            let emails = |p: &[Person]| p.iter().map(|p| p.email.clone()).collect::<Vec<_>>();
            (emails(&c.people), emails(&c.to), c.from.clone())
        };
        let alone = vec!["lina@example.com".to_owned()];
        let chat = b.chats().remove(0);
        // Also not the address that the moved mail came to.
        assert_eq!(
            who(&chat),
            (alone.clone(), alone.clone(), "ME@example.com".to_owned())
        );
        assert_eq!((chat.section, chat.unread), (Section::People, 1));
        assert_eq!(
            chat.moved,
            [Moved {
                thread: ThreadId(9),
                people: vec!["customer@example.org".into(), "omar@example.org".into()]
            }]
        );
        assert_eq!(
            b.home(LINA, ThreadId(9)),
            Some(group.to_owned()),
            "it knows its own chat"
        );
        // In a merged chat it is no address to write to.
        b.set_merges([vec![LINA.to_owned(), "1/p/lina@home.example".to_owned()]]);
        let chat = b.chats().remove(0);
        assert_eq!((chat.addresses.len(), chat.moved.len()), (1, 1));
        assert_eq!(who(&chat).1, alone);
        b.set_merges(Vec::new());
        // Its own mail is gone: the key says who the chat is with, never the moved mail.
        b.update(&[ThreadId(1)], Vec::new());
        let chat = b.chats().remove(0);
        assert_eq!(who(&chat), (alone.clone(), alone, String::new()));
        // Another thread with the same id, or people who are not those of the move.
        b.set_moves(moves(&[(9, "lina@example.com", LINA), (3, people, LINA)]));
        assert_eq!(keys(&b), [group, "1/p/customer@example.org"]);
        let mut b = book(mail());
        b.set_moves(moves(&[(9, people, LINA)]));
        b.set_moves(Moves::default());
        assert_eq!(b.chats(), before, "and back");
    }

    #[test]
    fn a_part_of_a_thread_moves_alone_and_never_to_the_other_part() {
        let t = joined(1, &[(lina(), &[me()]), (omar(), &[me()])]);
        let sara = "1/p/sara@example.com";
        let mut b = book(vec![t.clone()]);
        b.set_moves(moves(&[(1, "omar@example.org", sara)]));
        assert_eq!(chat_keys(&b), [LINA, sara]);
        let keys: Vec<_> = (b.split(ME, t.id, &t.messages).into_iter())
            .map(|(key, ids)| (key, ids.len()))
            .collect();
        assert_eq!(keys, [(LINA.to_owned(), 1), (sara.to_owned(), 1)]);
        b.set_moves(moves(&[(1, "omar@example.org", LINA)]));
        assert_eq!(chat_keys(&b), [LINA, OMAR]);
        b.set_moves(moves(&[
            (1, "omar@example.org", sara),
            (1, "lina@example.com", sara),
        ]));
        assert_eq!(b.threads(sara).len(), 1, "one of them");
        assert_eq!(b.split(ME, t.id, &t.messages).len(), 2);
    }

    fn group(keys: &[&str]) -> Vec<String> {
        keys.iter().map(|k| (*k).to_owned()).collect()
    }

    #[test]
    fn a_marked_sender_has_one_chat_of_that_kind_and_no_more_people() {
        let shop = || a("Shop", "Shop@example.com");
        let machine = |id, to: &[Address]| ChatThread {
            automated: true,
            ..thread(id, shop(), to)
        };
        let mail = vec![
            machine(1, &[me(), omar()]),
            thread(2, me(), &[shop()]),
            thread(3, shop(), &[me(), omar()]),
        ];
        let (person, auto) = ("1/p/shop@example.com", "1/a/shop@example.com");
        let both = "1/p/omar@example.org,shop@example.com";
        let mut b = book(mail);
        assert_eq!(keys(&b), [both, person, auto]);
        for (first, other, section) in [
            (person, auto, Section::People),
            (auto, person, Section::Automated),
        ] {
            b.set_merges([group(&[first, other])]);
            assert_eq!(keys(&b), [both, first], "a group stays a group");
            assert_eq!(b.threads(other), [ThreadId(2), ThreadId(1)]);
            let chat = b.chats().remove(1);
            assert_eq!(chat.section, section);
            let to: Vec<_> = chat.to.iter().map(|p| p.email.as_str()).collect();
            assert_eq!(to, ["Shop@example.com"], "nobody who also got its mail");
            assert!(chat.addresses.is_empty(), "it is no merged chat");
        }
        b.set_merges(Vec::new());
        assert_eq!(keys(&b), [both, person, auto]);
        // Also when the machine mail is all there is.
        let mut b = book(vec![machine(1, &[me(), omar()])]);
        b.set_merges([group(&[person, auto])]);
        assert_eq!(b.chats()[0].section, Section::People);
        assert_eq!(b.chats()[0].to.len(), 1);
    }

    #[test]
    fn a_merged_chat_has_the_mail_of_its_addresses_and_writes_to_one_of_them() {
        let home = || a("Lina", "Lina@home.example");
        let mail = || {
            vec![
                thread(1, lina(), &[me()]),
                ChatThread {
                    unread: true,
                    ..thread(2, home(), &[a("", "alias@example.com")])
                },
                thread(3, me(), &[lina()]),
                thread(4, omar(), &[me()]),
                thread(5, lina(), &[me(), home()]),
                ChatThread {
                    account: WORK,
                    ..thread(6, home(), &[a("", "me@work.example")])
                },
            ]
        };
        let merges = [group(&[
            "1/p/gone@example.com",
            "1/p/lina@example.com",
            "1/p/lina@home.example",
        ])];
        let mut b = book(mail());
        let before = b.chats();
        b.set_merges(merges.clone());
        let key = "1/p/gone@example.com";
        assert_eq!(
            keys(&b),
            [
                "2/p/lina@home.example",
                "1/p/lina@example.com,lina@home.example",
                "1/p/omar@example.org",
                key,
            ],
            "the group and the other account stay as they are"
        );
        let all = [ThreadId(3), ThreadId(2), ThreadId(1)];
        for part in [key, "1/p/lina@example.com", "1/p/lina@home.example"] {
            assert_eq!(b.threads(part), all, "{part}");
            assert_eq!(b.unread(part), [ThreadId(2)]);
        }
        assert_eq!(b.chat_of(ThreadId(2)), Some(key));
        let chat = b.chats().remove(3);
        assert_eq!((chat.section, chat.unread), (Section::People, 1));
        assert_eq!((chat.people.len(), chat.to.len()), (1, 1));
        assert_eq!(chat.to[0].email, "lina@example.com", "the last one used");
        let ways: Vec<_> = (chat.addresses.iter())
            .map(|w| (w.key.as_str(), w.person.email.as_str(), w.from.as_str()))
            .collect();
        assert_eq!(
            ways,
            [
                ("1/p/lina@example.com", "lina@example.com", "ME@example.com"),
                (
                    "1/p/lina@home.example",
                    "Lina@home.example",
                    "alias@example.com"
                ),
            ]
        );
        // Only the changed Threads read again, or everything: the same chats.
        let newer = ChatThread {
            date: 9,
            ..thread(7, home(), &[me()])
        };
        b.update(&[ThreadId(3), ThreadId(7)], vec![newer.clone()]);
        let mut full = Book::default();
        full.set_merges(merges);
        full.set_accounts([
            (
                ME,
                vec!["me@example.com".into(), "alias@example.com".into()],
            ),
            (WORK, vec!["me@work.example".into()]),
        ]);
        let mut now = mail();
        now.retain(|t| t.id != ThreadId(3));
        now.push(newer);
        for account in [ME, WORK] {
            let of = |t: &&ChatThread| t.account == account;
            full.replace(account, now.iter().filter(of).cloned().collect());
        }
        assert_eq!(b.chats(), full.chats());
        assert_eq!(b.chats()[0].to[0].email, "Lina@home.example");
        // Separate gives back the chats from before.
        let mut b = book(mail());
        b.set_merges([group(&["1/p/lina@example.com", "1/p/lina@home.example"])]);
        assert_ne!(b.chats(), before);
        b.set_merges(Vec::new());
        assert_eq!(b.chats(), before);
    }

    #[test]
    fn a_new_read_of_an_account_replaces_only_its_threads() {
        let work = ChatThread {
            account: WORK,
            ..thread(5, lina(), &[a("", "me@work.example")])
        };
        let mut b = book(vec![
            thread(1, lina(), &[me()]),
            thread(2, omar(), &[me()]),
            work.clone(),
        ]);
        let changed = ChatThread {
            unread: true,
            ..thread(1, lina(), &[me()])
        };
        b.replace(ME, vec![changed, thread(3, lina(), &[me()])]);
        let chats = b.chats();
        assert_eq!(chats.len(), 2, "Omar's only thread is gone, Work stays");
        assert_eq!((chats[1].unread, chats[1].date), (1, 3));
        // A removed account takes its chats along, and a late read of it changes nothing.
        b.set_accounts([(ME, vec!["me@example.com".into()])]);
        b.replace(WORK, vec![work]);
        assert_eq!(keys(&b), ["1/p/lina@example.com"]);
    }

    /// A Thread of these Messages, `(from, to)`, oldest first, as the store reads it.
    fn joined(id: i64, mails: &[(Address, &[Address])]) -> ChatThread {
        let messages: Vec<ChatMessage> = (mails.iter().zip(1..))
            .map(|((from, to), n)| ChatMessage {
                id: MessageId(id * 100 + n),
                date: id * 100 + n,
                seen: false,
                draft: false,
                automated: false,
                receipt: false,
                failure: false,
                hidden: false,
                snippet: format!("mail {n}"),
                from: from.clone(),
                recipients: to.to_vec(),
            })
            .collect();
        whole(id, messages)
    }

    fn whole(id: i64, messages: Vec<ChatMessage>) -> ChatThread {
        let all: Vec<&ChatMessage> = messages.iter().collect();
        let mut thread = ChatThread::of(ThreadId(id), ME, &all).unwrap();
        thread.messages = messages;
        thread
    }

    fn chat_keys(b: &Book) -> Vec<String> {
        let mut keys: Vec<String> = b.chats().into_iter().map(|c| c.key).collect();
        keys.sort();
        keys
    }

    const LINA: &str = "1/p/lina@example.com";
    const OMAR: &str = "1/p/omar@example.org";

    #[test]
    fn unrelated_people_in_one_thread_have_a_chat_each() {
        let t = joined(
            1,
            &[(lina(), &[me()]), (omar(), &[me()]), (me(), &[omar()])],
        );
        let b = book(vec![t.clone()]);
        assert_eq!(chat_keys(&b), [LINA, OMAR]);
        for chat in b.chats() {
            assert_eq!(chat.to, chat.people);
            assert_eq!(chat.to.len(), 1, "a mail from the box goes to one of them");
            assert_eq!(b.threads(&chat.key), [ThreadId(1)]);
            assert_eq!(b.unread(&chat.key), [ThreadId(1)]);
            assert!(b.holds(&chat.key, ThreadId(1)));
        }
        let line = |key: &str| {
            let chat = b.chats().into_iter().find(|c| c.key == key).unwrap();
            (chat.snippet, chat.date, chat.own)
        };
        assert_eq!(line(LINA), ("mail 1".into(), 101, false));
        assert_eq!(line(OMAR), ("mail 3".into(), 103, true));
        assert_eq!(b.chat_of(ThreadId(1)), Some(OMAR), "the newest mail's");
        assert_eq!(
            b.split(ME, t.id, &t.messages),
            [
                (LINA.to_owned(), vec![MessageId(101)]),
                (OMAR.to_owned(), vec![MessageId(102), MessageId(103)]),
            ]
        );
        // Read again without the other one's mail.
        let mut b = b;
        b.update(&[ThreadId(1)], vec![joined(1, &[(lina(), &[me()])])]);
        assert_eq!(chat_keys(&b), [LINA]);
        assert!(!b.is_split(ThreadId(1)));
    }

    #[test]
    fn a_forward_and_its_answer_are_in_the_chat_of_the_second_person() {
        let b = book(vec![joined(
            1,
            &[
                (lina(), &[me()]),
                (me(), &[omar()]),
                (omar(), &[me()]),
                (me(), &[lina()]),
            ],
        )]);
        assert_eq!(chat_keys(&b), [LINA, OMAR]);
        assert_eq!(b.chat_of(ThreadId(1)), Some(LINA));
    }

    #[test]
    fn a_reply_that_adds_a_person_and_a_group_stay_whole() {
        let nour = a("Nour", "nour@example.net");
        for mails in [
            // Omar is added, then writes to me alone.
            vec![
                (lina(), vec![me()]),
                (me(), vec![lina(), omar()]),
                (omar(), vec![me()]),
            ],
            // Two of a group answer in private, and then somebody ties them together later.
            vec![
                (lina(), vec![me()]),
                (omar(), vec![me()]),
                (nour, vec![me(), lina(), omar()]),
            ],
        ] {
            let mails: Vec<_> = mails
                .iter()
                .map(|(f, t)| (f.clone(), t.as_slice()))
                .collect();
            let t = joined(1, &mails);
            let b = book(vec![t.clone()]);
            assert_eq!(chat_keys(&b), [LINA]);
            assert!(b.split(ME, t.id, &t.messages).is_empty() && !b.is_split(ThreadId(1)));
        }
    }

    #[test]
    fn own_addresses_drafts_and_receipts_tie_nobody_together() {
        let at_work = a("Me", "me@work.example");
        let t = joined(
            1,
            &[
                (lina(), &[me(), at_work.clone()]),
                (omar(), &[me(), at_work]),
            ],
        );
        let keys = [
            "1/p/lina@example.com,me@work.example",
            "1/p/me@work.example,omar@example.org",
        ];
        assert_eq!(chat_keys(&book(vec![t])), keys);
        for draft in [true, false] {
            let mut t = joined(
                1,
                &[
                    (lina(), &[me()]),
                    (omar(), &[me()]),
                    (me(), &[lina(), omar()]),
                    (me(), &[]),
                ],
            );
            let mut messages = std::mem::take(&mut t.messages);
            (messages[2].draft, messages[2].receipt) = (draft, !draft);
            let t = whole(1, messages);
            let b = book(vec![t.clone()]);
            assert_eq!(chat_keys(&b), [LINA, OMAR]);
            let ids: Vec<usize> = (b.split(ME, t.id, &t.messages).iter())
                .map(|p| p.1.len())
                .collect();
            assert_eq!(ids.iter().sum::<usize>(), 4, "no mail is lost");
        }
        // Mail to oneself, then somebody answers: it has a chat of its own.
        let t = joined(1, &[(me(), &[]), (lina(), &[me()])]);
        assert_eq!(chat_keys(&book(vec![t])), ["1/p/", LINA]);
    }

    #[test]
    fn merged_addresses_are_one_person_in_a_thread() {
        let t = joined(1, &[(lina(), &[me()]), (omar(), &[me()])]);
        let mut b = book(vec![t.clone()]);
        b.set_merges([group(&[LINA, OMAR])]);
        assert_eq!(chat_keys(&b), [LINA]);
        assert_eq!(b.threads(OMAR), [ThreadId(1)]);
        assert_eq!(b.chats()[0].unread, 1);
        assert!(b.split(ME, t.id, &t.messages).is_empty());
        b.set_merges(Vec::new());
        assert_eq!(chat_keys(&b), [LINA, OMAR], "Separate gives both back");
    }

    #[test]
    fn unrelated_machine_mail_is_in_the_chat_of_its_sender() {
        let mut t = joined(
            1,
            &[
                (lina(), &[me()]),
                (a("Shop", "no-reply@shop.example"), &[me()]),
            ],
        );
        let mut messages = std::mem::take(&mut t.messages);
        messages[1].automated = true;
        let b = book(vec![whole(1, messages)]);
        assert_eq!(chat_keys(&b), ["1/a/no-reply@shop.example", LINA]);
    }

    #[test]
    fn a_delivery_failure_stays_with_its_mail() {
        let mut t = joined(
            1,
            &[
                (me(), &[lina()]),
                (a("", "mailer-daemon@example.net"), &[me()]),
            ],
        );
        let mut messages = std::mem::take(&mut t.messages);
        (messages[1].automated, messages[1].failure) = (true, true);
        assert_eq!(chat_keys(&book(vec![whole(1, messages)])), [LINA]);
    }

    #[test]
    fn a_part_that_is_deleted_leaves_its_chat_and_the_other_stays() {
        let mut t = joined(1, &[(lina(), &[me()]), (omar(), &[me()])]);
        let mut messages = std::mem::take(&mut t.messages);
        messages[0].hidden = true;
        let t = whole(1, messages);
        let mut b = book(vec![t.clone()]);
        assert_eq!(chat_keys(&b), [OMAR]);
        assert!(b.is_split(ThreadId(1)));
        assert_eq!(b.split(ME, t.id, &t.messages).len(), 2);
        // Grouped again, it is the same.
        b.group_again();
        assert_eq!(chat_keys(&b), [OMAR]);
    }
}
