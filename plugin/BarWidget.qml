pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Bar icon and journaling prompt KeyboardPanel for Omaday.
// Left-click opens the journaling prompt panel; right-click opens the full Omaday app.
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
  property int promptIndex: -1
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

  function launchApp(extraArgs) {
    root.close()
    const base = Util.shellQuote(root.omadayBin)
    root.bar.run(extraArgs ? (base + " " + extraArgs) : base)
  }

  function openFullApp() { launchApp("") }
  function launchNewEntry() { launchApp("--new") }
  function launchGratitude() { launchApp("--gratitude") }
  function launchPrompt(index) {
    const idx = Math.max(0, Math.min(15, Math.floor(Number(index) || 0)))
    launchApp("--prompt-index " + idx)
  }

  Component.onCompleted: refreshStatus()

  onOpenedChanged: {
    if (opened) refreshStatus()
  }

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
      if (!root.locked && root.writtenToday && root.streak > 0)
        return catalog.tn("tooltip.writtenStreak", root.streak).arg(Commons.I18n.formatNumber(root.streak))
      if (!root.locked && root.writtenToday)
        return catalog.t("tooltip.written")
      return catalog.t("tooltip.default")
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
      dotColor: button.foreground
      writtenToday: !root.locked && root.writtenToday
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(360))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PromptPanelView {
      anchors.fill: parent
      strings: catalog
      bar: root.bar
      owner: root
      active: root.opened
      locked: root.locked
      writtenToday: root.writtenToday
      streak: root.streak
      fixedPromptIndex: root.promptIndex
      onNewEntryRequested: root.launchNewEntry()
      onGratitudeRequested: root.launchGratitude()
      onPromptRequested: function(idx) { root.launchPrompt(idx) }
      onOpenAppRequested: root.openFullApp()
      onCloseRequested: root.close()
    }
  }
}
