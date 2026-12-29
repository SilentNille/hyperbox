//! The chats that the person put together (docs/adr/0031, "Merged chats"), as the settings keep
//! them: `{"<account>": [["lina@example.com", "lina@home.example"]]}`. The person makes each merge;
//! nothing here guesses one. Mail and the store know nothing of it.
//!
//! The same text has what else the person says about who a chat is with: `"senders": {"<account>":
//! {"news@example.com": "person"}}` for senders that Hyperbox took for the wrong kind, and
//! `"across": [[["<account>", "lina@example.com"], ["<other account>", "lina@example.com"]]]` for one
//! person who writes to more than one account, and `"moves": {"<account>": [{"thread": 12, "from":
//! "omar@example.org", "to": "p/lina@example.com"}]}` for a Thread that shows in another chat.

use std::collections::{BTreeMap, BTreeSet, HashMap};

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::chats::{Section, key, plain};
use crate::contract::model::{AccountId, ThreadId};

/// The addresses of one person, as the grouping compares them.
pub type Set = BTreeSet<String>;

/// What the person says a sender is.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    Person,
    Automated,
}

/// The choices by account, under the key that names the account in the settings.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Merges {
    sets: BTreeMap<String, Vec<Set>>,
    senders: BTreeMap<String, BTreeMap<String, Kind>>,
    /// One person in more than one account: the key of each account, and the address there.
    across: Vec<BTreeSet<(String, String)>>,
    /// One for each Thread and `from`.
    moves: BTreeMap<String, Vec<Move>>,
}

/// A Thread that the person put in another chat of its account. It is about this computer only: a
/// Thread has another id elsewhere.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
struct Move {
    thread: i64,
    /// The people of the chat that the Thread, or this part of it, is in on its own. An id that
    /// names another Thread by now (a new store) moves nothing.
    from: String,
    /// The key of the other chat, without its account.
    to: String,
}

/// By account, Thread and the people of its own chat: the key of the chat that it shows in.
pub type Moves = HashMap<(AccountId, ThreadId, String), String>;

/// A chat can say who it is with by its key alone. An address in quotes can have a comma, and would
/// name somebody else.
fn names_people(to: &str) -> bool {
    let people = to.strip_prefix("p/").or_else(|| to.strip_prefix("a/"));
    people.is_some_and(|p| !p.contains('"') && p.split(',').all(|email| email.contains('@')))
}

/// The names of `Merges::senders` and `Merges::across` in the settings: no account has a key like it.
const SENDERS: &str = "senders";
const ACROSS: &str = "across";
const MOVES: &str = "moves";

impl Merges {
    /// What the settings hold. A part that is no merge is left out.
    pub fn parse(text: &str) -> Self {
        let mut accounts = match serde_json::from_str(text) {
            Ok(Value::Object(accounts)) => accounts,
            _ => return Self::default(),
        };
        let mut senders = BTreeMap::new();
        if let Some(Value::Object(of)) = accounts.remove(SENDERS) {
            for (account, marks) in of {
                let marks = marks.as_object().into_iter().flatten();
                let marks: BTreeMap<_, _> = marks
                    .filter_map(|(email, kind)| {
                        Some((address(email)?, Kind::deserialize(kind).ok()?))
                    })
                    .collect();
                if !marks.is_empty() {
                    senders.insert(account, marks);
                }
            }
        }
        let list = |v: &Value| v.as_array().cloned().unwrap_or_default();
        let mut moves = BTreeMap::new();
        if let Some(Value::Object(of)) = accounts.remove(MOVES) {
            for (account, all) in of {
                let all = list(&all).into_iter();
                let all: Vec<Move> = all
                    .filter_map(|m| Move::deserialize(m).ok())
                    .filter(|m| names_people(&m.to))
                    .collect();
                if !all.is_empty() {
                    moves.insert(account, all);
                }
            }
        }
        let across = accounts.remove(ACROSS).unwrap_or_default();
        let across = unite(list(&across).iter().map(|set| {
            let member = |m: &Value| {
                let (account, email) = <(String, String)>::deserialize(m).ok()?;
                Some((account, address(&email)?))
            };
            list(set).iter().filter_map(member).collect()
        }));
        let set = |v: &Value| -> Set {
            (list(v).iter().filter_map(Value::as_str))
                .filter_map(address)
                .collect()
        };
        let accounts = accounts.into_iter().map(|(account, sets)| {
            let sets = unite(list(&sets).iter().map(set));
            (account, sets)
        });
        Self {
            sets: accounts.filter(|(_, sets)| !sets.is_empty()).collect(),
            senders,
            across,
            moves,
        }
    }

