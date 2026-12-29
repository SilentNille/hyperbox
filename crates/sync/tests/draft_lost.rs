//! A draft whose server copy another mail app sent or deleted is not sent a second time without
//! a question: it says so (`lost` in its summary), and a send that waits in the Outbox stops. No
//! text goes that the server's copy did not have, and a copy that only moved is not lost.

use std::sync::Arc;

use hyperbox_conformance::engine::*;
use hyperbox_conformance::mail::*;
use hyperbox_conformance::store::file_store;
use hyperbox_core::contract::Error;
use hyperbox_core::contract::model::{
    Account, AccountId, Address, Draft, Flags, FolderRole, MailBackend,
};
use hyperbox_core::contract::session::Session;
use hyperbox_core::contract::source::{Change, Changes, RemoteFolder, RemoteMessage, SyncCursor};
use hyperbox_sync::{
    DEFAULT_POLL, DEFAULT_UNDO_WINDOW, EditorDraft, Engine, OutboxId, OutboxState,
};
use serde_json::{Value, json};

const KEY: &str = "44444444-1234-4123-8123-444444444444";
/// The place of the server's copy of the first revision.
const COPY: &str = "remote-1";

fn folders(account: &Account) -> Vec<RemoteFolder> {
    let gmail = matches!(account.mail.backend, MailBackend::GmailRest);
    let mut all = if gmail {
        gmail_folders()
    } else {
        imap_folders()
    };
    let id = if gmail { "DRAFT" } else { "Drafts" };
    all.push(folder(id, "Drafts", Some(FolderRole::Drafts)));
    all
}

fn role(fake: &Fake, role: FolderRole) -> String {
    let script = fake.script();
    let found = script.folders.iter().find(|f| f.role == Some(role));
    found.unwrap().remote_id.clone()
}

fn editor(account: AccountId, revision: i64) -> EditorDraft {
    let address = |email: &str| Address {
        name: None,
        email: email.into(),
    };
    EditorDraft {
        key: KEY.into(),
        account,
        revision,
        updated: soon(0).unwrap(),
        editor: format!("editor-{revision}"),
        summary: json!({ "id": KEY, "revision": revision }).to_string(),
        content: draft_of(
            address("omar@example.org"),
            address("lina@example.com"),
            revision,
        ),
    }
}

fn draft_of(from: Address, to: Address, revision: i64) -> Draft {
    Draft {
        from: Some(from),
        to: vec![to],
        text: format!("words {revision}"),
        ..Default::default()
    }
}

/// The mail that the first upload put on the server, at `remote_id` in `folder`.
fn copy(fake: &Fake, remote_id: &str, folder: String, draft: bool) -> Change {
    let raw = fake.script().mirrored[0].1.clone().unwrap();
    Change::New(RemoteMessage {
        remote_id: remote_id.into(),
        provider_thread: None,
        folders: vec![folder],
        flags: Flags {
            seen: true,
            draft,
            ..Flags::default()
        },
        received: None,
        raw,
    })
}

fn deleted(remote_id: &str) -> Change {
    Change::Deleted {
        remote_id: remote_id.into(),
    }
}

/// An empty page of the Drafts folder: the server opened it.
fn drafts_open(fake: &Fake) {
    for _ in 0..4 {
        fake.script().folder_pages.push_back(Ok(Changes {
            changes: Vec::new(),
            cursor: SyncCursor("page".into()),
            more: false,
        }));
    }
}

/// The first revision is on the server, and a sync has seen it there.
async fn mirrored(account: Account) -> Setup {
    let fake = Fake::new(folders(&account));
    let app = setup(account, fake.clone()).await;
    (app.engine)
        .save_editor(editor(app.account, 1), None)
        .await
        .unwrap();
    fake.page(vec![inbox(1)], "c1", false);
    app.start();
    run_for(5).await;
    assert_eq!(fake.script().mirrored.len(), 1);
    let drafts = role(&fake, FolderRole::Drafts);
    sync(&app, vec![copy(&fake, COPY, drafts, true)], "c2").await;
    assert_eq!(lost(&app.engine).await, Some(false));
    drafts_open(&fake);
    app
}

