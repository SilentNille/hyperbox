# T-019: The Rust gate passes on this Mac

- **Priority**: P1
- **Importance**: Medium
- **Complexity**: S (small)
- **Depends on**: T-002

## Goal
`hb.py gate` can pass clippy and the Rust tests on this Mac.

## Tasks
- [ ] clippy `collapsible_if` in `crates/desktop/src/notifications/macos.rs:388`.
- [ ] `crates/graph/examples/probe.rs` does not compile on macOS (`hyperbox_auth::SecretService`).
- [ ] Tests that fail on `main`: `hyperbox-auth::accept_error an_accept_error_does_not_end_the_sign_in`, `hyperbox-imap::servers notify::a_decompression_bomb_is_refused`, `hyperbox-ai run::tests::run_short_with_stderr_kills_child_process_group_on_timeout`, `hyperbox text_editor::session::tests::a_huge_file_stops_the_session`.
- [ ] Flaky: six `hyperbox-ai::antigravity` tests pass only on the retry; `opencode::tests::run_models_cli_does_not_retry_on_timeout` failed once under load and passed alone; `hyperbox-ical` `costly_rules_and_zones_end_within_100_ms` failed once under load and passed on the retry; `tst_BookingResumeFlow` failed once in `qml_tests` and passed in a full `hb.py qmltest --all`.
- [ ] `hyperbox::qml qml_tests` in nextest needs about 5 minutes and is stopped after 120 s.

## Done when
- [ ] `hb.py gate --step fmt`, `--step clippy` and `--step test` pass, or each exception has a written reason.

## Log
