//! How the person arranged the list of chats (docs/adr/0031, "Pins, names and sections"), as the
//! settings keep it: `{"sections": [{"id": 1, "name": "Work", "closed": false}], "chats":
//! {"<account>": {"p/lina@example.com": {"pinned": true, "name": "Lina", "section": 1}}}}`.
//! A chat is named by its key without the account's id. Mail and the store know nothing of it, and
//! a chat whose mail is gone keeps its choices for when mail comes again.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::names;

/// The most characters of a name that the person gives.
const LONGEST: usize = 80;

/// A section that the person made.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Own {
    /// From 1.
    pub id: u32,
    pub name: String,
    #[serde(default)]
    pub closed: bool,
}

/// What the person chose for one chat.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct Choice {
    pub pinned: bool,
    /// The person's own name for the chat; empty without one.
    pub name: String,
    /// The [`Own`] section; 0 for none.
    pub section: u32,
}

/// One change, as QML writes it: `{"pin": true}`, `{"add": "Work"}`, `{"move": [1, -1]}`.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Change {
    Pin(bool),
    /// An empty name gives the chat the names of its people again.
    Name(String),
    /// Into the section; 0 gives the chat back to People, Groups or Automated.
    Place(u32),
    /// A new section with the chat in it. A name that a section has already means that section.
    Add(String),
    Rename(u32, String),
    /// By so many places, down when it is more than 0.
    Move(u32, i32),
    Fold(u32, bool),
    /// Its chats go back to where they came from.
    Remove(u32),
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Arrangement {
    sections: Vec<Own>,
    /// By the key that names the account in the settings, then by chat.
    chats: BTreeMap<String, BTreeMap<String, Choice>>,
}

/// A name that the person gives.
fn named(name: &str) -> String {
    let short: String = names::clean(name).chars().take(LONGEST).collect();
    short.trim_end().to_owned()
}

/// A name for a chat. One that reads as an address is none: it could name somebody who does not
/// get the mail.
fn chat_name(name: &str) -> String {
    let name = named(name);
    if names::reads_as_address(&name) {
        return String::new();
    }
    name
}

impl Arrangement {
    /// What the settings hold. A part that cannot be read is left out.
    pub fn parse(text: &str) -> Self {
        let mut all: Value = serde_json::from_str(text).unwrap_or_default();
        let mut made = Self::default();
        for own in all["sections"].as_array().into_iter().flatten() {
            let Ok(mut own) = Own::deserialize(own) else {
                continue;
            };
            own.name = named(&own.name);
            if own.id > 0 && !own.name.is_empty() && made.section(own.id).is_none() {
                made.sections.push(own);
            }
        }
        if let Some(Value::Object(accounts)) = all.get_mut("chats").map(Value::take) {
            for (account, chats) in accounts {
                let Value::Object(chats) = chats else {
                    continue;
                };
                let chats = chats.into_iter().filter_map(|(key, choice)| {
                    let mut choice = Choice::deserialize(choice).ok()?;
                    choice.name = chat_name(&choice.name);
                    Some((key, choice))
                });
                made.chats.insert(account, chats.collect());
            }
        }
        made.tidy();
        made
    }

    pub fn to_text(&self) -> String {
        json!({ "sections": self.sections, "chats": self.chats }).to_string()
    }

    /// Adds what another computer has. `here` gives an account of it the key of that account on this
    /// one. A chat with a choice here keeps it, and a section with a name that is here is that one.
    pub fn join(&mut self, other: &Self, here: impl Fn(&str) -> Option<String>) {
        let mut ids = BTreeMap::new();
        for own in &other.sections {
            ids.insert(own.id, self.section_named(&own.name, own.closed));
        }
        for (account, chats) in &other.chats {
            let Some(account) = here(account) else {
                continue;
            };
            let known = self.chats.entry(account).or_default();
            for (key, choice) in chats {
                known.entry(key.clone()).or_insert_with(|| Choice {
                    section: ids.get(&choice.section).copied().unwrap_or(0),
                    ..choice.clone()
                });
            }
        }
        self.tidy();
    }

