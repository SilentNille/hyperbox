//! The snippet: the start of a body as one short line for a mail list.

use std::borrow::Cow;

use hyperbox_core::contract::model::MessageBody;
use mail_parser::decoders::html::add_html_token;

/// At most this many characters (the contract's `MessageMeta::snippet`).
const MAX_CHARS: usize = 200;

/// The start of the body as one line of at most 200 characters. Uses the text part, else the
/// HTML part without its tags. Skips quoted lines (`> …`) and HTML block quotes, and stops at a
/// signature (`-- `), a reply header ("On … wrote:", "Am … schrieb …:") after the reply, or a
/// forwarded original. A reply header before any text is skipped: the reply is below the quote.
/// The address behind a link's text (`Shop <https://…>`) is left out.
pub fn snippet(body: &MessageBody) -> String {
    let source = match (&body.text, &body.html) {
        // Some mailers put their HTML in the text part too.
        (Some(text), _) if is_html(text) => Cow::Owned(html_text(text)),
        // Text parts that tools made from HTML can keep its references (`&nbsp;`).
        (Some(text), _) if !text.trim().is_empty() && text.contains('&') => {
            Cow::Owned(decode_entities(text))
        }
        (Some(text), _) if !text.trim().is_empty() => Cow::Borrowed(text.as_str()),
        (_, Some(html)) => Cow::Owned(html_text(html)),
        _ => return String::new(),
    };
    words(&source)
}

/// A stored snippet as a chat shows it. Gmail, Graph and JMAP make their own, with the quoted
/// reply on the same line and the padding of the mail in it; one stored by an older version can
/// have what [`snippet`] now leaves out.
pub fn chat_line(stored: &str) -> String {
    let text = if is_html(stored) {
        html_text(stored)
    } else {
        decode_entities(stored)
    };
    let mut line = words(&text);
    if let Some(end) = inline_quote(&line) {
        line.truncate(end);
    } else if stored.chars().count() >= MAX_CHARS && line.chars().count() < MAX_CHARS {
        // The end of a full line can be a part of a word: it goes, unless it was padding.
        if let Some((start, last)) = line.rsplit_once(' ')
            && stored.ends_with(last)
        {
            line = format!("{start}…");
        }
    }
    line
}

/// [`one_line`] without link addresses, or with them when there is nothing else.
fn words(text: &str) -> String {
    let line = one_line(text, false);
    if line.is_empty() {
        one_line(text, true)
    } else {
        line
    }
}

/// Joins the words of the lines that a person wrote, up to [`MAX_CHARS`].
fn one_line(text: &str, links: bool) -> String {
    let lines: Vec<&str> = text.lines().map(str::trim).collect();
    let mut out = String::new();
    let mut chars = 0;
    let mut n = 0;
    while let Some(&line) = lines.get(n) {
        if ends_the_reply(line) || (!out.is_empty() && original_header(&lines[n..])) {
            break;
        }
        let header = attribution(&lines, n);
        if header > 0 {
            // Text before it is the reply (top-posting). With none yet, the reply is below
            // the quote (bottom-posting): skip the header and the quoted lines.
            if !out.is_empty() {
                break;
            }
            n += header;
            continue;
        }
        n += 1;
        if line.starts_with('>') {
            continue;
        }
        let line = if links {
            Cow::Borrowed(line)
        } else {
            without_links(line)
        };
        for word in line.split_whitespace() {
            let word: String = word.chars().filter(|c| !invisible(*c)).collect();
            if word.is_empty() || is_rule(&word) {
                continue;
            }
            let word = short_link(&word);
            if !out.is_empty() {
                out.push(' ');
                chars += 1;
            }
            out.push_str(word);
            chars += word.chars().count();
            if chars >= MAX_CHARS {
                return truncate(out);
            }
        }
    }
    out
}

/// How many lines the reply header at line `n` has ("On Mon, 9 Nov 2026, Lina wrote:", "Am
/// 09.11.2026 um 09:41 schrieb Lina:"), 0 when there is none. It starts with "On " or "Am " and
/// can wrap, or it comes before a quoted line. "Here is what Lina wrote:" in a person's own text
/// is not one.
fn attribution(lines: &[&str], n: usize) -> usize {
    if lines[n].starts_with("On ") || lines[n].starts_with("Am ") {
        let mut header = String::new();
        for (more, line) in lines[n..].iter().take(3).enumerate() {
            header.push_str(line);
            let english = header.ends_with("wrote:") && (more < 2 || dated(&header));
            let german = header.ends_with(':') && header.contains(" schrieb") && dated(&header);
            if english || german {
                return more + 1;
            }
            header.push(' ');
        }
    }
    let wrote =
        lines[n].ends_with("wrote:") || (lines[n].ends_with(':') && lines[n].contains(" schrieb"));
    let quoted = || {
        lines[n + 1..]
            .iter()
            .find(|line| !line.is_empty())
            .is_some_and(|next| next.starts_with('>'))
    };
    usize::from(wrote && quoted())
}

