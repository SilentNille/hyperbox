//! The store speed check: 100,000 Messages in a file database. Run it with
//! `cargo test --release -p hyperbox-store --test speed -- --ignored --nocapture`.

use std::collections::HashMap;
use std::time::{Duration, Instant};

use hyperbox_core::chats::{Book, ChatThread};
use hyperbox_core::contract::model::{
    Account, AccountId, Address, AttachmentInfo, CredentialRef, Endpoint, Flags, FolderId,
    FolderRole, GrantId, MailBackend, MailSemantics, MessageBody, MessageId, MessageMeta,
    ProfileId, Security, ServiceConfig, Smtp, SubmitBackend,
};
use hyperbox_core::contract::query::{self, Query};
use hyperbox_core::contract::source::RemoteFolder;
use hyperbox_core::contract::store::{Page, Store};
use hyperbox_store::SqliteStore;

const MESSAGES: usize = 100_000;
const VOCABULARY: usize = 5_000;
/// Messages per `upsert_messages` call, as one sync page.
const BATCH: usize = 500;
/// A change of the chat, and an update after a new mail, off the GUI thread.
const CHAT_LIMIT: Duration = Duration::from_millis(50);
const LIMIT: Duration = Duration::from_millis(20);
/// The composer's people are read in the background after a sync.
const CORRESPONDENTS_LIMIT: Duration = Duration::from_millis(500);

/// A small fixed random source, so every run makes the same mail.
struct Rng(u64);

impl Rng {
    fn next(&mut self) -> u64 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        self.0
    }
    fn below(&mut self, n: usize) -> usize {
        (self.next() % n as u64) as usize
    }
    fn chance(&mut self, percent: usize) -> bool {
        self.below(100) < percent
    }
    /// A word rank with a Zipf-like spread: low ranks are common.
    fn rank(&mut self) -> usize {
        let u = (self.next() >> 11) as f64 / (1u64 << 53) as f64;
        ((VOCABULARY as f64).powf(u) as usize).saturating_sub(1)
    }
}

fn word(rank: usize) -> String {
    const SYLLABLES: [&str; 20] = [
        "ka", "lo", "mi", "ra", "te", "su", "no", "vi", "pe", "da", "ro", "li", "ma", "fe", "zu",
        "go", "ni", "sa", "be", "tu",
    ];
    let mut n = rank;
    let mut w = String::new();
    loop {
        w.push_str(SYLLABLES[n % 20]);
        n /= 20;
        if n == 0 {
            break;
        }
    }
    w.push('x');
    w
}

fn words(rng: &mut Rng, count: usize) -> String {
    (0..count)
        .map(|_| word(rng.rank()))
        .collect::<Vec<_>>()
        .join(" ")
}

/// Account `n`: on the Gmail API, or a password IMAP Account.
fn account(n: usize, gmail: bool) -> Account {
    let oauth = CredentialRef::OAuth {
        grant: GrantId::Mail,
    };
    let endpoint = |host: &str| Endpoint {
        host: host.into(),
        port: 993,
        security: Security::Tls,
        user: format!("me{n}@example.com"),
    };
    let (profile, mail, submit, semantics) = if gmail {
        (
            ProfileId::Google,
            ServiceConfig::new(MailBackend::GmailRest, oauth.clone()),
            ServiceConfig::new(SubmitBackend::GmailRest, oauth),
            MailSemantics::gmail(),
        )
    } else {
        (
            ProfileId::Generic,
            ServiceConfig::new(
                MailBackend::Imap(endpoint("imap.example.com")),
                CredentialRef::Password,
            ),
            ServiceConfig::new(
                SubmitBackend::Smtp(Smtp {
                    endpoint: endpoint("smtp.example.com"),
                    saves_sent: false,
                }),
                CredentialRef::Password,
            ),
            MailSemantics::folders(),
        )
    };
    Account {
        id: AccountId(0),
        address: format!("me{n}@example.com"),
        name: format!("Account {n}"),
        tone: n as u8 + 1,
        profile,
        identities: Vec::new(),
        mail,
        submit,
        calendar: None,
        semantics,
        settings: serde_json::Value::Null,
    }
}