    /// The id of the section with this name, which is made when there is none.
    fn section_named(&mut self, name: &str, closed: bool) -> u32 {
        let look = names::look(name);
        if let Some(own) = self.sections.iter().find(|s| names::look(&s.name) == look) {
            return own.id;
        }
        let id = (self.sections.iter().map(|s| s.id).max()).map_or(1, |id| id.saturating_add(1));
        self.sections.push(Own {
            id,
            name: name.to_owned(),
            closed,
        });
        id
    }

    /// The person's sections, in their order.
    pub fn sections(&self) -> &[Own] {
        &self.sections
    }

    fn section(&self, id: u32) -> Option<&Own> {
        self.sections.iter().find(|s| s.id == id)
    }

    /// The choices for a chat with these keys: a merged chat has those of each chat in it, and the
    /// first one that has a name or a section gives it.
    pub fn of(&self, account: &str, keys: &[&str]) -> Choice {
        let mut found = Choice::default();
        let Some(chats) = self.chats.get(account) else {
            return found;
        };
        for choice in keys.iter().filter_map(|k| chats.get(*k)) {
            found.pinned |= choice.pinned;
            if found.name.is_empty() {
                found.name.clone_from(&choice.name);
            }
            if found.section == 0 {
                found.section = choice.section;
            }
        }
        found
    }

    /// Makes one change. `chat` is the account and the keys of the chat that it is about; a change
    /// of a chat without one does nothing.
    pub fn change(&mut self, chat: Option<(&str, &[&str])>, change: Change) {
        match change {
            Change::Pin(on) => self.set(chat, |c| c.pinned, |c, first| c.pinned = on && first),
            Change::Name(name) => {
                let name = chat_name(&name);
                self.set(
                    chat,
                    |c| !c.name.is_empty(),
                    |c, first| c.name = if first { name.clone() } else { String::new() },
                );
            }
            Change::Place(id) => self.place(chat, id),
            Change::Add(name) => {
                let name = named(&name);
                if name.is_empty() {
                    return;
                }
                let id = self.section_named(&name, false);
                self.place(chat, id);
            }
            Change::Rename(id, name) => {
                let name = named(&name);
                if let Some(own) = self.sections.iter_mut().find(|s| s.id == id)
                    && !name.is_empty()
                {
                    own.name = name;
                }
            }
            Change::Move(id, by) => {
                if let Some(at) = self.sections.iter().position(|s| s.id == id) {
                    let last = self.sections.len() - 1;
                    let to = at.saturating_add_signed(by as isize).min(last);
                    let own = self.sections.remove(at);
                    self.sections.insert(to, own);
                }
            }
            Change::Fold(id, closed) => {
                if let Some(own) = self.sections.iter_mut().find(|s| s.id == id) {
                    own.closed = closed;
                }
            }
            Change::Remove(id) => self.sections.retain(|s| s.id != id),
        }
        self.tidy();
    }

    /// A pinned chat shows on top, not in its section: a move also takes the pin off, so that the
    /// person sees where the chat went.
    fn place(&mut self, chat: Option<(&str, &[&str])>, id: u32) {
        self.set(chat, |c| c.pinned, |c, _| c.pinned = false);
        self.set(
            chat,
            |c| c.section > 0,
            |c, first| c.section = if first { id } else { 0 },
        );
    }

    /// Writes one choice of a chat. In a merged chat one address keeps it, the one that `has` it
    /// already, so Separate gives it back to that chat.
    fn set(
        &mut self,
        chat: Option<(&str, &[&str])>,
        has: impl Fn(&Choice) -> bool,
        put: impl Fn(&mut Choice, bool),
    ) {
        let Some((account, keys)) = chat else {
            return;
        };
        let chats = self.chats.entry(account.to_owned()).or_default();
        let known = keys.iter().position(|k| chats.get(*k).is_some_and(&has));
        for (i, key) in keys.iter().enumerate() {
            let choice = chats.entry((*key).to_owned()).or_default();
            put(choice, i == known.unwrap_or(0));
        }
    }

