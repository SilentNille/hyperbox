import QtQuick
import QtQuick.Layouts
import Hyperbox
import Hyperbox.Ui

// The closed part "Grouping" of Settings › Appearance › Mail view (docs/adr/0031): the switch of the
// further choices, and the rules and marks made so far, each with a way to take it back. A rule or a
// mark counts while the switch is off too.
//     ChatGrouping { appearance: root.appearance }
ColumnLayout {
    id: root

    // Main's `appearance` settings.
    property QtObject appearance: null
    property bool open: false
    // hyperbox_core::arrange and hyperbox_core::merges wrote them.
    readonly property var arrangement: read(appearance.chatArrangement)
    readonly property var merges: read(appearance.chatMerges)
    readonly property var rules: (arrangement.rules ?? []).map(r => ({ domain: r.domain, section: arrangement.sections?.find(s => s.id === r.section)?.name ?? "" }))
    // The key of an account in the settings is [id, "address"].
    readonly property var marks: [].concat(...Object.entries(merges.senders ?? {}).map(([account, marks]) =>
        Object.entries(marks).map(([email, kind]) => ({ account, own: JSON.parse(account)[1], email, automated: kind === "automated" }))))

    function read(text) {
        try { return JSON.parse(text) ?? {} } catch (e) { return {} }
    }
    function removeRule(domain) {
        appearance.chatArrangement = JSON.stringify(Object.assign({}, arrangement, { rules: arrangement.rules.filter(r => r.domain !== domain) }))
    }
    function removeMark(account, email) {
        const all = read(appearance.chatMerges)
        delete all.senders[account][email]
        appearance.chatMerges = JSON.stringify(all)
    }

    spacing: 0

    Rectangle {
        Layout.fillWidth: true
        Layout.leftMargin: 16
        Layout.rightMargin: 16
        implicitHeight: 1
        color: Theme.lineStrong
    }
    Button {
        objectName: "chatGroupingToggle"
        Layout.alignment: Qt.AlignLeft
        Layout.leftMargin: 16 - leftPadding
        Layout.topMargin: 8
        Layout.bottomMargin: 8
        variant: "ghost"; size: "sm"
        text: qsTr("Grouping")
        icon.name: "chevron-right"
        iconRotation: 90 * more.progress
        Accessible.description: root.open ? qsTr("Expanded") : qsTr("Collapsed")
        onClicked: root.open = !root.open
    }
    Disclosure {
        id: more
        Layout.fillWidth: true
        expanded: root.open
        sourceComponent: ColumnLayout {
            spacing: 0
            SettingRow {
                title: qsTr("More grouping choices")
                description: qsTr("Shows a grouping button over the chats. Their menus can then mark a sender as automated or as a person, send everyone from a domain to a section, merge a person across accounts and move a thread to another chat.")
                Switch {
                    objectName: "chatToolsSwitch"
                    text: qsTr("More grouping choices")
                    hideLabel: true
                    checked: root.appearance.chatTools
                    onToggled: root.appearance.chatTools = checked
                }
            }
            Repeater {
                model: root.rules
                SettingRow {
                    id: rule
                    required property var modelData
                    // The section's name is no description: that one reads markup.
                    title: qsTr("Everyone from %1 goes to %2").arg(modelData.domain).arg(modelData.section)
                    IconButton {
                        objectName: "chatRuleRemove"
                        size: "sm"
                        icon.name: "x"
                        text: qsTr("Remove the rule for %1").arg(rule.modelData.domain)
                        onClicked: root.removeRule(rule.modelData.domain)
                    }
                }
            }
            Repeater {
                model: root.marks
                SettingRow {
                    id: mark
                    required property var modelData
                    title: modelData.email
                    description: (modelData.automated ? qsTr("Marked as automated in %1") : qsTr("Marked as a person in %1")).arg(modelData.own)
                    IconButton {
                        objectName: "chatMarkRemove"
                        size: "sm"
                        icon.name: "x"
                        text: qsTr("Remove the mark of %1").arg(mark.modelData.email)
                        onClicked: root.removeMark(mark.modelData.account, mark.modelData.email)
                    }
                }
            }
        }
    }
}
