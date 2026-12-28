# T-011: HTML mail quality

- **Priority**: P1
- **Importance**: High
- **Complexity**: L (large)
- **Depends on**: T-006

## Goal
Previews read cleanly, and designed mail looks right when opened.

## Tasks
- [x] Check previews for left-over HTML, tracking text and quoted replies.
- [x] Render the public templates of `tools/fidelity` and look at the worst results.
- [x] Fix clear faults with a test each; list the rest in this ticket.

## Done when
- [x] The worst results before and after are in this ticket's log.

## Log
- **Previews, for every new mail (Classic too)**, `crates/mime/src/snippet.rs`: all named characters (`&uuml;`, `&euro;`) and Windows-1252 numbers decode; a `>` inside an attribute and HTML in the text part leave nothing behind; more padding characters go; `<https://…>`, `[image: …]`, `[cid:…]` and lines of `****` go, a very long link shows its host only; German and Outlook reply headers end the text.
- **Previews, chat only**: `chat_line` cleans the stored line when the chat list and the timeline read it, so old mail and the previews that Gmail, Outlook and JMAP make are clean too, also when the quote is on the same line. No stored data changes.
- **Templates**: 16 of 24 rendered and compared with Chrome; the 8 others (sendwithus) are gone from their address (404), so `run.py fetch` stops there. The driver did not run at all: repaired, and it now saves the whole page.
- **Worst before, after** (Classic too, same renderer): Cerberus (3 templates), lists 40 px too far right, now as in Chrome. Airmail, a repeated header image drawn once and the button without its gradient, now as in Chrome. All 16 are now within 0.6 % of Chrome with the same height (1 px off in Airmail). The scores before are not comparable: the captures were cut at the screen height.
- **Checks**: 19 snippet tests (one with 2 MB of broken HTML), 30 app tests (`chat_book`, `staged`, `plain`), `tst_MailDocumentDesigned` (new), `tst_MailDocument`, `-Images`, `-Textures` passed. No capture of a chat: nothing new to see.
- **Not fixed**: a forward without own text has an empty preview; "View in browser" lines and text hidden for phones stay in it; reply headers in other languages than English and German stay; a tiled background has square corners.
- **To test at the end**: Classic compare of the mail list (new previews) and of open mails with lists or background images; previews of real German, Outlook and Gmail replies and of newsletters; designed mail in the narrow thread pane (only 800 px was compared) and in dark; a very large newsletter.
- **Final test, 2026-12-28**: Classic captures are byte-equal with the baseline in both themes. On a store file: previews of made-up German, Outlook and Gmail replies are clean, a mail with lists and a background image is right in the narrow dark pane, a mail of 9,000 rows opened. Not tested: real newsletters.