    /// No chat in a section that is not there, and nothing about a chat without a choice.
    fn tidy(&mut self) {
        let ids: Vec<u32> = self.sections.iter().map(|s| s.id).collect();
        for chats in self.chats.values_mut() {
            for choice in chats.values_mut() {
                if !ids.contains(&choice.section) {
                    choice.section = 0;
                }
            }
            chats.retain(|_, c| *c != Choice::default());
        }
        self.chats.retain(|_, chats| !chats.is_empty());
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const ME: &str = "[1,\"me@example.com\"]";
    const LINA: &str = "p/lina@example.com";
    const HOME: &str = "p/lina@home.example";

    fn change(a: &mut Arrangement, keys: &[&str], change: &str) {
        a.change(Some((ME, keys)), serde_json::from_str(change).unwrap());
        assert_eq!(Arrangement::parse(&a.to_text()), *a, "it reads back");
    }
    fn names(a: &Arrangement) -> Vec<&str> {
        a.sections().iter().map(|s| s.name.as_str()).collect()
    }

    #[test]
    fn a_chat_has_a_pin_a_name_and_a_section() {
        let mut a = Arrangement::default();
        change(&mut a, &[LINA], r#"{"add":"Friends"}"#);
        change(&mut a, &[LINA], r#"{"name":"  Lina\nfrom work "}"#);
        change(&mut a, &[LINA], r#"{"pin":true}"#);
        let lina = a.of(ME, &[LINA]);
        assert_eq!(
            (lina.pinned, lina.name.as_str(), lina.section),
            (true, "Lina from work", 1)
        );
        assert_eq!(a.of(ME, &[HOME]), Choice::default());
        assert_eq!(a.of("[2,\"me@example.com\"]", &[LINA]), Choice::default());
        change(&mut a, &[LINA], r#"{"place":1}"#);
        assert!(!a.of(ME, &[LINA]).pinned, "a move is seen");
        change(&mut a, &[LINA], r#"{"place":0}"#);
        change(&mut a, &[LINA], r#"{"name":""}"#);
        assert_eq!(a.of(ME, &[LINA]), Choice::default());
        assert!(a.chats.is_empty(), "nothing stays of it");
    }

    #[test]
    fn a_name_is_never_an_address() {
        let mut a = Arrangement::default();
        change(&mut a, &[LINA], r#"{"name":"omar@example.org"}"#);
        assert_eq!(a, Arrangement::default());
        let text = json!({ "chats": { ME: { LINA: { "name": "Omar <omar@example.org>" } } } });
        assert_eq!(
            Arrangement::parse(&text.to_string()),
            Arrangement::default()
        );
        change(
            &mut a,
            &[LINA],
            &json!({ "name": "é".repeat(500) }).to_string(),
        );
        assert_eq!(a.of(ME, &[LINA]).name.chars().count(), LONGEST);
    }

    #[test]
    fn sections_are_named_ordered_folded_and_removed() {
        let mut a = Arrangement::default();
        for name in ["Work", "Friends", "Club"] {
            change(&mut a, &[], &json!({ "add": name }).to_string());
        }
        change(&mut a, &[LINA], r#"{"add":"friends"}"#);
        assert_eq!(names(&a), ["Work", "Friends", "Club"], "no second one");
        change(&mut a, &[], r#"{"move":[3,-1]}"#);
        assert_eq!(names(&a), ["Work", "Club", "Friends"]);
        change(&mut a, &[], r#"{"move":[1,9]}"#);
        change(&mut a, &[], r#"{"move":[3,-9]}"#);
        assert_eq!(names(&a), ["Club", "Friends", "Work"]);
        change(&mut a, &[], r#"{"rename":[1,"Office"]}"#);
        change(&mut a, &[], r#"{"rename":[2," "]}"#);
        change(&mut a, &[], r#"{"fold":[1,true]}"#);
        assert_eq!(names(&a), ["Club", "Friends", "Office"]);
        assert!(a.sections()[2].closed && !a.sections()[0].closed);
        change(&mut a, &[HOME], r#"{"pin":true}"#);
        change(&mut a, &[], r#"{"remove":2}"#);
        assert_eq!(names(&a), ["Club", "Office"]);
        assert_eq!(a.of(ME, &[LINA]), Choice::default(), "its chat goes back");
        assert!(a.of(ME, &[HOME]).pinned, "another chat keeps its choice");
    }

    #[test]
    fn a_merged_chat_has_the_choices_of_its_chats_and_gives_them_back() {
        let mut a = Arrangement::default();
        change(&mut a, &[HOME], r#"{"pin":true}"#);
        change(&mut a, &[HOME], r#"{"name":"Lina"}"#);
        let both = [LINA, HOME];
        assert!(a.of(ME, &both).pinned && a.of(ME, &both).name == "Lina");
        change(&mut a, &both, r#"{"name":"Lina H"}"#);
        assert_eq!(a.of(ME, &[HOME]).name, "Lina H");
        assert_eq!(a.of(ME, &[LINA]).name, "", "one name, for one address");
        change(&mut a, &[LINA], r#"{"pin":true}"#);
        change(&mut a, &both, r#"{"pin":false}"#);
        assert!(!a.of(ME, &[LINA]).pinned && !a.of(ME, &[HOME]).pinned);
        change(&mut a, &both, r#"{"add":"Friends"}"#);
        assert_eq!(a.of(ME, &both).section, 1);
        change(&mut a, &both, r#"{"name":""}"#);
        change(&mut a, &both, r#"{"place":0}"#);
        assert!(a.chats.is_empty());
    }

    #[test]
    fn what_another_computer_has_joins_and_the_choices_here_stay() {
        let mut here = Arrangement::default();
        change(&mut here, &[LINA], r#"{"name":"Sister"}"#);
        change(&mut here, &[], r#"{"add":"Club"}"#);
        change(&mut here, &[], r#"{"add":"Work"}"#);
        let mut other = Arrangement::default();
        change(&mut other, &[HOME], r#"{"add":"work"}"#);
        change(&mut other, &[LINA], r#"{"name":"Boss"}"#);
        change(&mut other, &["p/omar@example.org"], r#"{"add":"Friends"}"#);
        let mut none = here.clone();
        none.join(&other, |_| None);
        assert!(none.chats == here.chats, "an account that is not here");
        here.join(&other, |key| (key == ME).then(|| ME.to_owned()));
        assert_eq!(names(&here), ["Club", "Work", "Friends"]);
        assert_eq!(here.of(ME, &[LINA]).name, "Sister");
        assert_eq!(here.of(ME, &[HOME]).section, 2, "the Work that is here");
        assert_eq!(here.of(ME, &["p/omar@example.org"]).section, 3);
    }

    #[test]
    fn a_broken_value_changes_nothing() {
        for text in [
            "",
            "{",
            "[]",
            "null",
            "7",
            r#"{"sections":7,"chats":7}"#,
            r#"{"sections":[7,{"id":0,"name":"a"},{"id":-1,"name":"a"},{"id":1,"name":" "}],
                "chats":{"a":7,"b":{"c":7,"d":{"section":4},"e":{"pinned":"yes"}}}}"#,
        ] {
            assert_eq!(Arrangement::parse(text), Arrangement::default(), "{text}");
        }
        let twice = r#"{"sections":[{"id":1,"name":"a"},{"id":1,"name":"b"}]}"#;
        assert_eq!(names(&Arrangement::parse(twice)), ["a"]);
        let mut a = Arrangement::parse(twice);
        a.change(None, Change::Pin(true));
        a.change(None, Change::Remove(9));
        a.change(None, Change::Move(9, 1));
        assert_eq!(a, Arrangement::parse(twice));
    }
}
