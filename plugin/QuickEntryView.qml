pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Minimalist Omawrite-style quick-capture panel: pure monochrome typography,
// borderless writing canvas, and quiet metadata tucked into the bottom bar.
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

  property bool forceNewEntry: false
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
    const cmd = [root.omadayBin, "quick", "--json", "--text", body]
    if (tagsInput.text.trim() !== "") {
      cmd.push("--tags")
      cmd.push(tagsInput.text.trim())
    }
    if (locationInput.text.trim() !== "") {
      cmd.push("--location")
      cmd.push(locationInput.text.trim())
    }
    if (root.forceNewEntry)
      cmd.push("--new")

    busy = true
    saveProc.command = cmd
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

  function triggerSync() {
    if (busy || syncProc.running) return
    busy = true
    showNotice(root.strings.t("status.syncing"), false)
    syncProc.command = [root.omadayBin, "sync", "--json"]
    syncProc.running = true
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
      tagsInput.text = ""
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
      root.showNotice(
        root.forceNewEntry ? root.strings.t("notice.savedNew") : root.strings.t("notice.savedToday"),
        false
      )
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
        root.showNotice(root.strings.t("error.unlock"), true)
        passInput.forceActiveFocus()
        return
      }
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

  Process {
    id: syncProc
    stdout: StdioCollector { id: syncOut }
    stderr: StdioCollector { id: syncErr }
    onExited: function(code) {
      root.busy = false
      if (code !== 0) {
        root.showNotice(root.strings.t("error.sync"), true)
        return
      }
      root.showNotice(root.strings.t("notice.synced"), false)
      root.refreshStatus()
    }
  }

  // Quiet top strip: date + streak on left, plain sync / open links on right.
  Item {
    id: topBar
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    height: Style.space(22)

    Row {
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(10)

      Text {
        textFormat: Text.PlainText
        text: new Date().toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat)
        color: root.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      Text {
        visible: !root.locked && root.streak > 0
        textFormat: Text.PlainText
        text: root.strings.tn("streak", root.streak).arg(Commons.I18n.formatNumber(root.streak))
        color: root.faint
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }

    Row {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(12)

      Text {
        textFormat: Text.PlainText
        text: root.strings.t("action.sync")
        color: syncMouse.containsMouse ? root.fg : root.faint
        font.family: Style.font.family
        font.pixelSize: Style.font.caption

        MouseArea {
          id: syncMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.triggerSync()
        }
      }

      Text {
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
  }

  // Locked state: calm centered passphrase line, no boxes or color fills.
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
      width: parent.width
      height: Style.space(28)

      TextInput {
        id: passInput
        anchors.fill: parent
        verticalAlignment: Text.AlignVCenter
        echoMode: TextInput.Password
        color: root.fg
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        clip: true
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
        color: passInput.activeFocus ? root.muted : root.hairline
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

  // Quiet bottom strip: borderless location & #tags on left, mode & save on right.
  Item {
    id: bottomBar
    visible: !root.locked
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: Style.space(22)

    Row {
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(12)

      TextInput {
        id: locationInput
        width: Math.max(Style.space(58), Math.min(Style.space(120), contentWidth + Style.space(6)))
        height: bottomBar.height
        verticalAlignment: Text.AlignVCenter
        color: activeFocus ? root.fg : root.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        clip: true
        Keys.onReturnPressed: entryInput.forceActiveFocus()
        Keys.onEscapePressed: root.closeRequested()

        Text {
          anchors.fill: parent
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: root.strings.t("placeholder.location")
          color: root.faint
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          visible: locationInput.text.length === 0
        }
      }

      TextInput {
        id: tagsInput
        width: Math.max(Style.space(48), Math.min(Style.space(130), contentWidth + Style.space(6)))
        height: bottomBar.height
        verticalAlignment: Text.AlignVCenter
        color: activeFocus ? root.fg : root.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        clip: true
        Keys.onReturnPressed: root.submitQuickEntry()
        Keys.onEscapePressed: root.closeRequested()

        Text {
          anchors.fill: parent
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: root.strings.t("placeholder.tags")
          color: root.faint
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          visible: tagsInput.text.length === 0
        }
      }
    }

    Row {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(12)

      Text {
        visible: root.notice !== ""
        textFormat: Text.PlainText
        text: root.notice
        color: root.noticeIsError ? Commons.Color.urgent : root.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      Text {
        visible: root.notice === ""
        textFormat: Text.PlainText
        text: root.forceNewEntry ? root.strings.t("mode.new") : root.strings.t("mode.append")
        color: modeMouse.containsMouse ? root.fg : root.faint
        font.family: Style.font.family
        font.pixelSize: Style.font.caption

        MouseArea {
          id: modeMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.forceNewEntry = !root.forceNewEntry
        }
      }

      Text {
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
}