/// Outlook's header of the mail that a reply is to: "From:" and soon "Sent:".
fn original_header(lines: &[&str]) -> bool {
    let is = |line: &str, names: &[&str]| {
        let line = line.trim_start_matches('*');
        names.iter().any(|name| line.starts_with(name))
    };
    is(lines[0], &["From:", "Von:"])
        && (lines[1..].iter().filter(|line| !line.is_empty()).take(3))
            .any(|line| is(line, &["Sent:", "Date:", "Gesendet:", "Datum:"]))
}

/// A date or a time in digits: what a reply header has and a sentence seldom does.
fn dated(text: &str) -> bool {
    has_year(text)
        || text.as_bytes().windows(3).any(|w| {
            w[0].is_ascii_digit() && matches!(w[1], b':' | b'.' | b'/') && w[2].is_ascii_digit()
        })
}

fn has_year(text: &str) -> bool {
    text.as_bytes()
        .windows(4)
        .any(|w| w.starts_with(b"20") && w[2].is_ascii_digit() && w[3].is_ascii_digit())
}

/// Where the text before a quote ends in a line that has both ("Yes. On Mon, 9 Nov 2026 at
/// 09:41, Lina <…> wrote: > Is 9 good?").
fn inline_quote(line: &str) -> Option<usize> {
    let cut = line.chars().count() >= MAX_CHARS - 20;
    line.match_indices(' ')
        .map(|(i, _)| i)
        .find(|i| starts_quote(&line[i + 1..], cut))
}

/// `cut`: the line is as long as a snippet can be, so the end of a header can be missing.
fn starts_quote(text: &str, cut: bool) -> bool {
    let header = |end: &str| match text.find(end) {
        Some(end) => dated(&text[..end]),
        None => cut && has_year(text) && text.contains(':'),
    };
    (text.starts_with("On ") && header(" wrote:"))
        || (text.starts_with("Am ") && header(" schrieb "))
        || (text.starts_with("From: ") && text.contains(" Sent: "))
        || (text.starts_with("Von: ") && text.contains(" Gesendet: "))
        || original_marker(text)
}

/// The line that mail apps write above a forwarded or quoted original.
fn original_marker(line: &str) -> bool {
    [
        "-----Original Message-----",
        "-----Ursprüngliche Nachricht-----",
        "---------- Forwarded message",
    ]
    .iter()
    .any(|marker| line.starts_with(marker))
}

/// A line after which the rest is not new text from the sender.
fn ends_the_reply(line: &str) -> bool {
    line == "--" || original_marker(line) || (line.len() >= 10 && line.bytes().all(|b| b == b'_'))
}

/// `line` without what a mailer writes for a link or an image next to its text:
/// `<https://…>`, `( https://… )`, `[image: Logo]`, `[cid:…]`.
fn without_links(line: &str) -> Cow<'_, str> {
    let mut out = String::new();
    let mut rest = line;
    let mut from = 0;
    while let Some(i) = rest[from..].find(['<', '(', '[']).map(|i| i + from) {
        let inside = &rest[i + 1..];
        let inside = inside.strip_prefix(' ').unwrap_or(inside);
        let open = rest.as_bytes()[i];
        let (close, image) = match open {
            b'<' => (b'>', false),
            b'(' => (b')', false),
            _ => (b']', true),
        };
        let link = ["http://", "https://", "mailto:"]
            .iter()
            .any(|scheme| inside.starts_with(scheme))
            || (image && (inside.starts_with("cid:") || inside.starts_with("image:")));
        // The next bracket of the kind ends it, so a line of open brackets is read once.
        let end = link
            .then(|| rest[i + 1..].bytes().position(|b| b == close || b == open))
            .flatten()
            .map(|end| i + 1 + end)
            .filter(|end| rest.as_bytes()[*end] == close);
        match end {
            Some(end) => {
                out.push_str(&rest[..i]);
                out.push(' ');
                rest = &rest[end + 1..];
                from = 0;
            }
            None => from = i + 1,
        }
    }
    if out.is_empty() {
        return Cow::Borrowed(rest);
    }
    out.push_str(rest);
    Cow::Owned(out)
}

