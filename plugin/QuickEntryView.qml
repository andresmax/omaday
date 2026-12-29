pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Quick-capture panel inside the Omarchy bar's KeyboardPanel.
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
  readonly property color dim: Qt.rgba(fg.r, fg.g, fg.b, 0.58)
  readonly property color borderColor: Qt.rgba(fg.r, fg.g, fg.b, 0.14)
  readonly property color fieldBg: Qt.rgba(fg.r, fg.g, fg.b, 0.06)
  readonly property color accentColor: Commons.Color.accent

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
    interval: 2600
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

  Column {
    anchors.fill: parent
    spacing: Style.space(10)

    // Header row: date, streak badge, Sync & Open App buttons.
    Item {
      width: parent.width
      height: Style.space(26)

      Row {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          text: new Date().toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), Locale.LongFormat)
          color: root.fg
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter
        }

        Rectangle {
          visible: !root.locked && root.streak > 0
          width: streakText.implicitWidth + Style.space(10)
          height: Style.space(18)
          radius: Style.space(4)
          color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.18)
          anchors.verticalCenter: parent.verticalCenter

          Text {
            id: streakText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.strings.tn("streak", root.streak).arg(Commons.I18n.formatNumber(root.streak))
            color: root.accentColor
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }
        }
      }

      Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(6)

        Rectangle {
          width: syncLabel.implicitWidth + Style.space(12)
          height: Style.space(24)
          radius: Style.space(4)
          color: syncMouse.containsMouse ? root.fieldBg : "transparent"
          border.color: root.borderColor

          Text {
            id: syncLabel
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.strings.t("action.sync")
            color: root.dim
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          MouseArea {
            id: syncMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.triggerSync()
          }
        }

        Rectangle {
          width: openLabel.implicitWidth + Style.space(12)
          height: Style.space(24)
          radius: Style.space(4)
          color: openMouse.containsMouse ? root.fieldBg : "transparent"
          border.color: root.borderColor

          Text {
            id: openLabel
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.strings.t("action.open")
            color: root.fg
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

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

    // Locked vault view.
    Column {
      visible: root.locked
      width: parent.width
      spacing: Style.space(10)
      topPadding: Style.space(40)

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: root.strings.t("locked.prompt")
        color: root.dim
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        wrapMode: Text.Wrap
      }

      Rectangle {
        width: Math.min(parent.width, Style.space(280))
        height: Style.space(34)
        anchors.horizontalCenter: parent.horizontalCenter
        radius: Style.space(4)
        color: root.fieldBg
        border.color: passInput.activeFocus ? root.accentColor : root.borderColor

        TextInput {
          id: passInput
          anchors.fill: parent
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(10)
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
            color: root.dim
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            visible: passInput.text.length === 0
          }
        }
      }

      Rectangle {
        width: unlockText.implicitWidth + Style.space(28)
        height: Style.space(30)
        anchors.horizontalCenter: parent.horizontalCenter
        radius: Style.space(4)
        color: root.accentColor
        opacity: root.busy ? 0.6 : 1

        Text {
          id: unlockText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.strings.t("action.unlock")
          color: Commons.Color.popups.background || "black"
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.submitUnlock()
        }
      }
    }

    // Unlocked quick-capture composer.
    Column {
      visible: !root.locked
      width: parent.width
      spacing: Style.space(8)

      Rectangle {
        width: parent.width
        height: Style.space(178)
        radius: Style.space(4)
        color: root.fieldBg
        border.color: entryInput.activeFocus ? root.accentColor : root.borderColor

        ScrollView {
          anchors.fill: parent
          anchors.margins: Style.space(8)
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
            placeholderText: root.strings.t("placeholder.entry")
            placeholderTextColor: root.dim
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
          }
        }
      }

      // Location + tags row.
      Row {
        width: parent.width
        spacing: Style.space(8)

        Rectangle {
          width: (parent.width - Style.space(8)) * 0.46
          height: Style.space(30)
          radius: Style.space(4)
          color: root.fieldBg
          border.color: locationInput.activeFocus ? root.accentColor : root.borderColor

          TextInput {
            id: locationInput
            anchors.fill: parent
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(8)
            verticalAlignment: Text.AlignVCenter
            color: root.fg
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            clip: true
            Keys.onEscapePressed: root.closeRequested()

            Text {
              anchors.fill: parent
              verticalAlignment: Text.AlignVCenter
              textFormat: Text.PlainText
              text: root.strings.t("placeholder.location")
              color: root.dim
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              visible: locationInput.text.length === 0
            }
          }
        }

        Rectangle {
          width: (parent.width - Style.space(8)) * 0.54
          height: Style.space(30)
          radius: Style.space(4)
          color: root.fieldBg
          border.color: tagsInput.activeFocus ? root.accentColor : root.borderColor

          TextInput {
            id: tagsInput
            anchors.fill: parent
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(8)
            verticalAlignment: Text.AlignVCenter
            color: root.fg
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
              color: root.dim
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              visible: tagsInput.text.length === 0
            }
          }
        }
      }

      // Footer: append/new toggle, notice, and Save button.
      Item {
        width: parent.width
        height: Style.space(30)

        Row {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Rectangle {
            width: modeText.implicitWidth + Style.space(12)
            height: Style.space(24)
            radius: Style.space(4)
            color: modeMouse.containsMouse ? root.fieldBg : "transparent"
            border.color: root.borderColor
            anchors.verticalCenter: parent.verticalCenter

            Text {
              id: modeText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.forceNewEntry ? root.strings.t("mode.new") : root.strings.t("mode.append")
              color: root.dim
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            MouseArea {
              id: modeMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.forceNewEntry = !root.forceNewEntry
            }
          }

          Text {
            visible: root.notice !== ""
            textFormat: Text.PlainText
            text: root.notice
            color: root.noticeIsError ? Commons.Color.urgent : root.accentColor
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        Rectangle {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: saveText.implicitWidth + Style.space(20)
          height: Style.space(28)
          radius: Style.space(4)
          color: root.accentColor
          opacity: (root.busy || entryInput.text.trim() === "") ? 0.45 : 1

          Text {
            id: saveText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.strings.t("action.save")
            color: Commons.Color.popups.background || "black"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.submitQuickEntry()
          }
        }
      }
    }
  }
}