async fn sync(app: &Setup, changes: Vec<Change>, cursor: &str) {
    app.fake.page(changes, cursor, false);
    app.engine.wake(app.account);
    run_for(3).await;
}

/// The phone sends or deletes the server's copy: it is gone, and the next sync will say so.
fn phone_takes(fake: &Fake) {
    fake.script().bodies.remove(COPY);
}

/// Whether the draft says that its server copy is gone; `None` when the draft is gone too.
async fn lost(engine: &Engine) -> Option<bool> {
    let summary = engine.editor_summaries().await.unwrap().pop()?;
    let summary: Value = serde_json::from_str(&summary).unwrap();
    Some(summary["lost"] == true)
}

async fn text(app: &Setup) -> Option<String> {
    app.engine.editor(KEY.into(), None).await.unwrap()
}

async fn send(app: &Setup, at: Option<i64>) -> OutboxId {
    let content = editor(app.account, 1).content;
    (app.engine)
        .send_editor(
            KEY.into(),
            app.account,
            content,
            None,
            at,
            Default::default(),
            None,
        )
        .await
        .unwrap()
}

async fn outbox(app: &Setup) -> Vec<OutboxState> {
    let items = app.engine.outbox().await.unwrap();
    items.into_iter().map(|i| i.state).collect()
}

fn sent(app: &Setup) -> usize {
    app.fake.script().sent.len()
}

fn soon(seconds: i64) -> Option<i64> {
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap();
    Some(now.as_secs() as i64 + seconds)
}

async fn a_draft_sent_on_the_phone_says_so(account: Account) {
    let app = mirrored(account).await;
    phone_takes(&app.fake);
    sync(&app, vec![deleted(COPY)], "c3").await;
    assert_eq!(lost(&app.engine).await, Some(true));
    assert_eq!(text(&app).await.as_deref(), Some("editor-1"));
}

#[tokio::test(start_paused = true)]
async fn a_draft_sent_on_the_phone_says_so_imap() {
    a_draft_sent_on_the_phone_says_so(imap_account()).await;
}

#[tokio::test(start_paused = true)]
async fn a_draft_sent_on_the_phone_says_so_gmail() {
    a_draft_sent_on_the_phone_says_so(gmail_account()).await;
}

/// The same Message-ID in Sent proves the send: a draft with no newer words goes.
#[tokio::test(start_paused = true)]
async fn a_draft_with_its_copy_in_sent_goes() {
    for account in [imap_account(), gmail_account()] {
        let app = mirrored(account).await;
        phone_takes(&app.fake);
        let folder = role(&app.fake, FolderRole::Sent);
        sync(
            &app,
            vec![deleted(COPY), copy(&app.fake, "s1", folder, false)],
            "c3",
        )
        .await;
        assert_eq!(text(&app).await, None);
        assert_eq!(lost(&app.engine).await, None);
    }
}

/// Gmail can keep the id of the draft for the sent mail.
#[tokio::test(start_paused = true)]
async fn a_draft_whose_copy_became_the_sent_mail_goes() {
    let app = mirrored(gmail_account()).await;
    let folders = vec![role(&app.fake, FolderRole::Sent)];
    let change = Change::Folders {
        remote_id: COPY.into(),
        folders,
    };
    sync(&app, vec![change], "c3").await;
    assert_eq!(text(&app).await, None);
}

