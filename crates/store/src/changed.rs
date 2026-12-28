//! The Threads that a store connection wrote, for a reader that keeps them in memory (the chats)
//! and would otherwise read a whole Account again after each new mail. In memory only: the
//! database does not know of it.

use std::collections::HashSet;
use std::sync::{Arc, Mutex, PoisonError};

use hyperbox_core::contract::Result;
use hyperbox_core::contract::model::ThreadId;

use crate::{Db, SqliteStore};

/// Above this, one read of everything is as good.
const MOST: usize = 5_000;

/// The Threads written since the last [`ChangedThreads::take`], also the ones that went. `None`:
/// any can be. It starts so, and costs nothing until the first `take`.
#[derive(Clone, Default)]
pub struct ChangedThreads(Arc<Mutex<Option<HashSet<ThreadId>>>>);

impl ChangedThreads {
    /// The Threads written until now; `None` when the caller must read all. Call it while no
    /// write runs (in the engine's `read`): a Thread of an open transaction reads as it was.
    pub fn take(&self) -> Option<HashSet<ThreadId>> {
        self.with(|ids| ids.replace(HashSet::new()))
    }

    pub(crate) fn add(&self, thread: ThreadId) {
        self.with(|ids| {
            if let Some(known) = ids {
                known.insert(thread);
                if known.len() > MOST {
                    *ids = None;
                }
            }
        });
    }

    pub(crate) fn all(&self) {
        self.with(|ids| *ids = None);
    }

    fn with<R>(&self, f: impl FnOnce(&mut Option<HashSet<ThreadId>>) -> R) -> R {
        f(&mut self.0.lock().unwrap_or_else(PoisonError::into_inner))
    }
}

impl SqliteStore {
    /// Notes the Threads that this connection writes from now on. Every write of a Message makes
    /// the row of its Thread again, so a hook on that table sees them all; the two that do not
    /// (`set_folders`, `set_message_folders`) say it themselves.
    pub fn changed_threads(&self) -> Result<ChangedThreads> {
        let changed = self.changed.clone();
        self.conn
            .update_hook(Some(move |_, _: &str, table: &str, row| {
                if table == "threads" {
                    changed.add(ThreadId(row));
                }
            }))
            .db()?;
        Ok(self.changed.clone())
    }
}
