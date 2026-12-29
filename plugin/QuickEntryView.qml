pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Ultra-minimal quick-capture panel: "New Journal Entry" + open at top,
// pure borderless writing canvas, and quiet save at the bottom-right.
Item {
  id: root

  required property var strings
  property bool active: false
  property string omadayBin: "omaday"
  property bool locked: false
  property bool encrypted: false
  property bool writtenToday: false
  property int streak: 0

  readonly property Item focusItem: root.locked ? passInput : entryInput

  signal statusUpdated(bool isLocked, bool isEncrypted, bool isWrittenToday, int streakCount)
  signal openAppRequested()
  signal closeRequested()

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Qt.rgba(fg.r, fg.g, fg.b, 0.50)
  readonly property color faint: Qt.rgba(fg.r, fg.g, fg.b, 0.28)
  readonly property color hairline: Qt.rgba(fg.r, fg.g, fg.b, 0.10)

  property bool busy: false
  property string notice: ""
  property bool noticeIsError: false

  onActiveChanged: {
    if (active) {
      notice = ""
      noticeIsError = false
      refreshStatus()
      Qt.callLater(function() {
        if (root.locked)
          passInput.forceActiveFocus()
        else
          entryInput.forceActiveFocus()
      })
    }
  }

  function showNotice(msg, isError) {
    notice = msg
    noticeIsError = Boolean(isError)
    noticeTimer.restart()
  }

  function refreshStatus() {
    if (!statusProc.running)
      statusProc.running = true
  }

  function submitQuickEntry() {
    const body = entryInput.text.trim()
    if (!body || busy) return
    busy = true
    saveProc.command = [root.omadayBin, "quick", "--new", "--json", "--text", body]
    saveProc.running = true
  }

  function submitUnlock() {
    const pass = passInput.text
    if (!pass || busy) return
    busy = true
    unlockProc.pendingPass = pass
    unlockProc.command = [root.omadayBin, "unlock", "--json"]
    unlockProc.running = true
  }

  Timer {
    id: noticeTimer
    interval: 2200
    onTriggered: root.notice = ""
  }

  Process {
    id: statusProc
    command: [root.omadayBin, "status", "--json"]
    stdout: StdioCollector { id: statusOut }
    onExited: function(code) {
      if (code !== 0) return
      try {
        const data = JSON.parse(statusOut.text.trim())
        if (data && data.ok) {
          root.statusUpdated(
            Boolean(data.locked),
            Boolean(data.encrypted),
            Boolean(data.writtenToday),
            Number(data.streak) || 0
          )
        }
      } catch (e) {}
    }
  }

  Process {
    id: saveProc
    stdout: StdioCollector { id: saveOut }
    stderr: StdioCollector { id: saveErr }
    onExited: function(code) {
      root.busy = false
      if (code !== 0) {
        root.showNotice(root.strings.t("error.save"), true)
        return
      }
      entryInput.text = ""
      try {
        const data = JSON.parse(saveOut.text.trim())
        if (data && data.ok) {
          root.statusUpdated(
            false,
            root.encrypted,
            Boolean(data.writtenToday),
            Number(data.streak) || 0
          )
        }
      } catch (e) {}
      root.showNotice(root.strings.t("notice.saved"), false)
    }
  }

  Process {
    id: unlockProc
    property string pendingPass: ""
    stdinEnabled: true
    stdout: StdioCollector { id: unlockOut }
    onRunningChanged: {
      if (running && pendingPass !== "") {
        write(pendingPass + "\n")
        pendingPass = ""
      }
    }
    onExited: function(code) {
      root.busy = false
      pendingPass = ""
      passInput.text = ""
      if (code !== 0) {
        passInputWrap.invalidPass = true
        passShake.restart()
        root.showNotice(root.strings.t("error.unlock"), true)
        passInput.forceActiveFocus()
        return
      }
      passInputWrap.invalidPass = false
      try {
        const data = JSON.parse(unlockOut.text.trim())
        if (data && data.ok) {
          root.statusUpdated(
            false,
            true,
            Boolean(data.writtenToday),
            Number(data.streak) || 0
          )
        }
      } catch (e) {}
      Qt.callLater(function() { entryInput.forceActiveFocus() })
    }
  }

  // Quiet top strip: "New Journal Entry" on left, "open" on right.
  Item {
    id: topBar
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    height: Style.space(22)

    Text {
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.strings.t("title.newEntry")
      color: root.muted
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }

    Text {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.strings.t("action.open")
      color: openMouse.containsMouse ? root.fg : root.faint
      font.family: Style.font.family
      font.pixelSize: Style.font.caption

      MouseArea {
        id: openMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.openAppRequested()
      }
    }
  }

  // Locked state: calm centered passphrase line.
  Column {
    visible: root.locked
    anchors.centerIn: parent
    width: Math.min(parent.width, Style.space(260))
    spacing: Style.space(12)

    Text {
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: root.strings.t("locked.prompt")
      color: root.muted
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      wrapMode: Text.Wrap
    }

    Item {
      id: passInputWrap
      property bool invalidPass: false
      width: parent.width
      height: Style.space(28)

      transform: Translate { id: passShakeTx; x: 0 }

      SequentialAnimation {
        id: passShake
        NumberAnimation { target: passShakeTx; property: "x"; to: -8; duration: 45; easing.type: Easing.OutQuad }
        NumberAnimation { target: passShakeTx; property: "x"; to: 8; duration: 45; easing.type: Easing.InOutQuad }
        NumberAnimation { target: passShakeTx; property: "x"; to: -5; duration: 40; easing.type: Easing.InOutQuad }
        NumberAnimation { target: passShakeTx; property: "x"; to: 5; duration: 40; easing.type: Easing.InOutQuad }
        NumberAnimation { target: passShakeTx; property: "x"; to: 0; duration: 35; easing.type: Easing.OutQuad }
      }

      TextInput {
        id: passInput
        anchors.fill: parent
        verticalAlignment: Text.AlignVCenter
        echoMode: TextInput.Password
        font.letterSpacing: text.length > 0 ? 2 : 0
        color: root.fg
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        clip: true
        onTextChanged: {
          if (passInputWrap.invalidPass && text.length > 0)
            passInputWrap.invalidPass = false
        }
        Keys.onReturnPressed: root.submitUnlock()
        Keys.onEnterPressed: root.submitUnlock()
        Keys.onEscapePressed: root.closeRequested()

        Text {
          anchors.fill: parent
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: root.strings.t("locked.placeholder")
          color: root.faint
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          visible: passInput.text.length === 0
        }
      }

      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: passInputWrap.invalidPass ? Commons.Color.urgent
             : passInput.activeFocus ? Commons.Color.accent : root.hairline
      }
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      text: root.notice !== "" ? root.notice : root.strings.t("action.unlock")
      color: root.noticeIsError ? Commons.Color.urgent
           : unlockMouse.containsMouse ? root.fg : root.muted
      font.family: Style.font.family
      font.pixelSize: Style.font.caption

      MouseArea {
        id: unlockMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.submitUnlock()
      }
    }
  }

  // Unlocked writing canvas: completely borderless.
  ScrollView {
    visible: !root.locked
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: topBar.bottom
    anchors.bottom: bottomBar.top
    anchors.topMargin: Style.space(12)
    anchors.bottomMargin: Style.space(10)
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

    TextArea {
      id: entryInput
      width: parent.width
      wrapMode: TextEdit.Wrap
      textFormat: TextEdit.PlainText
      color: root.fg
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      background: null
      padding: 0
      Keys.onPressed: function(event) {
        if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            && (event.modifiers & Qt.ControlModifier)) {
          event.accepted = true
          root.submitQuickEntry()
        } else if (event.key === Qt.Key_O && (event.modifiers & Qt.ControlModifier)) {
          event.accepted = true
          root.openAppRequested()
        } else if (event.key === Qt.Key_Escape) {
          event.accepted = true
          root.closeRequested()
        }
      }

      Text {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        textFormat: Text.PlainText
        text: root.strings.t("placeholder.entry")
        color: root.faint
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        visible: entryInput.length === 0
      }
    }
  }

  // Quiet bottom strip: transient notice on left, save on right.
  Item {
    id: bottomBar
    visible: !root.locked
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: Style.space(22)

    Text {
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      visible: root.notice !== ""
      textFormat: Text.PlainText
      text: root.notice
      color: root.noticeIsError ? Commons.Color.urgent : root.muted
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }

    Text {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.strings.t("action.save")
      color: (root.busy || entryInput.text.trim() === "")
        ? root.faint
        : (saveMouse.containsMouse ? root.fg : root.muted)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption

      MouseArea {
        id: saveMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.submitQuickEntry()
      }
    }
  }
}
