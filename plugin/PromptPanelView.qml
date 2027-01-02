pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Calm journaling prompt launcher for the Omarchy top bar:
// today's date + quiet "open" link, a warm invitation to write, and 3 buttons
// (blank new entry, daily gratitude, and a shuffleable random prompt).
PanelKeyCatcher {
  id: root

  required property var strings
  required property var bar
  required property var owner
  property bool active: false
  property bool locked: false
  property bool writtenToday: false
  property int streak: 0
  property bool appMissing: false
  property int fixedPromptIndex: -1
  property string appVersion: "0.1.0"

  signal newEntryRequested()
  signal gratitudeRequested()
  signal promptRequested(int promptIndex)
  signal openAppRequested()

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Qt.rgba(fg.r, fg.g, fg.b, 0.56)
  readonly property color faint: Qt.rgba(fg.r, fg.g, fg.b, 0.36)

  // All homepage prompts except index 14 ("What are you grateful for right now?"),
  // so the random prompt button never duplicates the dedicated gratitude button.
  readonly property var randomPromptIndices: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 15]

  property int currentPromptIndex: 0
  property int cursorIndex: 0
  property bool cursorActive: false

  implicitHeight: column.implicitHeight

  function pickRandomPrompt(avoidCurrent) {
    if (fixedPromptIndex >= 0 && fixedPromptIndex < 16) {
      currentPromptIndex = fixedPromptIndex
      return
    }
    const pool = randomPromptIndices
    if (pool.length === 0) return
    let next = pool[Math.floor(Math.random() * pool.length)]
    if (avoidCurrent && pool.length > 1 && next === currentPromptIndex) {
      const idx = pool.indexOf(currentPromptIndex)
      next = pool[(idx + 1 + Math.floor(Math.random() * (pool.length - 1))) % pool.length]
    }
    currentPromptIndex = next
  }

  function activateIndex(index) {
    if (root.appMissing) return
    if (index === 0) root.newEntryRequested()
    else if (index === 1) root.gratitudeRequested()
    else if (index === 2) root.promptRequested(root.currentPromptIndex)
  }

  Component.onCompleted: pickRandomPrompt(false)

  onActiveChanged: {
    if (active) {
      cursorActive = false
      cursorIndex = 0
      pickRandomPrompt(true)
    }
  }

  onFixedPromptIndexChanged: {
    if (fixedPromptIndex >= 0 && fixedPromptIndex < 16)
      currentPromptIndex = fixedPromptIndex
  }

  onMoveRequested: function(dx, dy) {
    if (root.appMissing || dy === 0) return
    if (!cursorActive) {
      cursorActive = true
      cursorIndex = dy > 0 ? 0 : 2
      return
    }
    cursorIndex = (cursorIndex + (dy > 0 ? 1 : -1) + 3) % 3
  }

  onActivateRequested: {
    if (root.appMissing) return
    if (cursorActive)
      activateIndex(cursorIndex)
    else
      activateIndex(0)
  }

  onTabRequested: function(direction) {
    if (root.bar) root.bar.switchPanelFrom(root.owner, direction)
  }

  onTextKey: function(t, modifiers) {
    if (root.appMissing || (modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)))
      return
    if (t === "1") activateIndex(0)
    else if (t === "2") activateIndex(1)
    else if (t === "3") activateIndex(2)
    else if (t === "r" || t === "R") pickRandomPrompt(true)
  }

  component PromptCard : CursorSurface {
    id: card

    required property int cardIndex
    required property string eyebrow
    required property string bodyText
    property bool showShuffle: false

    signal triggered()
    signal shuffleClicked()

    width: parent ? parent.width : 0
    implicitHeight: cardCol.implicitHeight + Style.space(20)
    bordered: true
    hasCursor: root.cursorActive && root.cursorIndex === card.cardIndex
    foreground: root.fg
    accent: Commons.Color.accent

    scale: cardMouse.pressed ? 0.985 : 1
    Behavior on scale {
      NumberAnimation {
        duration: Style.duration(140)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    MouseArea {
      id: cardMouse
      anchors.fill: parent
      scale: 1 / card.scale
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: {
        root.cursorActive = true
        root.cursorIndex = card.cardIndex
      }
      onExited: {
        if (root.cursorIndex === card.cardIndex)
          root.cursorActive = false
      }
      onClicked: card.triggered()
    }

    Column {
      id: cardCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(12)
      anchors.rightMargin: Style.space(12)
      spacing: Style.space(5)

      Item {
        width: parent.width
        implicitHeight: eyebrowLbl.implicitHeight

        Text {
          id: eyebrowLbl
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: card.eyebrow
          color: card.hasCursor ? root.muted : root.faint
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.8

          Behavior on color { ColorAnimation { duration: Style.duration(100) } }
        }

        Text {
          id: arrowLbl
          visible: !card.showShuffle
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: Commons.I18n.rightToLeft ? "←" : "→"
          color: card.hasCursor ? root.fg : root.faint
          font.family: Style.font.family
          font.pixelSize: Style.font.caption

          Behavior on color { ColorAnimation { duration: Style.duration(100) } }
        }

        PanelActionButton {
          id: shuffleBtn
          z: 2
          visible: card.showShuffle
          anchors.right: parent.right
          anchors.rightMargin: -Math.round((shuffleBtn.width - Style.font.caption) / 2)
          anchors.verticalCenter: eyebrowLbl.verticalCenter
          iconText: "󰑐"
          tooltipText: root.strings.t("action.anotherPrompt")
          foreground: root.muted
          hoverColor: root.fg
          fontFamily: Style.font.family
          fontSize: Style.font.caption
          size: Style.space(20)
          onClicked: card.shuffleClicked()
        }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: card.bodyText
        color: root.fg
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        wrapMode: Text.Wrap
      }
    }
  }

  Column {
    id: column
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    spacing: Style.space(10)

    // Quiet header strip: "omaday v0.1.0" on the left, "open" on the right.
    Item {
      width: parent.width
      implicitHeight: Math.max(brandRow.implicitHeight, openLbl.implicitHeight)

      Row {
        id: brandRow
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(6)

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "omaday"
          color: root.fg
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.weight: Font.Medium
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "v" + root.appVersion
          color: root.faint
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }

      Text {
        id: openLbl
        visible: !root.appMissing
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.strings.t("action.open")
        color: openMouse.containsMouse ? root.fg : root.faint
        font.family: Style.font.family
        font.pixelSize: Style.font.caption

        Behavior on color { ColorAnimation { duration: Style.duration(100) } }

        MouseArea {
          id: openMouse
          anchors.fill: parent
          anchors.margins: -Style.space(4)
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.openAppRequested()
        }
      }
    }

    // Notice shown when the companion omaday binary is not installed yet.
    CursorSurface {
      visible: root.appMissing
      width: parent.width
      implicitHeight: missingCol.implicitHeight + Style.space(20)
      bordered: true
      hasCursor: false
      foreground: root.fg
      accent: Commons.Color.accent

      Column {
        id: missingCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Style.space(12)
        anchors.rightMargin: Style.space(12)
        spacing: Style.space(5)

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.strings.t("missing.eyebrow")
          color: root.faint
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.8
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.strings.t("missing.body")
          color: root.fg
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          wrapMode: Text.Wrap
        }
      }
    }

    // 3 journaling entry buttons: blank, gratitude, and random homepage prompt.
    Column {
      visible: !root.appMissing
      width: parent.width
      spacing: Style.space(8)

      PromptCard {
        cardIndex: 0
        eyebrow: root.strings.t("card.blank.eyebrow")
        bodyText: root.strings.t("card.blank.body")
        onTriggered: root.newEntryRequested()
      }

      PromptCard {
        cardIndex: 1
        eyebrow: root.strings.t("card.gratitude.eyebrow")
        bodyText: root.strings.t("card.gratitude.body")
        onTriggered: root.gratitudeRequested()
      }

      PromptCard {
        cardIndex: 2
        eyebrow: root.strings.t("card.random.eyebrow")
        bodyText: root.strings.t("prompt." + root.currentPromptIndex)
        showShuffle: true
        onTriggered: root.promptRequested(root.currentPromptIndex)
        onShuffleClicked: root.pickRandomPrompt(true)
      }
    }
  }
}
