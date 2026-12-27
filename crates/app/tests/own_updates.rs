//! This fork must never replace itself with a release of the original project, which has no chat
//! mode, and must not send its problem reports there.

#[test]
fn no_update_or_report_goes_to_the_original() {
    for (file, text) in [
        ("updater.rs", include_str!("../src/updater.rs")),
        ("updates.rs", include_str!("../src/updates.rs")),
        ("diagnostics.rs", include_str!("../src/diagnostics.rs")),
        ("UpdateStatus.qml", include_str!("../qml/UpdateStatus.qml")),
    ] {
        assert!(
            !text.contains("daedlock/"),
            "{file} names the original's repository"
        );
    }
}