fn fill(store: &mut SqliteStore) {
    let mut rng = Rng(0x9e37_79b9_7f4a_7c15);
    let people: Vec<Address> = (0..400)
        .map(|i| Address {
            name: Some(format!("Person {}", word(i))),
            email: format!("{}@example{}.com", word(i), i % 7),
        })
        .collect();
    let mut accounts = Vec::new();
    for (n, gmail) in [true, false, true, false].into_iter().enumerate() {
        let id = store.add_account(&account(n, gmail)).unwrap();
        let folders = store
            .set_folders(
                id,
                &[
                    ("INBOX", Some(FolderRole::Inbox)),
                    ("Sent", Some(FolderRole::Sent)),
                    ("Archive", Some(FolderRole::Archive)),
                    ("Travel", None),
                ]
                .map(|(name, role)| RemoteFolder {
                    remote_id: name.into(),
                    name: name.into(),
                    role,
                }),
            )
            .unwrap();
        accounts.push((id, gmail, folders));
    }

    let start = 1_600_000_000;
    let mut made = 0;
    let mut thread_no = 0;
    let mut batch = Vec::with_capacity(BATCH);
    while made < MESSAGES {
        thread_no += 1;
        let (account, gmail, folders) = &accounts[rng.below(accounts.len())];
        let size = 1 + rng.below(4) + rng.below(3);
        let count = 3 + rng.below(5);
        let subject = words(&mut rng, count);
        let mut date = start + rng.below(5 * 365 * 86_400) as i64;
        let mut references: Vec<String> = Vec::new();
        for _ in 0..size.min(MESSAGES - made) {
            made += 1;
            let message_id = format!("m{made}@example.com");
            let inbox = rng.chance(25);
            let folder_ids: Vec<FolderId> = [
                inbox.then_some(folders[0].id),
                (!inbox).then_some(folders[2].id),
                rng.chance(5).then_some(folders[3].id),
            ]
            .into_iter()
            .flatten()
            .collect();
            let meta = MessageMeta {
                id: MessageId(0),
                account: *account,
                remote_id: format!("r{made}"),
                message_id: Some(message_id.clone()),
                in_reply_to: references.last().cloned(),
                references: references.clone(),
                provider_thread: gmail.then(|| format!("t{thread_no}")),
                subject: if references.is_empty() {
                    subject.clone()
                } else {
                    format!("Re: {subject}")
                },
                from: people[rng.below(people.len())].clone(),
                reply_to: Vec::new(),
                to: vec![people[rng.below(people.len())].clone()],
                cc: Vec::new(),
                bcc: Vec::new(),
                date,
                snippet: words(&mut rng, 12),
                flags: Flags {
                    seen: rng.chance(80),
                    starred: rng.chance(3),
                    ..Flags::default()
                },
                folders: folder_ids,
                attachments: if rng.chance(10) {
                    vec![AttachmentInfo {
                        name: "a.pdf".into(),
                        mime_type: "application/pdf".into(),
                        size: 1000,
                        part: "2".into(),
                        inline: false,
                    }]
                } else {
                    Vec::new()
                },
                automated: rng.chance(30),
                list_post: None,
                size: 4000,
            };
            let body = MessageBody {
                text: Some({
                    let count = 60 + rng.below(120);
                    words(&mut rng, count)
                }),
                html: None,
                missing: false,
            };
            batch.push((meta, body));
            if batch.len() == BATCH {
                store.upsert_messages(&batch).unwrap();
                batch.clear();
            }
            references.push(message_id);
            date += 600 + rng.below(86_400) as i64;
        }
    }
    store.upsert_messages(&batch).unwrap();
}

const FIRST_PAGE: Page = Page {
    before: None,
    limit: 50,
};

/// The first run, and the median of the next nine.
fn time(store: &SqliteStore, query: &Query, page: Page) -> (Duration, Duration, usize) {
    let mut runs: Vec<(Duration, usize)> = (0..10)
        .map(|_| {
            let t = Instant::now();
            let rows = store.threads(query, page).unwrap();
            (t.elapsed(), rows.len())
        })
        .collect();
    let first = runs.remove(0);
    runs.sort();
    (first.0, runs[runs.len() / 2].0, first.1)
}

