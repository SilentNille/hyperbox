//! Chats: the Threads of an Account grouped by the people on them (docs/adr/0031). Pure data, no
//! store and no Qt: the app reads the Threads, keeps them in a [`Book`] and shows its chats.

use std::borrow::Cow;
use std::collections::{BTreeMap, HashMap, HashSet};

use serde::Serialize;

use crate::contract::model::{
    AccountId, Address, AttachmentInfo, MessageMeta, ThreadId, ThreadRow, Timestamp,
};
use crate::merges::Set;
use crate::names;

/// What the grouping needs of one Thread.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChatThread {
    pub id: ThreadId,
    pub account: AccountId,
    /// The newest Message's date. A draft, a deleted Message and a read receipt do not count.
    pub date: Timestamp,
    /// A Message that is no read receipt is unread.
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
    /// The keys that the chats of a merged chat have on their own, also of one with no mail left.
    /// Empty for a chat that is not merged.
    pub keys: Vec<String>,
    /// The addresses of a merged chat, the one with the newest Thread first, without the person's
    /// own. A new mail goes to one of them. `people` and `to` have the first one only, so nothing
    /// that takes them for the people of a mail writes to two addresses of one person.
    pub addresses: Vec<Way>,
}

/// One address of a merged chat, with what its own chat has.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Way {
    pub key: String,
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
    threads: HashMap<ThreadId, Kept>,
    /// The key of the merged chat by the key that each of its chats has on its own.
    merged: HashMap<String, String>,
    /// Those keys by the key of the merged chat.
    parts: HashMap<String, Vec<String>>,
}

/// A Thread with the key of its chat, which asks for every address on it.
#[derive(Debug)]
struct Kept {
    thread: ChatThread,
    key: String,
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

    /// The addresses that share a chat. A merged chat has the key of its first address, so the key
    /// of any of them finds a chat before a merge, during it and after it.
    pub fn set_merges(&mut self, merges: impl IntoIterator<Item = (AccountId, Vec<Set>)>) {
        let mut merged = HashMap::new();
        let mut parts = HashMap::new();
        for (account, sets) in merges {
            for set in sets {
                let keys: Vec<String> = set
                    .iter()
                    .map(|email| key(account, Section::People, std::iter::once(email.as_str())))
                    .collect();
                merged.extend(keys.iter().map(|k| (k.clone(), keys[0].clone())));
                parts.insert(keys[0].clone(), keys);
            }
        }
        if self.merged != merged {
            self.merged = merged;
            self.parts = parts;
            self.group_again();
        }
    }

    fn group_again(&mut self) {
        let threads = std::mem::take(&mut self.threads);
        self.insert(threads.into_values().map(|k| k.thread));
    }

    /// The key of the chat that has the mail of the chat `key`: another one when it is merged.
    pub fn resolve<'a>(&'a self, key: &'a str) -> &'a str {
        self.merged.get(key).map_or(key, String::as_str)
    }

    /// The Account's Threads, read again. An Account the book does not know changes nothing.
    pub fn replace(&mut self, account: AccountId, threads: Vec<ChatThread>) {
        self.threads.retain(|_, k| k.thread.account != account);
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
        for thread in threads {
            if self.own.contains_key(&thread.account) {
                let (section, people) = self.place(&thread);
                let own = key(thread.account, section, people.keys().map(AsRef::as_ref));
                let key = self.merged.get(&own).cloned().unwrap_or(own);
                self.threads.insert(thread.id, Kept { thread, key });
            }
        }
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
        for Kept { thread: t, .. } in self.threads.values() {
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
        for Kept { thread: t, key } in newest_first(self.threads.values()) {
            let chat = chats.entry(key).or_insert_with(|| {
                let (section, people) = self.place(t);
                let people = apart(people.iter().map(|(email, a)| person(t.account, email, a)));
                let mut to = people.clone();
                to.retain(|p| !self.is_mine(&p.email));
                Chat {
                    key: key.clone(),
                    account: t.account,
                    section,
                    people,
                    to,
                    from: String::new(),
                    date: t.date,
                    unread: 0,
                    snippet: t.snippet.clone(),
                    own: self.is_own(t.account, &t.last_from.email),
                    last: (t.last_from.name.as_deref().and_then(shown))
                        .unwrap_or_else(|| t.last_from.email.trim().to_owned()),
                    keys: self.parts.get(key).cloned().unwrap_or_default(),
                    addresses: Vec::new(),
                }
            });
            chat.unread += u32::from(t.unread);
            if chat.from.is_empty() {
                chat.from = own_address(t);
            }
            if chat.keys.is_empty() {
                continue;
            }
            let (section, people) = self.place(t);
            for (email, a) in people.iter().filter(|(email, _)| !self.is_mine(email)) {
                let own = self::key(t.account, section, std::iter::once(email.as_ref()));
                let at = chat.addresses.iter().position(|w| w.key == own);
                let at = at.unwrap_or_else(|| {
                    chat.addresses.push(Way {
                        key: own,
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
            if let Some(first) = chat.addresses.first() {
                chat.to = vec![first.person.clone()];
            }
        }
        let mut chats: Vec<Chat> = chats.into_values().collect();
        chats.sort_by(|a, b| b.date.cmp(&a.date).then_with(|| a.key.cmp(&b.key)));
        chats
    }

    /// The Threads of the chat `key`, newest first.
    pub fn threads(&self, key: &str) -> Vec<ThreadId> {
        let key = self.resolve(key);
        let found = self.threads.values().filter(|k| k.key == key);
        newest_first(found).iter().map(|k| k.thread.id).collect()
    }

    /// Takes the read receipts out of a chat's rows: their date, their number and their unread
    /// state. The rows are newest first again.
    pub fn leave_out_receipts(&self, rows: &mut [ThreadRow]) {
        for row in rows.iter_mut() {
            if let Some(t) =
                (self.threads.get(&row.id).map(|k| &k.thread)).filter(|t| t.receipts > 0)
            {
                row.date = t.date;
                row.unread = t.unread;
                row.count = row.count.saturating_sub(t.receipts);
            }
        }
        rows.sort_by_key(|r| std::cmp::Reverse((r.date, r.id)));
    }

    /// The unread Threads of the chat `key`, newest first.
    pub fn unread(&self, key: &str) -> Vec<ThreadId> {
        let mut found = self.threads(key);
        found.retain(|id| self.threads[id].thread.unread);
        found
    }

    /// The chat that holds the Thread.
    pub fn chat_of(&self, thread: ThreadId) -> Option<&str> {
        self.threads.get(&thread).map(|k| k.key.as_str())
    }
}

fn newest_first<'a>(threads: impl Iterator<Item = &'a Kept>) -> Vec<&'a Kept> {
    let mut threads: Vec<&Kept> = threads.collect();
    threads.sort_by_key(|k| std::cmp::Reverse((k.thread.date, k.thread.id)));
    threads
}

/// `1/p/lina@example.com`: the Account, the kind (machine mail or people) and the addresses. An
/// address cannot hold an unquoted comma, and a quoted one only makes a key of its own.
fn key<'a>(account: AccountId, section: Section, people: impl Iterator<Item = &'a str>) -> String {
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
        let set = |emails: &[&str]| -> Vec<Set> {
            vec![emails.iter().map(|e| (*e).to_owned()).collect()]
        };
        let merges = [(
            ME,
            set(&["lina@example.com", "lina@home.example", "gone@example.com"]),
        )];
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
        b.set_merges([(ME, set(&["lina@example.com", "lina@home.example"]))]);
        assert_ne!(b.chats(), before);
        b.set_merges([]);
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
}