/// Words that the server's copy did not have stay, with the notice, and go to the server again.
#[tokio::test(start_paused = true)]
async fn newer_words_stay_and_say_so() {
    let app = mirrored(imap_account()).await;
    app.fake.script().down = Some(Error::Offline("fixture".into()));
    (app.engine)
        .save_editor(editor(app.account, 2), None)
        .await
        .unwrap();
    app.engine.wake(app.account);
    run_for(3).await;
    phone_takes(&app.fake);
    app.fake.script().down = None;
    let folder = role(&app.fake, FolderRole::Sent);
    sync(
        &app,
        vec![deleted(COPY), copy(&app.fake, "s1", folder, false)],
        "c3",
    )
    .await;
    run_for(60).await;
    assert_eq!(text(&app).await.as_deref(), Some("editor-2"));
    assert_eq!(lost(&app.engine).await, Some(true));
    let copies: Vec<i64> = app.fake.script().mirrored.iter().map(|m| m.0).collect();
    assert_eq!(copies, [1, 2]);
    // The new copy does not hide the loss.
    let drafts = role(&app.fake, FolderRole::Drafts);
    sync(&app, vec![copy(&app.fake, "remote-2", drafts, true)], "c4").await;
    assert_eq!(lost(&app.engine).await, Some(true));
}

/// Hyperbox replaced its copy: the old one goes, and nothing is lost.
#[tokio::test(start_paused = true)]
async fn a_copy_that_hyperbox_replaced_is_not_lost() {
    let app = mirrored(imap_account()).await;
    (app.engine)
        .save_editor(editor(app.account, 2), None)
        .await
        .unwrap();
    run_for(3).await;
    assert_eq!(app.fake.script().mirrored.len(), 2);
    let drafts = role(&app.fake, FolderRole::Drafts);
    let page = vec![deleted(COPY), copy(&app.fake, "remote-2", drafts, true)];
    sync(&app, page, "c3").await;
    assert_eq!(lost(&app.engine).await, Some(false));
}

/// Another place of the same mail: moved to a folder, or new ids for the whole mailbox. A send
/// after it leaves once.
#[tokio::test(start_paused = true)]
async fn a_moved_copy_is_not_lost() {
    for folder in ["Archive", "Drafts"] {
        let app = mirrored(imap_account()).await;
        phone_takes(&app.fake);
        let page = vec![deleted(COPY), copy(&app.fake, "moved", folder.into(), true)];
        sync(&app, page, "c3").await;
        assert_eq!(lost(&app.engine).await, Some(false), "{folder}");
        send(&app, None).await;
        run_for(60).await;
        assert_eq!(sent(&app), 1, "{folder}");
    }
}

/// The server does not answer, does not open Drafts, or starts the sync again and stops half-way.
#[tokio::test(start_paused = true)]
async fn a_copy_that_no_whole_sync_missed_is_not_lost() {
    let app = mirrored(imap_account()).await;
    phone_takes(&app.fake);
    app.fake.script().down = Some(Error::Offline("fixture".into()));
    app.engine.wake(app.account);
    run_for(5).await;
    assert_eq!(lost(&app.engine).await, Some(false), "offline");
    app.fake.script().down = None;

    // The page that deletes it came, and then the connection went.
    app.fake.page(vec![deleted(COPY)], "c3", true);
    let gone = Error::Offline("connection lost".into());
    app.fake.script().pages.push_back(Err(gone));
    app.fake.script().folder_pages.clear();
    let shut = Error::Rejected("Drafts does not open.".into());
    app.fake.script().folder_pages.push_back(Err(shut));
    app.engine.wake(app.account);
    run_for(0).await;
    tokio::time::sleep(std::time::Duration::from_millis(100)).await;
    assert_eq!(lost(&app.engine).await, Some(false), "half a sync");

    // The next whole sync cannot open Drafts, and the one after it can.
    run_for(20).await;
    assert_eq!(lost(&app.engine).await, Some(false), "a closed folder");
    drafts_open(&app.fake);
    sync(&app, vec![], "c5").await;
    assert_eq!(lost(&app.engine).await, Some(true));
}