/// A line drawn with characters (`*****`, `=====`).
fn is_rule(word: &str) -> bool {
    word.len() >= 4
        && word.starts_with(['*', '=', '-', '_', '~', '#'])
        && word.bytes().all(|b| b == word.as_bytes()[0])
}

/// The host of a link that is too long to read, else `word`.
fn short_link(word: &str) -> &str {
    let host = ["https://", "http://"]
        .iter()
        .find_map(|scheme| word.strip_prefix(scheme))
        .filter(|_| word.len() > 60)
        .and_then(|rest| rest.split(['/', '?', '#']).next());
    host.filter(|host| !host.is_empty()).unwrap_or(word)
}

/// Zero-width and soft characters that mailers use to pad preview text.
fn invisible(c: char) -> bool {
    matches!(
        c,
        '\u{00AD}'
            | '\u{034F}'
            | '\u{061C}'
            | '\u{115F}'
            | '\u{1160}'
            | '\u{180E}'
            | '\u{200B}'..='\u{200F}'
            | '\u{202A}'..='\u{202E}'
            | '\u{2060}'..='\u{206F}'
            | '\u{2800}'
            | '\u{3164}'
            | '\u{FEFF}'
            | '\u{FFA0}'
            | '\u{FFFC}'
    )
}

fn truncate(text: String) -> String {
    match text.char_indices().nth(MAX_CHARS) {
        Some((end, _)) => text[..end].trim_end().to_string(),
        None => text,
    }
}

/// The text is an HTML document or a part of one.
fn is_html(text: &str) -> bool {
    let text = text.trim_start();
    let starts = |tag: &str| {
        text.get(..tag.len())
            .is_some_and(|t| t.eq_ignore_ascii_case(tag))
    };
    starts("<html") || starts("<!doctype") || (starts_tag(text) && text.contains("</"))
}

/// The text of an HTML document, with a line break for each block. Drops the content of
/// `head`, `style`, `script` and `title`, comments, and block quotes (quoted replies).
fn html_text(html: &str) -> String {
    let mut out = String::with_capacity(html.len() / 2);
    let mut hidden: Option<String> = None;
    let mut quotes = 0usize;
    let mut rest = html;
    let mut quoted_values = true;
    while !rest.is_empty() {
        if let Some(after) = rest.strip_prefix("<!--") {
            rest = after.find("-->").map_or("", |i| &after[i + 3..]);
            continue;
        }
        if starts_tag(rest) {
            let end = tag_end(rest, &mut quoted_values);
            let inner = rest[1..end].trim_end_matches('>');
            rest = &rest[end..];
            let closing = inner.starts_with('/');
            let name = tag_name(inner);
            if let Some(open) = &hidden {
                // A head that is never closed ends where the body starts.
                if (closing && name == *open) || (open == "head" && name == "body") {
                    hidden = None;
                }
                continue;
            }
            match name.as_str() {
                "head" | "style" | "script" | "title" if !closing => hidden = Some(name),
                "blockquote" => {
                    quotes = if closing {
                        quotes.saturating_sub(1)
                    } else {
                        quotes + 1
                    };
                    out.push('\n');
                }
                "br" | "p" | "div" | "tr" | "td" | "th" | "li" | "table" | "hr" | "h1" | "h2"
                | "h3" | "h4" | "h5" | "h6" => out.push('\n'),
                _ => {}
            }
            continue;
        }
        // Text runs to the next tag; a `<` that starts no tag is text.
        let first = rest.chars().next().map_or(1, char::len_utf8);
        let end = rest[first..].find('<').map_or(rest.len(), |i| i + first);
        if hidden.is_none() && quotes == 0 {
            push_decoded(&mut out, &rest[..end]);
        }
        rest = &rest[end..];
    }
    out
}

/// The length of the tag at the start of `text`. A `>` in a quoted value (`alt="a > b"`) does not
/// end it. After a value whose quote never ends, `quoted_values` is off and the next `>` ends each
/// tag: broken HTML stays fast.
fn tag_end(text: &str, quoted_values: &mut bool) -> usize {
    let first = || text.find('>').map_or(text.len(), |i| i + 1);
    if !*quoted_values {
        return first();
    }
    let mut quote = None;
    let mut value = false;
    for (i, b) in text.bytes().enumerate() {
        match quote {
            Some(open) if b == open => quote = None,
            Some(_) => {}
            None if b == b'>' => return i + 1,
            None if value && matches!(b, b'"' | b'\'') => quote = Some(b),
            None => {}
        }
        value = b == b'=' || (value && b.is_ascii_whitespace());
    }
    *quoted_values = false;
    first()
}