/// The page after `pages` pages of `query`.
fn page_after(store: &SqliteStore, query: &Query, pages: usize) -> Page {
    let mut page = FIRST_PAGE;
    for _ in 0..pages {
        let last = store.threads(query, page).unwrap().pop().unwrap();
        page.before = Some((last.date, last.id));
    }
    page
}

#[test]
#[ignore = "slow: builds a database of 100,000 Messages"]
fn first_page_and_search_with_100k_messages() {
    let dir = tempfile::tempdir().unwrap();
    // HYPERBOX_SPEED_DB keeps the database between runs: it is filled only when it is not there.
    let path = std::env::var_os("HYPERBOX_SPEED_DB")
        .map_or_else(|| dir.path().join("mail.db"), Into::into);
    if !path.exists() {
        let t = Instant::now();
        fill(&mut SqliteStore::open(&path).unwrap());
        println!(
            "fill: {MESSAGES} Messages in batches of {BATCH} in {:.1} s ({:.0} a second)",
            t.elapsed().as_secs_f64(),
            MESSAGES as f64 / t.elapsed().as_secs_f64()
        );
    }

    // A new connection: SQLite's page cache is empty, so the first run of the first query reads
    // from the file.
    let store = SqliteStore::open(&path).unwrap();
    let mut worst = Duration::ZERO;
    let mut check = |name: &str, q: &Query, page: Page, measured: bool| {
        let (first, median, rows) = time(&store, q, page);
        println!("{name:<38} first {first:>9.2?}  median {median:>9.2?}  rows {rows}");
        if measured {
            worst = worst.max(first).max(median);
        }
    };
    let inbox = Query::unified_inbox();
    check("Unified Inbox, first page", &inbox, FIRST_PAGE, true);
    let page_20 = page_after(&store, &inbox, 19);
    check("Unified Inbox, page 20", &inbox, page_20, false);
    for (name, rank) in [("common", 3), ("medium", 150), ("rare", 3000)] {
        let w = word(rank);
        let q = query::parse(&w).unwrap();
        check(&format!("search, {name} word ({w})"), &q, FIRST_PAGE, true);
    }
    for (input, measured) in [
        ("nothinglikethis", true),
        ("is:unread -is:automated in:inbox", false),
        ("has:attachment in:travel", false),
        (&format!("from:{} after:2023-01-01", word(7)), false),
        (&format!("{} -{}", word(150), word(40)), false),
    ] {
        let q = query::parse(input).unwrap();
        check(input, &q, FIRST_PAGE, measured);
    }
    if !cfg!(debug_assertions) {
        assert!(worst < LIMIT, "slowest run {worst:?} is over {LIMIT:?}");
    }

    // The composer's people: a tenth of the people are the user, so about 10,000 Messages are
    // sent ones. It runs off the GUI thread, after a sync, so its limit is wider.
    let own: Vec<String> = (0..40)
        .map(|i| format!("{}@example{}.com", word(i * 10), (i * 10) % 7))
        .collect();
    let mut runs: Vec<(Duration, usize)> = (0..5)
        .map(|_| {
            let t = Instant::now();
            let people = store.correspondents(&own, 1_800_000_000).unwrap();
            (t.elapsed(), people.len())
        })
        .collect();
    let (first, people) = runs.remove(0);
    runs.sort();
    let median = runs[runs.len() / 2].0;
    println!(
        "{:<38} first {first:>9.2?}  median {median:>9.2?}  rows {people}",
        "correspondents"
    );
    if !cfg!(debug_assertions) {
        assert!(
            first.max(median) < CORRESPONDENTS_LIMIT,
            "correspondents took {first:?} / {median:?}"
        );
    }
}

