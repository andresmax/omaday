pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Bar icon and quick-capture KeyboardPanel for Omaday.
// Left-click opens quick capture; right-click launches the full Omaday app.
BarWidget {
  id: root
  moduleName: "max.omaday"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // open/close/opened are what `omarchy-shell shell toggle` looks for.
  property bool opened: false
  property bool popoutSwitchClosing: false

  // Status properties (also settable via `omarchy agent look plugin --set`).
  property bool writtenToday: false
  property int streak: 0
  property bool locked: false
  property bool encrypted: false
  property string omadayBin: "omaday"

  function open() { opened = true }
  function close() { opened = false }
  function closeForPopoutSwitch() {
    popoutSwitchClosing = true
    close()
    Qt.callLater(function() { root.popoutSwitchClosing = false })
  }

  function refreshStatus() {
    if (!statusProc.running)
      statusProc.running = true
  }

  function openFullApp() {
    root.close()
    root.bar.run(root.omadayBin)
  }

  Component.onCompleted: refreshStatus()

  Translations { id: catalog; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: statusProc
    command: [root.omadayBin, "status", "--json"]
    stdout: StdioCollector { id: statusOut }
    onExited: function(code) {
      if (code !== 0) return
      try {
        const data = JSON.parse(statusOut.text.trim())
        if (data && data.ok) {
          root.encrypted = Boolean(data.encrypted)
          root.locked = Boolean(data.locked)
          root.writtenToday = Boolean(data.writtenToday)
          root.streak = Number(data.streak) || 0
        }
      } catch (e) {
        // Ignore malformed output.
      }
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: " "
    labelVisible: false
    fixedWidth: vertical ? -1 : Style.bar.iconSlot
    fixedHeight: vertical ? Style.bar.iconSlot : -1
    tooltipText: {
      if (root.locked)
        return catalog.t("tooltip.locked")
      if (root.writtenToday && root.streak > 0)
        return catalog.tn("tooltip.writtenStreak", root.streak).arg(Commons.I18n.formatNumber(root.streak))
      if (root.writtenToday)
        return catalog.t("tooltip.written")
      return catalog.t("tooltip.empty")
    }
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.openFullApp()
      } else if (mouseButton === Qt.LeftButton) {
        root.opened = !root.opened
      }
    }

    JournalIcon {
      anchors.centerIn: parent
      width: Style.bar.iconSize
      height: width
      scale: button.pressScale
      color: button.foreground
      dotColor: Commons.Color.accent
      writtenToday: root.writtenToday
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: loadedContent ? loadedContent.focusItem : null
    contentWidth: fittedContentWidth(Style.space(460))
    contentHeight: fittedContentHeight(Style.space(340))

    content: QuickEntryView {
      anchors.fill: parent
      strings: catalog
      active: root.opened
      omadayBin: root.omadayBin
      locked: root.locked
      encrypted: root.encrypted
      writtenToday: root.writtenToday
      streak: root.streak
      onStatusUpdated: function(isLocked, isEncrypted, isWrittenToday, streakCount) {
        root.locked = isLocked
        root.encrypted = isEncrypted
        root.writtenToday = isWrittenToday
        root.streak = streakCount
      }
      onOpenAppRequested: root.openFullApp()
      onCloseRequested: root.close()
    }
  }
}