/// `<p`, `</p`, `<!doctype`: a tag, not a `<` in text.
fn starts_tag(text: &str) -> bool {
    let mut chars = text.chars();
    chars.next() == Some('<')
        && chars
            .next()
            .is_some_and(|c| c.is_ascii_alphabetic() || c == '/' || c == '!')
}

fn tag_name(inner: &str) -> String {
    inner
        .trim_start_matches('/')
        .chars()
        .take_while(char::is_ascii_alphanumeric)
        .map(|c| c.to_ascii_lowercase())
        .collect()
}

/// Appends `text` with its character references decoded (`&amp;`, `&#8217;`, `&#x2019;`).
fn push_decoded(out: &mut String, text: &str) {
    let mut rest = text;
    while let Some(i) = rest.find('&') {
        out.push_str(&rest[..i]);
        rest = &rest[i..];
        if let Some((c, len)) = reference(rest) {
            // `&#10;`, `&#0;`: a control character is not text for a one-line preview.
            if !c.is_control() {
                out.push(c);
            }
            rest = &rest[len..];
            continue;
        }
        out.push('&');
        rest = &rest[1..];
    }
    out.push_str(rest);
}

/// `text` with its character references decoded, double-escaped ones (`&amp;nbsp;`) too: plain
/// text that a tool made from HTML. Unknown and broken references stay as written.
pub fn decode_entities(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(i) = rest.find('&') {
        out.push_str(&rest[..i]);
        rest = &rest[i..];
        match reference(rest) {
            Some((c, len)) => {
                out.push(c);
                rest = &rest[len..];
            }
            None => {
                out.push('&');
                rest = &rest[1..];
            }
        }
    }
    out.push_str(rest);
    out
}

/// The character of the reference at the start of `s` (which starts with `&`) and its length.
/// A double-escaped reference (`&amp;nbsp;`, from HTML escaped twice) decodes to its character:
/// decoding stops after two rounds.
fn reference(s: &str) -> Option<(char, usize)> {
    let (c, len) = named(&s[1..])?;
    match c {
        '&' => Some(named(&s[1 + len..]).map_or((c, 1 + len), |(c, more)| (c, 1 + len + more))),
        _ => Some((c, 1 + len)),
    }
}

/// The character of `name;` at the start of `s`, and the length with the `;`.
fn named(s: &str) -> Option<(char, usize)> {
    let len = s
        .bytes()
        .take_while(|b| b.is_ascii_alphanumeric() || *b == b'#')
        .count();
    if len == 0 || s.as_bytes().get(len) != Some(&b';') {
        return None;
    }
    entity(&s[..len]).map(|c| (c, len + 1))
}