    pub fn to_text(&self) -> String {
        let mut all = json!(self.sets);
        if !self.senders.is_empty() {
            all[SENDERS] = json!(self.senders);
        }
        if !self.across.is_empty() {
            all[ACROSS] = json!(self.across);
        }
        if !self.moves.is_empty() {
            all[MOVES] = json!(self.moves);
        }
        all.to_string()
    }

    /// The keys that share a chat, for the accounts that are here with their keys in the settings.
    /// The first key of each group is the one of the chat.
    pub fn groups(&self, accounts: &[(AccountId, String)]) -> Vec<Vec<String>> {
        let person = |id, email: &str| key(id, Section::People, [email].into_iter());
        let machine = |id, email: &str| key(id, Section::Automated, [email].into_iter());
        let mut groups: Vec<Set> = Vec::new();
        let mut machines = Set::new();
        for (id, account) in accounts {
            for set in self.of(account) {
                groups.push(set.iter().map(|email| person(*id, email)).collect());
            }
            for (email, kind) in self.senders.get(account).into_iter().flatten() {
                groups.push([person(*id, email), machine(*id, email)].into());
                if *kind == Kind::Automated {
                    machines.insert(machine(*id, email));
                }
            }
        }
        for set in &self.across {
            // An account that is not here has no chat.
            let here = |name: &str| accounts.iter().find(|(_, a)| a == name).map(|(id, _)| *id);
            let keys = set.iter();
            groups.push(
                keys.filter_map(|(account, email)| Some(person(here(account)?, email)))
                    .collect(),
            );
        }
        let order = |group: Set| {
            let mut keys: Vec<String> = group.into_iter().collect();
            // A merged chat is one of people, whatever a mark of one of its addresses says.
            let people = keys.iter().filter(|k| is_person(k)).count();
            let machine = people == 1 && keys.iter().any(|k| machines.contains(k));
            keys.sort_by_key(|k| is_person(k) == machine);
            keys
        };
        unite(groups).into_iter().map(order).collect()
    }

    /// The moved Threads of the accounts that are here.
    pub fn moves(&self, accounts: &[(AccountId, String)]) -> Moves {
        let of = |(id, account): &(AccountId, String)| {
            let id = *id;
            let moves = self.moves.get(account).into_iter().flatten();
            moves.map(move |m| {
                let to = format!("{}/{}", id.0, m.to);
                ((id, ThreadId(m.thread), m.from.clone()), to)
            })
        };
        accounts.iter().flat_map(of).collect()
    }

    /// Shows the Thread in the chat `to` (a key without its account), or in its own one again.
    /// `from` has the people of its own chat.
    pub fn move_thread(&mut self, account: &str, thread: ThreadId, from: &str, to: Option<&str>) {
        let moves = self.moves.entry(account.to_owned()).or_default();
        moves.retain(|m| (m.thread, m.from.as_str()) != (thread.0, from));
        if let Some(to) = to.filter(|to| names_people(to)) {
            moves.push(Move {
                thread: thread.0,
                from: from.to_owned(),
                to: to.to_owned(),
            });
        }
        if moves.is_empty() {
            self.moves.remove(account);
        }
    }

    /// Without what is about this computer only.
    pub fn portable(mut self) -> Self {
        self.moves.clear();
        self
    }

    /// Says what the sender is, for all their mail.
    pub fn mark(&mut self, account: &str, email: &str, kind: Kind) {
        if let Some(email) = address(email) {
            let marks = self.senders.entry(account.to_owned()).or_default();
            marks.insert(email, kind);
        }
    }

    /// The sets of one account; no address is in two of them.
    pub fn of(&self, account: &str) -> &[Set] {
        self.sets.get(account).map_or(&[], Vec::as_slice)
    }

    /// Puts two addresses together, with all that each of them is merged with already.
    pub fn join(&mut self, account: &str, a: &str, b: &str) {
        let both: Set = [a, b].into_iter().filter_map(address).collect();
        let old = self.sets.remove(account).unwrap_or_default();
        let sets = unite(old.into_iter().chain([both]));
        if !sets.is_empty() {
            self.sets.insert(account.to_owned(), sets);
        }
    }

