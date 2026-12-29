//! The chats that the person put together (docs/adr/0031, "Merged chats"), as the settings keep
//! them: `{"<account>": [["lina@example.com", "lina@home.example"]]}`. The person makes each merge;
//! nothing here guesses one. Mail and the store know nothing of it.

use std::collections::{BTreeMap, BTreeSet};

use serde_json::{Value, json};

use crate::chats::plain;

/// The addresses of one person, as the grouping compares them.
pub type Set = BTreeSet<String>;

/// The merges by account, under the key that names the account in the settings.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Merges(BTreeMap<String, Vec<Set>>);

impl Merges {
    /// What the settings hold. A part that is no merge is left out.
    pub fn parse(text: &str) -> Self {
        let accounts = match serde_json::from_str(text) {
            Ok(Value::Object(accounts)) => accounts,
            _ => return Self::default(),
        };
        let list = |v: &Value| v.as_array().cloned().unwrap_or_default();
        let set = |v: &Value| -> Set {
            (list(v).iter().filter_map(Value::as_str))
                .filter_map(address)
                .collect()
        };
        let accounts = accounts.into_iter().map(|(account, sets)| {
            let sets = unite(list(&sets).iter().map(set));
            (account, sets)
        });
        Self(accounts.filter(|(_, sets)| !sets.is_empty()).collect())
    }

    pub fn to_text(&self) -> String {
        json!(self.0).to_string()
    }

    /// The sets of one account; no address is in two of them.
    pub fn of(&self, account: &str) -> &[Set] {
        self.0.get(account).map_or(&[], Vec::as_slice)
    }

    /// Puts two addresses together, with all that each of them is merged with already.
    pub fn join(&mut self, account: &str, a: &str, b: &str) {
        let both: Set = [a, b].into_iter().filter_map(address).collect();
        let old = self.0.remove(account).unwrap_or_default();
        let sets = unite(old.into_iter().chain([both]));
        if !sets.is_empty() {
            self.0.insert(account.to_owned(), sets);
        }
    }

    /// Adds what another computer has. `here` gives an account of it the key of that account on
    /// this one.
    pub fn add(&mut self, other: &Self, here: impl Fn(&str) -> Option<String>) {
        for (account, sets) in &other.0 {
            if let Some(account) = here(account) {
                let old = self.0.entry(account).or_default();
                *old = unite(old.drain(..).chain(sets.iter().cloned()));
            }
        }
    }

    /// Takes the merge that holds the address apart: each of its addresses is alone again.
    pub fn separate(&mut self, account: &str, email: &str) {
        let email = plain(email);
        if let Some(sets) = self.0.get_mut(account) {
            sets.retain(|set| !set.contains(email.as_ref()));
            if sets.is_empty() {
                self.0.remove(account);
            }
        }
    }
}

/// One address as a merge keeps it. A comma stands between the people of a group.
fn address(text: &str) -> Option<String> {
    let email = plain(text);
    (!email.is_empty() && !email.contains(',')).then(|| email.into_owned())
}

/// Sets that share an address are one set. An address alone is no merge.
fn unite(sets: impl IntoIterator<Item = Set>) -> Vec<Set> {
    let mut found: Vec<Set> = Vec::new();
    for mut set in sets {
        let (touching, rest): (Vec<Set>, Vec<Set>) =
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
