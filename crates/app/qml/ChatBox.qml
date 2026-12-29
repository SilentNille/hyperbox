import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Hyperbox
import Hyperbox.Ui

// The box under a chat (docs/adr/0031): a new mail to the chat's people from the chat's account.
// One row at first; with the keyboard in it or with a text it says who the mail goes to, who it is
// from and its subject, and it grows with the text. What it shows is the composition that ChatDrafts
// holds and sends (`message`), never a copy of its own.
//     ChatBox { drafts: compose.chats; chat: shell.chat; onExited: reason => messages.focus(reason) }
Item {
    id: root

    // The ChatDrafts.
    required property var drafts
    property var chat: null
    // The height the text may take before it scrolls.
    property real room: 240
    // Settings › Appearance › Enter key: Enter sends, and Shift Enter adds a line.
    property bool enterSends: false

    // The keyboard goes back to the messages.
    signal exited(int reason)

    // The composition of this chat, null with nothing written, and what the next mail is.
    readonly property var state: chat ? drafts.textOf(chat) : null
    readonly property var message: chat ? state ?? drafts.fresh(chat) : null
    readonly property bool sending: state !== null && drafts.flow.sends.submitting(state.key)
    // The saved text is on its way from the store.
    readonly property bool waits: chat !== null && drafts.waits(chat)
    readonly property string closed: state ? "" : chat?.closed ?? ""
    readonly property bool canSend: state !== null && state.text.trim() !== "" && !sending && !waits
    readonly property bool focused: area.activeFocus || subject.activeFocus
    readonly property bool open: held || state !== null
    // The addresses of a merged chat: the mail goes to one of them, and the person can choose which.
    readonly property var ways: chat?.addresses ?? []
    // They are in more than one account: then the account shows wherever the address does.
    readonly property bool across: new Set(ways.map(w => w.account)).size > 1
    readonly property string accountName: drafts.flow.account(message?.account ?? -1)?.name ?? ""
    readonly property alias addressMenu: addressMenu
    // The box is in use: the address that it shows stays, also before the first letter.
    readonly property bool held: holdsFocus || addressMenu.visible
    onHeldChanged: drafts.hold(chat, held)
    readonly property bool holdsFocus: {
        for (let item = Window.activeFocusItem; item; item = item.parent)
            if (item === root) return true
        return false
    }
    readonly property var people: message?.recipients ?? []
    readonly property string from: message ? drafts.flow.senderOf(message)?.address ?? "" : ""
    readonly property bool signed: message !== null
        && (state ? drafts.flow.signatureUse(state) : drafts.flow.signatureFor(message)) !== null
    // Every person with the address, not the first line only.
    property bool allPeople: false
    readonly property alias textArea: area
    readonly property alias subjectField: subject

    // The names that say who the people are, else their addresses.
    readonly property var labels: Format.whoLabels(people)
    function named(i) { return labels[i] === people[i].email ? labels[i] : people[i].email + " (" + labels[i] + ")" }
    function focusText(reason = Qt.OtherFocusReason) {
        area.forceActiveFocus(reason)
        area.cursorPosition = area.length
    }

    // The chat whose text the fields hold. A key pressed as the chat changes goes to that one.
    property var heldChat: null
    // The key of the composition whose text they hold (`state.key`), null with nothing written.
    property var heldText: null
    property bool filling: false
    property bool writing: false
    onChatChanged: follow()
    onStateChanged: follow()
    Component.onCompleted: follow()
    function follow() {
        if (writing) return
        const other = heldChat?.key !== chat?.key
        if (other) {
            // Letters that an input method still composes are the old chat's.
            if (area.preeditText !== "") Qt.inputMethod.commit()
            allPeople = false
            if (held) drafts.hold(chat, true)
        }
        filling = true
        if (other || heldText !== (state?.key ?? null)) {
            // A field forgets its undo steps only when its text changes: no undo may bring back the
            // words of another chat or of another mail.
            area.text = (state?.text ?? "") + " "
            subject.text = (state?.subject ?? "") + " "
        }
        heldChat = chat
        heldText = state?.key ?? null
        area.text = state?.text ?? ""
        subject.text = state?.subject ?? ""
        filling = false
    }
    function edited() {
        if (filling || !heldChat) return
        writing = true
        drafts.write(heldChat, { text: area.text, subject: subject.text })
        writing = false
        heldText = state?.key ?? null
    }
    function send() {
        if (canSend) drafts.send(state.chat)
    }
    // Not a KeyAction: the field takes a plain Enter before any shortcut. An input method that composes
    // takes its letters with Enter, and a key held down never sends.
    function pressed(event, composing) {
        if (!enterSends || composing || !Keymap.matches("compose.sendWithEnter", event)) return
        event.accepted = true
        if (!event.isAutoRepeat) send()
    }
    // The keys go to the messages while the mail is on its way, as from a reply: Z takes it back.
    // Where Enter sends, the person writes on: the next letters must not be keys of the mail.
    onSendingChanged: if (sending && holdsFocus && !enterSends) exited(Qt.OtherFocusReason)

    // A person that a mail goes to: the address in full, then the name in the room that is left.
    component PersonLine: RowLayout {
        id: person
        required property int index
        property string pattern: "%1"
        property color color: Theme.fgMuted
        readonly property string email: root.people[index]?.email ?? ""
        spacing: 6
        Label {
            objectName: "chatAddress"
            Layout.fillWidth: true
            Layout.minimumWidth: Math.min(Math.ceil(implicitWidth), person.width)
            Layout.maximumWidth: Math.ceil(implicitWidth)
            style: Theme.text.caption
            color: person.color
            wrapMode: Text.WrapAnywhere
            text: person.pattern.arg(person.email)
        }
        Label {
            objectName: "chatName"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            style: Theme.text.caption
            color: Theme.fgSubtle
            elide: Text.ElideRight
            text: root.labels[person.index] === person.email ? "" : root.labels[person.index] ?? ""
        }
    }

    KeyAction { action: "compose.send"; enabled: root.focused && root.canSend; onActivated: root.send() }
    KeyAction { action: "compose.popOut"; enabled: root.focused && !root.sending; onActivated: root.drafts.openFull(root.chat) }
    Keys.onEscapePressed: exited(Qt.TabFocusReason)

    implicitHeight: visible ? column.implicitHeight + 24 : 0
    visible: chat !== null

    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 16; rightMargin: 16; topMargin: 8 }
        spacing: 0

        // Nobody reads mail to this chat.
        RowLayout {
            objectName: "chatClosed"
            visible: root.closed !== ""
            Layout.fillWidth: true
            Layout.topMargin: 8
            Layout.bottomMargin: 8
            spacing: 8
            Icon { name: "mail"; size: 14; color: Theme.fgSubtle }
            Label {
                Layout.fillWidth: true
                style: Theme.text.caption
                color: Theme.fgMuted
                wrapMode: Text.Wrap
                text: root.closed === "self" ? qsTr("Only you are in this chat.")
                    : qsTr("%1 does not read replies.").arg(root.chat?.to[0]?.email ?? "")
            }
        }
        Rectangle {
            id: card
            objectName: "chatBox"
            visible: root.closed === ""
            Layout.fillWidth: true
            implicitHeight: inner.implicitHeight + 2
            radius: Theme.radiusLg
            color: Theme.surfaceCard
            border.width: 1
            border.color: root.focused ? Theme.accentSolid : hover.hovered ? Theme.controlHover : Theme.lineStrong
            HoverHandler { id: hover }
            TapHandler { onTapped: if (!root.focused) root.focusText(Qt.MouseFocusReason) }
            Rings {
                visible: root.focused
                rings: [{ width: 3, color: Theme.accentSoft }]
                radius: card.radius
            }

            ColumnLayout {
                id: inner
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
                spacing: 0

                // Who it goes to, and who it is from.
                GridLayout {
                    objectName: "chatRecipients"
                    visible: root.open
                    Layout.fillWidth: true
                    Layout.leftMargin: 14
                    Layout.rightMargin: 14
                    Layout.topMargin: 9
                    columns: root.width < 520 || root.allPeople || root.across ? 1 : 2
                    columnSpacing: 12
                    rowSpacing: 2
                    T.AbstractButton {
                        id: to
                        objectName: "chatTo"
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        readonly property bool more: root.people.length > 1
                        readonly property bool choice: root.ways.length > 1 && !root.sending && !root.waits
                        implicitWidth: line.implicitWidth
                        implicitHeight: line.implicitHeight
                        focusPolicy: more || choice ? Qt.TabFocus : Qt.NoFocus
                        hoverEnabled: more || choice
                        onClicked: {
                            if (more) root.allPeople = !root.allPeople
                            else if (choice) visualFocus ? addressMenu.popupFromKeyboard(to) : addressMenu.popup(to, 0, to.height + Theme.space1)
                        }
                        Accessible.name: qsTr("To %1").arg(root.people.map((p, i) => root.named(i)).join(", ")) + (choice ? ", " + qsTr("choose another address") : "")
                        contentItem: RowLayout {
                            id: line
                            spacing: 4
                            PersonLine {
                                visible: !to.more
                                color: to.choice && to.hovered ? Theme.fg : Theme.fgMuted
                                Layout.fillWidth: !to.choice
                                Layout.maximumWidth: to.choice ? to.width - 16 : Number.POSITIVE_INFINITY
                                Layout.minimumWidth: 0
                                index: 0
                                pattern: qsTr("To %1")
                            }
                            // The addresses first, so no name takes their room.
                            Label {
                                objectName: "chatToText"
                                visible: to.more
                                readonly property var addresses: root.labels.filter((label, i) => label === root.people[i].email)
                                readonly property var names: root.labels.filter((label, i) => label !== root.people[i].email)
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.maximumWidth: Math.ceil(implicitWidth)
                                style: Theme.text.caption
                                color: to.hovered ? Theme.fg : Theme.fgMuted
                                elide: Text.ElideRight
                                wrapMode: addresses.length ? Text.Wrap : Text.NoWrap
                                maximumLineCount: addresses.length ? 3 : 1
                                text: qsTr("To %1 people: %2").arg(root.people.length).arg(addresses.concat(names).join(", "))
                            }
                            Icon {
                                visible: to.more || to.choice
                                name: "chevron-down"
                                rotation: root.allPeople ? 180 : 0
                                size: 12
                                color: to.hovered ? Theme.fg : Theme.fgMuted
                            }
                            Item { visible: to.more || to.choice; Layout.fillWidth: true }
                        }
                        background: Item {
                            FocusRing { visible: to.visualFocus; radius: Theme.radiusSm }
                        }
                        // The addresses alone, each with its end in view: a name can be anyone's.
                        Menu {
                            id: addressMenu
                            objectName: "chatAddresses"
                            cardWidth: root.across ? 420 : 320
                            Repeater {
                                model: root.ways
                                MenuItem {
                                    required property var modelData
                                    checkable: true
                                    checked: modelData.account === root.message?.account && modelData.email.toLowerCase() === root.people[0]?.email.toLowerCase()
                                    pathLabel: true
                                    text: modelData.email
                                    hint: root.across ? qsTr("from %1").arg(root.drafts.flow.account(modelData.account)?.name ?? "") : ""
                                    onTriggered: {
                                        root.drafts.choose(root.chat, modelData)
                                        root.focusText()
                                    }
                                }
                            }
                        }
                    }
                    Flickable {
                        id: everyone
                        objectName: "chatEveryone"
                        visible: root.allPeople
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(contentHeight, 120)
                        contentWidth: width
                        contentHeight: list.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        ColumnLayout {
                            id: list
                            width: everyone.width
                            spacing: 2
                            Repeater {
                                model: root.allPeople ? root.people.length : 0
                                delegate: PersonLine { Layout.fillWidth: true }
                            }
                        }
                        WheelScroller { flickable: everyone }
                        T.ScrollBar.vertical: ScrollBar {}
                    }
                    Label {
                        objectName: "chatFromText"
                        Layout.maximumWidth: parent.columns === 1 ? Number.POSITIVE_INFINITY : root.width * 0.45
                        Layout.fillWidth: parent.columns === 1
                        style: Theme.text.caption
                        color: Theme.fgSubtle
                        elide: root.across ? Text.ElideNone : Text.ElideRight
                        wrapMode: root.across ? Text.WrapAnywhere : Text.NoWrap
                        text: (root.signed ? qsTr("From %1, with your signature") : qsTr("From %1")).arg(root.across ? root.from + " (" + root.accountName + ")" : root.from)
                    }
                }
                // The text was written to other people than those of the chat now, or from an address
                // that the account does not have any more.
                Label {
                    objectName: "chatDiffers"
                    readonly property bool people: root.state !== null && root.drafts.differs(root.state, root.chat)
                    readonly property bool sender: root.state !== null && !root.drafts.flow.sameAddress(root.state.from, root.from)
                    visible: people || sender
                    Layout.fillWidth: true
                    Layout.leftMargin: 14
                    Layout.rightMargin: 14
                    Layout.topMargin: 4
                    style: Theme.text.caption
                    color: Theme.warning
                    wrapMode: Text.Wrap
                    text: [people ? qsTr("The people in this chat changed. This mail still goes to those above.") : "",
                           sender ? qsTr("%1 is not an address of this account any more. This mail is from the address above.").arg(root.state?.from ?? "") : ""]
                        .filter(line => line !== "").join("\n")
                    Accessible.role: Accessible.AlertMessage
                }
                Label {
                    objectName: "chatLost"
                    visible: root.drafts.flow.lost(root.state)
                    Layout.fillWidth: true
                    Layout.leftMargin: 14
                    Layout.rightMargin: 14
                    Layout.topMargin: 4
                    style: Theme.text.caption
                    color: Theme.warning
                    wrapMode: Text.Wrap
                    text: root.drafts.flow.lostText
                    Accessible.role: Accessible.AlertMessage
                }
                T.TextField {
                    id: subject
                    objectName: "chatSubject"
                    visible: root.open
                    Layout.fillWidth: true
                    Layout.leftMargin: 14
                    Layout.rightMargin: 14
                    Layout.topMargin: 6
                    implicitHeight: contentHeight
                    readOnly: root.sending || root.waits
                    padding: 0
                    clip: true
                    font { family: Theme.fontSans; pixelSize: Theme.px(13); weight: Font.DemiBold }
                    color: Theme.fg
                    selectionColor: Theme.accentSoft
                    selectedTextColor: Theme.accentOnSoft
                    renderType: Text.NativeRendering
                    Accessible.name: qsTr("Subject")
                    onTextChanged: root.edited()
                    onAccepted: root.focusText()
                    // With no subject of its own the mail takes the first line: it shows here.
                    readonly property string first: root.state ? root.drafts.subjectOf(root.state) : ""
                    Label {
                        objectName: "chatSubjectHint"
                        anchors.fill: parent
                        visible: subject.text === "" && subject.preeditText === ""
                        style: Theme.text.caption
                        font: subject.font
                        color: Theme.fgSubtle
                        elide: Text.ElideRight
                        text: subject.first !== "" ? qsTr("Subject: %1").arg(subject.first) : qsTr("Subject (optional)")
                        Accessible.ignored: true
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 14
                    Layout.rightMargin: 6
                    spacing: 2
                    Flickable {
                        id: flick
                        Layout.fillWidth: true
                        Layout.topMargin: 9
                        Layout.bottomMargin: 9
                        Layout.preferredHeight: Math.min(Math.max(20, root.room), area.implicitHeight)
                        contentWidth: width
                        contentHeight: area.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        T.TextArea {
                            id: area
                            objectName: "chatText"
                            width: flick.width
                            // As the Qt styles do: else it keeps the height of the text on one line.
                            implicitHeight: Math.max(20, contentHeight)
                            readOnly: root.sending || root.waits
                            padding: 0
                            textFormat: TextEdit.PlainText
                            wrapMode: TextEdit.Wrap
                            font { family: Theme.fontSans; pixelSize: Theme.px(14) }
                            color: root.sending ? Theme.fgMuted : Theme.fg
                            selectionColor: Theme.accentSoft
                            selectedTextColor: Theme.accentOnSoft
                            renderType: Text.NativeRendering
                            Accessible.role: Accessible.EditableText
                            Accessible.name: hint.text
                            // Tab leaves the box, as in a form.
                            Keys.onTabPressed: nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason)
                            Keys.onBacktabPressed: nextItemInFocusChain(false).forceActiveFocus(Qt.BacktabFocusReason)
                            Keys.onPressed: event => root.pressed(event, inputMethodComposing || preeditText !== "")
                            onTextChanged: root.edited()
                            onCursorRectangleChanged: {
                                const c = cursorRectangle
                                if (c.y < flick.contentY) flick.contentY = c.y
                                else if (c.y + c.height > flick.contentY + flick.height) flick.contentY = c.y + c.height - flick.height
                            }
                            Label {
                                id: hint
                                visible: area.text === "" && area.preeditText === ""
                                width: parent.width
                                style: Theme.text.body
                                font: area.font
                                color: Theme.fgSubtle
                                elide: Text.ElideRight
                                text: root.people.length > 1 ? qsTr("New mail to %1 people").arg(root.people.length)
                                    : (root.across ? qsTr("New mail from %1 to %2").arg(root.accountName) : qsTr("New mail to %1")).arg((root.ways.length ? root.people[0]?.email : root.labels[0]) ?? "")
                                Accessible.ignored: true
                            }
                        }
                        WheelScroller { flickable: flick }
                        T.ScrollBar.vertical: ScrollBar {}
                    }
                    IconButton {
                        objectName: "chatFull"
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 6
                        size: "sm"
                        onCard: true
                        enabled: !root.sending
                        icon.name: "external"
                        text: qsTr("Open in the full composer")
                        kbd: Keymap.hint("compose.popOut")
                        tooltipAbove: true
                        onClicked: root.drafts.openFull(root.chat)
                    }
                    Button {
                        objectName: "chatSend"
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 6
                        Layout.leftMargin: 4
                        size: "sm"
                        variant: "primary"
                        enabled: root.canSend
                        icon.name: "send"
                        text: qsTr("Send")
                        kbd: Keymap.hint(root.enterSends ? "compose.sendWithEnter" : "compose.send")
                        tooltipAbove: true
                        onClicked: root.send()
                    }
                }
            }
        }
    }
}
