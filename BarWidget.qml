import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Store.js" as Store

// A bell with an unread badge, and a panel over the shell's notification
// history. Nothing is stored: the panel reads history.json and keeps its
// unread state for the session only.
BarWidget {
  id: root
  moduleName: "async.notification-center"

  readonly property string home: Quickshell.env("HOME")
  readonly property string historyPath: home + "/.local/state/omarchy/notifications/history.json"

  readonly property int maxEntries: Math.max(50, Math.min(5000, Number(setting("maxEntries", 500))))
  readonly property bool showBadge: setting("showBadge", true) !== false

  // ---------- session state
  property var entries: []          // newest first, from history.json
  property var hiddenKeys: []       // dismissed for this session only
  property double lastSeen: 0
  property double nowTick: Date.now() / 1000
  property string search: ""
  property bool popupOpen: false
  property bool primed: false
  property string historySignature: ""
  property bool dnd: false
  property string copiedKey: ""

  readonly property int unreadCount: {
    var count = 0
    for (var i = 0; i < entries.length; i++)
      if (Number(entries[i].ts) > lastSeen) count++
    return count
  }

  readonly property var filtered: {
    var out = []
    for (var i = 0; i < entries.length; i++) {
      if (hiddenKeys.indexOf(entries[i].key) >= 0) continue
      if (Store.matches(entries[i], search)) out.push(entries[i])
    }
    return out
  }

  // Grows with the list, but never past the room the panel has on screen.
  readonly property real listHeight: {
    var cap = Math.min(Style.space(430), Math.max(Style.space(80), panel.availableCardHeight - Style.space(190)))
    return Math.min(list.contentHeight, cap)
  }

  // ---------- open/close contract the bar's popout coordinator looks for
  readonly property bool opened: popupOpen
  function open() {
    nowTick = Date.now() / 1000
    lastSeen = nowTick
    popupOpen = true
    readDnd()
  }
  function close() {
    if (!popupOpen) return
    popupOpen = false
    search = ""
    lastSeen = Date.now() / 1000
  }
  function togglePanel() { popupOpen ? close() : open() }

  // ---------- history
  function applyHistory(incoming) {
    var signature = ""
    for (var s = 0; s < incoming.length; s++) signature += incoming[s].key + ","
    if (signature === historySignature) return
    historySignature = signature
    nowTick = Date.now() / 1000
    if (!primed) { lastSeen = nowTick; primed = true }
    entries = incoming.slice(0, maxEntries)
  }

  // ---------- entry actions
  function dismiss(entry) {
    hiddenKeys = hiddenKeys.concat([entry.key])
  }

  function clearAll() {
    var hidden = hiddenKeys.slice()
    for (var i = 0; i < entries.length; i++)
      if (hidden.indexOf(entries[i].key) < 0) hidden.push(entries[i].key)
    hiddenKeys = hidden
    lastSeen = Date.now() / 1000
  }

  function activate(entry) {
    var app = String(entry.source || entry.app || "")
    var url = Store.safeUrl(entry.link)
    if (!url) {
      var host = Store.hostOf(entry.source)
      if (host) url = "https://" + host + "/"
    }
    activateProc.running = false
    activateProc.command = ["bash", "-c",
      "if [ -n \"$1\" ] && omarchy-hyprland-focus-app \"$1\" >/dev/null 2>&1; then exit 0; fi\n" +
      "if [ -n \"$2\" ]; then exec xdg-open \"$2\"; fi\n" +
      "exit 1",
      "notification-center", app, url]
    activateProc.running = true
    close()
  }

  function copyCode(entry) {
    var code = String(entry.code || "")
    if (!code) return
    copyProc.running = false
    copyProc.command = ["wl-copy", "--sensitive", "--", code]
    copyProc.running = true
    copiedKey = entry.key
    copiedTimer.restart()
  }

  // ---------- do not disturb, through the shell's own IPC
  function readDnd() { dndRead.running = false; dndRead.running = true }
  function toggleDnd() {
    dnd = !dnd
    dndToggle.running = false
    dndToggle.running = true
  }

  // ---------- display helpers
  function slug(text) {
    return String(text || "").toLowerCase()
      .replace(/[^a-z0-9._-]+/g, "-").replace(/^[-.]+|[-.]+$/g, "").slice(0, 100)
  }

  // One icon name through the shell's own library, the theme, then the index.
  function entryIcon(name) {
    var value = String(name || "")
    if (!value) return ""
    if (value.charAt(0) === "/") return "file://" + value
    var library = root.bar && root.bar.shell ? root.bar.shell.appLibrary : null
    var indexed = library && library.iconIndex ? String(library.iconIndex[value] || "") : ""
    if (indexed && library.userIconsPath && indexed.indexOf(library.userIconsPath) === 0)
      return library.iconSource(value)
    var themed = Quickshell.iconPath(value, true)
    if (themed) return themed
    return indexed && library ? library.iconSource(value) : ""
  }

  // The app's mark, best first: what the sender named, its source, its app,
  // their slug forms, then whatever desktop entry matches.
  function iconFor(entry) {
    var names = []
    function add(name) {
      name = String(name || "")
      if (name && names.indexOf(name) < 0) names.push(name)
    }
    add(entry.appIcon)
    add(entry.source)
    add(entry.app)
    var base = names.slice()
    for (var i = 0; i < base.length; i++) add(slug(base[i]))
    for (i = 0; i < names.length; i++) {
      var found = entryIcon(names[i])
      if (found) return found
    }
    var lookups = [entry.app, entry.source, entry.appIcon]
    for (i = 0; i < lookups.length; i++) {
      var desktopEntry = DesktopEntries.heuristicLookup(String(lookups[i] || ""))
      if (desktopEntry) {
        var icon = entryIcon(desktopEntry.icon)
        if (icon) return icon
      }
    }
    return ""
  }

  function agoText(ts) {
    var value = Number(ts || 0)
    if (!value) return ""
    var seconds = Math.max(0, root.nowTick - value)
    if (seconds < 60) return strings.t("time.now")
    if (seconds < 3600) return strings.t("time.minutes").arg(Math.floor(seconds / 60))
    if (seconds < 86400) return strings.t("time.hours").arg(Math.floor(seconds / 3600))
    if (seconds < 7 * 86400) return strings.t("time.days").arg(Math.floor(seconds / 86400))
    return new Date(value * 1000).toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "d MMM")
  }

  function metaFor(entry) {
    var parts = []
    if (entry.app) parts.push(String(entry.app))
    var ago = agoText(entry.ts)
    if (ago) parts.push(ago)
    return parts.join(" · ")
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // The shell rewrites history.json atomically, which kills FileView's file
  // watch, so one long-lived reader prints it every couple of seconds and
  // applyHistory's signature keeps unchanged history from rebuilding the list.
  Process {
    id: historyRead
    command: ["bash", "-c",
      "while :; do cat -- \"$1\" 2>/dev/null; printf \"\\n\"; sleep 2; done",
      "notification-center", root.historyPath]
    stdout: SplitParser {
      onRead: function(line) {
        if (String(line).trim()) root.applyHistory(Store.parseHistory(line))
      }
    }
  }

  Timer {
    id: clockTimer
    interval: 30000
    repeat: true
    running: root.popupOpen
    onTriggered: root.nowTick = Date.now() / 1000
  }

  Timer {
    id: copiedTimer
    interval: 1400
    onTriggered: root.copiedKey = ""
  }

  Process {
    id: dndRead
    command: ["omarchy-shell", "notifications", "isDnd"]
    running: false
    stdout: StdioCollector {
      onStreamFinished: root.dnd = String(text).trim() === "on"
    }
  }

  Process {
    id: dndToggle
    command: ["omarchy-shell", "notifications", "toggleDnd"]
    running: false
    onExited: root.readDnd()
  }

  Process { id: activateProc; running: false }
  Process { id: copyProc; running: false }

  Component.onCompleted: historyRead.running = true

  ShellIpc {
    target: "notification-center"
    function toggle(): void { root.togglePanel() }
    function open(): void { root.open() }
    function close(): void { root.close() }
  }

  // ---------- the bar mark
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰂚"
    tooltipText: strings.t("bar.tooltip")
    onPressed: function(b) {
      if (b === Qt.RightButton) root.toggleDnd()
      else root.togglePanel()
    }
  }

  Rectangle {
    id: badge
    anchors { top: button.top; right: button.right; topMargin: Style.space(2); rightMargin: Style.space(1) }
    visible: root.showBadge && root.unreadCount > 0
    width: Math.max(height, badgeText.implicitWidth + Style.space(5))
    height: Style.space(11)
    radius: height / 2
    color: Commons.Color.urgent

    Text {
      id: badgeText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: root.unreadCount > 99 ? "99+" : String(root.unreadCount)
      color: "#ffffff"
      font.family: root.bar ? root.bar.fontFamily : Style.font.family
      font.pixelSize: Style.space(8)
      font.bold: true
    }
  }

  // ---------- the panel
  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.popupOpen
    centerOnBar: false
    focusTarget: searchField
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(8)

      RowLayout {
        width: parent.width
        spacing: Style.space(6)

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: strings.t("title")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
          elide: Text.ElideRight
        }

        Rectangle {
          id: dndButton
          Layout.preferredWidth: dndRow.implicitWidth + Style.space(14)
          Layout.preferredHeight: Style.space(24)
          radius: height / 2
          color: root.dnd ? Style.hoverFillFor(Commons.Color.popups.text, Commons.Color.accent) : "transparent"
          border.width: 1
          border.color: root.dnd ? Commons.Color.accent
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.25)

          Row {
            id: dndRow
            anchors.centerIn: parent
            spacing: Style.space(4)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.dnd ? "󰂛" : "󰂚"
              color: root.dnd ? Commons.Color.accent : Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: strings.t("dnd")
              color: root.dnd ? Commons.Color.accent : Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.toggleDnd()
          }
        }

        Rectangle {
          id: clearButton
          Layout.preferredWidth: clearLabel.implicitWidth + Style.space(14)
          Layout.preferredHeight: Style.space(24)
          radius: height / 2
          color: clearHover.hovered && root.filtered.length > 0
            ? Style.hoverFillFor(Commons.Color.popups.text, Commons.Color.accent) : "transparent"
          opacity: root.filtered.length > 0 ? 1 : 0.4

          HoverHandler { id: clearHover }

          Text {
            id: clearLabel
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("clearAll")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          MouseArea {
            anchors.fill: parent
            enabled: root.filtered.length > 0
            cursorShape: Qt.PointingHandCursor
            onClicked: root.clearAll()
          }
        }
      }

      TextField {
        id: searchField
        width: parent.width
        placeholderText: strings.t("search.placeholder")
        foreground: Commons.Color.popups.text
        Keys.onEscapePressed: root.close()
        onTextChanged: root.search = text
      }

      ListView {
        id: list
        width: parent.width
        height: root.listHeight
        visible: root.filtered.length > 0
        clip: true
        spacing: Style.space(1)
        boundsBehavior: Flickable.StopAtBounds
        model: root.filtered

        delegate: Item {
          id: rowItem
          required property var modelData
          width: list.width
          height: rowContent.implicitHeight + Style.space(14)

          HoverHandler { id: rowHover }

          Rectangle {
            anchors.fill: parent
            radius: Style.cornerRadius
            color: rowHover.hovered
              ? Style.hoverFillFor(Commons.Color.popups.text, Commons.Color.accent) : "transparent"
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.activate(rowItem.modelData)
          }

          Row {
            id: rowContent
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Style.space(7) }
            spacing: Style.space(8)

            Item {
              id: rowIcon
              width: Style.space(26)
              height: width

              Image {
                id: appImage
                anchors.fill: parent
                source: root.iconFor(rowItem.modelData)
                visible: source !== "" && status === Image.Ready
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                sourceSize.width: width * Screen.devicePixelRatio
                sourceSize.height: height * Screen.devicePixelRatio
              }

              Rectangle {
                anchors.fill: parent
                visible: !appImage.visible
                radius: Style.cornerRadius
                color: Style.normalFillFor(Commons.Color.popups.text, Commons.Color.accent, Commons.Color.urgent)

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: String(rowItem.modelData.app || rowItem.modelData.source || "?").substring(0, 1).toUpperCase()
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                }
              }
            }

            Column {
              id: rowColumn
              width: rowContent.width - rowIcon.width - rowRight.width - rowContent.spacing * 2
              spacing: Style.space(2)

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: String(rowItem.modelData.summary || "")
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: true
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
              }

              Text {
                width: parent.width
                visible: text !== ""
                textFormat: Text.PlainText
                text: String(rowItem.modelData.body || "")
                color: Qt.darker(Commons.Color.popups.text, 1.25)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
              }

              Row {
                spacing: Style.space(6)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: root.metaFor(rowItem.modelData)
                  color: Qt.darker(Commons.Color.popups.text, 1.5)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }

                Rectangle {
                  visible: String(rowItem.modelData.code || "") !== ""
                  height: Style.space(16)
                  width: codeLabel.implicitWidth + Style.space(10)
                  radius: Style.space(3)
                  color: Style.normalFillFor(Commons.Color.popups.text, Commons.Color.accent, Commons.Color.urgent)

                  Text {
                    id: codeLabel
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: root.copiedKey === rowItem.modelData.key
                      ? strings.t("copied") : String(rowItem.modelData.code || "")
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.copyCode(rowItem.modelData)
                  }
                }
              }
            }

            Item {
              id: rowRight
              width: Style.space(16)
              height: Style.space(16)

              Rectangle {
                anchors.centerIn: parent
                width: Style.space(7)
                height: width
                radius: width / 2
                visible: !rowHover.hovered && Number(rowItem.modelData.ts) > root.lastSeen
                color: Commons.Color.accent
              }

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "✕"
                visible: rowHover.hovered
                color: Commons.Color.popups.text
                font.pixelSize: Style.font.bodySmall

                MouseArea {
                  anchors.fill: parent
                  anchors.margins: -Style.space(4)
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.dismiss(rowItem.modelData)
                }
              }
            }
          }
        }
      }

      Item {
        width: parent.width
        height: Style.space(96)
        visible: root.filtered.length === 0

        Column {
          anchors.centerIn: parent
          spacing: Style.space(4)

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: root.entries.length === 0 ? strings.t("empty.title") : strings.t("empty.search")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.entries.length === 0
            textFormat: Text.PlainText
            text: strings.t("empty.body")
            color: Qt.darker(Commons.Color.popups.text, 1.5)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }
      }
    }
  }
}