/// Mail as a person with one large Account has it: 2,000 correspondents of whom a few write very
/// often, groups, machine mail, read receipts and some Trash.
fn fill_chats(store: &mut SqliteStore) -> AccountId {
    let mut rng = Rng(0x9e37_79b9_7f4a_7c15);
    let id = store.add_account(&account(0, false)).unwrap();
    let folders = store
        .set_folders(
            id,
            &[
                ("INBOX", Some(FolderRole::Inbox)),
                ("Archive", Some(FolderRole::Archive)),
                ("Trash", Some(FolderRole::Trash)),
            ]
            .map(|(name, role)| RemoteFolder {
                remote_id: name.into(),
                name: name.into(),
                role,
            }),
        )
        .unwrap();
    let me = Address {
        name: Some("Me".into()),
        email: "me0@example.com".into(),
    };
    let person = |rank: usize| Address {
        name: Some(format!("Person {}", word(rank))),
        email: format!("{}@example{}.com", word(rank), rank % 7),
    };
    let mut made = 0;
    let mut batch = Vec::with_capacity(BATCH);
    while made < MESSAGES {
        let first = made + 1;
        let robot = rng.chance(40);
        let size = if robot { 1 } else { 1 + rng.below(5) };
        // Machine mail has senders of its own.
        let rank = rng.rank() % 2_000 + if robot { 2_000 } else { 0 };
        let mut people = vec![person(rank)];
        if !robot && rng.chance(15) {
            people.extend((0..1 + rng.below(4)).map(|n| person(rank / 4 + n + 1)));
        }
        let mut date = 1_600_000_000 + rng.below(5 * 365 * 86_400) as i64;
        for n in 0..size.min(MESSAGES - made) {
            made += 1;
            let own = !robot && rng.chance(40);
            let receipt = !robot && n > 0 && rng.chance(3);
            let (from, to) = if own && !receipt {
                (me.clone(), people.clone())
            } else {
                let others = people[1..].iter().cloned();
                (people[0].clone(), others.chain([me.clone()]).collect())
            };
            let part = |mime_type: &str| AttachmentInfo {
                name: "a".into(),
                mime_type: mime_type.into(),
                size: 1000,
                part: "2".into(),
                inline: false,
            };
            let text = words(&mut rng, 25);
            let meta = MessageMeta {
                id: MessageId(0),
                account: id,
                remote_id: format!("r{made}"),
                message_id: Some(format!("m{made}@example.com")),
                in_reply_to: (n > 0).then(|| format!("m{first}@example.com")),
                references: (n > 0)
                    .then(|| format!("m{first}@example.com"))
                    .into_iter()
                    .collect(),
                provider_thread: None,
                subject: format!("Subject {first}"),
                from,
                reply_to: Vec::new(),
                to,
                cc: Vec::new(),
                bcc: Vec::new(),
                date,
                snippet: match rng.below(10) {
                    0 => format!("{text} &amp; https://example.com/{made} {text}"),
                    1 => format!("<p>{text}</p><p>{text}</p>"),
                    _ => text,
                }
                .chars()
                .take(200)
                .collect(),
                flags: Flags {
                    seen: rng.chance(90),
                    ..Flags::default()
                },
                folders: vec![folders[if rng.chance(2) { 2 } else { rng.below(2) }].id],
                attachments: if receipt {
                    vec![part("message/disposition-notification")]
                } else if rng.chance(10) {
                    vec![part("application/pdf")]
                } else {
                    Vec::new()
                },
                automated: robot || receipt,
                list_post: None,
                size: 4000,
            };
            batch.push((meta, MessageBody::default()));
            if batch.len() == BATCH {
                store.upsert_messages(&batch).unwrap();
                batch.clear();
            }
            date += 600 + rng.below(86_400) as i64;
        }
    }
    store.upsert_messages(&batch).unwrap();
    id
}

/// Runs `f` and prints how long it took.
fn step<R>(name: &str, f: impl FnOnce() -> R) -> R {
    let t = Instant::now();
    let out = f();
    println!("  {name:<44} {:>9.2?}", t.elapsed());
    out
}

fn clean(mut threads: Vec<ChatThread>) -> Vec<ChatThread> {
    step("clean the lines", || {
        for t in &mut threads {
            t.snippet = hyperbox_mime::chat_line(&t.snippet);
        }
    });
    threads
}