    /// Puts the chats of one person in two accounts together. Each is an account and an address.
    pub fn join_across(&mut self, one: (&str, &str), other: (&str, &str)) {
        let member = |(account, email): (&str, &str)| Some((account.to_owned(), address(email)?));
        let both: BTreeSet<_> = [one, other].into_iter().filter_map(member).collect();
        self.across = unite(self.across.drain(..).chain([both]));
    }

    /// Adds what another computer has. `here` gives an account of it the key of that account on
    /// this one.
    pub fn add(&mut self, other: &Self, here: impl Fn(&str) -> Option<String>) {
        for (account, sets) in &other.sets {
            if let Some(account) = here(account) {
                let old = self.sets.entry(account).or_default();
                *old = unite(old.drain(..).chain(sets.iter().cloned()));
            }
        }
        let across = other.across.iter().map(|set| {
            let member =
                |(account, email): &(String, String)| Some((here(account)?, email.clone()));
            set.iter().filter_map(member).collect()
        });
        self.across = unite(self.across.drain(..).chain(across));
        for (account, marks) in &other.senders {
            if let Some(account) = here(account) {
                let known = self.senders.entry(account).or_default();
                for (email, kind) in marks {
                    known.entry(email.clone()).or_insert(*kind);
                }
            }
        }
    }

    /// Takes the merge that holds the address apart: each of its addresses is alone again.
    pub fn separate(&mut self, account: &str, email: &str) {
        let email = plain(email);
        (self.across).retain(|set| !set.iter().any(|(a, e)| a == account && *e == email));
        if let Some(sets) = self.sets.get_mut(account) {
            sets.retain(|set| !set.contains(email.as_ref()));
            if sets.is_empty() {
                self.sets.remove(account);
            }
        }
    }
}

/// One address as a merge keeps it. A comma stands between the people of a group.
fn address(text: &str) -> Option<String> {
    let email = plain(text);
    (!email.is_empty() && !email.contains(',')).then(|| email.into_owned())
}

/// The key of a chat of people, not of a sender of automated mail.
pub(crate) fn is_person(key: &str) -> bool {
    key.split('/').nth(1) == Some("p")
}