/// Hyperbox was offline when the person pressed Send, and the phone sent the draft before it came
/// back: the message waits for the person. Edit, and Send again, sends it once.
#[tokio::test(start_paused = true)]
async fn an_offline_send_of_a_lost_draft_waits_for_the_person() {
    let app = mirrored(imap_account()).await;
    app.fake.script().down = Some(Error::Offline("fixture".into()));
    app.engine.wake(app.account);
    run_for(1).await;
    let id = send(&app, None).await;
    phone_takes(&app.fake);
    run_for(30).await;
    app.fake.script().down = None;
    sync(&app, vec![deleted(COPY)], "c3").await;
    run_for(120).await;
    assert_eq!(sent(&app), 0);
    let states = outbox(&app).await;
    assert!(
        matches!(&states[..], [OutboxState::Failed(why)] if why.contains("another app")),
        "{states:?}"
    );

    let back = app.engine.undo_editor(id, |_, _| unreachable!()).await;
    assert_eq!(back.unwrap(), "editor-1");
    assert_eq!(lost(&app.engine).await, Some(true));
    send(&app, None).await;
    run_for(60).await;
    assert_eq!(sent(&app), 1);
    assert!(outbox(&app).await.is_empty());
}

/// A send for later whose draft the phone sends first does not leave at its time, also when no
/// sync ran in between. Retry sends it.
#[tokio::test(start_paused = true)]
async fn a_scheduled_send_of_a_lost_draft_waits_for_the_person() {
    for synced in [true, false] {
        let app = mirrored(imap_account()).await;
        let id = send(&app, soon(90)).await;
        run_for(20).await;
        phone_takes(&app.fake);
        if synced {
            sync(&app, vec![deleted(COPY)], "c3").await;
        } else {
            app.fake.page(vec![deleted(COPY)], "c3", false);
        }
        run_for(240).await;
        assert_eq!(sent(&app), 0, "synced: {synced}");
        assert!(matches!(&outbox(&app).await[..], [OutboxState::Failed(_)]));
        app.engine.send_now(id).await.unwrap();
        run_for(30).await;
        assert_eq!(sent(&app), 1, "synced: {synced}");
    }
}

/// A draft with its copy on the server leaves as before, and Undo brings it back with no notice.
#[tokio::test(start_paused = true)]
async fn a_draft_with_its_copy_sends_and_comes_back() {
    let app = mirrored(imap_account()).await;
    let id = send(&app, soon(90)).await;
    (app.engine)
        .undo_editor(id, |_, _| unreachable!())
        .await
        .unwrap();
    sync(&app, vec![], "c3").await;
    assert_eq!(lost(&app.engine).await, Some(false));
    send(&app, None).await;
    run_for(60).await;
    assert_eq!(sent(&app), 1);
}

/// The loss is known after a restart, before any sync.
#[tokio::test(start_paused = true)]
async fn a_restart_keeps_the_notice() {
    let dir = tempfile::tempdir().unwrap();
    let queue = dir.path().join("queue.sqlite3");
    let account = imap_account();
    let fake = Fake::new(folders(&account));
    let open = async || {
        Engine::open(file_store(&dir), &queue, DEFAULT_UNDO_WINDOW)
            .await
            .unwrap()
    };
    let start = |engine: &Engine, id, fake: &Arc<Fake>| {
        engine
            .start(id, Session::single(fake.clone()), DEFAULT_POLL)
            .unwrap();
    };
    let engine = open().await;
    let id = engine.add_account(account).await.unwrap();
    engine.save_editor(editor(id, 1), None).await.unwrap();
    fake.page(vec![inbox(1)], "c1", false);
    start(&engine, id, &fake);
    run_for(5).await;
    assert_eq!(fake.script().mirrored.len(), 1);
    drop(engine);
    run_for(1).await;

    // Hyperbox was closed when the phone took the copy, and no sync ever saw it.
    phone_takes(&fake);
    drafts_open(&fake);
    let engine = open().await;
    assert_eq!(lost(&engine).await, Some(false));
    start(&engine, id, &fake);
    // The wall clock of the test starts again with each engine.
    run_for(20).await;
    engine.wake(id);
    run_for(3).await;
    assert_eq!(lost(&engine).await, Some(true));
    drop(engine);
    run_for(1).await;
    let engine = open().await;
    assert_eq!(lost(&engine).await, Some(true));
}
