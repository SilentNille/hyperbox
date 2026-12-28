//! The names of mail addresses as the app shows them. The sender writes the name, so it may hold
//! characters that hide the address beside it or that turn it around.

/// A name on one line: no control characters, no characters that change the direction of the text
/// or that show nothing, and one space between its words.
pub fn clean(name: &str) -> String {
    let shown: String = name
        .chars()
        .filter(|&c| !unseen(c))
        .map(|c| if c.is_control() || blank(c) { ' ' } else { c })
        .collect();
    shown.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Whether a name could be read as an address: `Lina <lina@example.com>`.
pub fn reads_as_address(name: &str) -> bool {
    name.contains([
        '@', '\u{FE6B}', '\u{FF20}', '<', '>', '\u{FF1C}', '\u{FF1E}',
    ])
}

/// The name as people tell it from another one: no letter case, and without the commas and the
/// characters of no width that nobody sees, the joiners and variation selectors too.
pub fn look(name: &str) -> String {
    let seen: String = clean(name)
        .chars()
        .filter(|&c| {
            !matches!(c, ',' | ';' | '\u{060C}' | '\u{061B}' | '\u{3001}' | '\u{FF0C}' | '\u{FF1B}'
                | '\u{200C}' | '\u{200D}' | '\u{180B}'..='\u{180F}' | '\u{FE00}'..='\u{FE0F}'
                | '\u{E0100}'..='\u{E01EF}')
        })
        .collect();
    let words: Vec<&str> = seen.split_whitespace().collect();
    words.join(" ").to_lowercase()
}

/// Direction marks, and characters of no width. The joiners stay: Persian and Hindi names need them.
fn unseen(c: char) -> bool {
    matches!(c, '\u{00AD}' | '\u{034F}' | '\u{061C}' | '\u{180E}' | '\u{200B}' | '\u{200E}' | '\u{200F}'
        | '\u{202A}'..='\u{202E}' | '\u{2060}'..='\u{206F}' | '\u{FEFF}' | '\u{FFF9}'..='\u{FFFB}'
        | '\u{E0000}'..='\u{E007F}')
}

/// Letters and symbols that look like a space.
fn blank(c: char) -> bool {
    matches!(
        c,
        '\u{115F}' | '\u{1160}' | '\u{2800}' | '\u{3164}' | '\u{FFA0}'
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_name_that_people_use_stays_as_it_is() {
        for name in [
            "Lina Haddad",
            "Haddad, Lina",
            "Kevin @ Linear",
            "Zoë O’Neill-Smith (Sales) 🚀",
            "محمد علی\u{200C}زاده",
            "क्\u{200D}ष",
            "山田 太郎",
            "\u{1F469}\u{200D}\u{1F4BB} Ada",
        ] {
            assert_eq!(clean(name), name);
        }
    }

    #[test]
    fn a_name_has_no_character_that_hides_or_turns_the_text_beside_it() {
        assert_eq!(clean("  Lina \t\u{A0}\u{3000} Haddad\u{A0}"), "Lina Haddad");
        assert_eq!(
            clean("Lina\r\nKarim\u{2028}Omar\u{85}Ede\0"),
            "Lina Karim Omar Ede"
        );
        assert_eq!(
            clean("\u{202E}\u{2067}Li\u{200B}na\u{2069}\u{202C}\u{200F}\u{E0041}"),
            "Lina"
        );
        assert_eq!(clean("Lina\u{3164}\u{2800}\u{115F}Haddad"), "Lina Haddad");
        assert_eq!(clean("\u{200E}\u{2800} \u{FEFF}"), "");
    }

    #[test]
    fn a_name_with_an_address_reads_as_one() {
        for name in [
            "lina@example.com",
            "Lina <lina>",
            "lina＠example.com",
            "Kevin @ Linear",
        ] {
            assert!(reads_as_address(name), "{name}");
        }
        for name in ["Lina Haddad", "Booking.com", "Haddad, Lina"] {
            assert!(!reads_as_address(name), "{name}");
        }
    }
}