/// Sets that share an address are one set. An address alone is no merge.
fn unite<T: Ord>(sets: impl IntoIterator<Item = BTreeSet<T>>) -> Vec<BTreeSet<T>> {
    let mut found: Vec<BTreeSet<T>> = Vec::new();
    for mut set in sets {
        let (touching, rest): (Vec<_>, Vec<_>) =
            (found.into_iter()).partition(|s| !s.is_disjoint(&set));
        set.extend(touching.into_iter().flatten());
        found = rest;
        found.push(set);
    }
    found.retain(|set| set.len() > 1);
    found
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sets(merges: &Merges, account: &str) -> Vec<String> {
        let line = |s: &Set| s.iter().cloned().collect::<Vec<_>>().join(" ");
        merges.of(account).iter().map(line).collect()
    }

    #[test]
    fn chains_and_loops_of_merges_are_one_set_and_separate_ends_it() {
        let mut m = Merges::default();
        m.join("one", "a@example.com", "B@example.com");
        m.join("one", "c@example.com", "d@example.com");
        assert_eq!(m.of("one").len(), 2);
        m.join("one", "b@example.com", "c@example.com");
        m.join("one", "d@example.com", "a@example.com");
        m.join("one", "x@example.com", "x@example.com");
        assert_eq!(
            sets(&m, "one"),
            ["a@example.com b@example.com c@example.com d@example.com"]
        );
        assert!(m.of("two").is_empty(), "another account has none of it");
        assert_eq!(Merges::parse(&m.to_text()), m);
        m.separate("one", "C@example.com");
        assert_eq!(m, Merges::default());
    }

    #[test]
    fn a_mark_puts_both_chats_of_a_sender_in_one_and_a_merge_is_always_of_people() {
        let here = [(AccountId(1), "one".to_owned())];
        let mut m = Merges::default();
        m.mark("one", "News@example.com", Kind::Person);
        m.mark("two", "x@example.com", Kind::Person);
        assert_eq!(
            m.groups(&here),
            [["1/p/news@example.com", "1/a/news@example.com"]]
        );
        m.mark("one", "news@example.com", Kind::Automated);
        assert_eq!(
            m.groups(&here),
            [["1/a/news@example.com", "1/p/news@example.com"]]
        );
        assert_eq!(Merges::parse(&m.to_text()), m);
        m.join("one", "news@example.com", "lina@example.com");
        assert_eq!(
            m.groups(&here),
            [[
                "1/p/lina@example.com",
                "1/p/news@example.com",
                "1/a/news@example.com"
            ]]
        );
        let mut other = Merges::default();
        other.mark("uno", "news@example.com", Kind::Person);
        other.mark("uno", "shop@example.com", Kind::Person);
        m.add(&other, |_| Some("one".to_owned()));
        assert_eq!(m.senders["one"]["news@example.com"], Kind::Automated);
        assert_eq!(m.senders["one"]["shop@example.com"], Kind::Person);
        let broken = r#"{"senders":{"one":{"a@x":"robot","":"person","b@x":7},"two":4}}"#;
        assert_eq!(Merges::parse(broken), Merges::default());
    }

    #[test]
    fn a_person_in_two_accounts_is_one_group_while_both_are_here() {
        let one = (AccountId(1), "one".to_owned());
        let two = (AccountId(2), "two".to_owned());
        let mut m = Merges::default();
        m.join_across(("one", "Lina@example.com"), ("two", "lina@example.com"));
        m.join("two", "lina@example.com", "lina@home.example");
        assert_eq!(Merges::parse(&m.to_text()), m);
        let all = [
            "1/p/lina@example.com",
            "2/p/lina@example.com",
            "2/p/lina@home.example",
        ];
        assert_eq!(m.groups(&[one.clone(), two.clone()]), [all]);
        assert_eq!(m.groups(std::slice::from_ref(&two)), [&all[1..]]);
        assert!(m.groups(std::slice::from_ref(&one)).is_empty());
        let mut other = Merges::default();
        other.add(&m, |a| (a == "one").then(|| "uno".to_owned()));
        assert_eq!(other.to_text(), "{}", "half a merge is none");
        other.add(&m, |a| Some(format!("my {a}")));
        assert_eq!(other.across.len(), 1);
        m.separate("two", "lina@example.com");
        assert_eq!(m, Merges::default());
        let broken = r#"{"across":[[["one","a@x"]],[["one","a@x"],["two",""],7],4]}"#;
        assert_eq!(Merges::parse(broken), Merges::default());
    }

    #[test]
    fn a_thread_moves_to_a_chat_that_its_key_can_name_and_back() {
        let here = [(AccountId(1), "one".to_owned())];
        let mut m = Merges::default();
        let to = "p/lina@example.com";
        m.move_thread(
            "one",
            ThreadId(5),
            "omar@example.org",
            Some("p/x@example.com"),
        );
        m.move_thread("one", ThreadId(5), "omar@example.org", Some(to));
        m.move_thread("one", ThreadId(5), "sara@example.org", Some(to));
        m.move_thread("two", ThreadId(6), "omar@example.org", Some(to));
        assert_eq!(Merges::parse(&m.to_text()), m);
        let moves = m.moves(&here);
        let of = |from: &str| moves.get(&(AccountId(1), ThreadId(5), from.to_owned()));
        assert_eq!(moves.len(), 2);
        for from in ["omar@example.org", "sara@example.org"] {
            assert_eq!(of(from).unwrap(), "1/p/lina@example.com");
        }
        assert_eq!(m.clone().portable(), Merges::default());
        m.move_thread("one", ThreadId(5), "omar@example.org", None);
        assert_eq!(m.moves(&here).len(), 1);
        // A comma in quotes would make two people of one.
        for bad in [
            "p/",
            "p/\"a@x,b\"@example.com",
            "x/a@example.com",
            "",
            "p/a@example.com,",
        ] {
            m.move_thread("one", ThreadId(5), "sara@example.org", Some(bad));
            assert!(m.moves(&here).is_empty(), "{bad}");
            let text = json!({"moves": {"one": [{"thread": 5, "from": "a", "to": bad}, 7]}});
            assert_eq!(Merges::parse(&text.to_string()), Merges::default());
        }
    }

    #[test]
    fn a_broken_value_is_no_merge() {
        for text in [
            "",
            "{",
            "[]",
            "null",
            "7",
            r#"{"one":7}"#,
            r#"{"one":[7,["a"],[]]}"#,
        ] {
            assert_eq!(Merges::parse(text), Merges::default(), "{text}");
        }
        let half =
            r#"{"one":[["a@x","b@x",7,null,""],"c",["b@x","c@x"],["d@x,e@x","d@x"]],"two":{}}"#;
        assert_eq!(sets(&Merges::parse(half), "one"), ["a@x b@x c@x"]);
    }
}