/// Chat mode on one Account of 100,000 Messages, as `chat_book.rs` and `thread_list_model.rs` do
/// it, without the JSON and Qt.
#[test]
#[ignore = "slow: builds a database of 100,000 Messages"]
fn chats_with_100k_messages() {
    let dir = tempfile::tempdir().unwrap();
    let path = std::env::var_os("HYPERBOX_SPEED_CHATS_DB")
        .map_or_else(|| dir.path().join("chats.db"), Into::into);
    if !path.exists() {
        fill_chats(&mut SqliteStore::open(&path).unwrap());
    }
    let mut store = SqliteStore::open(&path).unwrap();
    let account = store.accounts().unwrap()[0].id;
    let mut book = Book::default();
    book.set_accounts([(account, vec!["me0@example.com".into()])]);

    println!("first load");
    let t = Instant::now();
    let threads = clean(step("read the Threads", || {
        store.chat_threads(account).unwrap()
    }));
    step("into the book", || book.replace(account, threads));
    let chats = step("group", || book.chats());
    let load = t.elapsed();
    println!("  = {load:.2?}, {} chats", chats.len());

    let query = query::parse("-in:trash -in:spam").unwrap();
    let mut sizes: HashMap<&str, usize> = HashMap::new();
    for row in store
        .threads(
            &query,
            Page {
                before: None,
                limit: u32::MAX,
            },
        )
        .unwrap()
    {
        *sizes
            .entry(book.chat_of(row.id).unwrap_or_default())
            .or_default() += 1;
    }
    let largest = (chats.iter())
        .max_by_key(|c| sizes.get(c.key.as_str()))
        .unwrap();
    let mut change = Duration::ZERO;
    for (name, chat) in [("largest", largest), ("newest", &chats[0])] {
        println!("change to the {name} chat");
        let t = Instant::now();
        // Twice, as the list does: once for the page, once for the count.
        let mut rows = Vec::new();
        for _ in 0..2 {
            let ids = step("its Threads", || book.threads(&chat.key));
            rows = step("its rows", || {
                let ids = store.matching_thread_ids(&query, &ids).unwrap();
                store.thread_rows(&ids).unwrap()
            });
            step("without receipts", || {
                book.leave_out_receipts(&chat.key, &mut rows)
            });
        }
        let page: Vec<_> = rows.iter().take(50).map(|r| r.id).collect();
        step("the first Messages", || store.openers(&page).unwrap());
        let took = t.elapsed();
        println!("  = {took:.2?}, {} Threads", rows.len());
        change = change.max(took);
    }

    println!("update after a new mail");
    let (mut meta, body) = store
        .thread(book.threads(&largest.key)[0])
        .unwrap()
        .remove(0);
    meta.remote_id = format!("new{}", std::process::id());
    meta.message_id = Some(format!("{}@new.example.com", meta.remote_id));
    meta.date = 1_900_000_000;
    let changed = store.changed_threads().unwrap();
    changed.take();
    store.upsert_messages(&[(meta, body)]).unwrap();
    let reader = SqliteStore::open(&path).unwrap();
    let t = Instant::now();
    let ids: Vec<_> = changed.take().unwrap().into_iter().collect();
    let threads = clean(step("read the changed Threads", || {
        reader.chat_threads_of(&ids).unwrap()
    }));
    step("into the book", || book.update(&ids, threads));
    let chats = step("group", || book.chats());
    let update = t.elapsed();
    println!("  = {update:.2?}");

    let mut full = Book::default();
    full.set_accounts([(account, vec!["me0@example.com".into()])]);
    full.replace(account, clean(reader.chat_threads(account).unwrap()));
    assert!(
        chats == full.chats(),
        "the update gives what a full read gives"
    );
    if !cfg!(debug_assertions) {
        assert!(load < Duration::from_secs(1), "first load {load:?}");
        assert!(change < CHAT_LIMIT, "chat change {change:?}");
        assert!(update < CHAT_LIMIT, "update {update:?}");
    }
}