fn entity(name: &str) -> Option<char> {
    if let Some(number) = name.strip_prefix('#') {
        let code = match number.strip_prefix(['x', 'X']) {
            Some(hex) => u32::from_str_radix(hex, 16).ok()?,
            None => number.parse().ok()?,
        };
        // Mailers write the Windows-1252 number of these characters; browsers read them so.
        return match code {
            0x80 => Some('€'),
            0x85 => Some('…'),
            0x91 | 0x92 => Some('\''),
            0x93 | 0x94 => Some('"'),
            0x95 => Some('•'),
            0x96 => Some('–'),
            0x97 => Some('—'),
            0x99 => Some('™'),
            _ => char::from_u32(code),
        };
    }
    Some(match name {
        "nbsp" | "ensp" | "emsp" | "thinsp" => ' ',
        "amp" => '&',
        "lt" => '<',
        "gt" => '>',
        "quot" => '"',
        "apos" => '\'',
        "rsquo" | "lsquo" => '\'',
        "rdquo" | "ldquo" => '"',
        "ndash" => '–',
        "mdash" => '—',
        "hellip" => '…',
        "shy" => '\u{00AD}',
        "zwnj" => '\u{200C}',
        "zwj" => '\u{200D}',
        // `&uuml;`, `&euro;`: the full table, which gives an unknown reference back as it is.
        _ => {
            let mut text = String::new();
            add_html_token(&mut text, format!("&{name};").as_bytes(), false);
            let mut chars = text.chars();
            return chars.next().filter(|_| chars.next().is_none());
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn text(text: &str) -> String {
        snippet(&MessageBody {
            text: Some(text.into()),
            html: None,
            missing: false,
        })
    }

    fn html(html: &str) -> String {
        snippet(&MessageBody {
            text: None,
            html: Some(html.into()),
            missing: false,
        })
    }

    #[test]
    fn joins_lines_into_one() {
        assert_eq!(
            text("Hi Lina,\r\n\r\nThe gate  moved.\n"),
            "Hi Lina, The gate moved."
        );
    }

    #[test]
    fn double_escaped_references_decode() {
        // A school newsletter whose HTML was escaped twice.
        assert_eq!(
            html("<p>Term&amp;nbsp;starts Monday&amp;#39;s &amp;amp; AT&amp;T &amp;bogus;</p>"),
            "Term starts Monday's & AT&T &bogus;"
        );
        assert_eq!(
            text("Don&#39;t miss&amp;nbsp;it &amp;amp;amp; AT&T"),
            "Don't miss it &amp; AT&T"
        );
        assert_eq!(decode_entities("&amp;lt;b&amp;gt; & &;"), "<b> & &;");
    }

    #[test]
    fn stops_at_the_signature() {
        assert_eq!(text("See you.\n-- \nOmar\nExample Corp"), "See you.");
    }

    #[test]
    fn skips_the_quoted_reply() {
        let body = "Yes, 9 works.\n\nOn Mon, 9 Nov 2026 at 09:41, Lina <lina@example.com> wrote:\n> Is 9 good?\n";
        assert_eq!(text(body), "Yes, 9 works.");
        let wrapped = "Yes.\nOn Mon, 9 Nov 2026 at 09:41, Lina Haddad <\nlina@example.com> wrote:\n> Is 9 good?";
        assert_eq!(text(wrapped), "Yes.");
        assert_eq!(text("> old\nnew text"), "new text");
        // The quoted line can come after a blank line.
        assert_eq!(text("Ok.\nLina wrote:\n\n> Is 9 good?"), "Ok.");
    }

    #[test]
    fn a_reply_below_the_quote_is_the_snippet() {
        let bottom = "On Mon, 9 Nov 2026 at 09:41, Lina <lina@example.com> wrote:\n> Is 9 good?\n\nYes, 9 works.";
        assert_eq!(text(bottom), "Yes, 9 works.");
        let wrapped = "On Mon, 9 Nov 2026 at 09:41, Lina Haddad <\nlina@example.com> wrote:\n> Is 9 good?\nYes.";
        assert_eq!(text(wrapped), "Yes.");
    }

    #[test]
    fn wrote_in_a_persons_text_is_text() {
        let body = "Here's what Lina wrote:\nThe gate moved to B12.\n\nThanks";
        assert_eq!(
            text(body),
            "Here's what Lina wrote: The gate moved to B12. Thanks"
        );
    }

    #[test]
    fn stops_at_a_forwarded_original() {
        assert_eq!(text("FYI\n-----Original Message-----\nFrom: x"), "FYI");
        assert_eq!(
            text("FYI\n________________________________\nFrom: x"),
            "FYI"
        );
    }

    #[test]
    fn is_at_most_200_characters() {
        let long = "é".repeat(500);
        let s = text(&long);
        assert_eq!(s.chars().count(), 200);
        let words = "word ".repeat(100);
        assert!(text(&words).chars().count() <= 200);
        assert!(!text(&words).ends_with(' '));
    }

    #[test]
    fn strips_html() {
        let page = "<html><head><title>T</title><style>p{color:red}</style></head>\
            <body><!-- note --><p>Your order&nbsp;&amp; receipt</p><div>Total: &#36;12 &#x2014; paid</div>\
            <script>var a = '<p>';</script></body></html>";
        assert_eq!(html(page), "Your order & receipt Total: $12 — paid");
    }

    #[test]
    fn html_skips_block_quotes_and_padding() {
        let page = "<p>Sounds good&zwnj;&nbsp;&zwnj;</p><blockquote><p>Old text</p></blockquote>";
        assert_eq!(html(page), "Sounds good");
    }

    #[test]
    fn table_cells_are_separate_words() {
        let page =
            "<table><tr><th>Item</th><th>Price</th></tr><tr><td>Lamp</td><td>$12</td></tr></table>";
        assert_eq!(html(page), "Item Price Lamp $12");
    }

    #[test]
    fn references_to_controls_and_soft_hyphens_are_dropped() {
        assert_eq!(html("<p>a&#0;b&#x7;c&#10;d&#127;e</p>"), "abcde");
        assert_eq!(entity("shy"), Some('\u{00AD}'));
        assert_eq!(html("<p>pre&shy;view</p>"), "preview");
    }

    #[test]
    fn prefers_text_but_uses_html_when_text_is_blank() {
        let body = MessageBody {
            text: Some(" \n".into()),
            html: Some("<b>Bold</b> move".into()),
            missing: false,
        };
        assert_eq!(snippet(&body), "Bold move");
        assert_eq!(snippet(&MessageBody::default()), "");
    }

    #[test]
    fn a_reply_header_in_german_or_from_outlook_ends_the_reply() {
        for quote in [
            "Am Mo., 9. Nov. 2026 um 09:41 Uhr schrieb Lina Haddad <\nlina@example.com>:\n> Passt 9?",
            "Am 09.11.26 um 09:41 schrieb Lina:\n\nPasst 9?",
            "Von: Lina Haddad\nGesendet: Montag, 9. November 2026 09:41\nAn: Omar\nPasst 9?",
            "*From:* Lina\n*Sent:* Monday, 9 November 2026\nIs 9 good?",
        ] {
            assert_eq!(text(&format!("Ja, gern.\n\n{quote}")), "Ja, gern.");
        }
        assert_eq!(
            text("Am Montag schrieb ich folgendes:\nDas Tor ist zu."),
            "Am Montag schrieb ich folgendes: Das Tor ist zu."
        );
    }

    #[test]
    fn link_addresses_and_drawn_lines_are_left_out() {
        let mail = "[image: Logo]\n*******\nShop now<https://click.example.com/a?b=1> or view \
            ( https://example.com/view ) it\n=====\nThanks (all)";
        assert_eq!(text(mail), "Shop now or view it Thanks (all)");
        let long = format!("See https://docs.example.com/{}", "x".repeat(80));
        assert_eq!(text(&long), "See docs.example.com");
        assert_eq!(text("<https://example.com/a>"), "<https://example.com/a>");
    }

    #[test]
    fn html_left_overs_are_not_text() {
        assert_eq!(
            html("<img alt=\"a > b\"><p>Gr&uuml;&szlig;e &euro;5 it&#146;s</p>"),
            "Grüße €5 it's"
        );
        assert_eq!(text("<html><body><p>Hi</p></body></html>"), "Hi");
        assert_eq!(html("<head><style>p{}</style><body>Hi"), "Hi");
    }

    #[test]
    fn a_stored_line_ends_before_its_quote() {
        for (stored, shown) in [
            (
                "Yes. On Mon, Nov 9, 2026 at 9:41 AM Lina <lina@example.com> wrote: > Is 9 good?",
                "Yes.",
            ),
            ("Ja. Am 09.11.2026 um 09:41 schrieb Lina: Passt 9?", "Ja."),
            ("Ok Von: Lina Gesendet: Montag An: Omar", "Ok"),
            ("Sale \u{34f} \u{200c} \u{a0} \u{feff} \u{34f}", "Sale"),
            ("On Monday Lina wrote: hello", "On Monday Lina wrote: hello"),
        ] {
            assert_eq!(chat_line(stored), shown);
        }
        let cut = format!("{} On Mon, 9 Nov 2026 at 09:41, Lina <li", "a".repeat(160));
        assert_eq!(chat_line(&cut), "a".repeat(160));
    }

    #[test]
    fn broken_and_very_large_mail_stays_fast() {
        let start = std::time::Instant::now();
        for part in [
            "<a='\">",
            "<a",
            "<http://",
            "On \n",
            "(https://x",
            "&uuml",
            "wrote:\n\n",
        ] {
            let large = part.repeat(2_000_000 / part.len());
            let _ = (html(&large), text(&large));
        }
        assert!(start.elapsed().as_secs() < 20, "{:?}", start.elapsed());
    }

    #[test]
    fn broken_html_does_not_panic() {
        for page in [
            "<",
            "<p",
            "&",
            "&#;",
            "&#x110000;",
            "<!--",
            "<style>never closed",
            "a<b>&amp",
        ] {
            let _ = html(page);
        }
        assert_eq!(html("a < b"), "a < b");
    }
}
