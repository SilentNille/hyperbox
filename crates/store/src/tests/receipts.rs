//! Read receipts stay out of chats, and nothing else does (docs/adr/0031).

use hyperbox_core::chats::{Book, ChatThread, Section};
use hyperbox_core::contract::query::{FolderRef, Term};

use super::*;
use crate::{chat_thread_in, opener_in};

/// A report as servers and mail apps send it, about the mail `sent`. `parts`: the type and the
/// text of each part after the first.
fn report(kind: &str, from: &str, parts: &[(&str, &str)]) -> String {
    let mut raw = format!(
        "From: {from}\r\nTo: me1@example.com\r\nSubject: About your mail\r\n\
         Date: Thu, 01 Jan 1970 01:00:00 +0000\r\nMessage-ID: <{kind}@example.org>\r\n\
         In-Reply-To: <sent@example.com>\r\nReferences: <sent@example.com>\r\n\
         MIME-Version: 1.0\r\n\
         Content-Type: multipart/report; report-type={kind}; boundary=\"b\"\r\n\r\n\
         --b\r\nContent-Type: text/plain\r\n\r\nThis is a report.\r\n"
    );
    for (mime_type, text) in parts {
        raw += &format!("--b\r\nContent-Type: {mime_type}\r\n\r\n{text}\r\n");
    }
    raw + "--b--\r\n"
}

const NOTICE: (&str, &str) = (
    "message/disposition-notification",
    "Final-Recipient: rfc822;sam@example.org\r\n\
     Disposition: manual-action/MDN-sent-manually; displayed\r\n",
);
const FAILURE: (&str, &str) = (
    "message/delivery-status",
    "Reporting-MTA: dns;mail.example.org\r\n\r\n\
     Final-Recipient: rfc822;sam@example.org\r\nAction: failed\r\nStatus: 5.1.1\r\n",
);
const COPY: (&str, &str) = ("text/rfc822-headers", "Subject: Plan\r\n");

impl Fixture {
    fn receive(&mut self, raw: &[u8], remote_id: &str) {
        let (mut meta, body) = hyperbox_mime::parse(raw, self.account, remote_id, None).unwrap();
        meta.folders = vec![self.inbox];
        self.store.upsert_message(&meta, &body).unwrap();
    }

    /// The person's own mail that the reports are about, read.
    fn send(&mut self) {
        let sent = MessageMeta {
            from: person("Me", "me1@example.com"),
            to: vec![person("Sam Lee", "sam@example.org")],
            flags: Flags {
                seen: true,
                ..Flags::default()
            },
            folders: vec![self.archive],
            ..message(self.account, "sent")
        };
        self.add(&sent);
    }

    /// The Threads in chats, the same from the store file and from the contract.
    fn chats(&self) -> Vec<ChatThread> {
        let threads = self.store.chat_threads(self.account).unwrap();
        for row in self.rows(&Query::default().and(Term::Account(self.account))) {
            let messages = self.store.thread(row.id).unwrap();
            let messages: Vec<_> = messages.iter().map(|(meta, _)| meta).collect();
            let demo = chat_thread_in(&row, &messages, &[]);
            assert_eq!(demo.as_ref(), threads.iter().find(|t| t.id == row.id));
            assert_eq!(
                opener_in(row.id, messages.iter().copied()).as_ref(),
                self.store.openers(&[row.id]).unwrap().first()
            );
        }
        threads
    }

    fn book(&self) -> Book {
        let mut book = Book::default();
        book.set_accounts([(self.account, vec!["me1@example.com".into()])]);
        book.replace(self.account, self.chats());
        book
    }
}

#[test]
fn a_read_receipt_is_in_no_chat_and_stays_in_its_folder() {
    let mut f = fixture();
    let receipt = report(
        "disposition-notification",
        "Sam Lee <sam@example.org>",
        &[NOTICE, COPY],
    );
    // Alone, it makes no chat.
    f.receive(receipt.as_bytes(), "receipt");
    assert!(f.chats().is_empty());
    let inbox = Query::default().and(Term::In(FolderRef::Role(FolderRole::Inbox)));
    assert_eq!(f.rows(&inbox).len(), 1);
    // In the Thread of the mail it is about, it changes nothing.
    f.send();
    let threads = f.chats();
    assert_eq!(threads.len(), 1);
    assert_eq!(threads[0].snippet, "snippet sent");
    assert_eq!((threads[0].date, threads[0].unread), (1_000, false));
    let mut rows = f.rows(&inbox);
    assert_eq!((rows[0].count, rows[0].unread), (2, true));
    let book = f.book();
    book.leave_out_receipts(&book.chats()[0].key, &mut rows);
    assert_eq!(
        (rows[0].date, rows[0].count, rows[0].unread),
        (1_000, 1, false)
    );
}

#[test]
fn a_delivery_failure_shows_and_so_does_every_unclear_report() {
    let daemon = "Mail System <mailer-daemon@example.org>";
    let notice = "disposition-notification";
    let file = ("application/pdf", "%PDF");
    let reports = [
        report("delivery-status", daemon, &[FAILURE, COPY]),
        // Broken or unclear ones: they say receipt, but not all the way.
        report(notice, daemon, &[FAILURE]),
        report(notice, daemon, &[NOTICE, FAILURE]),
        report(notice, daemon, &[NOTICE, file]),
        report(notice, daemon, &[]),
    ];
    for raw in &reports {
        let mut f = fixture();
        f.send();
        f.receive(raw.as_bytes(), "report");
        let threads = f.chats();
        assert_eq!(threads.len(), 1, "{raw}");
        assert_eq!((threads[0].date, threads[0].unread), (3_600, true), "{raw}");
        assert_eq!(threads[0].last_from.email, "mailer-daemon@example.org");
        assert_eq!(threads[0].receipts, 0);
    }
    // Cut off anywhere, a report never stops the app.
    let receipt = report(notice, daemon, &[NOTICE, COPY]);
    for raw in reports.iter().chain([&receipt]) {
        for end in (0..raw.len()).step_by(7) {
            let _ = hyperbox_mime::parse(&raw.as_bytes()[..end], AccountId(1), "cut", None);
        }
    }
}

#[test]
fn an_automated_sender_has_one_chat() {
    let mut f = fixture();
    for n in 1..=2 {
        let raw = format!(
            "From: Shop <no-reply@shop.example.com>\r\nTo: me1@example.com\r\n\
             Message-ID: <order{n}@shop.example.com>\r\nSubject: Order {n}\r\n\r\nPaid.\r\n"
        );
        f.receive(raw.as_bytes(), &format!("order{n}"));
    }
    let chats = f.book().chats();
    assert_eq!(chats.len(), 1);
    assert_eq!((chats[0].section, chats[0].unread), (Section::Automated, 2));
}
