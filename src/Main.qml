import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Controls.Material
import QtQuick.Layouts
import Taller 1.0

ApplicationWindow {
    id: win
    width: 1180
    height: 780
    minimumWidth: 900
    minimumHeight: 560
    visible: true
    title: backend.repoValid ? qsTr("%1 — Taller").arg(backend.repoName) : "Taller"
    color: theme.background
    font.pixelSize: theme.textSize + 1

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    // Images and PDFs open in the preview surface instead of the text editor.
    readonly property bool isImagePreview: backend.currentFileKind === "image"
    readonly property bool isPdfPreview: backend.currentFileKind === "pdf"
    readonly property bool isPreview: isImagePreview || isPdfPreview
    readonly property bool isEditable: backend.currentFileKind === "text"
    readonly property real previewScale: previewImage.status === Image.Ready
                                          ? previewImage.displayScale : win.previewZoom
    // Unsaved means the editor text differs from what was last loaded or saved.
    property bool dirty: win.isEditable && editor.text !== backend.fileContent
    property string lastEditorText: ""
    readonly property bool isMarkup: win.isEditable && backend.markupKind !== ""
    property bool showMarkupPreview: false
    // Optional second editor pane; the single-file view is the default.
    property bool splitView: false
    property var altBackend: null
    property bool altDirty: win.altBackend !== null
                           && win.altBackend.currentFileKind === "text"
                           && altEditor.text !== win.altBackend.fileContent
    readonly property bool anyDirty: win.dirty || win.altDirty
    property string activePane: "main"
    property string altPendingFile: ""
    property bool suppressDraft: false
    property bool suppressAltDraft: false
    // Draft recovery prompt state.
    property string draftPath: ""
    property bool draftIsAlt: false
    property string draftText: ""
    property string draftCheckedFor: ""
    property string conflictTarget: ""
    // Side-by-side diff preference.
    property bool diffSideBySide: false
    // Quick-open palette state.
    property var quickOpenRows: []
    property int quickOpenIndex: 0
    property bool previewFit: true
    property real previewZoom: 1.0
    property string pendingFile: ""
    property string pendingAction: ""
    property string pendingArg: ""
    property bool quitApproved: false

    // Files pane.
    property string fileFilter: ""
    property bool treeMode: true
    property var expandedDirs: ({})
    property var fileRows: []
    property string fileMenuTarget: ""
    property string deleteTarget: ""
    property string deleteError: ""
    property string fileDialogMode: "new"
    property string fileDialogError: ""
    property string renameFrom: ""

    // Changes and diff.
    property string discardTarget: ""
    property string discardError: ""

    // Find bar.
    property bool findVisible: false
    property var findPositions: []
    property int findPos: 0

    // Bottom dock tabs: 0 changes, 1 history, 2 output, 3 terminal, 4 opencode, 5 problems.
    property int dockTab: 0
    property string terminalRepo: ""
    property string agentRepo: ""
    property string agentRunningPrompt: ""
    property string agentModel: ""
    property string agentCommandModel: ""

    // Multi-tab editor state. Buffers keep unsaved text per open path.
    property var openTabs: []
    property var tabBuffers: ({})
    property var tabDirtyMap: ({})
    property string tabSwitchTarget: ""

    // Find and replace.
    property bool replaceVisible: false

    // Command palette.
    property var paletteRows: []
    property int paletteIndex: 0

    // Go to line.
    property string goToLineError: ""

    // Dialogs and GitHub extras.
    property string settingsError: ""
    property string githubFilter: ""
    property int githubTab: 0
    property string githubSort: "updated"
    property bool githubHideForks: false
    property bool githubHideArchived: false
    property bool githubFavoritesOnly: false
    property bool cloneShallow: false
    property string cloneBranch: ""
    property string publishDescription: ""
    property bool publishPrivate: false
    property string githubSearchQuery: ""
    property string projectParent: ""
    property string projectName: ""
    property string projectTemplate: "empty"
    property string projectError: ""
    property string compareBase: ""
    property string compareHead: ""
    property string newTagName: ""
    property string newRemoteName: ""
    property string newRemoteUrl: ""
    property string stashMessage: ""
    property string fileHistoryTarget: ""

    // Toolbar overflow menu.
    property bool fileMoreOpen: false

    // Pane sizes are restored once in Component.onCompleted and saved on close.
    property real sidebarPreferred: 280
    property real dockPreferred: 250

    // Shared colors and sizes derived from the live Omarchy theme. Blending
    // foreground into the background keeps secondary text readable in every
    // theme, including light themes whose muted token is very pale.
    function tinted(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha)
    }

    function mix(first, second, amount) {
        return Qt.rgba(first.r * amount + second.r * (1 - amount),
                       first.g * amount + second.g * (1 - amount),
                       first.b * amount + second.b * (1 - amount),
                       1)
    }

    readonly property color chromeBackground: theme.colors.lighter_background || theme.background
    readonly property color sunkenBackground: theme.colors.darker_background || theme.background
    readonly property color gutterBackground: win.mix(theme.background, win.sunkenBackground, 0.62)
    readonly property color borderColor: win.mix(theme.foreground, theme.background, 0.22)
    readonly property color softBorder: win.mix(theme.foreground, theme.background, 0.14)
    readonly property color mutedText: win.mix(theme.foreground, theme.background, 0.72)
    readonly property color subtleText: win.mix(theme.foreground, theme.background, 0.52)
    readonly property color disabledText: win.mix(theme.foreground, theme.background, 0.38)
    readonly property color hoverFill: win.tinted(theme.colors.selection || theme.foreground,
                                                  theme.colors.selection ? 0.60 : 0.08)
    readonly property color pressedFill: win.tinted(theme.accent, 0.22)
    readonly property color selectedRowFill: win.tinted(theme.accent, theme.light ? 0.14 : 0.20)
    readonly property color fieldBackground: win.mix(theme.background, theme.foreground, 0.94)
    readonly property color panelBackground: win.sunkenBackground
    readonly property color disabledFill: win.tinted(theme.foreground, 0.07)
    readonly property color warningColor: theme.colors.orange || theme.colors.yellow || theme.accent
    readonly property color dangerColor: theme.colors.red || theme.accent
    readonly property color successColor: theme.colors.green || theme.accent
    readonly property color accentHover: win.mix(theme.accent, theme.foreground, 0.90)
    readonly property color accentPressed: win.mix(theme.accent, theme.foreground, 0.82)

    readonly property int controlHeight: Math.max(28, theme.textSize + 18)
    readonly property int denseControlHeight: Math.max(24, theme.textSize + 12)
    readonly property int toolbarHeight: Math.max(44, win.controlHeight + 14)
    readonly property int topBarHeight: Math.max(52, win.controlHeight + 22)
    readonly property int dockTabHeight: Math.max(38, win.controlHeight + 10)
    // Compact chrome for small 14-inch laptop screens.
    readonly property bool compactLayout: win.width < 1080

    readonly property int editorPixelSize: Math.max(8, theme.textSize + 2 + backend.editorFontDelta)
    readonly property var githubRows: {
        const query = win.githubFilter.trim().toLowerCase()
        const favs = backend.favoriteRepos
        const rows = []
        const repos = backend.githubRepos
        for (const repo of repos) {
            const fullName = String(repo.fullName)
            const haystack = (fullName + " " + String(repo.description) + " "
                              + String(repo.language)).toLowerCase()
            if (query !== "" && haystack.indexOf(query) < 0)
                continue
            if (win.githubFavoritesOnly && favs.indexOf(fullName) < 0)
                continue
            if (win.githubHideForks && repo.isFork)
                continue
            if (win.githubHideArchived && repo.isArchived)
                continue
            const copy = Object.assign({}, repo)
            copy.favorite = favs.indexOf(fullName) >= 0
            rows.push(copy)
        }
        const sort = win.githubSort
        rows.sort(function (a, b) {
            if (sort === "name")
                return String(a.fullName).localeCompare(String(b.fullName))
            if (sort === "stars")
                return Number(b.stars || 0) - Number(a.stars || 0)
            if (sort === "favorites") {
                const diff = (b.favorite ? 1 : 0) - (a.favorite ? 1 : 0)
                if (diff !== 0)
                    return diff
            }
            return String(b.updatedAt || "").localeCompare(String(a.updatedAt || ""))
        })
        return rows
    }
    readonly property var diffHunks: {
        const rows = []
        const lines = String(backend.diffText || "").split("\n")
        for (let i = 0; i < lines.length; ++i) {
            if (lines[i].indexOf("@@") === 0)
                rows.push({ index: rows.length, text: lines[i] })
        }
        return rows
    }
    readonly property var highlightColors: ({
        "comment": win.mix(theme.foreground, theme.background, 0.56),
        "string": theme.colors.green || theme.foreground,
        "keyword": theme.colors.magenta || theme.accent,
        "number": theme.colors.orange || theme.colors.yellow || theme.foreground,
        "tag": theme.colors.red || theme.foreground,
        "attr": theme.colors.cyan || theme.colors.blue || theme.foreground,
        "heading": theme.colors.blue || theme.accent
    })

    // Shared controls. Toolbar and ghost buttons only take a subtle fill on
    // hover; outlined buttons are for secondary dialog actions, and primary
    // buttons read their caption on the accent color.
    component CompactButton: Button {
        id: compact
        property bool dense: false
        property bool accentText: false
        property bool dangerText: false
        property bool outline: false
        property bool alignLeft: false
        flat: true
        focusPolicy: Qt.NoFocus
        topInset: 0
        bottomInset: 0
        leftInset: 0
        rightInset: 0
        leftPadding: compact.dense ? 6 : 9
        rightPadding: compact.dense ? 6 : 9
        topPadding: 0
        bottomPadding: 0
        font.pixelSize: compact.dense ? Math.max(9, theme.textSize - 1) : theme.textSize + 1
        contentItem: Label {
            text: compact.text
            font: compact.font
            color: !compact.enabled ? win.disabledText
                   : compact.dangerText ? win.dangerColor
                   : (compact.accentText || compact.checked) ? theme.accent
                   : theme.foreground
            horizontalAlignment: compact.alignLeft ? Text.AlignLeft : Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            implicitHeight: compact.dense ? win.denseControlHeight : win.controlHeight
            radius: Math.min(6, theme.radius)
            color: !compact.enabled ? "transparent"
                   : compact.down ? win.pressedFill
                   : compact.hovered ? win.hoverFill
                   : compact.checked ? win.selectedRowFill
                   : compact.outline ? win.fieldBackground
                   : "transparent"
            border.width: compact.outline ? 1 : 0
            border.color: compact.hovered && compact.enabled ? win.borderColor : win.softBorder
        }
    }

    component SecondaryButton: Button {
        id: secondary
        property bool danger: false
        property bool dense: false
        flat: true
        focusPolicy: Qt.NoFocus
        topInset: 0
        bottomInset: 0
        leftInset: 0
        rightInset: 0
        leftPadding: secondary.dense ? 8 : 12
        rightPadding: secondary.dense ? 8 : 12
        topPadding: 0
        bottomPadding: 0
        font.pixelSize: secondary.dense ? Math.max(9, theme.textSize - 1) : theme.textSize + 1
        contentItem: Label {
            text: secondary.text
            font: secondary.font
            color: !secondary.enabled ? win.disabledText
                   : secondary.danger ? win.dangerColor
                   : theme.foreground
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            implicitHeight: secondary.dense ? win.denseControlHeight : win.controlHeight
            radius: Math.min(6, theme.radius)
            color: !secondary.enabled ? "transparent"
                   : secondary.down ? (secondary.danger ? win.tinted(win.dangerColor, 0.16) : win.pressedFill)
                   : secondary.hovered ? (secondary.danger ? win.tinted(win.dangerColor, 0.10) : win.hoverFill)
                   : "transparent"
            border.width: 1
            border.color: !secondary.enabled ? win.softBorder
                          : secondary.hovered ? (secondary.danger ? win.dangerColor : theme.accent)
                          : secondary.danger ? win.mix(win.dangerColor, theme.background, 0.62)
                          : win.borderColor
        }
    }

    component PrimaryButton: Button {
        id: primary
        highlighted: true
        focusPolicy: Qt.NoFocus
        topInset: 0
        bottomInset: 0
        leftInset: 0
        rightInset: 0
        leftPadding: 14
        rightPadding: 14
        topPadding: 0
        bottomPadding: 0
        font.pixelSize: theme.textSize + 1
        font.weight: Font.DemiBold
        contentItem: Label {
            text: primary.text
            font: primary.font
            color: primary.enabled ? theme.accentForeground : win.disabledText
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            implicitHeight: win.controlHeight
            radius: Math.min(6, theme.radius)
            color: !primary.enabled ? win.disabledFill
                   : primary.down ? win.accentPressed
                   : primary.hovered ? win.accentHover
                   : theme.accent
            border.width: primary.enabled ? 0 : 1
            border.color: win.softBorder
        }
    }

    component AppField: Basic.TextField {
        id: field
        implicitHeight: win.controlHeight
        leftPadding: 10
        rightPadding: 10
        topPadding: 0
        bottomPadding: 0
        verticalAlignment: TextInput.AlignVCenter
        font.pixelSize: theme.textSize + 1
        color: field.enabled ? theme.foreground : win.disabledText
        placeholderTextColor: win.subtleText
        selectionColor: theme.accent
        selectedTextColor: theme.accentForeground
        background: Rectangle {
            implicitHeight: win.controlHeight
            color: win.fieldBackground
            radius: Math.min(6, theme.radius)
            border.width: 1
            border.color: field.activeFocus ? theme.accent : win.borderColor
        }
    }

    component AppCheckBox: Basic.CheckBox {
        id: check
        padding: 0
        spacing: 6
        implicitHeight: Math.max(22, theme.textSize + 10)
        font.pixelSize: theme.textSize
        contentItem: Label {
            text: check.text
            font: check.font
            color: check.enabled ? theme.foreground : win.disabledText
            leftPadding: check.mirrored ? 0 : check.indicator.width + check.spacing
            rightPadding: check.mirrored ? check.indicator.width + check.spacing : 0
            verticalAlignment: Text.AlignVCenter
        }
        indicator: Rectangle {
            implicitWidth: 16
            implicitHeight: 16
            x: check.mirrored ? check.width - width - check.rightPadding : check.leftPadding
            y: check.topPadding + (check.availableHeight - height) / 2
            radius: Math.min(6, theme.radius)
            color: check.checked ? theme.accent : "transparent"
            border.width: 1
            border.color: check.checked ? theme.accent
                          : check.hovered ? theme.accent : win.borderColor
            Label {
                anchors.centerIn: parent
                visible: check.checked
                text: "✓"
                color: theme.accentForeground
                font.pixelSize: Math.max(9, theme.textSize - 1)
                font.bold: true
            }
        }
    }

    component AppDialog: Dialog {
        id: dialog
        anchors.centerIn: Overlay.overlay
        modal: true
        closePolicy: Popup.CloseOnEscape
        padding: 20
        topPadding: 16
        bottomPadding: 18
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, theme.light ? 0.24 : 0.46)
        }
        background: Rectangle {
            color: theme.background
            border.color: win.borderColor
            border.width: 1
            radius: Math.min(8, Math.max(4, theme.radius))
        }
        header: Label {
            text: dialog.title
            visible: text !== ""
            padding: 20
            topPadding: 16
            bottomPadding: 2
            font.pixelSize: theme.textSize + 4
            font.bold: true
            color: theme.foreground
            elide: Text.ElideRight
        }
    }

    component AppMenuItem: Basic.MenuItem {
        id: menuItem
        implicitHeight: 30
        leftPadding: 10
        rightPadding: 10
        topPadding: 0
        bottomPadding: 0
        font.pixelSize: theme.textSize + 1
        contentItem: Label {
            text: menuItem.text
            font: menuItem.font
            color: menuItem.enabled ? theme.foreground : win.disabledText
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: Math.min(6, theme.radius)
            color: menuItem.highlighted && menuItem.enabled ? win.hoverFill : "transparent"
        }
    }

    component AppMenu: Basic.Menu {
        id: appMenu
        padding: 5
        background: Rectangle {
            implicitWidth: 190
            implicitHeight: 32
            color: theme.background
            border.width: 1
            border.color: win.borderColor
            radius: Math.min(6, theme.radius)
        }
    }

    component AppMenuSeparator: Basic.MenuSeparator {
        padding: 4
        leftPadding: 8
        rightPadding: 8
        contentItem: Rectangle {
            implicitWidth: 120
            implicitHeight: 1
            color: win.softBorder
        }
        background: Item {}
    }

    component TerminalPane: Rectangle {
        id: termPane
        property var session: null
        property string inputObjectName: ""
        property alias metrics: termMetrics
        property alias inputItem: termInput
        property alias flickable: termFlick
        property bool followOutput: true
        property bool ignoreScroll: false
        property real wheelAccum: 0
        default property alias content: termBox.data
        readonly property int padX: 10
        readonly property int padY: 8
        readonly property real lineHeight: Math.max(1, termInput.lineCount > 0 && termInput.contentHeight > 0
                                                   ? termInput.contentHeight / termInput.lineCount
                                                   : termMetrics.height)
        readonly property int totalLines: session ? session.historyRows + session.rows : 1
        color: win.sunkenBackground
        clip: true
        focus: false

        TextMetrics {
            id: termMetrics
            font: termInput.font
            text: "M"
        }

        function atBottom() {
            return termFlick.contentY + termFlick.height >= termFlick.contentHeight - 2
        }

        function scrollToBottom() {
            if (!termFlick)
                return
            ignoreScroll = true
            termFlick.contentY = Math.max(0, termFlick.contentHeight - termFlick.height)
            ignoreScroll = false
        }

        function scrollByLines(lines) {
            const maxY = Math.max(0, termFlick.contentHeight - termFlick.height)
            ignoreScroll = true
            termFlick.contentY = Math.max(0, Math.min(maxY, termFlick.contentY + lines * lineHeight))
            ignoreScroll = false
            followOutput = atBottom()
        }

        function cellAt(x, y) {
            return {
                row: Math.max(0, Math.floor((termFlick.contentY + y - padY) / lineHeight)),
                col: Math.max(0, Math.floor((x - padX) / Math.max(1, termMetrics.advanceWidth)))
            }
        }

        function forwardWheel(event, x, y) {
            if (!session) {
                event.accepted = false
                return
            }
            const dx = event.angleDelta.y !== 0 ? event.angleDelta.y : event.pixelDelta.y
            if (dx === 0) {
                event.accepted = false
                return
            }
            if (session.mouseMode > 0) {
                // The running app requested mouse events (opencode does):
                // forward the wheel so it scrolls its own UI.
                const cell = cellAt(x, y)
                if (event.angleDelta.y === 0) {
                    session.sendWheel(dx > 0 ? 1 : -1, cell.row, cell.col)
                } else {
                    wheelAccum += event.angleDelta.y
                    while (wheelAccum >= 120) {
                        session.sendWheel(1, cell.row, cell.col)
                        wheelAccum -= 120
                    }
                    while (wheelAccum <= -120) {
                        session.sendWheel(-1, cell.row, cell.col)
                        wheelAccum += 120
                    }
                }
            } else {
                const maxY = Math.max(0, termFlick.contentHeight - termFlick.height)
                const step = event.angleDelta.y !== 0 ? -event.angleDelta.y * 0.7 : -dx
                ignoreScroll = true
                termFlick.contentY = Math.max(0, Math.min(maxY, termFlick.contentY + step))
                ignoreScroll = false
                followOutput = atBottom()
            }
            event.accepted = true
        }

        function fit() {
            if (!session)
                return
            const width = termFlick.width - 2 * padX
            const height = termFlick.height - 2 * padY
            if (width > 0 && height > 0) {
                session.resize(Math.max(20, Math.floor(width / Math.max(1, termMetrics.advanceWidth))),
                               Math.max(5, Math.floor(height / Math.max(1, termMetrics.height))))
            }
        }

        function focusInput() {
            followOutput = true
            scrollToBottom()
            termInput.forceActiveFocus()
        }

        Item {
            id: termBox
            anchors.fill: parent

            Flickable {
                id: termFlick
                objectName: termPane.inputObjectName + "Flick"
                anchors.fill: parent
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                contentWidth: width
                contentHeight: Math.max(termInput.height + 2 * termPane.padY, height)
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                onHeightChanged: {
                    termPane.fit()
                    if (termPane.followOutput)
                        Qt.callLater(termPane.scrollToBottom)
                }
                onContentHeightChanged: {
                    if (termPane.followOutput)
                        termPane.scrollToBottom()
                }
                onContentYChanged: {
                    if (!termPane.ignoreScroll)
                        termPane.followOutput = atBottom()
                }
                onMovementEnded: termPane.followOutput = atBottom()

                TextEdit {
                    id: termInput
                    objectName: termPane.inputObjectName
                    x: termPane.padX
                    y: termPane.padY
                    width: Math.max(1, termFlick.width - 2 * termPane.padX)
                    height: Math.max(1, termPane.totalLines * termPane.lineHeight)
                    readOnly: true
                    selectByMouse: true
                    activeFocusOnTab: true
                    wrapMode: TextEdit.NoWrap
                    textFormat: TextEdit.PlainText
                    font.family: "monospace"
                    font.pixelSize: Math.max(8, theme.textSize)
                    color: theme.foreground
                    selectionColor: theme.accent
                    selectedTextColor: theme.accentForeground
                    text: termPane.session ? termPane.session.text : ""

                    onWidthChanged: termPane.fit()
                    Keys.onPressed: function (event) {
                        if ((event.modifiers & Qt.ShiftModifier) !== 0
                                && (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown)) {
                            termPane.scrollByLines(event.key === Qt.Key_PageUp ? -8 : 8)
                            event.accepted = true
                            return
                        }
                        if (termPane.session && termPane.session.running) {
                            termPane.followOutput = true
                            termPane.scrollToBottom()
                        }
                        if (termPane.session && win.handleTerminalKey(event, termPane.session))
                            event.accepted = true
                    }
                }

                Rectangle {
                    visible: termPane.session && termPane.session.cursorVisible
                             && termInput.activeFocus && termPane.session.running
                    x: termPane.padX
                       + (termPane.session ? termPane.session.cursorCol : 0) * termPane.metrics.advanceWidth
                    y: termPane.padY
                       + (termPane.session ? termPane.session.historyRows + termPane.session.cursorRow : 0)
                         * termPane.lineHeight
                    width: Math.max(2, termPane.metrics.advanceWidth)
                    height: Math.max(1, termPane.metrics.height)
                    color: theme.accent
                    opacity: 0.65
                    z: 3
                }
            }

            Label {
                anchors.centerIn: parent
                visible: termPane.session && termPane.session.error !== ""
                text: termPane.session ? termPane.session.error : ""
                color: win.dangerColor
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
            }

            WheelHandler {
                enabled: !termPane.session || termPane.session.mouseMode <= 0
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: function (event) {
                    termPane.forwardWheel(event, event.x, event.y)
                }
            }

            // Full-screen TUIs (opencode) enable mouse tracking. Forward their
            // clicks, drags and wheel so their own tabs and controls work; keep
            // the text selection below when no app asked for the mouse.
            MouseArea {
                id: termMouse
                objectName: termPane.inputObjectName + "Mouse"
                anchors.fill: parent
                z: 2
                enabled: termPane.session !== null && termPane.session.mouseMode > 0
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                hoverEnabled: enabled
                preventStealing: true

                function buttonNumber(button) {
                    if (button === Qt.MiddleButton)
                        return 2
                    if (button === Qt.RightButton)
                        return 3
                    return 1
                }

                onPressed: function (mouse) {
                    if (!termPane.session || termPane.session.mouseMode <= 0) {
                        mouse.accepted = false
                        return
                    }
                    termPane.focusInput()
                    const cell = termPane.cellAt(mouse.x, mouse.y)
                    termPane.session.sendMouseButton(buttonNumber(mouse.button), true,
                                                     cell.row, cell.col, mouse.modifiers)
                    mouse.accepted = true
                }
                onReleased: function (mouse) {
                    if (!termPane.session || termPane.session.mouseMode <= 0) {
                        mouse.accepted = false
                        return
                    }
                    const cell = termPane.cellAt(mouse.x, mouse.y)
                    termPane.session.sendMouseButton(buttonNumber(mouse.button), false,
                                                     cell.row, cell.col, mouse.modifiers)
                    mouse.accepted = true
                }
                onPositionChanged: function (mouse) {
                    if (!pressed || !termPane.session || termPane.session.mouseMode <= 0)
                        return
                    const cell = termPane.cellAt(mouse.x, mouse.y)
                    termPane.session.sendMouseMove(cell.row, cell.col, mouse.modifiers)
                }
                onWheel: function (wheel) {
                    termPane.forwardWheel(wheel, wheel.x, wheel.y)
                }
            }
        }

        onSessionChanged: {
            followOutput = true
            wheelAccum = 0
            Qt.callLater(function () {
                termPane.fit()
                termPane.scrollToBottom()
            })
        }
        onLineHeightChanged: Qt.callLater(termPane.fit)
        Component.onCompleted: {
            fit()
            scrollToBottom()
        }
    }

    component VDivider: Rectangle {
        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: 1
        Layout.preferredHeight: 18
        color: win.borderColor
        opacity: 0.75
    }

    component HDivider: Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        color: win.softBorder
    }

    function ensureTerminalRoom(minHeight) {
        if (win.dockPreferred >= minHeight)
            return
        const limit = Math.max(220, win.height - 300)
        win.dockPreferred = Math.min(minHeight, limit)
    }

    function selectDockTab(index) {
        if (index === 3) {
            win.openTerminalTab()
            return
        }
        if (index === 4) {
            win.openOpenCodeTab("")
            return
        }
        win.dockTab = index
    }

    function openTerminalTab() {
        if (!backend.repoValid)
            return
        win.ensureTerminalRoom(340)
        win.dockTab = 3
        if (!terminalSession.running || win.terminalRepo !== backend.repoPath) {
            win.terminalRepo = backend.repoPath
            terminalSession.startShell(backend.repoPath)
        }
        Qt.callLater(function () {
            if (terminalPane) {
                terminalPane.fit()
                terminalPane.focusInput()
                terminalPane.scrollToBottom()
            }
        })
    }

    function openOpenCodeTab(prompt) {
        if (!backend.repoValid)
            return
        win.ensureTerminalRoom(390)
        win.dockTab = 4
        const wantedPrompt = prompt ? String(prompt) : ""
        const wantedModel = win.agentModel.trim()
        if (!agentSession.running || win.agentRepo !== backend.repoPath
                || win.agentCommandModel !== wantedModel
                || (wantedPrompt !== "" && win.agentRunningPrompt !== wantedPrompt)) {
            win.agentRepo = backend.repoPath
            win.agentRunningPrompt = wantedPrompt
            win.agentCommandModel = wantedModel
            const args = []
            if (wantedModel !== "")
                args.push("--model", wantedModel)
            if (wantedPrompt !== "")
                args.push("--prompt", wantedPrompt)
            agentSession.startCommand(backend.repoPath, "opencode", args)
        }
        Qt.callLater(function () {
            if (agentPane) {
                agentPane.fit()
                agentPane.focusInput()
                agentPane.scrollToBottom()
            }
        })
    }

    function terminalSpecialKey(event) {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            return "Enter"
        if (event.key === Qt.Key_Backspace)
            return "Backspace"
        if (event.key === Qt.Key_Tab)
            return "Tab"
        if (event.key === Qt.Key_Backtab)
            return "Backtab"
        if (event.key === Qt.Key_Escape)
            return "Escape"
        if (event.key === Qt.Key_Up)
            return "Up"
        if (event.key === Qt.Key_Down)
            return "Down"
        if (event.key === Qt.Key_Left)
            return "Left"
        if (event.key === Qt.Key_Right)
            return "Right"
        if (event.key === Qt.Key_Home)
            return "Home"
        if (event.key === Qt.Key_End)
            return "End"
        if (event.key === Qt.Key_PageUp)
            return "PageUp"
        if (event.key === Qt.Key_PageDown)
            return "PageDown"
        if (event.key === Qt.Key_Insert)
            return "Insert"
        if (event.key === Qt.Key_Delete)
            return "Delete"
        if (event.key >= Qt.Key_F1 && event.key <= Qt.Key_F12)
            return "F" + (event.key - Qt.Key_F1 + 1)
        if (event.key === Qt.Key_Space)
            return "Space"
        if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9)
            return String.fromCharCode(event.key)
        if (event.key >= Qt.Key_A && event.key <= Qt.Key_Z)
            return String.fromCharCode(event.key)
        return ""
    }

    function controlOpenCodeSession(action) {
        if (!backend.repoValid)
            return
        if (!agentSession.running) {
            win.openOpenCodeTab("")
            return
        }
        if (action === "previous")
            agentSession.sendKey("Up", Qt.AltModifier)
        else if (action === "next")
            agentSession.sendKey("Down", Qt.AltModifier)
        else if (action === "list")
            agentSession.sendKey("O", Qt.ControlModifier)
        Qt.callLater(function () {
            if (agentPane)
                agentPane.focusInput()
        })
    }

    function handleTerminalKey(event, session) {
        const mods = event.modifiers
        const hasCtrlOrAlt = (mods & (Qt.ControlModifier | Qt.AltModifier)) !== 0
        const special = win.terminalSpecialKey(event)
        if (hasCtrlOrAlt && special !== "") {
            session.sendKey(special, mods)
            return true
        }
        if (special === "Enter" || special === "Backspace" || special === "Tab"
                || special === "Backtab" || special === "Escape" || special === "Force"
                || special === "Up" || special === "Down" || special === "Left" || special === "Right"
                || special === "Home" || special === "End" || special === "PageUp" || special === "PageDown"
                || special === "Insert" || special === "Delete" || (special.length > 1 && special[0] === "F")) {
            session.sendKey(special, mods)
            return true
        }
        if (event.text !== "" && event.text.length > 0) {
            session.sendText(event.text)
            return true
        }
        if (special !== "") {
            session.sendKey(special, mods)
            return true
        }
        return false
    }

    function restartTerminalTab() {
        if (win.dockTab === 3) {
            terminalSession.restart()
            Qt.callLater(function () { if (terminalPane) terminalPane.focusInput() })
        } else if (win.dockTab === 4) {
            const wantedModel = win.agentModel.trim()
            const args = []
            if (wantedModel !== "")
                args.push("--model", wantedModel)
            win.agentRepo = backend.repoPath
            win.agentRunningPrompt = ""
            win.agentCommandModel = wantedModel
            agentSession.startCommand(backend.repoPath, "opencode", args)
            Qt.callLater(function () { if (agentPane) agentPane.focusInput() })
        }
    }

    function openDefaultFile() {
        if (backend.currentFile !== "" || backend.files.length === 0)
            return
        var path = backend.defaultFileToOpen()
        if (path !== "")
            backend.openFile(path)
    }

    function selectFile(path) {
        if (path === backend.currentFile)
            return
        if (win.dirty) {
            win.pendingFile = path
            win.pendingAction = ""
            win.pendingArg = ""
            discardDialog.open()
        } else {
            backend.openFile(path)
        }
    }

    function pickAltFile() {
        var files = backend.files
        var recent = backend.recentFiles
        for (let i = 0; i < recent.length; ++i) {
            if (recent[i] !== backend.currentFile && files.indexOf(recent[i]) >= 0)
                return recent[i]
        }
        for (let j = 0; j < files.length; ++j) {
            if (files[j] !== backend.currentFile)
                return files[j]
        }
        return backend.currentFile
    }

    function syncAltText() {
        if (win.altBackend === null || !altEditor)
            return
        if (altEditor.text !== win.altBackend.fileContent) {
            win.suppressAltDraft = true
            altEditor.text = win.altBackend.fileContent
            win.suppressAltDraft = false
        }
        win.checkAltDraft()
    }

    function checkAltDraft() {
        if (win.altBackend === null || win.altBackend.currentFileKind !== "text"
                || win.altBackend.currentFile === "" || win.altBackend.externalFile)
            return
        const path = win.altBackend.currentFile
        if (win.altBackend.hasDraft(path)) {
            const draft = win.altBackend.draftFor(path)
            if (draft === win.altBackend.fileContent) {
                win.altBackend.discardDraft(path)
                return
            }
            win.draftPath = path
            win.draftText = draft
            win.draftIsAlt = true
            draftDialog.open()
        }
    }

    function openAltDefaultFile() {
        if (win.altBackend === null)
            return
        var path = win.pickAltFile()
        if (path !== "" && path !== win.altBackend.currentFile) {
            win.altBackend.openFile(path)
            win.syncAltText()
        }
    }

    function enableSplitView() {
        if (!backend.repoValid)
            return
        win.splitView = true
        if (win.altBackend === null) {
            win.altBackend = backend.createSecondary()
            win.openAltDefaultFile()
        } else if (win.altBackend.currentFile === "") {
            win.openAltDefaultFile()
        }
        win.activePane = "alt"
        Qt.callLater(function () {
            if (altEditor)
                altEditor.forceActiveFocus()
        })
    }

    function toggleSplitView() {
        if (!win.splitView) {
            win.enableSplitView()
        } else {
            win.splitView = false
            win.activePane = "main"
            editor.forceActiveFocus()
        }
    }

    function selectAltFile(path) {
        if (win.altBackend === null || path === "")
            return
        if (path === win.altBackend.currentFile)
            return
        if (win.altDirty) {
            win.altPendingFile = path
            altDiscardDialog.open()
        } else {
            win.altBackend.openFile(path)
            win.syncAltText()
        }
    }

    function openInActivePane(path) {
        if (win.splitView && win.activePane === "alt" && win.altBackend !== null) {
            if (path === win.altBackend.currentFile)
                return
            win.selectAltFile(path)
        } else {
            win.selectFile(path)
        }
    }

    function saveAltCurrent() {
        if (win.altBackend !== null && win.altDirty && win.altBackend.currentFileKind === "text"
                && win.altBackend.currentFile !== "")
            win.altBackend.saveFile(altEditor.text)
    }

    function saveCurrent() {
        if (win.splitView && win.activePane === "alt" && win.altBackend !== null) {
            win.saveAltCurrent()
            return
        }
        if (!win.isEditable || backend.currentFile === "")
            return
        var path = backend.currentFile
        var text = editor.text
        if (backend.formatOnSave) {
            var formatted = backend.formatText(path, text)
            if (formatted !== "" && formatted !== text) {
                win.suppressDraft = true
                editor.text = formatted
                win.suppressDraft = false
                text = formatted
            }
        }
        if (text !== backend.fileContent) {
            if (backend.saveFile(text)) {
                win.clearTabState(path)
                backend.discardDraft(path)
            }
        }
    }

    function resetAltEditorToDisk() {
        if (win.altBackend !== null && altEditor.text !== win.altBackend.fileContent) {
            win.suppressAltDraft = true
            altEditor.text = win.altBackend.fileContent
            win.suppressAltDraft = false
        }
    }

    function requestQuit() {
        if (win.anyDirty) {
            win.storeDrafts()
            quitDialog.open()
        } else {
            Qt.quit()
        }
    }

    function storeDrafts() {
        if (win.dirty && backend.currentFile !== "" && !backend.externalFile)
            backend.saveDraft(backend.currentFile, editor.text)
        if (win.altDirty && win.altBackend !== null && win.altBackend.currentFile !== "")
            win.altBackend.saveDraft(win.altBackend.currentFile, altEditor.text)
    }

    function discardAllDrafts() {
        if (backend.currentFile !== "")
            backend.discardDraft(backend.currentFile)
        if (win.altBackend !== null && win.altBackend.currentFile !== "")
            win.altBackend.discardDraft(win.altBackend.currentFile)
    }

    function saveGeometry() {
        backend.saveUi({
            windowWidth: win.width,
            windowHeight: win.height,
            windowX: win.x,
            windowY: win.y,
            sidebarWidth: sidebarPane.width > 0 ? sidebarPane.width : win.sidebarPreferred,
            changesHeight: dockPane.height > 0 ? dockPane.height : win.dockPreferred,
            splitView: win.splitView,
            diffSideBySide: win.diffSideBySide,
            dockTab: win.dockTab,
            openTabs: win.openTabs,
            agentModel: win.agentModel
        })
    }

    // ---------------------------------------------------------------- files

    function rebuildFileRows() {
        var files = backend.files
        var filter = win.fileFilter.trim().toLowerCase()
        var rows = []
        var i
        if (filter !== "") {
            for (i = 0; i < files.length; ++i) {
                if (files[i].toLowerCase().indexOf(filter) >= 0)
                    rows.push({ path: files[i], name: files[i], depth: 0, isDir: false, expanded: false })
            }
            win.fileRows = rows
            return
        }
        if (!win.treeMode) {
            for (i = 0; i < files.length; ++i)
                rows.push({ path: files[i], name: files[i], depth: 0, isDir: false, expanded: false })
            win.fileRows = rows
            return
        }
        const root = { dirs: {}, files: [] }
        for (let k = 0; k < files.length; ++k) {
            const parts = files[k].split("/")
            let node = root
            let prefix = ""
            for (let p = 0; p < parts.length - 1; ++p) {
                const dirName = parts[p]
                prefix = prefix === "" ? dirName : prefix + "/" + dirName
                if (!node.dirs[dirName])
                    node.dirs[dirName] = { path: prefix, name: dirName, dirs: {}, files: [] }
                node = node.dirs[dirName]
            }
            node.files.push({ path: files[k], name: parts[parts.length - 1] })
        }
        const expanded = win.expandedDirs
        function walk(current, depth) {
            const dirNames = Object.keys(current.dirs).sort()
            for (let d = 0; d < dirNames.length; ++d) {
                const dir = current.dirs[dirNames[d]]
                const isOpen = expanded[dir.path] === true
                rows.push({ path: dir.path, name: dir.name, depth: depth, isDir: true, expanded: isOpen })
                if (isOpen)
                    walk(dir, depth + 1)
            }
            current.files.sort(function (a, b) { return a.name < b.name ? -1 : (a.name > b.name ? 1 : 0) })
            for (let f = 0; f < current.files.length; ++f)
                rows.push({ path: current.files[f].path, name: current.files[f].name, depth: depth, isDir: false, expanded: false })
        }
        walk(root, 0)
        win.fileRows = rows
    }

    function toggleFolder(path) {
        var next = {}
        for (let key in win.expandedDirs)
            next[key] = win.expandedDirs[key]
        if (next[path])
            delete next[path]
        else
            next[path] = true
        win.expandedDirs = next
        win.rebuildFileRows()
    }

    function expandAncestors(path) {
        if (!win.treeMode || path === "" || path.indexOf("/") < 0)
            return
        var parts = path.split("/")
        var next = {}
        for (let key in win.expandedDirs)
            next[key] = win.expandedDirs[key]
        var prefix = ""
        var changed = false
        for (let i = 0; i < parts.length - 1; ++i) {
            prefix = prefix === "" ? parts[i] : prefix + "/" + parts[i]
            if (next[prefix] !== true) {
                next[prefix] = true
                changed = true
            }
        }
        if (changed) {
            win.expandedDirs = next
            win.rebuildFileRows()
        }
    }

    onFileFilterChanged: win.rebuildFileRows()

    function openNewFileDialog() {
        win.fileDialogMode = "new"
        win.renameFrom = ""
        win.fileDialogError = ""
        fileDialogField.text = ""
        fileDialog.open()
        Qt.callLater(function () { fileDialogField.forceActiveFocus() })
    }

    function openRenameDialog(path) {
        if (path === "")
            return
        win.fileDialogMode = "rename"
        win.renameFrom = path
        win.fileDialogError = ""
        fileDialogField.text = path
        fileDialog.open()
        Qt.callLater(function () {
            fileDialogField.forceActiveFocus()
            fileDialogField.selectAll()
        })
    }

    function confirmFileDialog() {
        var path = fileDialogField.text.trim()
        if (path === "") {
            win.fileDialogError = qsTr("Write a file path.")
            return
        }
        if (win.fileDialogMode === "new") {
            if (!backend.createFile(path)) {
                win.fileDialogError = backend.message
                return
            }
            fileDialog.close()
            if (!win.dirty)
                backend.openFile(path)
        } else {
            if (!backend.renameFile(win.renameFrom, path)) {
                win.fileDialogError = backend.message
                return
            }
            fileDialog.close()
        }
    }

    function askDelete(path) {
        if (path === "")
            return
        win.deleteTarget = path
        win.deleteError = ""
        deleteDialog.open()
    }

    function confirmDelete() {
        if (backend.deleteFile(win.deleteTarget)) {
            deleteDialog.close()
        } else {
            win.deleteError = backend.message
        }
    }

    function askDiscard(path) {
        if (path === "" || backend.changedPaths.indexOf(path) < 0)
            return
        win.discardTarget = path
        win.discardError = ""
        confirmDiscardDialog.open()
    }

    function confirmDiscardFile() {
        if (backend.discardFile(win.discardTarget)) {
            confirmDiscardDialog.close()
        } else {
            win.discardError = backend.message
        }
    }

    // ----------------------------------------------------------- unsaved guard

    function performAction(action, arg) {
        if (action === "pull")
            backend.pull()
        else if (action === "checkout")
            backend.checkoutBranch(arg)
        else if (action === "script")
            backend.runScript(arg)
        else if (action === "reload")
            backend.reloadCurrent()
        else if (action === "open")
            win.discardAndOpenTab(arg)
        else if (action === "closeTab")
            win.closeTab(arg)
        else if (action === "repo") {
            if (backend.setRepoPath(arg)) {
                settingsDialog.close()
            } else {
                settingsRepoField.text = arg
                win.settingsError = backend.message
                settingsDialog.open()
                Qt.callLater(function () { settingsRepoField.forceActiveFocus() })
            }
        }
    }

    function runGuarded(action, arg) {
        if (win.dirty) {
            win.pendingFile = ""
            win.pendingAction = action
            win.pendingArg = arg || ""
            discardDialog.open()
        } else {
            win.performAction(action, arg || "")
        }
    }

    function requestPull() {
        win.runGuarded("pull", "")
    }

    function runScript(path) {
        win.runGuarded("script", path)
    }

    function switchBranch(name) {
        if (name === backend.branch)
            return
        win.runGuarded("checkout", name)
    }

    function resetEditorToDisk() {
        win.suppressDraft = true
        if (editor.text !== backend.fileContent)
            editor.text = backend.fileContent
        win.suppressDraft = false
    }

    // --------------------------------------------------------------- find bar

    function activeEditor() {
        return win.splitView && win.activePane === "alt" && win.altBackend !== null
                && win.altBackend.currentFileKind === "text" ? altEditor : editor
    }

    function activeFlick() {
        return win.activeEditor() === altEditor ? altEditorFlick : editorFlick
    }

    function activeEditable() {
        if (win.splitView && win.activePane === "alt" && win.altBackend !== null)
            return win.altBackend.currentFileKind === "text"
        return win.isEditable
    }

    function openFind() {
        if (!win.activeEditable())
            return
        win.replaceVisible = false
        win.findVisible = true
        findField.forceActiveFocus()
        findField.selectAll()
        win.updateFind(true)
    }

    function openReplace() {
        if (!win.activeEditable())
            return
        win.replaceVisible = true
        win.findVisible = true
        findField.forceActiveFocus()
        findField.selectAll()
        win.updateFind(true)
    }

    function closeFind() {
        win.findVisible = false
        win.replaceVisible = false
        win.findPositions = []
        win.findPos = 0
        win.activeEditor().forceActiveFocus()
    }

    function replaceAllInFile() {
        if (!win.activeEditable() || findField.text === "")
            return 0
        var ed = win.activeEditor()
        var needle = findField.text
        var replacement = replaceField.text
        var text = ed.text
        var hay = matchCaseBox.checked ? text : text.toLowerCase()
        var what = matchCaseBox.checked ? needle : needle.toLowerCase()
        var out = ""
        var from = 0
        var count = 0
        for (;;) {
            var at = hay.indexOf(what, from)
            if (at < 0)
                break
            out += text.substring(from, at) + replacement
            from = at + what.length
            count++
        }
        out += text.substring(from)
        if (count > 0) {
            ed.text = out
            win.updateFind(true)
        }
        return count
    }

    function replaceCurrentInFile() {
        if (!win.activeEditable() || win.findPositions.length === 0)
            return
        var ed = win.activeEditor()
        var at = win.findPositions[win.findPos]
        ed.select(at, at + findField.text.length)
        ed.removeSelectedText()
        ed.insert(at, replaceField.text)
        win.updateFind(true)
    }

    function replaceAllInRepository() {
        var count = backend.replaceInRepository(repoSearchField.text, repoReplaceField.text,
                                                 repoMatchCaseBox.checked)
        if (count > 0)
            win.runRepoSearch()
    }

    function updateFind(reset) {
        var ed = win.activeEditor()
        var needle = findField.text
        var text = ed.text
        var positions = []
        if (needle.length > 0) {
            const hay = matchCaseBox.checked ? text : text.toLowerCase()
            const what = matchCaseBox.checked ? needle : needle.toLowerCase()
            let from = 0
            while (from <= hay.length - what.length) {
                const at = hay.indexOf(what, from)
                if (at < 0)
                    break
                positions.push(at)
                from = at + Math.max(1, what.length)
            }
        }
        win.findPositions = positions
        if (positions.length === 0) {
            win.findPos = 0
            return
        }
        if (reset) {
            const start = ed.cursorPosition
            let idx = 0
            for (let i = 0; i < positions.length; ++i) {
                if (positions[i] >= start) {
                    idx = i
                    break
                }
            }
            win.findPos = idx
        } else if (win.findPos >= positions.length) {
            win.findPos = 0
        }
        win.selectFindMatch()
    }

    function selectFindMatch() {
        if (win.findPositions.length === 0 || findField.text.length === 0)
            return
        var at = win.findPositions[win.findPos]
        win.activeEditor().select(at, at + findField.text.length)
        Qt.callLater(win.ensureEditorCursorVisible)
    }

    function findNext() {
        win.updateFind(false)
        if (win.findPositions.length === 0)
            return
        win.findPos = (win.findPos + 1) % win.findPositions.length
        win.selectFindMatch()
    }

    function findPrevious() {
        win.updateFind(false)
        if (win.findPositions.length === 0)
            return
        win.findPos = (win.findPos - 1 + win.findPositions.length) % win.findPositions.length
        win.selectFindMatch()
    }

    function ensureEditorCursorVisible() {
        var flick = win.activeFlick()
        var ed = win.activeEditor()
        var r = ed.cursorRectangle
        if (r.y < flick.contentY + 8)
            flick.contentY = Math.max(0, r.y - 8)
        else if (r.y + r.height > flick.contentY + flick.height - 8)
            flick.contentY = Math.max(0, r.y + r.height - flick.height + 16)
        if (r.x < flick.contentX + 8)
            flick.contentX = Math.max(0, r.x - 8)
        else if (r.x + r.width > flick.contentX + flick.width - 8)
            flick.contentX = Math.max(0, r.x + r.width - flick.width + 16)
    }

    // --------------------------------------------------------------- editor

    function lineNumbersText() {
        var count = Math.max(1, editor.lineCount)
        var out = ""
        for (let i = 1; i <= count; ++i)
            out += i + (i < count ? "\n" : "")
        return out
    }

    function altLineNumbersText() {
        if (win.altBackend === null || win.altBackend.currentFileKind !== "text")
            return ""
        var count = Math.max(1, altEditor.lineCount)
        var out = ""
        for (let i = 1; i <= count; ++i)
            out += i + (i < count ? "\n" : "")
        return out
    }

    function previewCurrent() {
        if (backend.currentFile !== "")
            backend.openInBrowser("")
    }

    function adjustFont(delta) {
        backend.setEditorFontDelta(backend.editorFontDelta + delta)
    }

    function changePreviewZoom(direction) {
        const current = win.previewFit ? previewImage.fitScale : win.previewZoom
        win.previewFit = false
        win.previewZoom = Math.min(4, Math.max(0.25, current + direction * 0.25))
    }

    // -------------------------------------------------------------- markup

    function markupHtml() {
        if (!win.isMarkup)
            return ""
        var source = (editor.text !== backend.fileContent) ? editor.text : backend.fileContent
        return backend.renderMarkup(source, backend.markupKind)
    }

    // -------------------------------------------------------------- drafts

    function onEditorTextChanged() {
        // Changing the open file can emit textChanged before the backend sends
        // the new contents; ignore that duplicate so the old text is not saved
        // under the new file's path.
        const textNow = editor.text
        if (textNow === win.lastEditorText)
            return
        win.lastEditorText = textNow
        if (win.suppressDraft)
            return
        if (backend.currentFile !== "" && !backend.externalFile && win.isEditable)
            win.setTabBuffer(backend.currentFile, editor.text, editor.text !== backend.fileContent)
        if (win.dirty && backend.currentFile !== "" && !backend.externalFile) {
            win.draftCheckedFor = backend.currentFile
            draftTimer.restart()
        } else if (!win.dirty && backend.currentFile !== "" && !backend.externalFile
                   && win.draftCheckedFor === backend.currentFile && !draftDialog.opened) {
            if (backend.hasDraft(backend.currentFile))
                backend.discardDraft(backend.currentFile)
        }
    }

    function onAltEditorTextChanged() {
        if (win.suppressAltDraft || win.altBackend === null)
            return
        if (win.altDirty && win.altBackend.currentFile !== "")
            altDraftTimer.restart()
    }

    function checkDraftFor(path) {
        if (path === "" || path !== backend.currentFile || win.isPreview || backend.externalFile)
            return
        if (win.draftCheckedFor === path)
            return
        win.draftCheckedFor = path
        if (!backend.hasDraft(path))
            return
        var draft = backend.draftFor(path)
        if (draft === backend.fileContent) {
            backend.discardDraft(path)
            return
        }
        win.draftPath = path
        win.draftText = draft
        win.draftIsAlt = false
        draftDialog.open()
    }

    function restoreDraft() {
        if (win.draftIsAlt && win.altBackend !== null && win.draftPath !== ""
                && win.draftPath === win.altBackend.currentFile) {
            win.suppressAltDraft = true
            altEditor.text = win.draftText
            win.suppressAltDraft = false
            altDraftTimer.restart()
        } else if (win.draftPath !== "" && win.draftPath === backend.currentFile) {
            win.suppressDraft = true
            editor.text = win.draftText
            win.suppressDraft = false
            win.draftCheckedFor = win.draftPath
            draftTimer.restart()
        }
        win.draftIsAlt = false
        draftDialog.close()
    }

    function discardRecoveredDraft() {
        if (win.draftPath !== "") {
            if (win.draftIsAlt && win.altBackend !== null)
                win.altBackend.discardDraft(win.draftPath)
            else
                backend.discardDraft(win.draftPath)
        }
        win.draftIsAlt = false
        draftDialog.close()
    }

    // ---------------------------------------------------------- quick open

    function updateQuickOpen() {
        var query = quickOpenField.text.trim().toLowerCase()
        var files = backend.files
        var rows = []
        for (let i = 0; i < files.length && rows.length < 100; ++i) {
            if (query === "" || files[i].toLowerCase().indexOf(query) >= 0)
                rows.push(files[i])
        }
        win.quickOpenRows = rows
        if (rows.length === 0)
            win.quickOpenIndex = 0
        else if (win.quickOpenIndex >= rows.length)
            win.quickOpenIndex = rows.length - 1
        if (quickOpenList)
            quickOpenList.currentIndex = win.quickOpenIndex
    }

    function openQuickOpen() {
        win.quickOpenIndex = 0
        quickOpenField.text = ""
        win.updateQuickOpen()
        quickOpenPalette.open()
        Qt.callLater(function () {
            quickOpenField.forceActiveFocus()
            quickOpenField.selectAll()
        })
    }

    function moveQuickOpen(delta) {
        if (win.quickOpenRows.length === 0)
            return
        win.quickOpenIndex = Math.min(win.quickOpenRows.length - 1,
                                      Math.max(0, win.quickOpenIndex + delta))
        if (quickOpenList)
            quickOpenList.positionViewAtIndex(win.quickOpenIndex, ListView.Contain)
    }

    function openQuickOpenSelection() {
        if (win.quickOpenIndex < 0 || win.quickOpenIndex >= win.quickOpenRows.length)
            return
        var path = win.quickOpenRows[win.quickOpenIndex]
        quickOpenPalette.close()
        win.openInActivePane(path)
    }

    // --------------------------------------------------------- repo search

    function openRepoSearch() {
        repoSearchField.text = ""
        backend.searchRepository("", false)
        repoSearchDialog.open()
        Qt.callLater(function () {
            repoSearchField.forceActiveFocus()
            repoSearchField.selectAll()
        })
    }

    function runRepoSearch() {
        backend.searchRepository(repoSearchField.text, repoMatchCaseBox.checked)
    }

    function openSearchResult(path, line, query) {
        repoSearchDialog.close()
        win.openInActivePane(path)
        const term = query === undefined ? "" : String(query)
        Qt.callLater(function () {
            var ed = win.activeEditor()
            if (!ed || ed.text === undefined)
                return
            const lines = ed.text.split("\n")
            let pos = 0
            for (let i = 1; i < line && i <= lines.length; ++i)
                pos += lines[i - 1].length + 1
            const text = line >= 1 && line <= lines.length ? lines[line - 1] : ""
            let start = 0
            let length = text.length
            if (term !== "") {
                let at = text.indexOf(term)
                if (at < 0)
                    at = text.toLowerCase().indexOf(term.toLowerCase())
                if (at >= 0) {
                    start = at
                    length = term.length
                }
            }
            ed.cursorPosition = pos + start
            ed.select(pos + start, pos + start + length)
            ed.forceActiveFocus()
            win.ensureEditorCursorVisible()
        })
    }

    // ------------------------------------------------------------ conflicts

    function openConflict(path) {
        if (path === "")
            return
        win.conflictTarget = path
        backend.loadConflictSides(path)
        conflictDialog.open()
    }

    function changeFor(path) {
        var list = backend.changeList
        for (var i = 0; i < list.length; ++i) {
            if (String(list[i].path) === String(path))
                return list[i]
        }
        return null
    }

    function diffIsStaged() {
        var change = win.changeFor(backend.diffPath)
        return change !== null && change.staged === true && change.unstaged !== true
    }

    function shortcutRows() {
        var map = backend.shortcuts
        return [
            { key: "save", label: qsTr("Save file") },
            { key: "quit", label: qsTr("Quit Taller") },
            { key: "refresh", label: qsTr("Refresh repository") },
            { key: "newFile", label: qsTr("New file") },
            { key: "newProject", label: qsTr("New project") },
            { key: "openAgent", label: qsTr("Open opencode") },
            { key: "agentFile", label: qsTr("Ask opencode about this file") },
            { key: "terminal", label: qsTr("Toggle terminal tab") },
            { key: "find", label: qsTr("Find in file") },
            { key: "replace", label: qsTr("Replace in file") },
            { key: "findNext", label: qsTr("Find next") },
            { key: "quickOpen", label: qsTr("Quick open file") },
            { key: "repoSearch", label: qsTr("Search in repository") },
            { key: "goToLine", label: qsTr("Go to line") },
            { key: "commandPalette", label: qsTr("Command palette") },
            { key: "settings", label: qsTr("Open repository settings") },
            { key: "split", label: qsTr("Toggle split view") },
            { key: "github", label: qsTr("GitHub projects") }
        ].map(function (row) {
            row.sequence = String(map[row.key] || "")
            return row
        })
    }

    function resolveOpenConflict(strategy) {
        var path = win.conflictTarget
        conflictDialog.close()
        if (path !== "")
            backend.resolveConflict(path, strategy)
    }

    // --------------------------------------------------------------- diff

    function padLine(number, width) {
        var value = number > 0 ? String(number) : ""
        while (value.length < width)
            value = " " + value
        return value
    }

    function diffLineNumbersText() {
        const rows = backend.diffLines
        let maxLine = 1
        for (let k = 0; k < rows.length; ++k)
            maxLine = Math.max(maxLine, rows[k].oldLine || 0, rows[k].newLine || 0)
        const width = String(maxLine).length
        const out = []
        for (let i = 0; i < rows.length; ++i) {
            const row = rows[i]
            if (row.kind === "header" || row.kind === "hunk")
                out.push(win.padLine(0, width) + " " + win.padLine(0, width))
            else
                out.push(win.padLine(row.oldLine, width) + " " + win.padLine(row.newLine, width))
        }
        return out.join("\n")
    }

    function currentPdfMatchText() {
        if (backend.pdfMatchIndex < 0 || backend.pdfMatchIndex >= backend.pdfMatches.length)
            return ""
        var item = backend.pdfMatches[backend.pdfMatchIndex]
        return item && item.snippet !== undefined ? item.snippet : ""
    }

    function pdfMatchCountText() {
        if (pdfSearchField.text.trim() === "")
            return ""
        if (backend.pdfSearching)
            return qsTr("Searching…")
        if (backend.pdfMatches.length === 0)
            return qsTr("No matches")
        return qsTr("%1 / %2").arg(backend.pdfMatchIndex + 1).arg(backend.pdfMatches.length)
    }

    // ------------------------------------------------------------- dialogs

    function openSettings() {
        settingsRepoField.text = backend.repoPath
        win.settingsError = ""
        settingsDialog.open()
        Qt.callLater(function () {
            settingsRepoField.forceActiveFocus()
            settingsRepoField.selectAll()
        })
    }

    function applySettings() {
        var path = settingsRepoField.text
        if (path.trim() === backend.repoPath) {
            settingsDialog.close()
            return
        }
        if (win.dirty) {
            settingsDialog.close()
            win.runGuarded("repo", path)
            return
        }
        if (!backend.setRepoPath(path)) {
            win.settingsError = backend.message
            return
        }
        settingsDialog.close()
    }

    function openBranches() {
        newBranchField.text = ""
        var branchList = backend.branches
        win.compareBase = backend.branch !== "" ? backend.branch
                          : (branchList.length > 0 ? String(branchList[0]) : "")
        win.compareHead = ""
        for (var i = 0; i < branchList.length; ++i) {
            if (String(branchList[i]) !== win.compareBase) {
                win.compareHead = String(branchList[i])
                break
            }
        }
        branchDialog.open()
    }

    function openAmendDialog() {
        amendField.text = backend.commits.length > 0
                ? String(backend.commits[0].subject || "") : ""
        amendDialog.open()
        Qt.callLater(function () {
            amendField.forceActiveFocus()
            amendField.selectAll()
        })
    }

    function handleDroppedUrl(url) {
        var raw = String(url)
        if (raw.indexOf("file://") === 0) {
            let path = decodeURIComponent(raw.substring(7))
            const repo = String(backend.repoPath)
            if (repo !== "" && path.indexOf(repo + "/") === 0) {
                win.openInActivePane(path.substring(repo.length + 1))
                return
            }
            // The host part of file://localhost/... is empty on local drops.
            if (path.indexOf("/") !== 0 && path.indexOf("localhost/") === 0)
                path = path.substring(9)
            backend.openPath(path)
        } else {
            backend.openPath(raw)
        }
    }

    function openGithubDialog() {
        win.githubFilter = ""
        win.githubTab = 0
        win.cloneBranch = ""
        win.cloneShallow = false
        win.publishDescription = ""
        win.publishPrivate = false
        win.githubSearchQuery = ""
        githubUserField.text = backend.githubUser
        githubTokenField.text = ""
        githubProjectsDirField.text = backend.projectsDir
        githubFilterField.text = ""
        if (githubSearchField)
            githubSearchField.text = ""
        backend.refreshGithubLocalState()
        githubDialog.open()
        if (backend.githubUser !== "")
            backend.fetchGithubRepos()
        Qt.callLater(function () {
            if (backend.githubUser === "")
                githubUserField.forceActiveFocus()
        })
    }

    function connectGithub() {
        if (!backend.saveGithubSettings(githubUserField.text, githubTokenField.text,
                                        githubProjectsDirField.text))
            return
        githubTokenField.text = ""
        backend.fetchGithubRepos()
    }

    function openGithubProject(repo) {
        if (!repo)
            return
        if (repo.cloned) {
            githubDialog.close()
            win.runGuarded("repo", String(repo.localPath))
        } else if (win.cloneBranch.trim() !== "" || win.cloneShallow) {
            backend.cloneRepositoryWithOptions(String(repo.fullName), win.cloneBranch, win.cloneShallow)
        } else {
            backend.cloneRepository(String(repo.fullName))
        }
    }

    function runGithubSearch() {
        win.githubSearchQuery = githubSearchField.text
        backend.searchGithub(githubSearchField.text)
    }

    function cycleGithubSort() {
        if (win.githubSort === "updated")
            win.githubSort = "name"
        else if (win.githubSort === "name")
            win.githubSort = "stars"
        else if (win.githubSort === "stars")
            win.githubSort = "favorites"
        else
            win.githubSort = "updated"
    }

    function githubSortLabel() {
        if (win.githubSort === "name")
            return qsTr("Name")
        if (win.githubSort === "stars")
            return qsTr("Stars")
        if (win.githubSort === "favorites")
            return qsTr("Favorites")
        return qsTr("Updated")
    }

    function openRecentProject(path) {
        if (path === "")
            return
        githubDialog.close()
        win.runGuarded("repo", path)
    }

    // ---------------------------------------------------------- editor tabs

    function copyMap(source) {
        var out = {}
        for (var key in source)
            out[key] = source[key]
        return out
    }

    function addOpenTab(path) {
        if (path === "" || win.openTabs.indexOf(path) >= 0)
            return
        var tabs = win.openTabs.slice()
        tabs.push(path)
        win.openTabs = tabs
    }

    function removeOpenTab(path) {
        var tabs = []
        for (var i = 0; i < win.openTabs.length; ++i) {
            if (win.openTabs[i] !== path)
                tabs.push(win.openTabs[i])
        }
        win.openTabs = tabs
        var buffers = win.copyMap(win.tabBuffers)
        delete buffers[path]
        win.tabBuffers = buffers
        var dirty = win.copyMap(win.tabDirtyMap)
        delete dirty[path]
        win.tabDirtyMap = dirty
    }

    function setTabBuffer(path, text, isDirty) {
        if (path === "")
            return
        var buffers = win.copyMap(win.tabBuffers)
        var dirty = win.copyMap(win.tabDirtyMap)
        if (isDirty) {
            if (buffers[path] === text && dirty[path] === true)
                return
            buffers[path] = text
            dirty[path] = true
        } else {
            if (!(path in buffers) && !(path in dirty))
                return
            delete buffers[path]
            delete dirty[path]
        }
        win.tabBuffers = buffers
        win.tabDirtyMap = dirty
    }

    function clearTabState(path) {
        if (path === "")
            return
        var buffers = win.copyMap(win.tabBuffers)
        delete buffers[path]
        win.tabBuffers = buffers
        var dirty = win.copyMap(win.tabDirtyMap)
        delete dirty[path]
        win.tabDirtyMap = dirty
    }

    function isTabDirty(path) {
        if (path === backend.currentFile && !backend.externalFile)
            return win.dirty
        return win.tabDirtyMap[path] === true
    }

    function rememberActiveTab() {
        var path = backend.currentFile
        if (path === "" || backend.externalFile || !win.isEditable)
            return
        var changed = editor.text !== backend.fileContent
        win.setTabBuffer(path, editor.text, changed)
        if (changed)
            backend.saveDraft(path, editor.text)
    }

    function switchTab(path) {
        if (path === "" || path === backend.currentFile)
            return
        win.rememberActiveTab()
        win.addOpenTab(path)
        win.tabSwitchTarget = path
        backend.openFile(path)
    }

    function discardAndOpenTab(path) {
        if (backend.currentFile !== "" && !backend.externalFile) {
            backend.discardDraft(backend.currentFile)
            win.clearTabState(backend.currentFile)
        }
        win.addOpenTab(path)
        win.tabSwitchTarget = ""
        backend.openFile(path)
    }

    function closeTab(path) {
        if (path === backend.currentFile && !backend.externalFile) {
            if (win.dirty) {
                win.pendingFile = ""
                win.pendingAction = "closeTab"
                win.pendingArg = path
                discardDialog.open()
                return
            }
            win.clearTabState(path)
            backend.discardDraft(path)
            var index = win.openTabs.indexOf(path)
            var remaining = []
            for (var i = 0; i < win.openTabs.length; ++i) {
                if (win.openTabs[i] !== path)
                    remaining.push(win.openTabs[i])
            }
            if (remaining.length > 0) {
                var next = remaining[Math.min(Math.max(0, index), remaining.length - 1)]
                win.openTabs = remaining
                win.tabSwitchTarget = next
                backend.openFile(next)
            } else {
                win.openTabs = []
                win.addOpenTab(path)
                win.resetEditorToDisk()
            }
            return
        }
        win.removeOpenTab(path)
        backend.discardDraft(path)
    }

    function closeActiveTab() {
        if (backend.currentFile !== "")
            win.closeTab(backend.currentFile)
    }

    function pruneOpenTabs() {
        var files = backend.files
        var tabs = []
        for (var i = 0; i < win.openTabs.length; ++i) {
            if (files.indexOf(win.openTabs[i]) >= 0)
                tabs.push(win.openTabs[i])
        }
        if (tabs.length !== win.openTabs.length)
            win.openTabs = tabs
        if (backend.currentFile !== "" && files.indexOf(backend.currentFile) >= 0)
            win.addOpenTab(backend.currentFile)
    }

    // ------------------------------------------------------- go to line/location

    function openGoToLine() {
        if (!win.activeEditable())
            return
        goToLineField.text = ""
        win.goToLineError = ""
        goToLineDialog.open()
        Qt.callLater(function () {
            goToLineField.forceActiveFocus()
            goToLineField.selectAll()
        })
    }

    function confirmGoToLine() {
        var ed = win.activeEditor()
        var line = parseInt(goToLineField.text, 10)
        if (isNaN(line) || line < 1 || line > Math.max(1, ed.lineCount)) {
            win.goToLineError = qsTr("Enter a line between 1 and %1").arg(Math.max(1, ed.lineCount))
            return
        }
        var lines = ed.text.split("\n")
        var pos = 0
        for (var i = 0; i < line - 1 && i < lines.length; ++i)
            pos += lines[i].length + 1
        ed.cursorPosition = pos
        ed.select(pos, pos)
        ed.forceActiveFocus()
        goToLineDialog.close()
        Qt.callLater(win.ensureEditorCursorVisible)
    }

    function goToLocation(path, line) {
        if (path === "")
            return
        if (win.splitView && win.activePane === "alt" && win.altBackend !== null) {
            if (path !== win.altBackend.currentFile)
                win.selectAltFile(path)
        } else if (path !== backend.currentFile) {
            win.switchTab(path)
        }
        var targetLine = Math.max(1, Number(line) || 1)
        Qt.callLater(function () {
            var ed = win.activeEditor()
            if (!ed || ed.text === undefined)
                return
            var lines = ed.text.split("\n")
            var n = Math.min(targetLine, Math.max(1, lines.length))
            var pos = 0
            for (var i = 0; i < n - 1 && i < lines.length; ++i)
                pos += lines[i].length + 1
            ed.cursorPosition = pos
            ed.select(pos, pos)
            ed.forceActiveFocus()
            Qt.callLater(win.ensureEditorCursorVisible)
        })
    }

    function formatCurrentFile() {
        if (!win.isEditable || backend.currentFile === "")
            return
        var formatted = backend.formatText(backend.currentFile, editor.text)
        if (formatted !== editor.text)
            editor.text = formatted
    }

    // -------------------------------------------------------- command palette

    function paletteActions() {
        var list = [
            { label: qsTr("Save file"), hint: backend.shortcut("save"), action: "save" },
            { label: qsTr("Format file"), hint: "", action: "format" },
            { label: qsTr("Refresh repository"), hint: backend.shortcut("refresh"), action: "refresh" },
            { label: qsTr("New file…"), hint: backend.shortcut("newFile"), action: "newFile" },
            { label: qsTr("New project…"), hint: backend.shortcut("newProject"), action: "newProject" },
            { label: qsTr("Open repository settings"), hint: backend.shortcut("settings"), action: "settings" },
            { label: qsTr("GitHub projects"), hint: backend.shortcut("github"), action: "github" },
            { label: qsTr("Publish to GitHub"), hint: "", action: "publish" },
            { label: qsTr("Check GitHub activity"), hint: "", action: "activity" },
            { label: qsTr("Search GitHub repositories"), hint: "", action: "searchGithub" },
            { label: qsTr("Detect GitHub token"), hint: "", action: "detectAuth" },
            { label: qsTr("Check for updates"), hint: "", action: "update" },
            { label: qsTr("Toggle terminal tab"), hint: backend.shortcut("terminal"), action: "terminal" },
            { label: qsTr("Open opencode"), hint: backend.shortcut("openAgent"), action: "opencode" },
            { label: qsTr("Ask opencode about this file"), hint: backend.shortcut("agentFile"), action: "agentFile" },
            { label: qsTr("Explain this file with opencode"), hint: "", action: "agentExplain" },
            { label: qsTr("Review this file with opencode"), hint: "", action: "agentReview" },
            { label: qsTr("Refactor this file with opencode"), hint: "", action: "agentRefactor" },
            { label: qsTr("Fix this file with opencode"), hint: "", action: "agentFix" },
            { label: qsTr("Start reviewing opencode changes"), hint: "", action: "beginReview" },
            { label: qsTr("Accept opencode changes"), hint: "", action: "acceptAgent" },
            { label: qsTr("Discard opencode changes"), hint: "", action: "discardAgent" },
            { label: qsTr("Find in file"), hint: backend.shortcut("find"), action: "find" },
            { label: qsTr("Replace in file"), hint: backend.shortcut("replace"), action: "replace" },
            { label: qsTr("Find next"), hint: backend.shortcut("findNext"), action: "findNext" },
            { label: qsTr("Quick open file"), hint: backend.shortcut("quickOpen"), action: "quickOpen" },
            { label: qsTr("Search in repository"), hint: backend.shortcut("repoSearch"), action: "repoSearch" },
            { label: qsTr("Go to line"), hint: backend.shortcut("goToLine"), action: "goToLine" },
            { label: qsTr("Close current tab"), hint: "", action: "closeTab" },
            { label: qsTr("Toggle split view"), hint: backend.shortcut("split"), action: "split" },
            { label: qsTr("Toggle side-by-side diff"), hint: "", action: "diffMode" },
            { label: qsTr("Show changes tab"), hint: "", action: "changes" },
            { label: qsTr("Show history tab"), hint: "", action: "history" },
            { label: qsTr("Show output tab"), hint: "", action: "output" },
            { label: qsTr("Show problems tab"), hint: "", action: "problems" },
            { label: qsTr("Stage all changes"), hint: "", action: "stageAll" },
            { label: qsTr("Unstage all changes"), hint: "", action: "unstageAll" },
            { label: qsTr("Write a commit message"), hint: "", action: "commit" },
            { label: qsTr("Push"), hint: "", action: "push" },
            { label: qsTr("Pull"), hint: "", action: "pull" },
            { label: qsTr("Fetch"), hint: "", action: "fetch" },
            { label: qsTr("Git tools: stashes, remotes and tags"), hint: "", action: "gitTools" },
            { label: qsTr("Branches and comparison"), hint: "", action: "branches" },
            { label: qsTr("File history"), hint: "", action: "fileHistory" },
            { label: qsTr("Undo last file delete or rename"), hint: "", action: "undoFile" },
            { label: qsTr("Reset editor font size"), hint: "", action: "fontReset" },
            { label: qsTr("Keyboard shortcuts"), hint: "F1", action: "help" },
            { label: qsTr("Quit Taller"), hint: backend.shortcut("quit"), action: "quit" }
        ]
        var tasks = backend.tasks
        for (var i = 0; i < tasks.length; ++i) {
            list.push({ label: qsTr("Run task: %1").arg(String(tasks[i].label)), hint: "",
                        action: "task", arg: String(tasks[i].id) })
        }
        return list
    }

    function updatePalette() {
        var query = paletteField.text.trim().toLowerCase()
        var actions = win.paletteActions()
        var rows = []
        for (var i = 0; i < actions.length; ++i) {
            if (query === "" || String(actions[i].label).toLowerCase().indexOf(query) >= 0)
                rows.push(actions[i])
        }
        win.paletteRows = rows
        if (rows.length === 0)
            win.paletteIndex = 0
        else if (win.paletteIndex >= rows.length)
            win.paletteIndex = rows.length - 1
        if (paletteList)
            paletteList.currentIndex = win.paletteIndex
    }

    function openPalette() {
        paletteField.text = ""
        win.paletteIndex = 0
        win.updatePalette()
        commandPalette.open()
        Qt.callLater(function () {
            paletteField.forceActiveFocus()
            paletteField.selectAll()
        })
    }

    function movePalette(delta) {
        if (win.paletteRows.length === 0)
            return
        win.paletteIndex = Math.min(win.paletteRows.length - 1,
                                    Math.max(0, win.paletteIndex + delta))
        if (paletteList)
            paletteList.positionViewAtIndex(win.paletteIndex, ListView.Contain)
    }

    function runPaletteSelection() {
        if (win.paletteIndex < 0 || win.paletteIndex >= win.paletteRows.length)
            return
        var row = win.paletteRows[win.paletteIndex]
        commandPalette.close()
        win.runPaletteAction(String(row.action), row.arg === undefined ? "" : String(row.arg))
    }

    function runPaletteAction(action, arg) {
        if (action === "save")
            win.saveCurrent()
        else if (action === "format")
            win.formatCurrentFile()
        else if (action === "refresh")
            backend.refresh()
        else if (action === "newFile")
            win.openNewFileDialog()
        else if (action === "newProject")
            win.openProjectWizard()
        else if (action === "settings")
            win.openSettings()
        else if (action === "github")
            win.openGithubDialog()
        else if (action === "publish") {
            win.githubTab = 2
            win.openGithubDialog()
            win.githubTab = 2
        } else if (action === "activity") {
            win.openGithubDialog()
            win.githubTab = 1
            backend.fetchGithubActivity()
        } else if (action === "searchGithub") {
            win.openGithubDialog()
            win.githubTab = 3
        } else if (action === "detectAuth") {
            backend.detectGithubAuth()
            win.openGithubDialog()
        } else if (action === "update") {
            win.openSettings()
            backend.checkForUpdates(true)
        } else if (action === "terminal")
            win.openTerminalTab()
        else if (action === "opencode")
            win.openOpenCodeTab("")
        else if (action === "agentFile")
            win.openOpenCodeTab(backend.agentPromptForFile())
        else if (action === "agentExplain")
            win.openOpenCodeAction("explain")
        else if (action === "agentReview")
            win.openOpenCodeAction("review")
        else if (action === "agentRefactor")
            win.openOpenCodeAction("refactor")
        else if (action === "agentFix")
            win.openOpenCodeAction("fix")
        else if (action === "beginReview")
            backend.beginAgentReview()
        else if (action === "acceptAgent")
            backend.acceptAgentChanges()
        else if (action === "discardAgent")
            backend.discardAgentChanges()
        else if (action === "find")
            win.openFind()
        else if (action === "replace")
            win.openReplace()
        else if (action === "findNext")
            win.findNext()
        else if (action === "quickOpen")
            win.openQuickOpen()
        else if (action === "repoSearch")
            win.openRepoSearch()
        else if (action === "goToLine")
            win.openGoToLine()
        else if (action === "closeTab")
            win.closeActiveTab()
        else if (action === "split")
            win.toggleSplitView()
        else if (action === "diffMode") {
            win.diffSideBySide = !win.diffSideBySide
            win.saveGeometry()
        } else if (action === "changes") {
            win.dockTab = 0
        } else if (action === "history") {
            win.dockTab = 1
        } else if (action === "output") {
            win.dockTab = 2
        } else if (action === "problems") {
            win.dockTab = 5
        } else if (action === "stageAll")
            backend.stageAll()
        else if (action === "unstageAll")
            backend.unstageAll()
        else if (action === "commit") {
            win.dockTab = 0
            commitField.forceActiveFocus()
        } else if (action === "push")
            backend.push()
        else if (action === "pull")
            win.requestPull()
        else if (action === "fetch")
            backend.fetch()
        else if (action === "gitTools")
            win.openGitExtrasDialog()
        else if (action === "branches")
            win.openBranches()
        else if (action === "fileHistory")
            win.openFileHistory(backend.currentFile)
        else if (action === "undoFile")
            backend.undoFileOperation()
        else if (action === "fontReset")
            backend.setEditorFontDelta(0)
        else if (action === "help")
            help.open()
        else if (action === "quit")
            win.requestQuit()
        else if (action === "task")
            backend.runTask(arg)
    }

    // ------------------------------------------------------- project wizard

    function openProjectWizard() {
        win.projectParent = backend.projectsDir !== "" ? backend.projectsDir : "~/Projects"
        win.projectName = ""
        win.projectTemplate = "empty"
        win.projectError = ""
        projectWizard.open()
        Qt.callLater(function () {
            projectNameField.forceActiveFocus()
            projectNameField.selectAll()
        })
    }

    function templateLabel(id) {
        if (id === "web")
            return qsTr("Web page")
        if (id === "python")
            return qsTr("Python")
        if (id === "node")
            return qsTr("Node.js")
        if (id === "qt")
            return qsTr("Qt Widgets")
        if (id === "rust")
            return qsTr("Rust")
        return qsTr("Blank repository")
    }

    function confirmProjectWizard() {
        if (win.projectName.trim() === "") {
            win.projectError = qsTr("Write a project name.")
            return
        }
        if (backend.createProject(win.projectParent, win.projectName, win.projectTemplate)) {
            win.projectError = ""
            projectWizard.close()
        } else {
            win.projectError = backend.message
        }
    }

    // ---------------------------------------------------------- git extras

    function openGitExtrasDialog() {
        win.newTagName = ""
        win.newRemoteName = ""
        win.newRemoteUrl = ""
        win.stashMessage = ""
        gitExtrasDialog.open()
    }

    function openFileHistory(path) {
        if (path === "")
            return
        win.fileHistoryTarget = path
        backend.showFileHistory(path)
        fileHistoryDialog.open()
    }

    function showCommitFromHistory(hash) {
        fileHistoryDialog.close()
        win.dockTab = 1
        backend.showCommit(hash)
    }

    // ------------------------------------------------------------ opencode

    function openOpenCodeAction(kind) {
        var verb = "Explain"
        if (kind === "review")
            verb = "Review"
        else if (kind === "refactor")
            verb = "Refactor"
        else if (kind === "fix")
            verb = "Fix bugs in"
        var prompt = (backend.currentFile !== ""
                      ? verb + " " + backend.currentFile + " in this repository."
                      : verb + " this repository.")
        if (editor.text !== "" && win.activeEditable())
            prompt += "\n\n" + editor.text.slice(0, 6000)
        backend.beginAgentReview()
        win.openOpenCodeTab(prompt)
    }

    function findCountText() {
        if (findField.text === "")
            return ""
        if (win.findPositions.length === 0)
            return qsTr("No matches")
        var current = Number(win.findPos + 1).toLocaleString(Qt.locale(), "f", 0)
        var total = Number(win.findPositions.length).toLocaleString(Qt.locale(), "f", 0)
        return qsTr("%1 / %2").arg(current).arg(total)
    }

    onClosing: function (close) {
        win.saveGeometry()
        if (win.anyDirty && !win.quitApproved) {
            win.storeDrafts()
            close.accepted = false
            quitDialog.open()
        }
    }

    onActiveChanged: if (active) backend.refresh()

    Component.onCompleted: {
        var ui = backend.savedUi
        win.width = Math.max(win.minimumWidth, Number(ui.windowWidth) || 1180)
        win.height = Math.max(win.minimumHeight, Number(ui.windowHeight) || 780)
        if (Number(ui.windowX) >= 0 && Number(ui.windowY) >= 0) {
            win.x = Number(ui.windowX)
            win.y = Number(ui.windowY)
        }
        win.sidebarPreferred = Number(ui.sidebarWidth) > 0 ? Number(ui.sidebarWidth) : 280
        win.dockPreferred = Number(ui.changesHeight) > 0 ? Number(ui.changesHeight) : 250
        win.diffSideBySide = String(ui.diffSideBySide) === "true"
        win.agentModel = String(ui.agentModel || "")
        win.rebuildFileRows()
        var savedTabs = ui.openTabs || []
        for (var t = 0; t < savedTabs.length; ++t) {
            if (backend.files.indexOf(String(savedTabs[t])) >= 0)
                win.addOpenTab(String(savedTabs[t]))
        }
        win.openDefaultFile()
        if (backend.currentFile !== "" && !backend.externalFile)
            win.addOpenTab(backend.currentFile)
        var savedDock = Number(ui.dockTab) || 0
        if (savedDock >= 0 && savedDock <= 5)
            win.dockTab = savedDock
        if (String(ui.splitView) === "true")
            win.enableSplitView()
        if (backend.repoValid && win.dockTab === 3)
            Qt.callLater(win.openTerminalTab)
        else if (backend.repoValid && win.dockTab === 4)
            Qt.callLater(function () { win.openOpenCodeTab("") })
    }

    Connections {
        target: backend

        function onFilesChanged() {
            win.openDefaultFile()
            win.rebuildFileRows()
            win.pruneOpenTabs()
            if (win.splitView && win.altBackend !== null && win.altBackend.currentFile === "")
                win.openAltDefaultFile()
        }

        function onFileContentChanged() {
            const activePath = backend.currentFile
            if (win.tabSwitchTarget === activePath && activePath !== ""
                    && Object.prototype.hasOwnProperty.call(win.tabBuffers, activePath)) {
                win.suppressDraft = true
                if (editor.text !== win.tabBuffers[activePath])
                    editor.text = win.tabBuffers[activePath]
                win.suppressDraft = false
                win.draftCheckedFor = activePath
                win.setTabBuffer(activePath, editor.text, editor.text !== backend.fileContent)
            } else if (editor.text !== backend.fileContent) {
                win.suppressDraft = true
                editor.text = backend.fileContent
                win.suppressDraft = false
                if (activePath !== "" && !backend.externalFile)
                    win.setTabBuffer(activePath, "", false)
            }
            win.tabSwitchTarget = ""
            if (backend.currentFile !== "" && !win.isPreview) {
                const path = backend.currentFile
                Qt.callLater(function () { win.checkDraftFor(path) })
            }
        }

        function onCurrentFileChanged() {
            // Text is refreshed by onFileContentChanged; a rename only changes
            // the path, so unsaved edits must stay in the editor.
            if (backend.currentFile !== "" && backend.repoValid && !backend.externalFile)
                win.addOpenTab(backend.currentFile)
            if (win.isPreview) {
                win.findVisible = false
                win.findPositions = []
                win.findPos = 0
            } else if (win.findVisible) {
                win.updateFind(true)
            }
            win.showMarkupPreview = false
            win.draftCheckedFor = ""
            win.draftPath = ""
            if (pdfSearchField.text !== "") {
                pdfSearchTimer.stop()
                pdfSearchField.text = ""
            }
            win.previewFit = true
            win.previewZoom = 1.0
            if (win.fileFilter.trim() === "")
                win.expandAncestors(backend.currentFile)
        }

        function onDiskChangedChanged() {
            if (!backend.diskChanged)
                return
            if (!backend.diskMissing && !win.dirty) {
                win.suppressDraft = true
                backend.reloadCurrent()
                win.suppressDraft = false
            }
        }

        function onChangesChanged() {
            if (backend.conflictPaths.length > 0 || backend.mergeInProgress)
                win.dockTab = 0
        }

        function onRepoChanged() {
            searchField.text = ""
            win.expandedDirs = ({})
            win.openTabs = []
            win.tabBuffers = ({})
            win.tabDirtyMap = ({})
            win.tabSwitchTarget = ""
            win.rebuildFileRows()
            win.altPendingFile = ""
            if (win.altBackend !== null)
                win.altBackend.setRepoPath(backend.repoPath)
            terminalSession.stop()
            agentSession.stop()
            win.terminalRepo = ""
            win.agentRepo = ""
            win.agentRunningPrompt = ""
            win.agentCommandModel = ""
            if (win.dockTab === 3)
                win.openTerminalTab()
            else if (win.dockTab === 4)
                win.openOpenCodeTab("")
        }

        function onOperationFinished(operation, ok) {
            if (operation === "commit" && ok)
                commitField.text = ""
        }

        function onScriptChanged() {
            if (backend.scriptRunning)
                win.dockTab = 2
        }

        function onCloneFinished(fullName, path, ok, error) {
            if (!ok)
                return
            githubDialog.close()
            win.runGuarded("repo", path)
        }

        function onOutputChanged() {
            Qt.callLater(function () {
                outputArea.cursorPosition = outputArea.text.length
                outputFlick.contentY = Math.max(0, outputFlick.contentHeight - outputFlick.height)
            })
        }
    }

    Connections {
        target: win.altBackend

        function onFileContentChanged() {
            if (win.altBackend === null)
                return
            if (altEditor.text !== win.altBackend.fileContent) {
                win.suppressAltDraft = true
                altEditor.text = win.altBackend.fileContent
                win.suppressAltDraft = false
            }
        }

        function onCurrentFileChanged() {
            if (win.altBackend !== null && win.altBackend.currentFileKind !== "text"
                    && win.splitView && win.activePane === "alt")
                win.activePane = "main"
        }

        function onDiskChangedChanged() {
            if (win.altBackend === null || !win.altBackend.diskChanged)
                return
            if (!win.altBackend.diskMissing && !win.altDirty) {
                win.suppressAltDraft = true
                win.altBackend.reloadCurrent()
                win.suppressAltDraft = false
            }
        }

        function onFilesChanged() {
            if (win.altBackend !== null && win.altBackend.currentFile === ""
                    && win.altBackend.repoPath === backend.repoPath)
                win.openAltDefaultFile()
        }
    }

    // This is an app you type into most of the time, so shortcuts live on Ctrl
    // and F1 instead of bare letters.
    Shortcut { sequence: backend.shortcut("save"); onActivated: win.saveCurrent() }
    Shortcut { sequence: backend.shortcut("quit"); onActivated: win.requestQuit() }
    Shortcut { sequence: backend.shortcut("refresh"); onActivated: backend.refresh() }
    Shortcut { sequence: backend.shortcut("openAgent"); onActivated: win.openOpenCodeTab("") }
    Shortcut { sequence: backend.shortcut("agentFile"); onActivated: win.openOpenCodeTab(backend.agentPromptForFile()) }
    Shortcut { sequence: backend.shortcut("terminal"); onActivated: win.openTerminalTab() }
    Shortcut { sequence: backend.shortcut("find"); onActivated: win.openFind() }
    Shortcut { sequence: backend.shortcut("replace"); onActivated: win.openReplace() }
    Shortcut { sequence: backend.shortcut("findNext"); onActivated: win.findNext() }
    Shortcut { sequence: backend.shortcut("quickOpen"); onActivated: win.openQuickOpen() }
    Shortcut { sequence: backend.shortcut("repoSearch"); onActivated: win.openRepoSearch() }
    Shortcut { sequence: backend.shortcut("newFile"); onActivated: win.openNewFileDialog() }
    Shortcut { sequence: backend.shortcut("newProject"); onActivated: win.openProjectWizard() }
    Shortcut { sequence: backend.shortcut("settings"); onActivated: win.openSettings() }
    Shortcut { sequence: backend.shortcut("github"); onActivated: win.openGithubDialog() }
    Shortcut { sequence: backend.shortcut("commandPalette"); onActivated: win.openPalette() }
    Shortcut { sequence: backend.shortcut("goToLine"); onActivated: win.openGoToLine() }
    Shortcut { objectName: "splitShortcut"; sequence: backend.shortcut("split"); onActivated: win.toggleSplitView() }
    Shortcut {
        sequence: "Ctrl+Shift+V"
        onActivated: if (win.isMarkup) win.showMarkupPreview = !win.showMarkupPreview
    }
    Shortcut {
        sequence: "Ctrl+="
        onActivated: if (win.isPreview) win.changePreviewZoom(1); else win.adjustFont(1)
    }
    Shortcut {
        sequence: "Ctrl+-"
        onActivated: if (win.isPreview) win.changePreviewZoom(-1); else win.adjustFont(-1)
    }
    Shortcut {
        sequence: "PgUp"
        enabled: win.isPdfPreview && !backend.pdfLoading
        onActivated: backend.goToPdfPage(backend.pdfPage - 1)
    }
    Shortcut {
        sequence: "PgDown"
        enabled: win.isPdfPreview && !backend.pdfLoading
        onActivated: backend.goToPdfPage(backend.pdfPage + 1)
    }
    Shortcut { sequence: "F5"; onActivated: win.previewCurrent() }
    Shortcut { sequence: "F1"; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "Ctrl+?"; onActivated: help.opened ? help.close() : help.open() }

    Timer {
        id: draftTimer
        interval: 700
        onTriggered: {
            if (win.dirty && backend.currentFile !== "" && !backend.externalFile)
                backend.saveDraft(backend.currentFile, editor.text)
        }
    }
    Timer {
        id: altDraftTimer
        interval: 700
        onTriggered: {
            if (win.altDirty && win.altBackend !== null && win.altBackend.currentFile !== "")
                win.altBackend.saveDraft(win.altBackend.currentFile, altEditor.text)
        }
    }
    Timer {
        id: pdfSearchTimer
        interval: 300
        onTriggered: backend.searchPdf(pdfSearchField.text)
    }
    Timer {
        id: repoSearchTimer
        interval: 250
        onTriggered: win.runRepoSearch()
    }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // Top bar: repository, branch, git actions, terminal, opencode.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: win.topBarHeight
                color: win.chromeBackground

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: win.borderColor
                    opacity: 0.75
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 6

                    Label {
                        text: "Taller"
                        font.bold: true
                        font.pixelSize: theme.textSize + 5
                        color: theme.foreground
                    }
                    VDivider { Layout.leftMargin: 4; Layout.rightMargin: 2 }
                    CompactButton {
                        id: repoButton
                        objectName: "repoButton"
                        Layout.maximumWidth: 180
                        text: (backend.repoValid ? backend.repoName : qsTr("Open repository")) + " ▾"
                        outline: true
                        onClicked: win.openSettings()
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Change repository")
                    }
                    CompactButton {
                        objectName: "newProjectButton"
                        Layout.maximumWidth: 150
                        text: win.compactLayout ? "+" : qsTr("New project")
                        outline: true
                        onClicked: win.openProjectWizard()
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Create a project from a template (Ctrl+Shift+N)")
                    }
                    CompactButton {
                        objectName: "githubButton"
                        Layout.maximumWidth: 150
                        text: qsTr("GitHub")
                        outline: true
                        onClicked: win.openGithubDialog()
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Connect a GitHub user and open their projects")
                    }
                    CompactButton {
                        id: branchButton
                        objectName: "branchButton"
                        Layout.maximumWidth: 200
                        text: (backend.branch === "" ? qsTr("No branch") : backend.branch) + " ▾"
                        outline: true
                        enabled: backend.branch !== "" || backend.branches.length > 0
                        onClicked: win.openBranches()
                        ToolTip.visible: hovered
                        ToolTip.text: backend.upstream !== ""
                                      ? qsTr("Branch %1 tracking %2").arg(backend.branch).arg(backend.upstream)
                                      : qsTr("Branches and fetch")
                    }
                    Label {
                        visible: backend.ahead > 0 || backend.behind > 0
                        text: "↑" + backend.ahead + " ↓" + backend.behind
                        color: theme.accent
                        font.bold: true
                        font.pixelSize: theme.textSize
                    }
                    Item { Layout.fillWidth: true }

                    CompactButton {
                        objectName: "pullButton"
                        text: win.compactLayout ? "↓" : qsTr("Pull")
                        enabled: !backend.busy && backend.branch !== ""
                        onClicked: win.requestPull()
                    }
                    CompactButton {
                        objectName: "pushButton"
                        text: win.compactLayout ? "↑" : qsTr("Push")
                        enabled: !backend.busy && backend.branch !== ""
                        onClicked: backend.push()
                    }
                    VDivider {}
                    CompactButton {
                        objectName: "refreshButton"
                        text: win.compactLayout ? "↻" : qsTr("Refresh")
                        enabled: !backend.busy
                        onClicked: backend.refresh()
                    }
                    CompactButton {
                        objectName: "terminalButton"
                        text: win.compactLayout ? ">_" : qsTr("Terminal")
                        enabled: backend.repoValid
                        onClicked: win.openTerminalTab()
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Open the terminal tab")
                    }
                    VDivider {}
                    CompactButton {
                        objectName: "settingsButton"
                        text: win.compactLayout ? "⚙" : qsTr("Settings")
                        onClicked: win.openSettings()
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Repository path and editor font size")
                    }
                    PrimaryButton {
                        objectName: "agentButton"
                        text: "opencode"
                        Layout.leftMargin: 2
                        enabled: backend.repoValid
                        onClicked: win.openOpenCodeTab("")
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Open the opencode tab")
                    }
                }
            }

            SplitView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                orientation: Qt.Horizontal
                handle: Rectangle {
                    implicitWidth: 5
                    color: SplitHandle.pressed ? theme.accent
                         : (SplitHandle.hovered ? (win.borderColor) : "transparent")
                }

                // Left pane: the repository files, as a folder tree or a flat
                // list, filtered by the search field.
                Rectangle {
                    id: sidebarPane
                    SplitView.minimumWidth: 220
                    SplitView.preferredWidth: win.sidebarPreferred
                    SplitView.maximumWidth: 560
                    SplitView.fillHeight: true
                    color: win.chromeBackground

                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 1
                        color: win.borderColor
                        opacity: 0.75
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 11
                        anchors.topMargin: 10
                        anchors.bottomMargin: 8
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Label {
                                Layout.fillWidth: true
                                text: qsTr("Files").toUpperCase()
                                font.bold: true
                                font.pixelSize: Math.max(9, theme.textSize - 1)
                                font.letterSpacing: 0.8
                                color: win.mutedText
                                leftPadding: 4
                            }
                            CompactButton {
                                objectName: "undoFileButton"
                                visible: backend.canUndoFile
                                dense: true
                                text: qsTr("Undo")
                                onClicked: backend.undoFileOperation()
                                ToolTip.visible: hovered
                                ToolTip.text: backend.fileUndoLabel
                            }
                            CompactButton {
                                id: newFileButton
                                objectName: "newFileButton"
                                dense: true
                                text: "+"
                                font.pixelSize: theme.textSize + 2
                                font.bold: true
                                onClicked: win.openNewFileDialog()
                                ToolTip.visible: hovered
                                ToolTip.text: qsTr("New file")
                            }
                            CompactButton {
                                id: recentButton
                                objectName: "recentButton"
                                dense: true
                                text: qsTr("Recent")
                                enabled: backend.recentFiles.length > 0
                                onClicked: recentMenu.open()
                                ToolTip.visible: hovered
                                ToolTip.text: qsTr("Recent files")

                                AppMenu {
                                    id: recentMenu
                                    y: recentButton.height
                                    x: win.rightToLeft ? recentButton.width - width : 0
                                    width: 280
                                    Repeater {
                                        model: backend.recentFiles
                                        delegate: AppMenuItem {
                                            required property string modelData
                                            text: modelData
                                            onTriggered: win.openInActivePane(modelData)
                                        }
                                    }
                                }
                            }
                            CompactButton {
                                id: viewButton
                                objectName: "viewButton"
                                dense: true
                                text: win.treeMode ? qsTr("Tree") : qsTr("Flat")
                                onClicked: {
                                    win.treeMode = !win.treeMode
                                    win.rebuildFileRows()
                                }
                                ToolTip.visible: hovered
                                ToolTip.text: qsTr("Switch between folder tree and flat list")
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            AppField {
                                id: searchField
                                objectName: "fileSearchField"
                                Layout.fillWidth: true
                                implicitHeight: win.denseControlHeight + 4
                                placeholderText: qsTr("Search files")
                                selectByMouse: true
                                onTextChanged: win.fileFilter = text
                                Keys.onEscapePressed: text = ""
                            }
                            CompactButton {
                                objectName: "clearSearchButton"
                                visible: searchField.text !== ""
                                dense: true
                                text: "×"
                                font.pixelSize: theme.textSize + 2
                                onClicked: searchField.text = ""
                                ToolTip.visible: hovered
                                ToolTip.text: qsTr("Clear search")
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            ListView {
                                id: fileList
                                objectName: "fileList"
                                anchors.fill: parent
                                clip: true
                                spacing: 1
                                model: win.fileRows
                                ScrollBar.vertical: ScrollBar {}
                                delegate: Rectangle {
                                    id: fileRow
                                    required property var modelData
                                    required property int index
                                    readonly property bool selected: !fileRow.modelData.isDir
                                                                     && fileRow.modelData.path === backend.currentFile
                                    readonly property bool changed: backend.changedPaths.indexOf(fileRow.modelData.path) >= 0
                                    width: ListView.view.width
                                    height: Math.max(30, theme.textSize + 18)
                                    radius: Math.min(6, theme.radius)
                                    color: fileRow.selected ? win.selectedRowFill
                                           : (rowMouse.containsMouse ? win.hoverFill : "transparent")

                                    Rectangle {
                                        visible: fileRow.selected
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 2
                                        width: 2
                                        height: Math.min(parent.height - 10, 16)
                                        radius: 1
                                        color: theme.accent
                                    }

                                    Label {
                                        anchors.fill: parent
                                        leftPadding: win.rightToLeft ? 8 : 12 + fileRow.modelData.depth * 14
                                        rightPadding: win.rightToLeft ? 12 + fileRow.modelData.depth * 14 : 8
                                        verticalAlignment: Text.AlignVCenter
                                        text: fileRow.modelData.isDir
                                              ? (fileRow.modelData.expanded ? "▾ " : "▸ ") + fileRow.modelData.name
                                              : ((win.treeMode && win.fileFilter.trim() === "")
                                                 ? fileRow.modelData.name : fileRow.modelData.path)
                                        elide: Text.ElideMiddle
                                        font.pixelSize: theme.textSize + 1
                                        font.bold: fileRow.selected || fileRow.modelData.isDir
                                                  || fileRow.changed
                                        color: fileRow.selected ? theme.accent
                                               : fileRow.changed ? theme.accent
                                               : fileRow.modelData.isDir ? win.mutedText
                                               : theme.foreground
                                    }
                                    MouseArea {
                                        id: rowMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: function (mouse) {
                                            if (mouse.button === Qt.RightButton) {
                                                if (!fileRow.modelData.isDir) {
                                                    win.fileMenuTarget = fileRow.modelData.path
                                                    fileMenu.popup()
                                                }
                                            } else if (fileRow.modelData.isDir) {
                                                win.toggleFolder(fileRow.modelData.path)
                                            } else {
                                                win.openInActivePane(fileRow.modelData.path)
                                            }
                                        }
                                    }
                                    ToolTip.visible: rowMouse.containsMouse && !fileRow.modelData.isDir
                                                           && win.treeMode && win.fileFilter.trim() === ""
                                    ToolTip.text: fileRow.modelData.path
                                    ToolTip.delay: 500
                                }
                            }

                            Label {
                                anchors.centerIn: parent
                                width: parent.width - 20
                                visible: win.fileRows.length === 0
                                text: win.fileFilter.trim() !== ""
                                      ? qsTr("No matching files")
                                      : (backend.repoValid ? qsTr("No files") : qsTr("No repository open."))
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.Wrap
                                color: win.mutedText
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: backend.files.length > 0
                            wrapMode: Text.Wrap
                            font.pixelSize: Math.max(9, theme.textSize - 1)
                            color: win.subtleText
                            text: qsTr("Right-click a file to rename or delete it.")
                            leftPadding: 4
                        }
                    }
                }

                // Right side: editor above, git and output dock below.
                SplitView {
                    orientation: Qt.Vertical
                    SplitView.fillWidth: true
                    SplitView.fillHeight: true
                    handle: Rectangle {
                        implicitHeight: 5
                        color: SplitHandle.pressed ? theme.accent
                             : (SplitHandle.hovered ? (win.borderColor) : "transparent")
                    }

                    ColumnLayout {
                        SplitView.fillWidth: true
                        SplitView.fillHeight: true
                        SplitView.minimumHeight: 170
                        spacing: 0

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: win.toolbarHeight
                            color: win.chromeBackground

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 1
                                color: win.borderColor
                                opacity: 0.75
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 3

                                Label {
                                    objectName: "fileTitle"
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 60
                                    text: backend.currentFile !== "" ? backend.currentFile : qsTr("No file open")
                                    elide: Text.ElideMiddle
                                    font.bold: true
                                    font.pixelSize: theme.textSize + 1
                                    color: theme.foreground
                                }
                                Rectangle {
                                    visible: win.dirty
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitWidth: dirtyLabel.implicitWidth + 14
                                    implicitHeight: Math.max(20, theme.textSize + 8)
                                    radius: height / 2
                                    color: win.tinted(win.dangerColor, 0.15)
                                    border.width: 1
                                    border.color: win.tinted(win.dangerColor, 0.40)

                                    Label {
                                        id: dirtyLabel
                                        objectName: "dirtyLabel"
                                        anchors.centerIn: parent
                                        visible: win.dirty
                                        text: qsTr("Unsaved")
                                        color: win.dangerColor
                                        font.bold: true
                                        font.pixelSize: Math.max(9, theme.textSize - 1)
                                    }
                                }
                                VDivider {}
                                CompactButton {
                                    objectName: "undoButton"
                                    visible: !win.compactLayout
                                    text: qsTr("Undo")
                                    font.pixelSize: theme.textSize
                                    leftPadding: 7
                                    rightPadding: 7
                                    enabled: win.isEditable && editor.canUndo
                                    onClicked: editor.undo()
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Undo (Ctrl+Z)")
                                }
                                CompactButton {
                                    objectName: "redoButton"
                                    visible: !win.compactLayout
                                    text: qsTr("Redo")
                                    font.pixelSize: theme.textSize
                                    leftPadding: 7
                                    rightPadding: 7
                                    enabled: win.isEditable && editor.canRedo
                                    onClicked: editor.redo()
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Redo (Ctrl+Shift+Z)")
                                }
                                VDivider {}
                                CompactButton {
                                    objectName: "findButton"
                                    text: qsTr("Find")
                                    font.pixelSize: theme.textSize
                                    leftPadding: 7
                                    rightPadding: 7
                                    enabled: win.isEditable && backend.currentFile !== ""
                                    onClicked: win.openFind()
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Find in the file (Ctrl+F)")
                                }
                                VDivider {}
                                CompactButton {
                                    objectName: "previewButton"
                                    visible: !win.compactLayout
                                    text: qsTr("Preview")
                                    font.pixelSize: theme.textSize
                                    leftPadding: 7
                                    rightPadding: 7
                                    enabled: backend.currentFile !== "" && !backend.busy
                                    onClicked: win.previewCurrent()
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Open the current file in the browser (F5)")
                                }
                                CompactButton {
                                    objectName: "agentFileButton"
                                    text: qsTr("Ask opencode")
                                    font.pixelSize: theme.textSize
                                    leftPadding: 7
                                    rightPadding: 7
                                    enabled: backend.currentFile !== "" && !backend.busy
                                    onClicked: win.openOpenCodeTab(backend.agentPromptForFile())
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Open opencode with the current file as context (Ctrl+Shift+O)")
                                }
                                CompactButton {
                                    objectName: "markupPreviewButton"
                                    visible: win.isMarkup
                                    text: win.showMarkupPreview
                                          ? qsTr("Source")
                                          : (backend.markupKind === "markdown"
                                             ? qsTr("Render Markdown") : qsTr("Render HTML"))
                                    font.pixelSize: theme.textSize
                                    leftPadding: 7
                                    rightPadding: 7
                                    accentText: win.showMarkupPreview
                                    onClicked: win.showMarkupPreview = !win.showMarkupPreview
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Show the rendered preview inside Taller (Ctrl+Shift+V)")
                                }
                                CompactButton {
                                    objectName: "splitViewButton"
                                    visible: !win.compactLayout
                                    text: win.splitView ? qsTr("Single view") : qsTr("Split view")
                                    font.pixelSize: theme.textSize
                                    leftPadding: 7
                                    rightPadding: 7
                                    accentText: win.splitView
                                    enabled: backend.repoValid
                                    onClicked: win.toggleSplitView()
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Switch between one editor and two side-by-side files (Ctrl+\\)")
                                }
                                VDivider {}
                                CompactButton {
                                    id: fileActionsButton
                                    objectName: "fileActionsButton"
                                    text: qsTr("File") + " ▾"
                                    font.pixelSize: theme.textSize
                                    leftPadding: 7
                                    rightPadding: 7
                                    onClicked: editorFileMenu.open()

                                    AppMenu {
                                        id: editorFileMenu
                                        y: fileActionsButton.height
                                        x: win.rightToLeft ? fileActionsButton.width - width : 0
                                        AppMenuItem {
                                            text: qsTr("Go to line…")
                                            enabled: win.activeEditable()
                                            onTriggered: win.openGoToLine()
                                        }
                                        AppMenuItem {
                                            text: qsTr("Format file")
                                            enabled: win.activeEditable()
                                            onTriggered: win.formatCurrentFile()
                                        }
                                        AppMenuSeparator {}
                                        AppMenuItem {
                                            text: qsTr("Rename…")
                                            enabled: backend.currentFile !== ""
                                            onTriggered: win.openRenameDialog(backend.currentFile)
                                        }
                                        AppMenuItem {
                                            text: qsTr("Delete…")
                                            enabled: backend.currentFile !== ""
                                            onTriggered: win.askDelete(backend.currentFile)
                                        }
                                        AppMenuSeparator {}
                                        AppMenuItem {
                                            text: qsTr("Discard changes")
                                            enabled: backend.changedPaths.indexOf(backend.currentFile) >= 0
                                            onTriggered: win.askDiscard(backend.currentFile)
                                        }
                                        AppMenuItem {
                                            text: qsTr("Reload from disk")
                                            enabled: backend.currentFile !== ""
                                            onTriggered: win.runGuarded("reload", "")
                                        }
                                        AppMenuItem {
                                            text: qsTr("File history")
                                            enabled: backend.currentFile !== ""
                                            onTriggered: win.openFileHistory(backend.currentFile)
                                        }
                                        AppMenuSeparator {}
                                        AppMenuItem {
                                            text: backend.fileUndoLabel !== ""
                                                  ? backend.fileUndoLabel : qsTr("Undo last delete or rename")
                                            enabled: backend.canUndoFile
                                            onTriggered: backend.undoFileOperation()
                                        }
                                    }
                                }
                                PrimaryButton {
                                    objectName: "saveButton"
                                    text: qsTr("Save")
                                    Layout.leftMargin: 2
                                    enabled: win.dirty && win.isEditable && backend.currentFile !== "" && !backend.busy
                                    focusPolicy: Qt.NoFocus
                                    onClicked: win.saveCurrent()
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Save the current file (Ctrl+S)")
                                }
                            }
                        }

                        Rectangle {
                            visible: win.findVisible
                            Layout.fillWidth: true
                            Layout.preferredHeight: visible
                                                    ? Math.max(44, win.controlHeight + 14)
                                                      + (win.replaceVisible
                                                         ? Math.max(34, win.denseControlHeight + 12) : 0)
                                                    : 0
                            color: win.mix(win.chromeBackground, theme.background, 0.45)

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 1
                                color: win.borderColor
                                opacity: 0.75
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                anchors.topMargin: 6
                                anchors.bottomMargin: 6
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    AppField {
                                        id: findField
                                        objectName: "findField"
                                        Layout.preferredWidth: win.compactLayout ? 190 : 240
                                        placeholderText: qsTr("Find in file")
                                        selectByMouse: true
                                        onTextChanged: if (win.findVisible) win.updateFind(true)
                                        onAccepted: win.findNext()
                                        Keys.onEscapePressed: win.closeFind()
                                    }
                                    AppCheckBox {
                                        id: matchCaseBox
                                        objectName: "matchCaseBox"
                                        text: qsTr("Match case")
                                        onCheckedChanged: if (win.findVisible) win.updateFind(true)
                                    }
                                    Label {
                                        id: findCount
                                        objectName: "findCount"
                                        Layout.preferredWidth: 90
                                        font.pixelSize: theme.textSize
                                        color: (win.findPositions.length === 0 && findField.text !== "")
                                               ? win.dangerColor : win.mutedText
                                        text: win.findCountText()
                                    }
                                    CompactButton {
                                        objectName: "findPreviousButton"
                                        text: qsTr("Previous")
                                        font.pixelSize: theme.textSize
                                        enabled: win.findPositions.length > 0
                                        onClicked: win.findPrevious()
                                    }
                                    CompactButton {
                                        objectName: "findNextButton"
                                        text: qsTr("Next")
                                        font.pixelSize: theme.textSize
                                        enabled: win.findPositions.length > 0
                                        onClicked: win.findNext()
                                    }
                                    Item { Layout.fillWidth: true }
                                    CompactButton {
                                        objectName: "replaceToggleButton"
                                        text: win.replaceVisible ? qsTr("Hide replace") : qsTr("Replace")
                                        font.pixelSize: theme.textSize
                                        accentText: win.replaceVisible
                                        onClicked: win.replaceVisible = !win.replaceVisible
                                    }
                                    CompactButton {
                                        objectName: "findCloseButton"
                                        text: qsTr("Close")
                                        font.pixelSize: theme.textSize
                                        onClicked: win.closeFind()
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    visible: win.replaceVisible
                                    spacing: 8

                                    AppField {
                                        id: replaceField
                                        objectName: "replaceField"
                                        Layout.fillWidth: true
                                        Layout.maximumWidth: 420
                                        placeholderText: qsTr("Replace with")
                                        selectByMouse: true
                                        onAccepted: win.replaceCurrentInFile()
                                        Keys.onEscapePressed: win.closeFind()
                                    }
                                    CompactButton {
                                        objectName: "replaceCurrentButton"
                                        text: qsTr("Replace")
                                        font.pixelSize: theme.textSize
                                        enabled: win.findPositions.length > 0
                                        onClicked: win.replaceCurrentInFile()
                                    }
                                    CompactButton {
                                        objectName: "replaceAllButton"
                                        text: qsTr("Replace all")
                                        font.pixelSize: theme.textSize
                                        enabled: findField.text !== "" && win.activeEditable()
                                        onClicked: win.replaceAllInFile()
                                    }
                                    Item { Layout.fillWidth: true }
                                    Label {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignRight
                                        elide: Text.ElideRight
                                        text: qsTr("Only in the current file")
                                        font.pixelSize: Math.max(9, theme.textSize - 1)
                                        color: win.subtleText
                                    }
                                }
                            }
                        }

                        RowLayout {
                            id: editorRow
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 0

                            ColumnLayout {
                                id: mainEditorPane
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 0

                        // Open file tabs with per-tab dirty indicators.
                        Rectangle {
                            visible: win.openTabs.length > 0 && backend.repoValid
                            Layout.fillWidth: true
                            Layout.preferredHeight: visible ? Math.max(32, win.denseControlHeight + 8) : 0
                            color: win.chromeBackground
                            clip: true

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 1
                                color: win.borderColor
                                opacity: 0.75
                            }

                            ListView {
                                id: editorTabList
                                objectName: "editorTabList"
                                anchors.fill: parent
                                anchors.leftMargin: 4
                                anchors.rightMargin: 4
                                orientation: ListView.Horizontal
                                spacing: 1
                                clip: true
                                model: win.openTabs
                                delegate: Rectangle {
                                    id: editorTab
                                    required property string modelData
                                    readonly property bool active: editorTab.modelData === backend.currentFile
                                    readonly property bool dirtyTab: win.isTabDirty(editorTab.modelData)
                                    width: Math.min(220, Math.max(92, tabLabel.implicitWidth
                                                    + (editorTab.dirtyTab ? 14 : 0) + 34))
                                    height: editorTabList.height
                                    radius: Math.min(6, theme.radius)
                                    color: editorTab.active ? theme.background
                                           : (tabMouse.containsMouse ? win.hoverFill : "transparent")

                                    Rectangle {
                                        visible: editorTab.active
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        height: 2
                                        radius: 1
                                        color: theme.accent
                                    }
                                    MouseArea {
                                        id: tabMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                        onClicked: function (mouse) {
                                            if (mouse.button === Qt.MiddleButton)
                                                win.closeTab(editorTab.modelData)
                                            else
                                                win.switchTab(editorTab.modelData)
                                        }
                                    }
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 2
                                        spacing: 4

                                        Label {
                                            id: tabLabel
                                            Layout.fillWidth: true
                                            text: editorTab.modelData
                                            elide: Text.ElideMiddle
                                            font.pixelSize: Math.max(9, theme.textSize - 1)
                                            font.bold: editorTab.active
                                            color: editorTab.active ? theme.foreground : win.mutedText
                                        }
                                        Label {
                                            visible: editorTab.dirtyTab
                                            text: "●"
                                            font.pixelSize: Math.max(7, theme.textSize - 3)
                                            color: win.warningColor
                                        }
                                        CompactButton {
                                            objectName: "tabCloseButton"
                                            dense: true
                                            text: "×"
                                            leftPadding: 3
                                            rightPadding: 3
                                            Layout.preferredWidth: 20
                                            focusPolicy: Qt.NoFocus
                                            onClicked: win.closeTab(editorTab.modelData)
                                            ToolTip.visible: hovered
                                            ToolTip.text: qsTr("Close tab")
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            id: diskBanner
                            objectName: "diskBanner"
                            visible: backend.diskChanged
                            Layout.fillWidth: true
                            Layout.preferredHeight: visible ? Math.max(38, win.denseControlHeight + 14) : 0
                            color: win.tinted(win.warningColor, 0.14)

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 1
                                color: win.tinted(win.warningColor, 0.35)
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 8

                                Rectangle {
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitWidth: 7
                                    implicitHeight: 7
                                    radius: 3.5
                                    color: win.warningColor
                                }
                                Label {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    font.pixelSize: theme.textSize
                                    color: theme.foreground
                                    text: backend.diskMissing
                                          ? qsTr("This file was deleted on disk.")
                                          : (win.dirty
                                             ? qsTr("This file changed on disk. Your local edits were kept.")
                                             : qsTr("This file changed on disk."))
                                }
                                CompactButton {
                                    objectName: "diskReloadButton"
                                    dense: true
                                    text: qsTr("Reload")
                                    onClicked: {
                                        backend.reloadCurrent()
                                        backend.dismissDiskChange()
                                    }
                                }
                                CompactButton {
                                    objectName: "diskKeepButton"
                                    dense: true
                                    visible: win.dirty
                                    text: qsTr("Keep my changes")
                                    onClicked: backend.dismissDiskChange()
                                }
                            }
                        }

                        // Editor with a fixed gutter of line numbers; the code
                        // scrolls horizontally and the gutter follows vertical scroll.
                        Rectangle {
                            visible: !win.isPreview && !win.showMarkupPreview && backend.repoValid
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            color: theme.background
                            LayoutMirroring.enabled: false
                            clip: true

                            TextMetrics {
                                id: digitMetrics
                                font: editor.font
                                text: "0000"
                            }

                            Rectangle {
                                id: gutter
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: Math.max(44, Math.ceil(digitMetrics.advanceWidth
                                        * Math.max(2, String(Math.max(1, editor.lineCount)).length) / 4) + 24)
                                color: win.gutterBackground
                                clip: true

                                // A read-only TextArea, not a Text: it lays out
                                // lines exactly like the editor, so the numbers
                                // stay aligned with wrapped or long code lines.
                                TextArea {
                                    id: lineNumbers
                                    objectName: "lineNumbers"
                                    width: gutter.width
                                    y: -editorFlick.contentY
                                    readOnly: true
                                    activeFocusOnPress: false
                                    selectByMouse: false
                                    wrapMode: TextEdit.NoWrap
                                    horizontalAlignment: TextEdit.AlignRight
                                    text: win.lineNumbersText()
                                    font.family: editor.font.family
                                    font.pixelSize: editor.font.pixelSize
                                    leftPadding: 6
                                    rightPadding: 8
                                    topPadding: 14
                                    bottomPadding: 14
                                    color: win.subtleText
                                    background: null
                                }
                                Rectangle {
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: 1
                                    color: win.borderColor
                                    opacity: 0.75
                                }
                            }

                            Flickable {
                                id: editorFlick
                                anchors.left: gutter.right
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                clip: true
                                contentWidth: Math.max(editor.implicitWidth, width)
                                contentHeight: Math.max(editor.implicitHeight, height)
                                boundsBehavior: Flickable.StopAtBounds
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }

                                TextArea {
                                    id: editor
                                    objectName: "editor"
                                    width: Math.max(implicitWidth, editorFlick.width)
                                    height: Math.max(implicitHeight, editorFlick.height)
                                    readOnly: !win.isEditable
                                    wrapMode: TextEdit.NoWrap
                                    selectByMouse: true
                                    font.family: "monospace"
                                    font.pixelSize: win.editorPixelSize
                                    color: theme.foreground
                                    selectionColor: theme.accent
                                    selectedTextColor: theme.accentForeground
                                    leftPadding: 16
                                    rightPadding: 16
                                    topPadding: 14
                                    bottomPadding: 14
                                    background: Rectangle { color: "transparent" }
                                    onActiveFocusChanged: if (activeFocus) win.activePane = "main"
                                    onTextChanged: win.onEditorTextChanged()
                                    onCursorRectangleChanged: if (activeFocus) win.ensureEditorCursorVisible()
                                    Keys.onTabPressed: function (event) {
                                        editor.insert(editor.cursorPosition, "    ")
                                        event.accepted = true
                                    }
                                    Keys.onEscapePressed: function (event) {
                                        if (win.findVisible) {
                                            win.closeFind()
                                            event.accepted = true
                                        }
                                    }
                                    Highlighter {
                                        textDocument: editor.textDocument
                                        language: backend.currentFile !== ""
                                                  ? backend.languageFor(backend.currentFile) : "text"
                                        colors: win.highlightColors
                                    }
                                }
                            }
                        }

                        // In-app rendered preview for Markdown and HTML files.
                        Rectangle {
                            id: markupPane
                            objectName: "markupPane"
                            visible: win.showMarkupPreview && win.isMarkup
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            color: theme.background
                            clip: true

                            ScrollView {
                                anchors.fill: parent
                                anchors.margins: 24
                                clip: true

                                TextArea {
                                    id: markupArea
                                    objectName: "markupArea"
                                    readOnly: true
                                    textFormat: TextEdit.RichText
                                    wrapMode: TextEdit.Wrap
                                    text: win.markupHtml()
                                    font.pixelSize: theme.textSize + 2
                                    color: theme.foreground
                                    selectionColor: theme.accent
                                    selectedTextColor: theme.accentForeground
                                    leftPadding: 0
                                    rightPadding: 0
                                    topPadding: 0
                                    bottomPadding: 0
                                    background: Rectangle { color: "transparent" }
                                }
                            }
                        }

                        // Preview for images and PDF pages, with zoom and PDF
                        // page navigation.
                        Rectangle {
                            id: previewPane
                            objectName: "previewPane"
                            visible: win.isPreview
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            color: theme.background
                            clip: true

                            ColumnLayout {
                                anchors.fill: parent
                                spacing: 0

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: win.toolbarHeight
                                    color: win.chromeBackground

                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: 1
                                        color: win.borderColor
                                        opacity: 0.75
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        spacing: 4

                                        Label {
                                            objectName: "previewTitle"
                                            text: win.isPdfPreview ? qsTr("PDF") : qsTr("Image")
                                            font.bold: true
                                            font.pixelSize: Math.max(9, theme.textSize - 1)
                                            font.letterSpacing: 0.6
                                            color: win.mutedText
                                            Layout.rightMargin: 4
                                        }
                                        CompactButton {
                                            objectName: "pdfPreviousButton"
                                            visible: win.isPdfPreview
                                            text: qsTr("Previous")
                                            font.pixelSize: theme.textSize
                                            leftPadding: 7
                                            rightPadding: 7
                                            enabled: !backend.pdfLoading && backend.pdfPage > 0
                                            onClicked: backend.goToPdfPage(backend.pdfPage - 1)
                                        }
                                        Label {
                                            objectName: "pdfPageLabel"
                                            visible: win.isPdfPreview
                                            text: backend.pdfPageCount > 0
                                                  ? qsTr("Page %1 of %2").arg(backend.pdfPage + 1).arg(backend.pdfPageCount)
                                                  : (backend.pdfLoading ? qsTr("Loading PDF…") : "")
                                            font.pixelSize: theme.textSize
                                            color: win.mutedText
                                        }
                                        CompactButton {
                                            objectName: "pdfNextButton"
                                            visible: win.isPdfPreview
                                            text: qsTr("Next")
                                            font.pixelSize: theme.textSize
                                            leftPadding: 7
                                            rightPadding: 7
                                            enabled: !backend.pdfLoading && backend.pdfPage + 1 < backend.pdfPageCount
                                            onClicked: backend.goToPdfPage(backend.pdfPage + 1)
                                        }
                                        Item { Layout.fillWidth: true }
                                        Label {
                                            objectName: "previewInfo"
                                            visible: win.isImagePreview && previewImage.status === Image.Ready
                                            text: previewImage.sourceSize.width + " × " + previewImage.sourceSize.height + " px"
                                            font.pixelSize: theme.textSize
                                            color: win.mutedText
                                        }
                                        CompactButton {
                                            objectName: "previewFitButton"
                                            text: qsTr("Fit")
                                            font.pixelSize: theme.textSize
                                            leftPadding: 7
                                            rightPadding: 7
                                            enabled: previewImage.status === Image.Ready && !win.previewFit
                                            onClicked: {
                                                win.previewFit = true
                                                win.previewZoom = 1.0
                                            }
                                        }
                                        CompactButton {
                                            objectName: "previewZoomOutButton"
                                            text: "−"
                                            font.pixelSize: theme.textSize
                                            leftPadding: 7
                                            rightPadding: 7
                                            enabled: previewImage.status === Image.Ready && win.previewScale > 0.25
                                            onClicked: win.changePreviewZoom(-1)
                                            ToolTip.visible: hovered
                                            ToolTip.text: qsTr("Zoom out (Ctrl+-)")
                                        }
                                        Label {
                                            objectName: "previewZoomLabel"
                                            Layout.minimumWidth: 44
                                            horizontalAlignment: Text.AlignHCenter
                                            text: Math.round(win.previewScale * 100) + "%"
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        CompactButton {
                                            objectName: "previewZoomInButton"
                                            text: "+"
                                            font.pixelSize: theme.textSize
                                            leftPadding: 7
                                            rightPadding: 7
                                            enabled: previewImage.status === Image.Ready && win.previewScale < 4
                                            onClicked: win.changePreviewZoom(1)
                                            ToolTip.visible: hovered
                                            ToolTip.text: qsTr("Zoom in (Ctrl+=)")
                                        }
                                        VDivider { visible: win.isPdfPreview }
                                        CompactButton {
                                            objectName: "pdfRotateButton"
                                            visible: win.isPdfPreview
                                            text: qsTr("Rotate")
                                            font.pixelSize: theme.textSize
                                            leftPadding: 7
                                            rightPadding: 7
                                            enabled: previewImage.status === Image.Ready && !backend.pdfLoading
                                            onClicked: backend.rotatePdfPage()
                                            ToolTip.visible: hovered
                                            ToolTip.text: qsTr("Rotate the page 90 degrees")
                                        }
                                        CompactButton {
                                            objectName: "pdfCopyButton"
                                            visible: win.isPdfPreview
                                            text: qsTr("Copy text")
                                            font.pixelSize: theme.textSize
                                            leftPadding: 7
                                            rightPadding: 7
                                            enabled: !backend.pdfLoading && backend.pdfPageCount > 0
                                            onClicked: backend.copyPdfPageText()
                                            ToolTip.visible: hovered
                                            ToolTip.text: qsTr("Copy the text of the current page")
                                        }
                                    }
                                }

                                Rectangle {
                                    visible: win.isPdfPreview
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: visible ? Math.max(44, win.controlHeight + 14) : 0
                                    color: win.chromeBackground

                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: 1
                                        color: win.borderColor
                                        opacity: 0.75
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        anchors.topMargin: 6
                                        anchors.bottomMargin: 6
                                        spacing: 8

                                        AppField {
                                            id: pdfSearchField
                                            objectName: "pdfSearchField"
                                            Layout.preferredWidth: 220
                                            placeholderText: qsTr("Search in the PDF")
                                            selectByMouse: true
                                            onTextChanged: {
                                                pdfSearchTimer.stop()
                                                if (text.length === 0)
                                                    backend.searchPdf("")
                                                else
                                                    pdfSearchTimer.restart()
                                            }
                                            onAccepted: {
                                                pdfSearchTimer.stop()
                                                backend.searchPdf(text)
                                            }
                                            Keys.onEscapePressed: function (event) {
                                                text = ""
                                                backend.searchPdf("")
                                                event.accepted = true
                                            }
                                        }
                                        CompactButton {
                                            objectName: "pdfPrevMatchButton"
                                            text: qsTr("Previous")
                                            font.pixelSize: theme.textSize
                                            leftPadding: 7
                                            rightPadding: 7
                                            enabled: backend.pdfMatches.length > 0 && backend.pdfMatchIndex > 0
                                            onClicked: backend.selectPdfMatch(backend.pdfMatchIndex - 1)
                                        }
                                        Label {
                                            objectName: "pdfMatchLabel"
                                            Layout.preferredWidth: 74
                                            horizontalAlignment: Text.AlignHCenter
                                            visible: pdfSearchField.text.trim() !== ""
                                            text: win.pdfMatchCountText()
                                            font.pixelSize: theme.textSize
                                            color: (backend.pdfMatches.length === 0 && !backend.pdfSearching
                                                    && pdfSearchField.text.trim() !== "")
                                                   ? win.dangerColor : win.mutedText
                                        }
                                        CompactButton {
                                            objectName: "pdfNextMatchButton"
                                            text: qsTr("Next")
                                            font.pixelSize: theme.textSize
                                            leftPadding: 7
                                            rightPadding: 7
                                            enabled: backend.pdfMatches.length > 0
                                                     && backend.pdfMatchIndex + 1 < backend.pdfMatches.length
                                            onClicked: backend.selectPdfMatch(backend.pdfMatchIndex + 1)
                                        }
                                        Label {
                                            objectName: "pdfMatchSnippet"
                                            Layout.fillWidth: true
                                            visible: pdfSearchField.text.trim() !== ""
                                            text: win.currentPdfMatchText()
                                            elide: Text.ElideRight
                                            font.family: "monospace"
                                            font.pixelSize: theme.textSize
                                            color: win.mutedText
                                        }
                                    }
                                }

                                Rectangle {
                                    id: previewFrame
                                    objectName: "previewFrame"
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    color: win.sunkenBackground
                                    clip: true

                                    Canvas {
                                        id: checkerboard
                                        anchors.fill: parent
                                        visible: win.isImagePreview && previewImage.status === Image.Ready
                                        property color colorA: win.mix(theme.background, theme.foreground, 0.96)
                                        property color colorB: win.mix(theme.background, theme.foreground, 0.92)
                                        onColorAChanged: requestPaint()
                                        onColorBChanged: requestPaint()
                                        onWidthChanged: requestPaint()
                                        onHeightChanged: requestPaint()
                                        onVisibleChanged: if (visible) requestPaint()
                                        onPaint: {
                                            const ctx = getContext("2d")
                                            ctx.clearRect(0, 0, width, height)
                                            const size = 16
                                            for (let y = 0; y < height; y += size) {
                                                for (let x = 0; x < width; x += size) {
                                                    ctx.fillStyle = ((Math.floor(x / size) + Math.floor(y / size)) % 2 === 0)
                                                            ? colorA : colorB
                                                    ctx.fillRect(x, y, size, size)
                                                }
                                            }
                                        }
                                    }

                                    Label {
                                        objectName: "previewStatus"
                                        anchors.centerIn: parent
                                        width: Math.min(parent.width - 48, 520)
                                        visible: win.isPdfPreview && backend.pdfError !== ""
                                        text: backend.pdfError
                                        wrapMode: Text.Wrap
                                        horizontalAlignment: Text.AlignHCenter
                                        color: win.dangerColor
                                    }
                                    Label {
                                        objectName: "previewLoading"
                                        anchors.centerIn: parent
                                        visible: win.isPdfPreview && backend.pdfLoading && backend.pdfImageUrl === ""
                                        text: qsTr("Rendering page…")
                                        color: win.mutedText
                                    }
                                    Label {
                                        objectName: "imageErrorLabel"
                                        anchors.centerIn: parent
                                        width: Math.min(parent.width - 48, 520)
                                        visible: win.isImagePreview && previewImage.status === Image.Error
                                        text: qsTr("Could not load this image.")
                                        wrapMode: Text.Wrap
                                        horizontalAlignment: Text.AlignHCenter
                                        color: win.dangerColor
                                    }

                                    Flickable {
                                        id: previewFlick
                                        objectName: "previewFlick"
                                        anchors.fill: parent
                                        clip: true
                                        contentWidth: Math.max(width, previewImage.boxWidth + 48)
                                        contentHeight: Math.max(height, previewImage.boxHeight + 48)
                                        boundsBehavior: Flickable.StopAtBounds
                                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                        ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }

                                        Image {
                                            id: previewImage
                                            objectName: "previewImage"
                                            readonly property bool sideways: win.isPdfPreview
                                                                             && (Math.round(backend.pdfRotation / 90) % 2 !== 0)
                                            readonly property real boxWidth: sideways ? height : width
                                            readonly property real boxHeight: sideways ? width : height
                                            x: Math.max(24, (previewFlick.width - boxWidth) / 2) + (boxWidth - width) / 2
                                            y: Math.max(24, (previewFlick.height - boxHeight) / 2) + (boxHeight - height) / 2
                                            source: win.isImagePreview
                                                    ? backend.currentFileUrl + "?v=" + backend.fileRevision
                                                    : (win.isPdfPreview ? backend.pdfImageUrl : "")
                                            cache: false
                                            asynchronous: true
                                            smooth: true
                                            fillMode: Image.PreserveAspectFit
                                            rotation: win.isPdfPreview ? backend.pdfRotation : 0
                                            transformOrigin: Item.Center
                                            readonly property real fitScale: Math.min(
                                                1.0,
                                                Math.max(0.05, (previewFlick.width - 48) / Math.max(1, sourceSize.width)),
                                                Math.max(0.05, (previewFlick.height - 48) / Math.max(1, sourceSize.height)))
                                            readonly property real displayScale: win.previewFit ? fitScale : win.previewZoom
                                            width: Math.max(1, sourceSize.width * displayScale)
                                            height: Math.max(1, sourceSize.height * displayScale)
                                        }
                                    }
                                }
                            }
                        }

                        // Shown when no repository is open yet.
                        Rectangle {
                            objectName: "welcomePane"
                            visible: !backend.repoValid
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            color: theme.background
                            z: 4

                            ColumnLayout {
                                anchors.centerIn: parent
                                width: Math.min(parent.width - 48, 460)
                                spacing: 14

                                Label {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: qsTr("No repository open")
                                    font.bold: true
                                    font.pixelSize: theme.textSize + 6
                                    color: theme.foreground
                                }
                                Label {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.Wrap
                                    text: qsTr("Open a local git repository or connect a GitHub user to browse all their projects.")
                                    color: win.mutedText
                                    font.pixelSize: theme.textSize + 1
                                }
                                RowLayout {
                                    Layout.alignment: Qt.AlignHCenter
                                    spacing: 10

                                    SecondaryButton {
                                        objectName: "welcomeNewProjectButton"
                                        text: qsTr("New project")
                                        onClicked: win.openProjectWizard()
                                    }
                                    SecondaryButton {
                                        objectName: "welcomeGithubButton"
                                        text: qsTr("GitHub projects")
                                        onClicked: win.openGithubDialog()
                                    }
                                    PrimaryButton {
                                        objectName: "welcomeOpenButton"
                                        text: qsTr("Open repository")
                                        onClicked: win.openSettings()
                                    }
                                }
                            }
                        }
                        }

                        Rectangle {
                            visible: win.splitView
                            Layout.fillHeight: true
                            Layout.preferredWidth: 1
                            color: win.borderColor
                            opacity: 0.75
                        }

                        // Optional second editor pane for the split view.
                            Rectangle {
                                id: altPane
                                objectName: "altPane"
                                visible: win.splitView
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                color: theme.background
                                clip: true

                                ColumnLayout {
                                    anchors.fill: parent
                                    spacing: 0

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: win.toolbarHeight
                                        color: win.chromeBackground

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            height: 1
                                            color: win.borderColor
                                            opacity: 0.75
                                        }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            spacing: 4

                                            Label {
                                                objectName: "altFileTitle"
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 40
                                                text: win.altBackend !== null && win.altBackend.currentFile !== ""
                                                      ? win.altBackend.currentFile : qsTr("No file open")
                                                elide: Text.ElideMiddle
                                                font.bold: true
                                                font.pixelSize: theme.textSize + 1
                                                color: theme.foreground
                                            }
                                            Rectangle {
                                                visible: win.altDirty
                                                Layout.alignment: Qt.AlignVCenter
                                                implicitWidth: altDirtyLabel.implicitWidth + 14
                                                implicitHeight: Math.max(20, theme.textSize + 8)
                                                radius: height / 2
                                                color: win.tinted(win.dangerColor, 0.15)
                                                border.width: 1
                                                border.color: win.tinted(win.dangerColor, 0.40)

                                                Label {
                                                    id: altDirtyLabel
                                                    objectName: "altDirtyLabel"
                                                    anchors.centerIn: parent
                                                    visible: win.altDirty
                                                    text: qsTr("Unsaved")
                                                    color: win.dangerColor
                                                    font.bold: true
                                                    font.pixelSize: Math.max(9, theme.textSize - 1)
                                                }
                                            }
                                            CompactButton {
                                                objectName: "altChooseButton"
                                                text: qsTr("Choose file")
                                                font.pixelSize: theme.textSize
                                                leftPadding: 7
                                                rightPadding: 7
                                                onClicked: {
                                                    win.activePane = "alt"
                                                    win.openQuickOpen()
                                                }
                                                ToolTip.visible: hovered
                                                ToolTip.text: qsTr("Open another file in this pane (Ctrl+P)")
                                            }
                                            PrimaryButton {
                                                objectName: "altSaveButton"
                                                text: qsTr("Save")
                                                enabled: win.altDirty && win.altBackend !== null && !win.altBackend.busy
                                                focusPolicy: Qt.NoFocus
                                                onClicked: win.saveAltCurrent()
                                            }
                                        }
                                    }

                                    Rectangle {
                                        objectName: "altDiskBanner"
                                        visible: win.altBackend !== null && win.altBackend.diskChanged
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: visible ? Math.max(36, win.denseControlHeight + 12) : 0
                                        color: win.tinted(win.warningColor, 0.14)

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            height: 1
                                            color: win.tinted(win.warningColor, 0.35)
                                        }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            spacing: 6

                                            Label {
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                font.pixelSize: theme.textSize
                                                color: theme.foreground
                                                text: win.altBackend !== null && win.altBackend.diskMissing
                                                      ? qsTr("This file was deleted on disk.")
                                                      : qsTr("This file changed on disk.")
                                            }
                                            CompactButton {
                                                objectName: "altDiskReloadButton"
                                                dense: true
                                                text: qsTr("Reload")
                                                onClicked: {
                                                    if (win.altBackend !== null) {
                                                        win.altBackend.reloadCurrent()
                                                        win.altBackend.dismissDiskChange()
                                                    }
                                                }
                                            }
                                            CompactButton {
                                                dense: true
                                                visible: win.altDirty
                                                text: qsTr("Keep my changes")
                                                onClicked: if (win.altBackend !== null) win.altBackend.dismissDiskChange()
                                            }
                                        }
                                    }

                                    Rectangle {
                                        visible: win.altBackend === null || win.altBackend.currentFileKind === "text"
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        color: theme.background
                                        LayoutMirroring.enabled: false
                                        clip: true

                                        TextMetrics {
                                            id: altDigitMetrics
                                            font: altEditor.font
                                            text: "0000"
                                        }

                                        Rectangle {
                                            id: altGutter
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            width: Math.max(44, Math.ceil(altDigitMetrics.advanceWidth
                                                    * Math.max(2, String(Math.max(1, altEditor.lineCount)).length) / 4) + 24)
                                            color: win.gutterBackground
                                            clip: true

                                            TextArea {
                                                id: altLineNumbers
                                                objectName: "altLineNumbers"
                                                width: altGutter.width
                                                y: -altEditorFlick.contentY
                                                readOnly: true
                                                activeFocusOnPress: false
                                                selectByMouse: false
                                                wrapMode: TextEdit.NoWrap
                                                horizontalAlignment: TextEdit.AlignRight
                                                text: win.altLineNumbersText()
                                                font.family: altEditor.font.family
                                                font.pixelSize: altEditor.font.pixelSize
                                                leftPadding: 6
                                                rightPadding: 8
                                                topPadding: 14
                                                bottomPadding: 14
                                                color: win.subtleText
                                                background: null
                                            }
                                            Rectangle {
                                                anchors.right: parent.right
                                                anchors.top: parent.top
                                                anchors.bottom: parent.bottom
                                                width: 1
                                                color: win.borderColor
                                                opacity: 0.75
                                            }
                                        }

                                        Flickable {
                                            id: altEditorFlick
                                            anchors.left: altGutter.right
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            clip: true
                                            contentWidth: Math.max(altEditor.implicitWidth, width)
                                            contentHeight: Math.max(altEditor.implicitHeight, height)
                                            boundsBehavior: Flickable.StopAtBounds
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                            ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }

                                            TextArea {
                                                id: altEditor
                                                objectName: "altEditor"
                                                width: Math.max(implicitWidth, altEditorFlick.width)
                                                height: Math.max(implicitHeight, altEditorFlick.height)
                                                readOnly: win.altBackend === null
                                                          || win.altBackend.currentFileKind !== "text"
                                                wrapMode: TextEdit.NoWrap
                                                selectByMouse: true
                                                font.family: "monospace"
                                                font.pixelSize: win.editorPixelSize
                                                color: theme.foreground
                                                selectionColor: theme.accent
                                                selectedTextColor: theme.accentForeground
                                                leftPadding: 16
                                                rightPadding: 16
                                                topPadding: 14
                                                bottomPadding: 14
                                                background: Rectangle { color: "transparent" }
                                                onActiveFocusChanged: if (activeFocus) win.activePane = "alt"
                                                onTextChanged: win.onAltEditorTextChanged()
                                                onCursorRectangleChanged: if (activeFocus) win.ensureEditorCursorVisible()
                                                Keys.onTabPressed: function (event) {
                                                    altEditor.insert(altEditor.cursorPosition, "    ")
                                                    event.accepted = true
                                                }
                                                Keys.onEscapePressed: function (event) {
                                                    if (win.findVisible) {
                                                        win.closeFind()
                                                        event.accepted = true
                                                    }
                                                }
                                                Highlighter {
                                                    textDocument: altEditor.textDocument
                                                    language: win.altBackend !== null && win.altBackend.currentFile !== ""
                                                              ? win.altBackend.languageFor(win.altBackend.currentFile)
                                                              : "text"
                                                    colors: win.highlightColors
                                                }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        visible: win.altBackend !== null && win.altBackend.currentFileKind !== "text"
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        color: win.sunkenBackground
                                        clip: true

                                        RowLayout {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: 10
                                            spacing: 6
                                            visible: win.altBackend !== null && win.altBackend.currentFileKind === "pdf"

                                            CompactButton {
                                                objectName: "altPdfPreviousButton"
                                                dense: true
                                                text: qsTr("Previous")
                                                enabled: win.altBackend !== null && !win.altBackend.pdfLoading
                                                         && win.altBackend.pdfPage > 0
                                                onClicked: if (win.altBackend !== null)
                                                           win.altBackend.goToPdfPage(win.altBackend.pdfPage - 1)
                                            }
                                            Label {
                                                text: win.altBackend !== null && win.altBackend.pdfPageCount > 0
                                                      ? qsTr("Page %1 of %2").arg(win.altBackend.pdfPage + 1).arg(win.altBackend.pdfPageCount)
                                                      : ""
                                                font.pixelSize: theme.textSize
                                                color: win.mutedText
                                            }
                                            CompactButton {
                                                objectName: "altPdfNextButton"
                                                dense: true
                                                text: qsTr("Next")
                                                enabled: win.altBackend !== null && !win.altBackend.pdfLoading
                                                         && win.altBackend.pdfPage + 1 < win.altBackend.pdfPageCount
                                                onClicked: if (win.altBackend !== null)
                                                           win.altBackend.goToPdfPage(win.altBackend.pdfPage + 1)
                                            }
                                            Item { Layout.fillWidth: true }
                                            CompactButton {
                                                dense: true
                                                text: qsTr("Rotate")
                                                onClicked: if (win.altBackend !== null) win.altBackend.rotatePdfPage()
                                            }
                                        }

                                        Flickable {
                                            anchors.fill: parent
                                            anchors.topMargin: win.altBackend !== null
                                                              && win.altBackend.currentFileKind === "pdf" ? 48 : 0
                                            clip: true
                                            contentWidth: Math.max(width, altPreviewImage.width + 32)
                                            contentHeight: Math.max(height, altPreviewImage.height + 32)
                                            boundsBehavior: Flickable.StopAtBounds
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                            ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }

                                            Image {
                                                id: altPreviewImage
                                                objectName: "altPreviewImage"
                                                x: Math.max(16, (parent.width - width) / 2)
                                                y: Math.max(16, (parent.height - height) / 2)
                                                source: win.altBackend === null ? ""
                                                        : (win.altBackend.currentFileKind === "image"
                                                           ? win.altBackend.currentFileUrl + "?v=" + win.altBackend.fileRevision
                                                           : (win.altBackend.currentFileKind === "pdf"
                                                              ? win.altBackend.pdfImageUrl : ""))
                                                cache: false
                                                asynchronous: true
                                                smooth: true
                                                fillMode: Image.PreserveAspectFit
                                                readonly property real altScale: Math.min(
                                                    1.0,
                                                    Math.max(0.05, (width > 0 ? 400 : 400) / Math.max(1, sourceSize.width)),
                                                    Math.max(0.05, 400 / Math.max(1, sourceSize.height)))
                                                width: Math.max(1, sourceSize.width * Math.min(1, 360 / Math.max(1, sourceSize.width)))
                                                height: Math.max(1, sourceSize.height * Math.min(1, 360 / Math.max(1, sourceSize.width)))
                                                rotation: win.altBackend !== null
                                                          && win.altBackend.currentFileKind === "pdf"
                                                          ? win.altBackend.pdfRotation : 0
                                                transformOrigin: Item.Center
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Bottom dock: changes and diff, history, script output.
                    ColumnLayout {
                        id: dockPane
                        SplitView.fillWidth: true
                        SplitView.preferredHeight: win.dockPreferred
                        SplitView.minimumHeight: 120
                        spacing: 0

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: win.dockTabHeight
                            color: win.chromeBackground

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                height: 1
                                color: win.borderColor
                                opacity: 0.75
                            }
                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 1
                                color: win.borderColor
                                opacity: 0.75
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 10
                                spacing: 1

                                Repeater {
                                    model: [
                                        { label: qsTr("Changes") },
                                        { label: qsTr("History") },
                                        { label: backend.scriptRunning ? qsTr("Output ●") : qsTr("Output") },
                                        { label: qsTr("Terminal") },
                                        { label: "opencode" },
                                        { label: backend.diagnostics.length > 0
                                                     ? qsTr("Problems") + " " + backend.diagnostics.length
                                                     : qsTr("Problems") }
                                    ]
                                    delegate: Item {
                                        id: dockTabItem
                                        required property var modelData
                                        required property int index
                                        Layout.preferredWidth: dockTabLabel.implicitWidth + 28
                                        Layout.fillHeight: true

                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.topMargin: 6
                                            anchors.bottomMargin: 5
                                            anchors.leftMargin: 2
                                            anchors.rightMargin: 2
                                            radius: Math.min(6, theme.radius)
                                            color: dockTabMouse.containsMouse && win.dockTab !== dockTabItem.index
                                                   ? win.hoverFill : "transparent"
                                        }
                                        Label {
                                            id: dockTabLabel
                                            anchors.centerIn: parent
                                            text: dockTabItem.modelData.label
                                            font.bold: win.dockTab === dockTabItem.index
                                            font.pixelSize: theme.textSize + 1
                                            color: win.dockTab === dockTabItem.index
                                                   ? theme.foreground : win.mutedText
                                        }
                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 8
                                            anchors.bottom: parent.bottom
                                            height: 2
                                            radius: 1
                                            color: theme.accent
                                            visible: win.dockTab === dockTabItem.index
                                        }
                                        MouseArea {
                                            id: dockTabMouse
                                            objectName: "dockTabButton" + dockTabItem.index
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: win.selectDockTab(dockTabItem.index)
                                        }
                                    }
                                }
                                Item { Layout.fillWidth: true }
                                CompactButton {
                                    objectName: "terminalRestartButton"
                                    visible: win.dockTab === 3 || win.dockTab === 4
                                    text: qsTr("Restart")
                                    dense: true
                                    onClicked: win.restartTerminalTab()
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Restart this terminal session")
                                }
                                Label {
                                    visible: win.dockTab === 2 && backend.scriptRunning
                                    text: qsTr("Running %1…").arg(backend.runningScript)
                                    font.pixelSize: theme.textSize
                                    color: theme.accent
                                    elide: Text.ElideRight
                                    Layout.maximumWidth: 300
                                }
                            }
                        }

                        // Changes tab: changed files, diff and commit actions.
                        Item {
                            visible: win.dockTab === 0
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Label {
                                        objectName: "changesLabel"
                                        text: backend.changes.length === 0
                                              ? qsTr("No changes")
                                              : qsTr("%Ln changed files", "", backend.changes.length)
                                        font.bold: true
                                        font.pixelSize: theme.textSize + 1
                                        color: theme.foreground
                                        Layout.rightMargin: 4
                                    }
                                    CompactButton {
                                        objectName: "stageAllButton"
                                        text: qsTr("Stage all")
                                        font.pixelSize: theme.textSize
                                        leftPadding: 7
                                        rightPadding: 7
                                        enabled: !backend.busy && backend.changeList.length > 0
                                        onClicked: backend.stageAll()
                                        ToolTip.visible: hovered
                                        ToolTip.text: qsTr("Stage every changed file")
                                    }
                                    CompactButton {
                                        objectName: "unstageAllButton"
                                        text: qsTr("Unstage all")
                                        font.pixelSize: theme.textSize
                                        leftPadding: 7
                                        rightPadding: 7
                                        enabled: !backend.busy && backend.hasStaged
                                        onClicked: backend.unstageAll()
                                        ToolTip.visible: hovered
                                        ToolTip.text: qsTr("Unstage every staged file")
                                    }
                                    Item { Layout.fillWidth: true }
                                    AppField {
                                        id: commitField
                                        objectName: "commitField"
                                        Layout.preferredWidth: win.compactLayout ? 170 : 230
                                        placeholderText: qsTr("Commit message")
                                        selectByMouse: true
                                        onAccepted: if (commitButton.enabled) backend.commit(text)
                                    }
                                    CompactButton {
                                        objectName: "commitSuggestButton"
                                        text: qsTr("Suggest")
                                        font.pixelSize: theme.textSize
                                        leftPadding: 7
                                        rightPadding: 7
                                        enabled: backend.changes.length > 0
                                        onClicked: commitSuggestMenu.open()
                                        ToolTip.visible: hovered
                                        ToolTip.text: qsTr("Suggested commit messages")

                                        AppMenu {
                                            id: commitSuggestMenu
                                            y: parent.height
                                            width: 300
                                            Repeater {
                                                model: commitSuggestMenu.opened
                                                       ? backend.commitMessageSuggestions() : []
                                                delegate: AppMenuItem {
                                                    required property string modelData
                                                    text: modelData
                                                    onTriggered: {
                                                        commitField.text = modelData
                                                        commitField.forceActiveFocus()
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    SecondaryButton {
                                        id: commitButton
                                        objectName: "commitButton"
                                        text: qsTr("Commit")
                                        enabled: backend.changes.length > 0
                                                 && commitField.text.trim() !== "" && !backend.busy
                                        onClicked: backend.commit(commitField.text)
                                    }
                                    PrimaryButton {
                                        id: commitPushButton
                                        objectName: "commitPushButton"
                                        text: win.compactLayout ? qsTr("Commit & push") : qsTr("Commit and push")
                                        enabled: backend.changes.length > 0
                                                 && commitField.text.trim() !== "" && !backend.busy
                                        onClicked: backend.commitAndPush(commitField.text)
                                    }
                                }

                                // Git extras and opencode change review.
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 4

                                    CompactButton {
                                        objectName: "stashButton"
                                        dense: true
                                        text: qsTr("Stash")
                                        enabled: !backend.busy && backend.changes.length > 0
                                        onClicked: backend.stashSave("")
                                        ToolTip.visible: hovered
                                        ToolTip.text: qsTr("Save all changes in a stash")
                                    }
                                    CompactButton {
                                        objectName: "gitToolsButton"
                                        dense: true
                                        text: qsTr("Stashes, remotes & tags")
                                        enabled: backend.repoValid
                                        onClicked: win.openGitExtrasDialog()
                                    }
                                    CompactButton {
                                        objectName: "compareBranchesButton"
                                        dense: true
                                        text: qsTr("Compare branches")
                                        enabled: backend.branches.length > 1
                                        onClicked: win.openBranches()
                                    }
                                    Item { Layout.fillWidth: true }
                                    CompactButton {
                                        objectName: "agentReviewButton"
                                        dense: true
                                        text: backend.agentReviewActive
                                              ? qsTr("Review opencode changes")
                                              : qsTr("Prepare opencode review")
                                        accentText: backend.agentReviewActive
                                        enabled: backend.repoValid
                                        onClicked: {
                                            if (backend.agentReviewActive)
                                                win.dockTab = 0
                                            else
                                                backend.beginAgentReview()
                                        }
                                        ToolTip.visible: hovered
                                        ToolTip.text: qsTr("Snapshot the working tree before opencode edits it")
                                    }
                                }

                                Rectangle {
                                    objectName: "agentReviewBanner"
                                    visible: backend.agentReviewActive
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: visible ? Math.max(36, win.denseControlHeight + 12) : 0
                                    color: win.tinted(theme.accent, 0.12)
                                    radius: Math.min(6, theme.radius)
                                    border.width: 1
                                    border.color: win.tinted(theme.accent, 0.35)

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 6
                                        spacing: 6

                                        Label {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: backend.agentChangedPaths.length > 0
                                                  ? qsTr("opencode changed %Ln files", "",
                                                         backend.agentChangedPaths.length)
                                                  : qsTr("Reviewing opencode changes")
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        CompactButton {
                                            objectName: "acceptAgentButton"
                                            dense: true
                                            accentText: true
                                            text: qsTr("Keep changes")
                                            onClicked: backend.acceptAgentChanges()
                                        }
                                        CompactButton {
                                            objectName: "discardAgentButton"
                                            dense: true
                                            dangerText: true
                                            text: qsTr("Discard changes")
                                            onClicked: backend.discardAgentChanges()
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    spacing: 10

                                    Rectangle {
                                        Layout.preferredWidth: 330
                                        Layout.fillHeight: true
                                        color: win.panelBackground
                                        border.width: 1
                                        border.color: win.borderColor
                                        radius: Math.min(6, theme.radius)
                                        clip: true

                                        ColumnLayout {
                                            anchors.fill: parent
                                            spacing: 0

                                            Rectangle {
                                                objectName: "mergeBanner"
                                                visible: backend.mergeInProgress || backend.conflictPaths.length > 0
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: visible ? Math.max(34, win.denseControlHeight + 10) : 0
                                                color: win.tinted(win.dangerColor, 0.14)

                                                Rectangle {
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    height: 1
                                                    color: win.tinted(win.dangerColor, 0.35)
                                                }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 6
                                                    spacing: 4

                                                    Label {
                                                        Layout.fillWidth: true
                                                        elide: Text.ElideRight
                                                        font.pixelSize: theme.textSize
                                                        font.bold: backend.conflictPaths.length > 0
                                                        color: theme.foreground
                                                        text: backend.conflictPaths.length > 0
                                                              ? qsTr("%Ln conflicts", "", backend.conflictPaths.length)
                                                              : qsTr("Merge in progress")
                                                    }
                                                    CompactButton {
                                                        objectName: "continueMergeButton"
                                                        dense: true
                                                        text: qsTr("Continue")
                                                        enabled: !backend.busy && backend.conflictPaths.length === 0
                                                        visible: backend.mergeInProgress
                                                        onClicked: backend.continueMerge()
                                                    }
                                                    CompactButton {
                                                        objectName: "abortMergeButton"
                                                        dense: true
                                                        dangerText: true
                                                        text: qsTr("Abort")
                                                        enabled: !backend.busy && backend.mergeInProgress
                                                        onClicked: backend.abortMerge()
                                                    }
                                                }
                                            }

                                            Item {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true

                                                ListView {
                                                    id: changesList
                                                    objectName: "changesList"
                                                    anchors.fill: parent
                                                    anchors.margins: 4
                                                    clip: true
                                                    spacing: 1
                                                    model: backend.changeList
                                                    ScrollBar.vertical: ScrollBar {}
                                                    delegate: Rectangle {
                                                        id: changeRow
                                                        required property var modelData
                                                        readonly property bool selected: backend.diffPath === changeRow.modelData.path
                                                        width: ListView.view.width
                                                        height: Math.max(32, theme.textSize + 18)
                                                        radius: Math.min(6, theme.radius)
                                                        color: changeRow.selected ? win.selectedRowFill
                                                               : (changeMouse.containsMouse ? win.hoverFill : "transparent")

                                                        Rectangle {
                                                            visible: changeRow.selected
                                                            anchors.left: parent.left
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            anchors.leftMargin: 2
                                                            width: 2
                                                            height: Math.min(parent.height - 10, 16)
                                                            radius: 1
                                                            color: theme.accent
                                                        }

                                                        MouseArea {
                                                            id: changeMouse
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            onClicked: {
                                                                if (changeRow.modelData.conflict) {
                                                                    win.openConflict(changeRow.modelData.path)
                                                                } else if (backend.diffPath === changeRow.modelData.path) {
                                                                    backend.showDiff("")
                                                                } else {
                                                                    backend.showDiff(changeRow.modelData.path)
                                                                }
                                                            }
                                                        }
                                                        RowLayout {
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 10
                                                            anchors.rightMargin: 4
                                                            spacing: 4

                                                            Label {
                                                                Layout.preferredWidth: 16
                                                                text: changeRow.modelData.status
                                                                font.bold: true
                                                                font.family: "monospace"
                                                                horizontalAlignment: Text.AlignHCenter
                                                                color: changeRow.modelData.conflict
                                                                       ? win.dangerColor : theme.accent
                                                            }
                                                            Label {
                                                                Layout.fillWidth: true
                                                                Layout.minimumWidth: 24
                                                                text: changeRow.modelData.path
                                                                elide: Text.ElideMiddle
                                                                font.pixelSize: theme.textSize
                                                                font.bold: changeRow.selected
                                                                color: changeRow.modelData.conflict ? win.dangerColor
                                                                       : changeRow.selected ? theme.accent
                                                                       : theme.foreground
                                                            }
                                                            CompactButton {
                                                                id: resolveConflictButton
                                                                objectName: "resolveConflictButton"
                                                                dense: true
                                                                dangerText: true
                                                                visible: changeRow.modelData.conflict === true
                                                                text: qsTr("Resolve")
                                                                onClicked: win.openConflict(changeRow.modelData.path)
                                                            }
                                                            CompactButton {
                                                                id: stageChangeButton
                                                                objectName: "stageFileButton"
                                                                dense: true
                                                                accentText: true
                                                                visible: !changeRow.modelData.conflict
                                                                text: changeRow.modelData.unstaged ? qsTr("Stage") : qsTr("Unstage")
                                                                enabled: !backend.busy
                                                                onClicked: {
                                                                    if (changeRow.modelData.unstaged)
                                                                        backend.stageFile(changeRow.modelData.path)
                                                                    else
                                                                        backend.unstageFile(changeRow.modelData.path)
                                                                }
                                                            }
                                                            CompactButton {
                                                                id: discardChangeButton
                                                                objectName: "discardFileButton"
                                                                dense: true
                                                                dangerText: true
                                                                text: qsTr("Discard")
                                                                enabled: !backend.busy
                                                                onClicked: win.askDiscard(changeRow.modelData.path)
                                                            }
                                                        }
                                                    }
                                                }

                                                Label {
                                                    anchors.centerIn: parent
                                                    width: parent.width - 20
                                                    horizontalAlignment: Text.AlignHCenter
                                                    visible: backend.changes.length === 0
                                                    text: qsTr("No changes")
                                                    color: win.mutedText
                                                }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        color: win.panelBackground
                                        border.width: 1
                                        border.color: win.borderColor
                                        radius: Math.min(6, theme.radius)
                                        clip: true
                                        LayoutMirroring.enabled: false

                                        ColumnLayout {
                                            anchors.fill: parent
                                            spacing: 0

                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Math.max(32, win.denseControlHeight + 8)
                                                color: win.chromeBackground

                                                Rectangle {
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    height: 1
                                                    color: win.borderColor
                                                    opacity: 0.75
                                                }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 6
                                                    spacing: 6

                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: backend.diffPath !== ""
                                                              ? backend.diffPath : qsTr("Select a changed file")
                                                        elide: Text.ElideMiddle
                                                        font.family: "monospace"
                                                        font.pixelSize: Math.max(9, theme.textSize - 1)
                                                        color: win.mutedText
                                                    }
                                                    CompactButton {
                                                        objectName: "diffModeButton"
                                                        dense: true
                                                        text: win.diffSideBySide ? qsTr("Unified") : qsTr("Side by side")
                                                        enabled: backend.diffText !== ""
                                                        onClicked: {
                                                            win.diffSideBySide = !win.diffSideBySide
                                                            win.saveGeometry()
                                                        }
                                                        ToolTip.visible: hovered
                                                        ToolTip.text: qsTr("Switch between unified and side-by-side diff")
                                                    }
                                                }
                                            }

                                            Rectangle {
                                                visible: backend.diffPath !== "" && win.diffHunks.length > 0
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: visible
                                                                        ? Math.max(30, win.denseControlHeight + 6) : 0
                                                color: win.mix(win.chromeBackground, theme.background, 0.35)

                                                Rectangle {
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    height: 1
                                                    color: win.softBorder
                                                }

                                                ListView {
                                                    id: hunkList
                                                    objectName: "diffHunkList"
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 6
                                                    anchors.rightMargin: 6
                                                    orientation: ListView.Horizontal
                                                    spacing: 4
                                                    clip: true
                                                    model: win.diffHunks
                                                    delegate: CompactButton {
                                                        objectName: "stageHunkButton"
                                                        required property var modelData
                                                        dense: true
                                                        width: implicitWidth
                                                        text: win.diffIsStaged()
                                                              ? qsTr("Unstage hunk %1").arg(modelData.index + 1)
                                                              : qsTr("Stage hunk %1").arg(modelData.index + 1)
                                                        enabled: !backend.busy && backend.diffPath !== ""
                                                        onClicked: {
                                                            if (win.diffIsStaged())
                                                                backend.unstageHunk(backend.diffPath,
                                                                                    modelData.index)
                                                            else
                                                                backend.stageHunk(backend.diffPath,
                                                                                  modelData.index)
                                                        }
                                                        ToolTip.visible: hovered
                                                        ToolTip.text: modelData.text
                                                    }
                                                }
                                            }

                                            Flickable {
                                                id: diffFlick
                                                visible: !win.diffSideBySide
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                clip: true
                                                contentWidth: diffGutter.width + diffArea.width
                                                contentHeight: Math.max(diffArea.implicitHeight, height)
                                                boundsBehavior: Flickable.StopAtBounds
                                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                                ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }

                                                Rectangle {
                                                    id: diffGutter
                                                    width: 70
                                                    height: Math.max(diffArea.implicitHeight, diffFlick.height)
                                                    color: win.gutterBackground

                                                    Rectangle {
                                                        anchors.right: parent.right
                                                        anchors.top: parent.top
                                                        anchors.bottom: parent.bottom
                                                        width: 1
                                                        color: win.borderColor
                                                        opacity: 0.75
                                                    }

                                                    TextArea {
                                                        objectName: "diffLineNumbers"
                                                        width: parent.width
                                                        readOnly: true
                                                        activeFocusOnPress: false
                                                        selectByMouse: false
                                                        wrapMode: TextEdit.NoWrap
                                                        horizontalAlignment: TextEdit.AlignRight
                                                        text: win.diffLineNumbersText()
                                                        font.family: "monospace"
                                                        font.pixelSize: theme.textSize
                                                        leftPadding: 4
                                                        rightPadding: 8
                                                        topPadding: 8
                                                        bottomPadding: 8
                                                        color: win.subtleText
                                                        background: null
                                                    }
                                                }

                                                TextArea {
                                                    id: diffArea
                                                    objectName: "diffArea"
                                                    x: diffGutter.width
                                                    width: Math.max(implicitWidth, diffFlick.width - diffGutter.width)
                                                    height: Math.max(implicitHeight, diffFlick.height)
                                                    readOnly: true
                                                    wrapMode: TextEdit.NoWrap
                                                    selectByMouse: true
                                                    font.family: "monospace"
                                                    font.pixelSize: theme.textSize
                                                    leftPadding: 10
                                                    rightPadding: 10
                                                    topPadding: 8
                                                    bottomPadding: 8
                                                    color: theme.foreground
                                                    selectionColor: theme.accent
                                                    selectedTextColor: theme.accentForeground
                                                    text: backend.diffText
                                                    background: Rectangle { color: "transparent" }
                                                    Highlighter {
                                                        textDocument: diffArea.textDocument
                                                        language: "diff"
                                                        colors: win.highlightColors
                                                    }
                                                }
                                            }

                                            ListView {
                                                id: diffSideList
                                                objectName: "diffSideBySideList"
                                                visible: win.diffSideBySide
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                clip: true
                                                model: backend.diffRows
                                                ScrollBar.vertical: ScrollBar {}
                                                ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }
                                                delegate: Rectangle {
                                                    id: diffSideRow
                                                    required property var modelData
                                                    width: diffSideList.width
                                                    height: Math.max(22, theme.textSize + 10)
                                                    color: diffSideRow.modelData.header
                                                           ? win.chromeBackground
                                                           : "transparent"

                                                    Label {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 10
                                                        anchors.rightMargin: 10
                                                        visible: diffSideRow.modelData.header === true
                                                        verticalAlignment: Text.AlignVCenter
                                                        text: diffSideRow.modelData.headerText || ""
                                                        elide: Text.ElideRight
                                                        font.family: "monospace"
                                                        font.pixelSize: theme.textSize
                                                        font.bold: true
                                                        color: win.mutedText
                                                    }

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        visible: !diffSideRow.modelData.header
                                                        spacing: 0

                                                        Rectangle {
                                                            Layout.fillWidth: true
                                                            Layout.fillHeight: true
                                                            color: diffSideRow.modelData.leftKind === "del"
                                                                   ? win.tinted(win.dangerColor, 0.16)
                                                                   : "transparent"

                                                            RowLayout {
                                                                anchors.fill: parent
                                                                spacing: 0

                                                                Label {
                                                                    Layout.preferredWidth: 40
                                                                    horizontalAlignment: Text.AlignRight
                                                                    rightPadding: 6
                                                                    text: diffSideRow.modelData.leftLine > 0
                                                                          ? String(diffSideRow.modelData.leftLine) : ""
                                                                    font.family: "monospace"
                                                                    font.pixelSize: theme.textSize
                                                                    color: win.subtleText
                                                                }
                                                                Label {
                                                                    Layout.fillWidth: true
                                                                    clip: true
                                                                    text: diffSideRow.modelData.leftText || ""
                                                                    elide: Text.ElideRight
                                                                    font.family: "monospace"
                                                                    font.pixelSize: theme.textSize
                                                                    color: diffSideRow.modelData.leftKind === "del"
                                                                           ? win.dangerColor
                                                                           : theme.foreground
                                                                }
                                                            }
                                                        }
                                                        Rectangle {
                                                            Layout.preferredWidth: 1
                                                            Layout.fillHeight: true
                                                            color: win.borderColor
                                                        }
                                                        Rectangle {
                                                            Layout.fillWidth: true
                                                            Layout.fillHeight: true
                                                            color: diffSideRow.modelData.rightKind === "add"
                                                                   ? win.tinted(win.successColor, 0.16)
                                                                   : "transparent"

                                                            RowLayout {
                                                                anchors.fill: parent
                                                                spacing: 0

                                                                Label {
                                                                    Layout.preferredWidth: 40
                                                                    horizontalAlignment: Text.AlignRight
                                                                    rightPadding: 6
                                                                    text: diffSideRow.modelData.rightLine > 0
                                                                          ? String(diffSideRow.modelData.rightLine) : ""
                                                                    font.family: "monospace"
                                                                    font.pixelSize: theme.textSize
                                                                    color: win.subtleText
                                                                }
                                                                Label {
                                                                    Layout.fillWidth: true
                                                                    clip: true
                                                                    text: diffSideRow.modelData.rightText || ""
                                                                    elide: Text.ElideRight
                                                                    font.family: "monospace"
                                                                    font.pixelSize: theme.textSize
                                                                    color: diffSideRow.modelData.rightKind === "add"
                                                                           ? win.successColor
                                                                           : theme.foreground
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        Label {
                                            anchors.centerIn: parent
                                            width: parent.width - 24
                                            horizontalAlignment: Text.AlignHCenter
                                            wrapMode: Text.Wrap
                                            visible: backend.changes.length > 0 && backend.diffText === ""
                                            text: qsTr("No text diff to show.")
                                            color: win.mutedText
                                        }
                                    }
                                }
                            }
                        }

                        // History tab: recent commits, commit detail and fetch.
                        Item {
                            visible: win.dockTab === 1
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Label {
                                        text: qsTr("Recent commits")
                                        font.bold: true
                                        font.pixelSize: theme.textSize + 1
                                        color: theme.foreground
                                        Layout.rightMargin: 4
                                    }
                                    Label {
                                        visible: backend.branch !== ""
                                        text: backend.upstream === ""
                                              ? backend.branch
                                              : qsTr("%1 → %2").arg(backend.branch).arg(backend.upstream)
                                        color: win.mutedText
                                        font.pixelSize: theme.textSize
                                        elide: Text.ElideRight
                                    }
                                    Item { Layout.fillWidth: true }
                                    CompactButton {
                                        objectName: "undoCommitButton"
                                        text: qsTr("Undo last commit")
                                        font.pixelSize: theme.textSize
                                        leftPadding: 7
                                        rightPadding: 7
                                        enabled: !backend.busy && backend.commits.length > 0
                                        onClicked: confirmUndoDialog.open()
                                        ToolTip.visible: hovered
                                        ToolTip.text: qsTr("Undo the last commit and keep its changes in the working tree")
                                    }
                                    CompactButton {
                                        objectName: "amendCommitButton"
                                        text: qsTr("Amend")
                                        font.pixelSize: theme.textSize
                                        leftPadding: 7
                                        rightPadding: 7
                                        enabled: !backend.busy && backend.commits.length > 0
                                        onClicked: win.openAmendDialog()
                                        ToolTip.visible: hovered
                                        ToolTip.text: qsTr("Change the message of the last commit")
                                    }
                                    CompactButton {
                                        objectName: "fetchButton"
                                        text: qsTr("Fetch")
                                        font.pixelSize: theme.textSize
                                        leftPadding: 7
                                        rightPadding: 7
                                        enabled: !backend.busy && backend.branch !== ""
                                        onClicked: backend.fetch()
                                        ToolTip.visible: hovered
                                        ToolTip.text: qsTr("Check GitHub for changes without merging them")
                                    }
                                    CompactButton {
                                        objectName: "historyGitToolsButton"
                                        dense: true
                                        text: qsTr("Git tools")
                                        enabled: backend.repoValid
                                        onClicked: win.openGitExtrasDialog()
                                    }
                                    CompactButton {
                                        objectName: "historyCompareButton"
                                        dense: true
                                        text: qsTr("Compare")
                                        enabled: backend.branches.length > 1
                                        onClicked: win.openBranches()
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    spacing: 10

                                    Rectangle {
                                        Layout.preferredWidth: 360
                                        Layout.fillHeight: true
                                        color: win.panelBackground
                                        border.width: 1
                                        border.color: win.borderColor
                                        radius: Math.min(6, theme.radius)
                                        clip: true

                                        ListView {
                                            id: historyList
                                            objectName: "historyList"
                                            anchors.fill: parent
                                            anchors.margins: 4
                                            clip: true
                                            spacing: 1
                                            model: backend.commits
                                            ScrollBar.vertical: ScrollBar {}
                                            delegate: Rectangle {
                                                id: commitRow
                                                required property var modelData
                                                required property int index
                                                readonly property bool selected: backend.commitDetailHash === commitRow.modelData.hash
                                                width: ListView.view.width
                                                height: Math.max(32, theme.textSize + 18)
                                                radius: Math.min(6, theme.radius)
                                                color: commitRow.selected ? win.selectedRowFill
                                                       : (commitMouse.containsMouse ? win.hoverFill : "transparent")

                                                Rectangle {
                                                    visible: commitRow.selected
                                                    anchors.left: parent.left
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    anchors.leftMargin: 2
                                                    width: 2
                                                    height: Math.min(parent.height - 10, 16)
                                                    radius: 1
                                                    color: theme.accent
                                                }

                                                MouseArea {
                                                    id: commitMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    onClicked: {
                                                        if (backend.commitDetailHash === commitRow.modelData.hash)
                                                            backend.closeCommit()
                                                        else
                                                            backend.showCommit(commitRow.modelData.hash)
                                                    }
                                                }
                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 6
                                                    anchors.rightMargin: 8
                                                    spacing: 8

                                                    Item {
                                                        Layout.preferredWidth: 14
                                                        Layout.fillHeight: true

                                                        Rectangle {
                                                            anchors.centerIn: parent
                                                            width: 2
                                                            height: parent.height
                                                            color: win.softBorder
                                                        }
                                                        Rectangle {
                                                            anchors.centerIn: parent
                                                            width: 9
                                                            height: 9
                                                            radius: 4.5
                                                            color: commitRow.index === 0 ? theme.accent
                                                                   : commitRow.index % 2 === 0
                                                                     ? win.successColor : win.warningColor
                                                        }
                                                    }
                                                    Label {
                                                        Layout.preferredWidth: 60
                                                        text: commitRow.modelData.hash
                                                        font.family: "monospace"
                                                        font.pixelSize: theme.textSize
                                                        color: theme.accent
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: commitRow.modelData.subject
                                                        elide: Text.ElideRight
                                                        font.pixelSize: theme.textSize
                                                        font.bold: commitRow.selected
                                                        color: theme.foreground
                                                    }
                                                    Label {
                                                        text: commitRow.modelData.date
                                                        font.pixelSize: theme.textSize
                                                        color: win.mutedText
                                                    }
                                                }
                                            }
                                        }
                                        Label {
                                            anchors.centerIn: parent
                                            visible: backend.commits.length === 0
                                            text: qsTr("No commits yet")
                                            horizontalAlignment: Text.AlignHCenter
                                            color: win.mutedText
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        color: win.panelBackground
                                        border.width: 1
                                        border.color: win.borderColor
                                        radius: Math.min(6, theme.radius)
                                        clip: true
                                        LayoutMirroring.enabled: false

                                        ColumnLayout {
                                            anchors.fill: parent
                                            spacing: 0

                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Math.max(32, win.denseControlHeight + 8)
                                                color: win.chromeBackground

                                                Rectangle {
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    height: 1
                                                    color: win.borderColor
                                                    opacity: 0.75
                                                }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 6
                                                    spacing: 6

                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: backend.commitDetailHash !== ""
                                                              ? qsTr("Commit %1").arg(backend.commitDetailHash)
                                                              : qsTr("Commit details")
                                                        font.family: "monospace"
                                                        font.pixelSize: Math.max(9, theme.textSize - 1)
                                                        font.bold: true
                                                        color: win.mutedText
                                                    }
                                                    CompactButton {
                                                        objectName: "closeCommitButton"
                                                        dense: true
                                                        visible: backend.commitDetailHash !== ""
                                                        text: qsTr("Close")
                                                        onClicked: backend.closeCommit()
                                                    }
                                                }
                                            }

                                            ScrollView {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                clip: true

                                                TextArea {
                                                    id: commitDetailArea
                                                    objectName: "commitDetailArea"
                                                    readOnly: true
                                                    wrapMode: TextEdit.Wrap
                                                    selectByMouse: true
                                                    font.family: "monospace"
                                                    font.pixelSize: theme.textSize
                                                    leftPadding: 10
                                                    rightPadding: 10
                                                    topPadding: 8
                                                    bottomPadding: 8
                                                    color: theme.foreground
                                                    selectionColor: theme.accent
                                                    selectedTextColor: theme.accentForeground
                                                    text: backend.commitDetailText
                                                    background: Rectangle { color: "transparent" }
                                                }
                                            }
                                        }
                                        Label {
                                            anchors.centerIn: parent
                                            width: parent.width - 24
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                            visible: backend.commitDetailHash === ""
                                            text: qsTr("Select a commit to see its files and diff.")
                                            color: win.mutedText
                                            wrapMode: Text.Wrap
                                        }
                                    }
                                }
                            }
                        }

                        // Output tab: repository scripts and their output.
                        Item {
                            visible: win.dockTab === 2
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Label {
                                        text: qsTr("Scripts")
                                        font.bold: true
                                        font.pixelSize: theme.textSize + 1
                                        color: theme.foreground
                                        Layout.rightMargin: 4
                                    }
                                    Repeater {
                                        model: backend.scripts
                                        delegate: SecondaryButton {
                                            id: scriptButton
                                            objectName: "scriptButton"
                                            required property string modelData
                                            text: scriptButton.modelData.replace(/^scripts\//, "")
                                            enabled: !backend.scriptRunning
                                            focusPolicy: Qt.NoFocus
                                            font.pixelSize: theme.textSize
                                            onClicked: win.runScript(scriptButton.modelData)
                                            ToolTip.visible: hovered
                                            ToolTip.text: qsTr("Run %1 in the repository").arg(scriptButton.modelData)
                                        }
                                    }
                                    Label {
                                        visible: backend.scripts.length === 0
                                        text: qsTr("No scripts in scripts/")
                                        color: win.mutedText
                                        font.pixelSize: theme.textSize
                                    }
                                    Item { Layout.fillWidth: true }
                                    CompactButton {
                                        objectName: "stopScriptButton"
                                        visible: backend.scriptRunning
                                        dangerText: true
                                        text: qsTr("Stop")
                                        font.pixelSize: theme.textSize
                                        leftPadding: 7
                                        rightPadding: 7
                                        onClicked: backend.stopScript()
                                    }
                                    CompactButton {
                                        objectName: "clearOutputButton"
                                        text: qsTr("Clear")
                                        font.pixelSize: theme.textSize
                                        leftPadding: 7
                                        rightPadding: 7
                                        enabled: backend.output !== ""
                                        onClicked: backend.clearOutput()
                                    }
                                }

                                // Detected project tasks from package.json, Makefile,
                                // Cargo.toml and pyproject.toml.
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Label {
                                        text: qsTr("Tasks")
                                        font.bold: true
                                        font.pixelSize: theme.textSize + 1
                                        color: theme.foreground
                                        Layout.rightMargin: 4
                                    }
                                    Repeater {
                                        model: backend.tasks
                                        delegate: SecondaryButton {
                                            id: taskButton
                                            objectName: "taskButton"
                                            required property var modelData
                                            dense: true
                                            text: String(taskButton.modelData.label)
                                            enabled: !backend.scriptRunning
                                            focusPolicy: Qt.NoFocus
                                            font.pixelSize: theme.textSize
                                            onClicked: backend.runTask(String(taskButton.modelData.id))
                                            ToolTip.visible: hovered
                                            ToolTip.text: qsTr("Run %1 in the repository").arg(
                                                                String(taskButton.modelData.label))
                                        }
                                    }
                                    Label {
                                        visible: backend.tasks.length === 0
                                        text: qsTr("No project tasks found")
                                        color: win.mutedText
                                        font.pixelSize: theme.textSize
                                    }
                                    Item { Layout.fillWidth: true }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    color: win.panelBackground
                                    border.width: 1
                                    border.color: win.borderColor
                                    radius: Math.min(6, theme.radius)
                                    clip: true
                                    LayoutMirroring.enabled: false

                                    Flickable {
                                        id: outputFlick
                                        anchors.fill: parent
                                        clip: true
                                        contentWidth: width
                                        contentHeight: Math.max(outputArea.implicitHeight, height)
                                        boundsBehavior: Flickable.StopAtBounds
                                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                        TextArea {
                                            id: outputArea
                                            objectName: "outputArea"
                                            width: outputFlick.width
                                            height: Math.max(implicitHeight, outputFlick.height)
                                            readOnly: true
                                            selectByMouse: true
                                            wrapMode: TextEdit.Wrap
                                            font.family: "monospace"
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                            selectionColor: theme.accent
                                            selectedTextColor: theme.accentForeground
                                            leftPadding: 12
                                            rightPadding: 12
                                            topPadding: 10
                                            bottomPadding: 10
                                            placeholderText: qsTr("Script output will appear here.")
                                            text: backend.output
                                            background: Rectangle { color: "transparent" }
                                        }
                                    }
                                }
                            }
                        }

                        // Terminal tab: an embedded shell in the repository.
                        Item {
                            visible: win.dockTab === 3
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            TerminalPane {
                                id: terminalPane
                                objectName: "terminalPane"
                                anchors.fill: parent
                                anchors.margins: 8
                                session: terminalSession
                                inputObjectName: "terminalInput"
                            }
                        }

                        // opencode tab: the agent in an embedded terminal with
                        // quick actions, model selection and change review.
                        Item {
                            visible: win.dockTab === 4
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            ColumnLayout {
                                anchors.fill: parent
                                spacing: 0

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Math.max(34, win.denseControlHeight + 10)
                                    color: win.mix(win.chromeBackground, theme.background, 0.35)

                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: 1
                                        color: win.softBorder
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        spacing: 4

                                        CompactButton {
                                            objectName: "agentExplainButton"
                                            dense: true
                                            text: qsTr("Explain")
                                            enabled: backend.repoValid
                                            onClicked: win.openOpenCodeAction("explain")
                                        }
                                        CompactButton {
                                            objectName: "agentReviewFileButton"
                                            dense: true
                                            text: qsTr("Review")
                                            enabled: backend.repoValid
                                            onClicked: win.openOpenCodeAction("review")
                                        }
                                        CompactButton {
                                            objectName: "agentRefactorButton"
                                            dense: true
                                            text: qsTr("Refactor")
                                            enabled: backend.repoValid
                                            onClicked: win.openOpenCodeAction("refactor")
                                        }
                                        CompactButton {
                                            objectName: "agentFixButton"
                                            dense: true
                                            text: qsTr("Fix")
                                            enabled: backend.repoValid
                                            onClicked: win.openOpenCodeAction("fix")
                                        }
                                        CompactButton {
                                            objectName: "agentPreviousSessionButton"
                                            dense: true
                                            text: "‹"
                                            enabled: backend.repoValid
                                            onClicked: win.controlOpenCodeSession("previous")
                                            ToolTip.visible: hovered
                                            ToolTip.text: qsTr("Previous opencode session")
                                        }
                                        CompactButton {
                                            objectName: "agentSessionsButton"
                                            dense: true
                                            text: qsTr("Sessions")
                                            enabled: backend.repoValid
                                            onClicked: win.controlOpenCodeSession("list")
                                            ToolTip.visible: hovered
                                            ToolTip.text: qsTr("Open opencode session list")
                                        }
                                        CompactButton {
                                            objectName: "agentNextSessionButton"
                                            dense: true
                                            text: "›"
                                            enabled: backend.repoValid
                                            onClicked: win.controlOpenCodeSession("next")
                                            ToolTip.visible: hovered
                                            ToolTip.text: qsTr("Next opencode session")
                                        }
                                        Item { Layout.fillWidth: true }
                                        CompactButton {
                                            objectName: "agentAcceptButton"
                                            dense: true
                                            visible: backend.agentReviewActive
                                            accentText: true
                                            text: qsTr("Keep")
                                            onClicked: backend.acceptAgentChanges()
                                        }
                                        CompactButton {
                                            objectName: "agentDiscardButton"
                                            dense: true
                                            visible: backend.agentReviewActive
                                            dangerText: true
                                            text: qsTr("Discard")
                                            onClicked: backend.discardAgentChanges()
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 8
                                    Layout.rightMargin: 8
                                    Layout.topMargin: 4
                                    spacing: 6

                                    Label {
                                        text: qsTr("Model")
                                        font.pixelSize: theme.textSize
                                        color: win.mutedText
                                    }
                                    AppField {
                                        id: agentModelField
                                        objectName: "agentModelField"
                                        Layout.preferredWidth: 240
                                        Layout.fillWidth: false
                                        implicitHeight: win.denseControlHeight
                                        placeholderText: qsTr("Default model (e.g. provider/model)")
                                        selectByMouse: true
                                        text: win.agentModel
                                        onTextChanged: win.agentModel = text
                                        onAccepted: {
                                            if (backend.repoValid) {
                                                win.saveGeometry()
                                                win.openOpenCodeTab("")
                                            }
                                        }
                                    }
                                    CompactButton {
                                        objectName: "agentApplyModelButton"
                                        dense: true
                                        text: qsTr("Apply")
                                        enabled: backend.repoValid
                                        onClicked: {
                                            win.saveGeometry()
                                            win.openOpenCodeTab("")
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                }

                                TerminalPane {
                                    id: agentPane
                                    objectName: "agentPane"
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.margins: 8
                                    session: agentSession
                                    inputObjectName: "agentInput"
                                }
                            }
                        }

                        // Problems tab: diagnostics for the current file.
                        Item {
                            visible: win.dockTab === 5
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Label {
                                        text: backend.diagnostics.length > 0
                                              ? qsTr("Problems (%1)").arg(backend.diagnostics.length)
                                              : qsTr("Problems")
                                        font.bold: true
                                        font.pixelSize: theme.textSize + 1
                                        color: theme.foreground
                                    }
                                    Label {
                                        visible: backend.diagnosticsRunning
                                        text: qsTr("Checking…")
                                        color: theme.accent
                                        font.pixelSize: theme.textSize
                                    }
                                    Item { Layout.fillWidth: true }
                                    CompactButton {
                                        objectName: "runDiagnosticsButton"
                                        dense: true
                                        text: qsTr("Check again")
                                        onClicked: backend.runDiagnostics()
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    color: win.panelBackground
                                    border.width: 1
                                    border.color: win.borderColor
                                    radius: Math.min(6, theme.radius)
                                    clip: true

                                    ListView {
                                        id: diagnosticsList
                                        objectName: "diagnosticsList"
                                        anchors.fill: parent
                                        anchors.margins: 4
                                        clip: true
                                        spacing: 2
                                        model: backend.diagnostics
                                        ScrollBar.vertical: ScrollBar {}
                                        delegate: Rectangle {
                                            id: diagnosticRow
                                            required property var modelData
                                            width: ListView.view.width
                                            height: Math.max(38, theme.textSize * 2 + 14)
                                            radius: Math.min(6, theme.radius)
                                            color: diagMouse.containsMouse ? win.hoverFill : "transparent"

                                            MouseArea {
                                                id: diagMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                onClicked: win.goToLocation(
                                                               String(diagnosticRow.modelData.path),
                                                               Number(diagnosticRow.modelData.line || 1))
                                            }
                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                spacing: 8

                                                Rectangle {
                                                    Layout.alignment: Qt.AlignVCenter
                                                    implicitWidth: 8
                                                    implicitHeight: 8
                                                    radius: 4
                                                    color: String(diagnosticRow.modelData.severity) === "warning"
                                                           ? win.warningColor : win.dangerColor
                                                }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 1

                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: String(diagnosticRow.modelData.path)
                                                              + ":" + String(diagnosticRow.modelData.line || 1)
                                                        elide: Text.ElideMiddle
                                                        font.family: "monospace"
                                                        font.pixelSize: Math.max(9, theme.textSize - 1)
                                                        color: theme.accent
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: String(diagnosticRow.modelData.message || "")
                                                        elide: Text.ElideRight
                                                        font.pixelSize: theme.textSize
                                                        color: theme.foreground
                                                    }
                                                }
                                                Label {
                                                    text: String(diagnosticRow.modelData.source || "")
                                                    font.pixelSize: Math.max(9, theme.textSize - 1)
                                                    color: win.subtleText
                                                }
                                            }
                                        }
                                    }
                                    Label {
                                        anchors.centerIn: parent
                                        width: parent.width - 32
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.Wrap
                                        visible: backend.diagnostics.length === 0 && !backend.diagnosticsRunning
                                        text: backend.currentFile === ""
                                              ? qsTr("Open a text file to check it for problems.")
                                              : qsTr("No problems found in this file.")
                                        color: win.mutedText
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Status bar.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.max(28, theme.textSize + 14)
                color: win.chromeBackground

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 1
                    color: win.borderColor
                    opacity: 0.75
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 8

                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: 6
                        implicitHeight: 6
                        radius: 3
                        color: backend.busy ? win.warningColor : win.successColor
                        opacity: backend.busy ? 1.0 : 0.85
                    }
                    Label {
                        objectName: "statusLabel"
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        font.pixelSize: theme.textSize
                        color: backend.busy ? theme.accent : win.mutedText
                        text: backend.busy ? qsTr("Working…")
                                           : (backend.message !== "" ? backend.message : qsTr("Ready"))
                    }
                    Label {
                        objectName: "fileCount"
                        font.pixelSize: theme.textSize
                        color: win.subtleText
                        text: qsTr("%Ln files", "", backend.files.length)
                    }
                }
            }
        }
    }

    // Embedded terminal sessions for the bottom dock tabs.
    TerminalSession {
        id: terminalSession
        objectName: "terminalSession"
        onRunningChanged: if (!running && win.dockTab === 3 && error === "")
            if (terminalPane) terminalPane.focusInput()
    }
    TerminalSession {
        id: agentSession
        objectName: "agentSession"
        onRunningChanged: if (!running && win.dockTab === 4 && error === "")
            if (agentPane) agentPane.focusInput()
    }

    // Right-click menu for a file in the tree.
    AppMenu {
        id: fileMenu
        AppMenuItem {
            text: qsTr("Open")
            onTriggered: win.openInActivePane(win.fileMenuTarget)
        }
        AppMenuItem {
            text: qsTr("Rename…")
            onTriggered: win.openRenameDialog(win.fileMenuTarget)
        }
        AppMenuItem {
            text: qsTr("Delete…")
            onTriggered: win.askDelete(win.fileMenuTarget)
        }
        AppMenuItem {
            text: qsTr("File history")
            onTriggered: win.openFileHistory(win.fileMenuTarget)
        }
        AppMenuSeparator {}
        AppMenuItem {
            text: qsTr("Discard changes")
            enabled: backend.changedPaths.indexOf(win.fileMenuTarget) >= 0
            onTriggered: win.askDiscard(win.fileMenuTarget)
        }
    }

    // Asked when leaving a file with unsaved edits, and before an action that
    // would replace those edits (pull, branch switch, script, reload).
    AppDialog {
        id: discardDialog
        objectName: "discardDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 500
        title: qsTr("Unsaved changes")
        closePolicy: Popup.CloseOnEscape
        onClosed: {
            win.pendingFile = ""
            win.pendingAction = ""
            win.pendingArg = ""
        }

        contentItem: ColumnLayout {
            spacing: 16
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: win.pendingFile !== ""
                      ? qsTr("You have unsaved changes in %1.").arg(backend.currentFile)
                      : qsTr("You have unsaved changes in %1. Continue anyway?").arg(backend.currentFile)
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                SecondaryButton {
                    objectName: "discardCancelButton"
                    text: qsTr("Cancel")
                    onClicked: {
                        win.pendingFile = ""
                        win.pendingAction = ""
                        win.pendingArg = ""
                        discardDialog.close()
                    }
                }
                SecondaryButton {
                    objectName: "discardConfirmButton"
                    danger: true
                    text: win.pendingFile !== "" ? qsTr("Discard") : qsTr("Discard and continue")
                    onClicked: {
                        if (win.pendingFile !== "") {
                            const target = win.pendingFile
                            win.pendingFile = ""
                            win.pendingAction = ""
                            win.pendingArg = ""
                            discardDialog.close()
                            win.discardAndOpenTab(target)
                        } else {
                            const action = win.pendingAction
                            const arg = win.pendingArg
                            win.pendingAction = ""
                            win.pendingArg = ""
                            discardDialog.close()
                            win.resetEditorToDisk()
                            win.performAction(action, arg)
                        }
                    }
                }
                PrimaryButton {
                    id: saveAndOpenButton
                    objectName: "discardSaveButton"
                    text: win.pendingFile !== "" ? qsTr("Save and open") : qsTr("Save and continue")
                    onClicked: {
                        if (backend.saveFile(editor.text)) {
                            if (win.pendingFile !== "") {
                                const target = win.pendingFile
                                win.pendingFile = ""
                                win.pendingAction = ""
                                win.pendingArg = ""
                                discardDialog.close()
                                win.clearTabState(backend.currentFile)
                                win.addOpenTab(target)
                                win.tabSwitchTarget = ""
                                backend.openFile(target)
                            } else {
                                const action = win.pendingAction
                                const arg = win.pendingArg
                                win.pendingAction = ""
                                win.pendingArg = ""
                                discardDialog.close()
                                win.performAction(action, arg)
                            }
                        }
                    }
                }
            }
        }
    }

    AppDialog {
        id: quitDialog
        objectName: "quitDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 468
        title: qsTr("Unsaved changes")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 16
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("You have unsaved changes in %1. Quit anyway?").arg(
                          win.altDirty && !win.dirty && win.altBackend !== null
                          ? win.altBackend.currentFile : backend.currentFile)
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                SecondaryButton {
                    text: qsTr("Cancel")
                    onClicked: quitDialog.close()
                }
                SecondaryButton {
                    danger: true
                    text: qsTr("Discard and quit")
                    onClicked: {
                        win.discardAllDrafts()
                        win.quitApproved = true
                        quitDialog.close()
                        Qt.quit()
                    }
                }
            }
        }
    }

    // New file and rename share one dialog.
    AppDialog {
        id: fileDialog
        objectName: "fileDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 480
        title: win.fileDialogMode === "new" ? qsTr("New file") : qsTr("Rename file")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 14
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: win.fileDialogMode === "new"
                      ? qsTr("Path of the new file, relative to the repository:")
                      : qsTr("New path for %1:").arg(win.renameFrom)
                color: win.mutedText
            }
            AppField {
                id: fileDialogField
                objectName: "fileDialogField"
                Layout.fillWidth: true
                placeholderText: qsTr("folder/file.ext")
                selectByMouse: true
                onAccepted: win.confirmFileDialog()
                onTextChanged: win.fileDialogError = ""
            }
            Label {
                objectName: "fileDialogError"
                Layout.fillWidth: true
                visible: win.fileDialogError !== ""
                wrapMode: Text.Wrap
                text: win.fileDialogError
                color: win.dangerColor
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                SecondaryButton {
                    text: qsTr("Cancel")
                    onClicked: fileDialog.close()
                }
                PrimaryButton {
                    objectName: "fileDialogConfirmButton"
                    text: win.fileDialogMode === "new" ? qsTr("Create") : qsTr("Rename")
                    onClicked: win.confirmFileDialog()
                }
            }
        }
    }

    AppDialog {
        id: deleteDialog
        objectName: "deleteDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 480
        title: qsTr("Delete file")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 14
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Delete %1? This cannot be undone.").arg(win.deleteTarget)
            }
            Label {
                Layout.fillWidth: true
                visible: win.deleteError !== ""
                wrapMode: Text.Wrap
                text: win.deleteError
                color: win.dangerColor
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                SecondaryButton {
                    text: qsTr("Cancel")
                    onClicked: deleteDialog.close()
                }
                SecondaryButton {
                    id: deleteConfirmButton
                    objectName: "deleteConfirmButton"
                    danger: true
                    text: qsTr("Delete")
                    onClicked: win.confirmDelete()
                }
            }
        }
    }

    AppDialog {
        id: confirmDiscardDialog
        objectName: "confirmDiscardDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 480
        title: qsTr("Discard changes")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 14
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Discard all changes in %1? This cannot be undone.").arg(win.discardTarget)
            }
            Label {
                Layout.fillWidth: true
                visible: win.discardError !== ""
                wrapMode: Text.Wrap
                text: win.discardError
                color: win.dangerColor
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                SecondaryButton {
                    text: qsTr("Cancel")
                    onClicked: confirmDiscardDialog.close()
                }
                SecondaryButton {
                    objectName: "confirmDiscardButton"
                    danger: true
                    text: qsTr("Discard")
                    onClicked: win.confirmDiscardFile()
                }
            }
        }
    }

    AppDialog {
        id: branchDialog
        objectName: "branchDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: Math.min(560, win.width - 28)
        implicitHeight: Math.min(640, win.height - 28)
        title: qsTr("Branches")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 10
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: backend.upstream !== ""
                      ? qsTr("Current branch %1 tracks %2.").arg(backend.branch).arg(backend.upstream)
                      : qsTr("Current branch: %1").arg(backend.branch === "" ? qsTr("none") : backend.branch)
                color: win.mutedText
            }
            ListView {
                id: branchList
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(180, Math.max(40, contentHeight))
                clip: true
                spacing: 2
                model: backend.branches
                ScrollBar.vertical: ScrollBar {}
                delegate: Rectangle {
                    id: branchRow
                    required property string modelData
                    readonly property bool selected: branchRow.modelData === backend.branch
                    width: ListView.view.width
                    height: Math.max(34, theme.textSize + 20)
                    radius: Math.min(6, theme.radius)
                    color: branchRow.selected ? win.selectedRowFill
                           : (branchHover.containsMouse ? win.hoverFill : "transparent")

                    MouseArea {
                        id: branchHover
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.NoButton
                    }
                    Rectangle {
                        visible: branchRow.selected
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 2
                        width: 2
                        height: 16
                        radius: 1
                        color: theme.accent
                    }
                    Label {
                        anchors.left: parent.left
                        anchors.right: branchAction.left
                        anchors.leftMargin: 12
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: branchRow.modelData + (branchRow.selected ? "  ✓" : "")
                        elide: Text.ElideMiddle
                        font.bold: branchRow.selected
                        color: branchRow.selected ? theme.accent : theme.foreground
                    }
                    CompactButton {
                        id: branchAction
                        anchors.right: parent.right
                        anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !branchRow.selected
                        accentText: true
                        dense: true
                        text: qsTr("Switch")
                        enabled: !backend.busy
                        onClicked: {
                            branchDialog.close()
                            win.switchBranch(branchRow.modelData)
                        }
                    }
                }
            }
            Label {
                visible: backend.branches.length === 0
                text: qsTr("No branches")
                color: win.mutedText
            }
            Label {
                text: qsTr("Create a new branch")
                font.bold: true
                color: win.mutedText
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                AppField {
                    id: newBranchField
                    objectName: "newBranchField"
                    Layout.fillWidth: true
                    placeholderText: qsTr("Branch name")
                    selectByMouse: true
                    onAccepted: if (createBranchButton.enabled) backend.createBranch(text)
                }
                PrimaryButton {
                    id: createBranchButton
                    objectName: "createBranchButton"
                    text: qsTr("Create branch")
                    enabled: newBranchField.text.trim() !== "" && !backend.busy
                    focusPolicy: Qt.NoFocus
                    onClicked: {
                        var name = newBranchField.text.trim()
                        branchDialog.close()
                        backend.createBranch(name)
                    }
                }
            }
            HDivider {}
            Label {
                text: qsTr("Compare branches")
                font.bold: true
                color: win.mutedText
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                AppField {
                    id: compareBaseField
                    objectName: "compareBaseField"
                    Layout.fillWidth: true
                    placeholderText: qsTr("Base branch")
                    selectByMouse: true
                    text: win.compareBase
                    onTextChanged: win.compareBase = text
                }
                Label {
                    text: "→"
                    color: win.mutedText
                }
                AppField {
                    id: compareHeadField
                    objectName: "compareHeadField"
                    Layout.fillWidth: true
                    placeholderText: qsTr("Head branch")
                    selectByMouse: true
                    text: win.compareHead
                    onTextChanged: win.compareHead = text
                }
                SecondaryButton {
                    objectName: "compareBranchesRunButton"
                    dense: true
                    text: qsTr("Compare")
                    enabled: win.compareBase.trim() !== "" && win.compareHead.trim() !== ""
                             && win.compareBase.trim() !== win.compareHead.trim()
                    onClicked: backend.compareBranches(win.compareBase.trim(), win.compareHead.trim())
                }
            }
            Rectangle {
                visible: String(backend.branchCompare.title || "") !== ""
                Layout.fillWidth: true
                Layout.preferredHeight: visible ? 150 : 0
                color: win.panelBackground
                border.width: 1
                border.color: win.borderColor
                radius: Math.min(6, theme.radius)
                clip: true

                ScrollView {
                    anchors.fill: parent
                    anchors.margins: 6
                    clip: true

                    TextArea {
                        id: branchCompareText
                        objectName: "branchCompareText"
                        readOnly: true
                        wrapMode: TextEdit.NoWrap
                        selectByMouse: true
                        font.family: "monospace"
                        font.pixelSize: Math.max(9, theme.textSize - 1)
                        color: theme.foreground
                        background: Rectangle { color: "transparent" }
                        text: {
                            var info = backend.branchCompare
                            if (info.loading)
                                return qsTr("Comparing…")
                            if (String(info.error || "") !== "")
                                return String(info.error)
                            var parts = []
                            if (String(info.commits || "") !== "")
                                parts.push(String(info.commits))
                            if (String(info.stat || "") !== "")
                                parts.push(String(info.stat))
                            return parts.length > 0 ? parts.join("\n\n") : qsTr("No differences between these branches.")
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                CompactButton {
                    objectName: "fetchInDialogButton"
                    text: qsTr("Fetch")
                    enabled: !backend.busy
                    onClicked: backend.fetch()
                }
                Item { Layout.fillWidth: true }
                SecondaryButton {
                    text: qsTr("Close")
                    onClicked: branchDialog.close()
                }
            }
        }
    }

    AppDialog {
        id: settingsDialog
        objectName: "settingsDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: Math.min(540, win.width - 28)
        implicitHeight: Math.min(640, win.height - 28)
        title: qsTr("Settings")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 12
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            ScrollView {
                id: settingsScroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                ColumnLayout {
                    width: settingsScroll.availableWidth
                    spacing: 12

                    Label {
                        text: qsTr("Repository path")
                        font.bold: true
                        color: theme.foreground
                    }
                    AppField {
                        id: settingsRepoField
                        objectName: "settingsRepoField"
                        Layout.fillWidth: true
                        placeholderText: qsTr("~/Projects/my-project")
                        selectByMouse: true
                        onAccepted: win.applySettings()
                        onTextChanged: win.settingsError = ""
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: qsTr("The folder must contain a .git directory.")
                        color: win.mutedText
                    }
                    HDivider { Layout.topMargin: 2; Layout.bottomMargin: 2 }
                    Label {
                        text: qsTr("Application language")
                        font.bold: true
                        color: theme.foreground
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        CompactButton {
                            objectName: "languageSpanishButton"
                            dense: true
                            outline: true
                            text: qsTr("Spanish")
                            accentText: backend.appLanguage === "es"
                            onClicked: backend.setAppLanguage("es")
                        }
                        CompactButton {
                            objectName: "languageEnglishButton"
                            dense: true
                            outline: true
                            text: qsTr("English")
                            accentText: backend.appLanguage === "en"
                            onClicked: backend.setAppLanguage("en")
                        }
                        Item { Layout.fillWidth: true }
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: qsTr("Changes the language of the interface immediately.")
                        font.pixelSize: Math.max(9, theme.textSize - 1)
                        color: win.subtleText
                    }
                    HDivider { Layout.topMargin: 2; Layout.bottomMargin: 2 }
                    Label {
                        text: qsTr("Editor")
                        font.bold: true
                        color: theme.foreground
                    }
                    RowLayout {
                        spacing: 8

                        SecondaryButton {
                            objectName: "fontSmallerButton"
                            text: "−"
                            Layout.preferredWidth: 34
                            leftPadding: 0
                            rightPadding: 0
                            enabled: backend.editorFontDelta > -6
                            focusPolicy: Qt.NoFocus
                            onClicked: win.adjustFont(-1)
                        }
                        Label {
                            objectName: "fontSizeLabel"
                            Layout.preferredWidth: 42
                            horizontalAlignment: Text.AlignHCenter
                            text: String(win.editorPixelSize)
                            color: theme.foreground
                        }
                        SecondaryButton {
                            objectName: "fontBiggerButton"
                            text: "+"
                            Layout.preferredWidth: 34
                            leftPadding: 0
                            rightPadding: 0
                            enabled: backend.editorFontDelta < 20
                            focusPolicy: Qt.NoFocus
                            onClicked: win.adjustFont(1)
                        }
                        CompactButton {
                            text: qsTr("Reset")
                            enabled: backend.editorFontDelta !== 0
                            onClicked: backend.setEditorFontDelta(0)
                        }
                        Item { Layout.fillWidth: true }
                    }
                    AppCheckBox {
                        id: formatOnSaveBox
                        objectName: "formatOnSaveCheckBox"
                        text: qsTr("Format file on save")
                        checked: backend.formatOnSave
                        onToggled: backend.setFormatOnSave(checked)
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: qsTr("Uses clang-format, prettier, black, rustfmt or gofmt when available.")
                        font.pixelSize: Math.max(9, theme.textSize - 1)
                        color: win.subtleText
                    }
                    HDivider { Layout.topMargin: 2; Layout.bottomMargin: 2 }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Label {
                            text: qsTr("Keyboard shortcuts")
                            font.bold: true
                            color: theme.foreground
                        }
                        Item { Layout.fillWidth: true }
                        CompactButton {
                            objectName: "resetShortcutsButton"
                            text: qsTr("Restore defaults")
                            onClicked: backend.resetShortcuts()
                        }
                    }
                    Repeater {
                        model: win.shortcutRows()
                        delegate: RowLayout {
                            id: shortcutRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 8

                            Label {
                                Layout.fillWidth: true
                                text: shortcutRow.modelData.label
                                elide: Text.ElideRight
                                font.pixelSize: theme.textSize
                                color: theme.foreground
                            }
                            AppField {
                                objectName: "shortcutField_" + shortcutRow.modelData.key
                                Layout.preferredWidth: 126
                                implicitHeight: win.denseControlHeight
                                placeholderText: shortcutRow.modelData.sequence
                                selectByMouse: true
                                text: shortcutRow.modelData.sequence
                                onEditingFinished: {
                                    if (text.trim() !== shortcutRow.modelData.sequence)
                                        backend.setShortcut(shortcutRow.modelData.key, text)
                                }
                            }
                        }
                    }
                    HDivider { Layout.topMargin: 2; Layout.bottomMargin: 2 }
                    Label {
                        text: qsTr("Updates")
                        font.bold: true
                        color: theme.foreground
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Label {
                            objectName: "appVersionLabel"
                            text: qsTr("Taller %1").arg(backend.appVersion())
                            font.pixelSize: theme.textSize
                            color: win.mutedText
                        }
                        Item { Layout.fillWidth: true }
                        SecondaryButton {
                            objectName: "checkUpdatesButton"
                            dense: true
                            text: backend.updateInfo.checking ? qsTr("Checking…")
                                                              : qsTr("Check for updates")
                            enabled: !backend.updateInfo.checking
                            onClicked: backend.checkForUpdates(true)
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        visible: !backend.updateInfo.checking
                                  && String(backend.updateInfo.error || "") !== ""
                        text: String(backend.updateInfo.error || "")
                        color: win.dangerColor
                        font.pixelSize: theme.textSize
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        visible: backend.updateInfo.checked === true
                                  && String(backend.updateInfo.error || "") === ""
                                  && backend.updateInfo.available === true
                        text: qsTr("Version %1 is available.").arg(String(backend.updateInfo.latest || ""))
                        color: win.successColor
                        font.pixelSize: theme.textSize
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        visible: backend.updateInfo.checked === true
                                  && String(backend.updateInfo.error || "") === ""
                                  && !backend.updateInfo.available
                        text: qsTr("You are using the latest version.")
                        color: win.mutedText
                        font.pixelSize: theme.textSize
                    }
                    CompactButton {
                        objectName: "openReleaseButton"
                        visible: backend.updateInfo.available === true
                                 && String(backend.updateInfo.url || "") !== ""
                        text: qsTr("Open release page")
                        accentText: true
                        onClicked: Qt.openUrlExternally(String(backend.updateInfo.url))
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                visible: win.settingsError !== ""
                wrapMode: Text.Wrap
                text: win.settingsError
                color: win.dangerColor
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                SecondaryButton {
                    text: qsTr("Cancel")
                    onClicked: settingsDialog.close()
                }
                PrimaryButton {
                    objectName: "settingsApplyButton"
                    text: qsTr("Use repository")
                    onClicked: win.applySettings()
                }
            }
        }
    }

    AppDialog {
        id: githubDialog
        objectName: "githubDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: Math.min(800, win.width - 28)
        implicitHeight: Math.min(640, win.height - 28)
        title: qsTr("GitHub projects")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 8
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Connect a GitHub user to list all their public projects. Add a token to include private repositories. Clones are saved in the projects folder.")
                color: win.mutedText
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                AppField {
                    id: githubUserField
                    objectName: "githubUserField"
                    Layout.preferredWidth: win.compactLayout ? 150 : 200
                    placeholderText: qsTr("GitHub user")
                    selectByMouse: true
                    onAccepted: win.connectGithub()
                }
                AppField {
                    id: githubTokenField
                    objectName: "githubTokenField"
                    Layout.fillWidth: true
                    placeholderText: backend.githubTokenSaved
                                   ? qsTr("Token saved (leave blank to keep it)")
                                   : qsTr("Token (optional, for private repositories)")
                    echoMode: TextInput.Password
                    selectByMouse: true
                    onAccepted: win.connectGithub()
                }
                PrimaryButton {
                    objectName: "githubConnectButton"
                    text: qsTr("Connect")
                    enabled: !backend.githubLoading && !backend.cloning
                    onClicked: win.connectGithub()
                }
                CompactButton {
                    objectName: "githubDetectButton"
                    text: qsTr("Detect token")
                    outline: true
                    onClicked: backend.detectGithubAuth()
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Use GITHUB_TOKEN, GH_TOKEN or gh auth token")
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Label {
                    text: qsTr("Projects folder")
                    color: theme.foreground
                }
                AppField {
                    id: githubProjectsDirField
                    objectName: "githubProjectsDirField"
                    Layout.fillWidth: true
                    placeholderText: qsTr("~/Projects")
                    selectByMouse: true
                    onAccepted: win.connectGithub()
                }
                CompactButton {
                    objectName: "githubForgetTokenButton"
                    visible: backend.githubTokenSaved
                    text: qsTr("Forget token")
                    onClicked: backend.clearGithubToken()
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 4

                CompactButton {
                    objectName: "githubReposTabButton"
                    dense: true
                    text: qsTr("Repositories")
                    accentText: win.githubTab === 0
                    onClicked: win.githubTab = 0
                }
                CompactButton {
                    objectName: "githubActivityTabButton"
                    dense: true
                    text: qsTr("Activity")
                    accentText: win.githubTab === 1
                    onClicked: {
                        win.githubTab = 1
                        backend.fetchGithubActivity()
                    }
                }
                CompactButton {
                    objectName: "githubPublishTabButton"
                    dense: true
                    text: qsTr("Publish")
                    accentText: win.githubTab === 2
                    onClicked: win.githubTab = 2
                }
                CompactButton {
                    objectName: "githubSearchTabButton"
                    dense: true
                    text: qsTr("Search")
                    accentText: win.githubTab === 3
                    onClicked: win.githubTab = 3
                }
                Item { Layout.fillWidth: true }
                Label {
                    visible: backend.githubUser !== "" && !backend.githubLoading
                    text: qsTr("%Ln projects", "", backend.githubRepos.length)
                    color: win.mutedText
                    font.pixelSize: Math.max(9, theme.textSize - 1)
                }
            }

            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: win.githubTab

                // Repositories.
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        AppField {
                            id: githubFilterField
                            objectName: "githubFilterField"
                            Layout.fillWidth: true
                            placeholderText: qsTr("Filter projects by name, description or language")
                            selectByMouse: true
                            onTextChanged: win.githubFilter = text
                        }
                        CompactButton {
                            objectName: "githubSortButton"
                            dense: true
                            text: qsTr("Sort: %1").arg(win.githubSortLabel())
                            onClicked: win.cycleGithubSort()
                        }
                        Label {
                            objectName: "githubCountLabel"
                            visible: backend.githubUser !== "" && !backend.githubLoading
                            text: qsTr("%Ln projects", "", backend.githubRepos.length)
                            color: win.mutedText
                        }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 12

                        AppCheckBox {
                            objectName: "githubHideForksBox"
                            text: qsTr("Hide forks")
                            checked: win.githubHideForks
                            onToggled: win.githubHideForks = checked
                        }
                        AppCheckBox {
                            objectName: "githubHideArchivedBox"
                            text: qsTr("Hide archived")
                            checked: win.githubHideArchived
                            onToggled: win.githubHideArchived = checked
                        }
                        AppCheckBox {
                            objectName: "githubFavoritesOnlyBox"
                            text: qsTr("Favorites only")
                            checked: win.githubFavoritesOnly
                            onToggled: win.githubFavoritesOnly = checked
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Label {
                            text: qsTr("Clone options")
                            color: win.mutedText
                            font.pixelSize: Math.max(9, theme.textSize - 1)
                        }
                        AppField {
                            id: cloneBranchField
                            objectName: "cloneBranchField"
                            Layout.preferredWidth: 150
                            implicitHeight: win.denseControlHeight
                            placeholderText: qsTr("Branch (default)")
                            selectByMouse: true
                            text: win.cloneBranch
                            onTextChanged: win.cloneBranch = text
                        }
                        AppCheckBox {
                            id: cloneShallowBox
                            objectName: "cloneShallowBox"
                            text: qsTr("Shallow clone")
                            checked: win.cloneShallow
                            onToggled: win.cloneShallow = checked
                        }
                        Item { Layout.fillWidth: true }
                    }
                    RowLayout {
                        visible: backend.recentProjects.length > 0
                        Layout.fillWidth: true
                        spacing: 4

                        Label {
                            text: qsTr("Recent")
                            color: win.mutedText
                            font.pixelSize: Math.max(9, theme.textSize - 1)
                        }
                        Repeater {
                            model: backend.recentProjects.slice(0, win.compactLayout ? 3 : 5)
                            delegate: CompactButton {
                                id: recentProjectButton
                                required property string modelData
                                dense: true
                                text: recentProjectButton.modelData.split("/").pop()
                                onClicked: win.openRecentProject(recentProjectButton.modelData)
                                ToolTip.visible: hovered
                                ToolTip.text: recentProjectButton.modelData
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 180
                        color: win.panelBackground
                        border.width: 1
                        border.color: win.borderColor
                        radius: Math.min(6, theme.radius)

                        ListView {
                            id: githubList
                            objectName: "githubList"
                            anchors.fill: parent
                            anchors.margins: 4
                            clip: true
                            spacing: 4
                            model: win.githubRows
                            ScrollBar.vertical: ScrollBar {}

                            delegate: Rectangle {
                                id: githubRow
                                required property var modelData
                                width: ListView.view.width
                                height: Math.max(64, rowColumn.implicitHeight + 18)
                                radius: Math.min(6, theme.radius)
                                color: githubRowMouse.containsMouse ? win.hoverFill : "transparent"

                                MouseArea {
                                    id: githubRowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.NoButton
                                }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 8
                                    spacing: 8

                                    CompactButton {
                                        objectName: "githubFavoriteButton"
                                        dense: true
                                        text: githubRow.modelData.favorite ? "★" : "☆"
                                        accentText: githubRow.modelData.favorite
                                        onClicked: backend.toggleFavorite(String(githubRow.modelData.fullName))
                                        ToolTip.visible: hovered
                                        ToolTip.text: githubRow.modelData.favorite
                                                      ? qsTr("Remove from favorites")
                                                      : qsTr("Add to favorites")
                                    }
                                    ColumnLayout {
                                        id: rowColumn
                                        Layout.fillWidth: true
                                        spacing: 3

                                        RowLayout {
                                            spacing: 6

                                            Label {
                                                text: githubRow.modelData.fullName
                                                font.bold: true
                                                font.pixelSize: theme.textSize + 1
                                                color: theme.foreground
                                                elide: Text.ElideRight
                                                Layout.maximumWidth: win.compactLayout ? 260 : 360
                                            }
                                            Label {
                                                visible: githubRow.modelData.isPrivate
                                                text: qsTr("Private")
                                                font.pixelSize: Math.max(9, theme.textSize - 1)
                                                color: win.warningColor
                                            }
                                            Label {
                                                visible: githubRow.modelData.isFork
                                                text: qsTr("Fork")
                                                font.pixelSize: Math.max(9, theme.textSize - 1)
                                                color: win.mutedText
                                            }
                                            Label {
                                                visible: githubRow.modelData.isArchived
                                                text: qsTr("Archived")
                                                font.pixelSize: Math.max(9, theme.textSize - 1)
                                                color: win.mutedText
                                            }
                                            Label {
                                                visible: githubRow.modelData.cloned
                                                         && backend.localRepoDirty(String(githubRow.modelData.fullName))
                                                text: qsTr("Local changes")
                                                font.pixelSize: Math.max(9, theme.textSize - 1)
                                                color: win.warningColor
                                            }
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            visible: String(githubRow.modelData.description) !== ""
                                            text: String(githubRow.modelData.description)
                                            elide: Text.ElideRight
                                            font.pixelSize: theme.textSize
                                            color: win.mutedText
                                        }
                                        Label {
                                            text: {
                                                var parts = []
                                                if (String(githubRow.modelData.language) !== "")
                                                    parts.push(String(githubRow.modelData.language))
                                                if (String(githubRow.modelData.updatedAt) !== "")
                                                    parts.push(qsTr("Updated %1").arg(githubRow.modelData.updatedAt))
                                                if (githubRow.modelData.cloned)
                                                    parts.push(qsTr("Cloned"))
                                                return parts.join(" · ")
                                            }
                                            font.pixelSize: Math.max(9, theme.textSize - 1)
                                            color: win.subtleText
                                        }
                                    }
                                    CompactButton {
                                        text: qsTr("Open on GitHub")
                                        onClicked: Qt.openUrlExternally(String(githubRow.modelData.htmlUrl))
                                    }
                                    PrimaryButton {
                                        objectName: "githubRepoButton"
                                        text: githubRow.modelData.cloned ? qsTr("Open") : qsTr("Clone")
                                        enabled: !backend.cloning && !backend.githubLoading
                                        onClicked: win.openGithubProject(githubRow.modelData)
                                    }
                                }
                            }
                        }
                        Label {
                            objectName: "githubStatusLabel"
                            anchors.centerIn: parent
                            width: parent.width - 32
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            visible: backend.githubLoading || win.githubRows.length === 0
                            text: backend.githubLoading
                                  ? qsTr("Loading repositories…")
                                  : (backend.githubError !== ""
                                     ? backend.githubError
                                     : (backend.githubUser === ""
                                        ? qsTr("Enter a GitHub user and press Connect.")
                                        : qsTr("No repositories found.")))
                            color: backend.githubError !== "" && !backend.githubLoading
                                   ? win.dangerColor : win.mutedText
                        }
                    }
                    RowLayout {
                        visible: backend.cloning || backend.cloningStage !== ""
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 8
                            radius: 4
                            color: win.softBorder

                            Rectangle {
                                width: parent.width * Math.max(0, Math.min(1, backend.cloningProgress))
                                height: parent.height
                                radius: 4
                                color: theme.accent
                            }
                        }
                        Label {
                            objectName: "githubCloneStageLabel"
                            text: backend.cloningStage !== ""
                                  ? backend.cloningStage
                                  : qsTr("Cloning %1…").arg(backend.cloningRepo)
                            color: theme.accent
                            elide: Text.ElideRight
                            font.pixelSize: theme.textSize
                        }
                        CompactButton {
                            objectName: "cancelCloneButton"
                            visible: backend.cloning
                            dense: true
                            dangerText: true
                            text: qsTr("Cancel")
                            onClicked: backend.cancelClone()
                        }
                        CompactButton {
                            objectName: "retryCloneButton"
                            visible: !backend.cloning && backend.githubError !== ""
                            dense: true
                            text: qsTr("Retry")
                            onClicked: backend.retryClone()
                        }
                    }
                    Label {
                        visible: backend.githubError !== "" && win.githubRows.length > 0
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: backend.githubError
                        color: win.dangerColor
                        font.pixelSize: theme.textSize
                    }
                }

                // Activity: notifications, issues, pull requests and Actions.
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Label {
                            text: qsTr("GitHub activity")
                            font.bold: true
                            color: theme.foreground
                        }
                        Item { Layout.fillWidth: true }
                        CompactButton {
                            objectName: "githubActivityRefreshButton"
                            dense: true
                            text: qsTr("Refresh")
                            onClicked: backend.fetchGithubActivity()
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        visible: backend.githubActivity.loading === true
                        text: qsTr("Loading activity…")
                        color: win.mutedText
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        visible: backend.githubActivity.loading !== true
                                 && String(backend.githubActivity.error || "") !== ""
                        text: String(backend.githubActivity.error || "")
                        color: win.dangerColor
                    }
                    ScrollView {
                        id: activityScroll
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true

                        ColumnLayout {
                            width: activityScroll.availableWidth
                            spacing: 8

                            Label {
                                text: qsTr("Notifications")
                                font.bold: true
                                color: win.mutedText
                            }
                            Repeater {
                                model: backend.githubActivity.notifications || []
                                delegate: Rectangle {
                                    id: notificationRow
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: Math.max(28, theme.textSize + 16)
                                    color: "transparent"

                                    RowLayout {
                                        anchors.fill: parent
                                        spacing: 6

                                        Label {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: String(notificationRow.modelData.type)
                                                  + " · " + String(notificationRow.modelData.title)
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        Label {
                                            text: String(notificationRow.modelData.repo)
                                            font.pixelSize: Math.max(9, theme.textSize - 1)
                                            color: win.subtleText
                                        }
                                        CompactButton {
                                            dense: true
                                            text: qsTr("Open")
                                            onClicked: Qt.openUrlExternally(
                                                           String(notificationRow.modelData.url))
                                        }
                                    }
                                }
                            }
                            Label {
                                visible: (backend.githubActivity.notifications || []).length === 0
                                text: qsTr("No notifications")
                                color: win.subtleText
                                font.pixelSize: theme.textSize
                            }
                            HDivider {}
                            Label {
                                text: qsTr("Open issues")
                                font.bold: true
                                color: win.mutedText
                            }
                            Repeater {
                                model: backend.githubActivity.issues || []
                                delegate: Rectangle {
                                    id: issueRow
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: Math.max(28, theme.textSize + 16)
                                    color: "transparent"

                                    RowLayout {
                                        anchors.fill: parent
                                        spacing: 6

                                        Label {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: "#" + String(issueRow.modelData.number)
                                                  + " " + String(issueRow.modelData.title)
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        Label {
                                            text: String(issueRow.modelData.repo)
                                            font.pixelSize: Math.max(9, theme.textSize - 1)
                                            color: win.subtleText
                                        }
                                        CompactButton {
                                            dense: true
                                            text: qsTr("Open")
                                            onClicked: Qt.openUrlExternally(String(issueRow.modelData.url))
                                        }
                                    }
                                }
                            }
                            Label {
                                visible: (backend.githubActivity.issues || []).length === 0
                                text: qsTr("No open issues")
                                color: win.subtleText
                                font.pixelSize: theme.textSize
                            }
                            HDivider {}
                            Label {
                                text: qsTr("Open pull requests")
                                font.bold: true
                                color: win.mutedText
                            }
                            Repeater {
                                model: backend.githubActivity.pulls || []
                                delegate: Rectangle {
                                    id: pullRow
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: Math.max(28, theme.textSize + 16)
                                    color: "transparent"

                                    RowLayout {
                                        anchors.fill: parent
                                        spacing: 6

                                        Label {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: "#" + String(pullRow.modelData.number)
                                                  + " " + String(pullRow.modelData.title)
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        Label {
                                            text: String(pullRow.modelData.repo)
                                            font.pixelSize: Math.max(9, theme.textSize - 1)
                                            color: win.subtleText
                                        }
                                        CompactButton {
                                            dense: true
                                            text: qsTr("Open")
                                            onClicked: Qt.openUrlExternally(String(pullRow.modelData.url))
                                        }
                                    }
                                }
                            }
                            Label {
                                visible: (backend.githubActivity.pulls || []).length === 0
                                text: qsTr("No open pull requests")
                                color: win.subtleText
                                font.pixelSize: theme.textSize
                            }
                            HDivider {}
                            Label {
                                text: qsTr("Actions")
                                font.bold: true
                                color: win.mutedText
                            }
                            Repeater {
                                model: backend.githubActivity.actions || []
                                delegate: Rectangle {
                                    id: actionRow
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: Math.max(28, theme.textSize + 16)
                                    color: "transparent"

                                    RowLayout {
                                        anchors.fill: parent
                                        spacing: 6

                                        Label {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: String(actionRow.modelData.name)
                                                  + " · " + String(actionRow.modelData.title)
                                            font.pixelSize: theme.textSize
                                            color: theme.foreground
                                        }
                                        Label {
                                            text: String(actionRow.modelData.status)
                                                  + (String(actionRow.modelData.conclusion || "") !== ""
                                                     ? " · " + String(actionRow.modelData.conclusion) : "")
                                            font.pixelSize: Math.max(9, theme.textSize - 1)
                                            color: String(actionRow.modelData.conclusion) === "success"
                                                   ? win.successColor
                                                   : (String(actionRow.modelData.conclusion) === "failure"
                                                      ? win.dangerColor : win.subtleText)
                                        }
                                        CompactButton {
                                            dense: true
                                            text: qsTr("Open")
                                            onClicked: Qt.openUrlExternally(String(actionRow.modelData.url))
                                        }
                                    }
                                }
                            }
                            Label {
                                visible: (backend.githubActivity.actions || []).length === 0
                                text: qsTr("No workflow runs")
                                color: win.subtleText
                                font.pixelSize: theme.textSize
                            }
                        }
                    }
                }

                // Publish the local repository to GitHub.
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    Label {
                        text: qsTr("Publish the open repository to GitHub")
                        font.bold: true
                        color: theme.foreground
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: backend.repoValid
                              ? qsTr("Taller will create %1 on your account, add origin and push the current branch.").arg(backend.repoName)
                              : qsTr("Open a git repository to publish it.")
                        color: win.mutedText
                    }
                    AppField {
                        id: publishDescriptionField
                        objectName: "publishDescriptionField"
                        Layout.fillWidth: true
                        placeholderText: qsTr("Description (optional)")
                        selectByMouse: true
                        text: win.publishDescription
                        onTextChanged: win.publishDescription = text
                    }
                    AppCheckBox {
                        id: publishPrivateBox
                        objectName: "publishPrivateBox"
                        text: qsTr("Private repository")
                        checked: win.publishPrivate
                        onToggled: win.publishPrivate = checked
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        PrimaryButton {
                            objectName: "publishButton"
                            text: backend.publishing ? qsTr("Publishing…") : qsTr("Publish to GitHub")
                            enabled: backend.repoValid && !backend.publishing
                                     && backend.githubTokenSaved
                            onClicked: backend.publishRepository(win.publishDescription,
                                                                 win.publishPrivate)
                        }
                        Label {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: qsTr("A saved token is required to publish.")
                            visible: !backend.githubTokenSaved
                            color: win.mutedText
                            font.pixelSize: Math.max(9, theme.textSize - 1)
                        }
                    }
                    Label {
                        objectName: "publishStatusLabel"
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        visible: backend.publishStatus !== ""
                        text: backend.publishStatus
                        color: theme.accent
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        visible: backend.githubError !== "" && win.githubTab === 2
                        text: backend.githubError
                        color: win.dangerColor
                    }
                    Item { Layout.fillHeight: true }
                }

                // Cross-repository search on GitHub.
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        AppField {
                            id: githubSearchField
                            objectName: "githubSearchField"
                            Layout.fillWidth: true
                            placeholderText: qsTr("Search repositories on GitHub")
                            selectByMouse: true
                            onTextChanged: win.githubSearchQuery = text
                            onAccepted: win.runGithubSearch()
                        }
                        SecondaryButton {
                            objectName: "githubSearchButton"
                            dense: true
                            text: qsTr("Search")
                            enabled: githubSearchField.text.trim() !== ""
                                     && backend.githubActivity.searchLoading !== true
                            onClicked: win.runGithubSearch()
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        visible: backend.githubActivity.searchLoading === true
                        text: qsTr("Searching…")
                        color: win.mutedText
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        visible: String(backend.githubActivity.searchError || "") !== ""
                        text: String(backend.githubActivity.searchError || "")
                        color: win.dangerColor
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        color: win.panelBackground
                        border.width: 1
                        border.color: win.borderColor
                        radius: Math.min(6, theme.radius)
                        clip: true

                        ListView {
                            id: githubSearchList
                            objectName: "githubSearchList"
                            anchors.fill: parent
                            anchors.margins: 4
                            clip: true
                            spacing: 4
                            model: backend.githubActivity.searchResults || []
                            ScrollBar.vertical: ScrollBar {}

                            delegate: Rectangle {
                                id: searchRepoRow
                                required property var modelData
                                width: ListView.view.width
                                height: Math.max(54, searchRepoColumn.implicitHeight + 14)
                                radius: Math.min(6, theme.radius)
                                color: "transparent"

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 6
                                    spacing: 8

                                    CompactButton {
                                        dense: true
                                        text: searchRepoRow.modelData.favorite ? "★" : "☆"
                                        accentText: searchRepoRow.modelData.favorite
                                        onClicked: backend.toggleFavorite(
                                                       String(searchRepoRow.modelData.fullName))
                                    }
                                    ColumnLayout {
                                        id: searchRepoColumn
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Label {
                                            Layout.fillWidth: true
                                            text: String(searchRepoRow.modelData.fullName)
                                            elide: Text.ElideRight
                                            font.bold: true
                                            color: theme.foreground
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            visible: String(searchRepoRow.modelData.description) !== ""
                                            text: String(searchRepoRow.modelData.description)
                                            elide: Text.ElideRight
                                            font.pixelSize: Math.max(9, theme.textSize - 1)
                                            color: win.mutedText
                                        }
                                    }
                                    Label {
                                        text: String(searchRepoRow.modelData.language || "")
                                        font.pixelSize: Math.max(9, theme.textSize - 1)
                                        color: win.subtleText
                                    }
                                    CompactButton {
                                        dense: true
                                        text: qsTr("Open on GitHub")
                                        onClicked: Qt.openUrlExternally(
                                                       String(searchRepoRow.modelData.htmlUrl))
                                    }
                                    PrimaryButton {
                                        text: searchRepoRow.modelData.cloned ? qsTr("Open")
                                                                             : qsTr("Clone")
                                        enabled: !backend.cloning && !backend.githubLoading
                                        onClicked: win.openGithubProject(searchRepoRow.modelData)
                                    }
                                }
                            }
                        }
                        Label {
                            anchors.centerIn: parent
                            width: parent.width - 32
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            visible: backend.githubActivity.searchLoading !== true
                                     && String(backend.githubActivity.searchError || "") === ""
                                     && (backend.githubActivity.searchResults || []).length === 0
                            text: qsTr("Search GitHub for public repositories.")
                            color: win.mutedText
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Label {
                    objectName: "githubCloningLabel"
                    visible: backend.cloning
                    text: qsTr("Cloning %1…").arg(backend.cloningRepo)
                    color: theme.accent
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                Item { Layout.fillWidth: true }
                SecondaryButton {
                    text: qsTr("Close")
                    onClicked: githubDialog.close()
                }
            }
        }
    }

    AppDialog {
        id: altDiscardDialog
        objectName: "altDiscardDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 480
        title: qsTr("Unsaved changes")
        closePolicy: Popup.CloseOnEscape
        onClosed: win.altPendingFile = ""

        contentItem: ColumnLayout {
            spacing: 16
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("You have unsaved changes in %1.").arg(
                          win.altBackend !== null ? win.altBackend.currentFile : "")
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                SecondaryButton {
                    text: qsTr("Cancel")
                    onClicked: altDiscardDialog.close()
                }
                SecondaryButton {
                    objectName: "altDiscardConfirmButton"
                    danger: true
                    text: qsTr("Discard")
                    onClicked: {
                        var target = win.altPendingFile
                        win.altPendingFile = ""
                        altDiscardDialog.close()
                        win.resetAltEditorToDisk()
                        if (win.altBackend !== null && target !== "") {
                            win.altBackend.openFile(target)
                            win.syncAltText()
                        }
                    }
                }
                PrimaryButton {
                    objectName: "altDiscardSaveButton"
                    text: qsTr("Save and open")
                    onClicked: {
                        var target = win.altPendingFile
                        win.altPendingFile = ""
                        altDiscardDialog.close()
                        win.saveAltCurrent()
                        if (win.altBackend !== null && target !== "") {
                            win.altBackend.openFile(target)
                            win.syncAltText()
                        }
                    }
                }
            }
        }
    }

    AppDialog {
        id: draftDialog
        objectName: "draftDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 500
        title: qsTr("Recover unsaved draft")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 16
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Taller found unsaved changes in %1 from a previous session.").arg(win.draftPath)
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                SecondaryButton {
                    objectName: "discardDraftButton"
                    text: qsTr("Discard draft")
                    onClicked: win.discardRecoveredDraft()
                }
                PrimaryButton {
                    objectName: "restoreDraftButton"
                    text: qsTr("Restore draft")
                    onClicked: win.restoreDraft()
                }
            }
        }
    }

    AppDialog {
        id: quickOpenPalette
        objectName: "quickOpenPalette"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 560
        implicitHeight: 420
        padding: 14
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 8
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            AppField {
                id: quickOpenField
                objectName: "quickOpenField"
                Layout.fillWidth: true
                placeholderText: qsTr("Type a file name…")
                selectByMouse: true
                font.pixelSize: theme.textSize + 1
                onTextChanged: {
                    win.quickOpenIndex = 0
                    win.updateQuickOpen()
                }
                onAccepted: win.openQuickOpenSelection()
                Keys.onDownPressed: function (event) {
                    win.moveQuickOpen(1)
                    event.accepted = true
                }
                Keys.onUpPressed: function (event) {
                    win.moveQuickOpen(-1)
                    event.accepted = true
                }
                Keys.onEscapePressed: function (event) {
                    quickOpenPalette.close()
                    event.accepted = true
                }
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: win.panelBackground
                border.width: 1
                border.color: win.borderColor
                radius: Math.min(6, theme.radius)
                clip: true

                ListView {
                    id: quickOpenList
                    objectName: "quickOpenList"
                    anchors.fill: parent
                    anchors.margins: 4
                    clip: true
                    spacing: 1
                    model: win.quickOpenRows
                    currentIndex: win.quickOpenIndex
                    highlightFollowsCurrentItem: true
                    ScrollBar.vertical: ScrollBar {}
                    delegate: Rectangle {
                        id: quickRow
                        required property string modelData
                        required property int index
                        readonly property bool selected: quickRow.index === win.quickOpenIndex
                        width: ListView.view.width
                        height: Math.max(32, theme.textSize + 18)
                        radius: Math.min(6, theme.radius)
                        color: quickRow.selected ? win.selectedRowFill
                               : (quickMouse.containsMouse ? win.hoverFill : "transparent")
                        Rectangle {
                            visible: quickRow.selected
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 2
                            width: 2
                            height: 16
                            radius: 1
                            color: theme.accent
                        }
                        Label {
                            anchors.fill: parent
                            anchors.leftMargin: win.rightToLeft ? 10 : 14
                            anchors.rightMargin: win.rightToLeft ? 14 : 10
                            verticalAlignment: Text.AlignVCenter
                            text: quickRow.modelData
                            elide: Text.ElideMiddle
                            font.family: "monospace"
                            font.pixelSize: theme.textSize
                            font.bold: quickRow.selected
                            color: quickRow.selected ? theme.accent : theme.foreground
                        }
                        MouseArea {
                            id: quickMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                win.quickOpenIndex = quickRow.index
                                win.openQuickOpenSelection()
                            }
                        }
                    }
                }
                Label {
                    anchors.centerIn: parent
                    width: parent.width - 24
                    visible: win.quickOpenRows.length === 0
                    text: qsTr("No matching files")
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: win.mutedText
                }
            }
        }
    }

    AppDialog {
        id: repoSearchDialog
        objectName: "repoSearchDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 720
        implicitHeight: 520
        padding: 14
        title: qsTr("Search in the repository")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 8
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                AppField {
                    id: repoSearchField
                    objectName: "repoSearchField"
                    Layout.fillWidth: true
                    placeholderText: qsTr("Search text in all files")
                    selectByMouse: true
                    font.pixelSize: theme.textSize + 1
                    onTextChanged: {
                        repoSearchTimer.stop()
                        if (text.length === 0) {
                            repoSearchTimer.stop()
                            backend.searchRepository("", false)
                        } else {
                            repoSearchTimer.restart()
                        }
                    }
                    onAccepted: {
                        repoSearchTimer.stop()
                        win.runRepoSearch()
                    }
                    Keys.onEscapePressed: function (event) {
                        repoSearchDialog.close()
                        event.accepted = true
                    }
                }
                AppCheckBox {
                    id: repoMatchCaseBox
                    objectName: "repoMatchCaseBox"
                    text: qsTr("Match case")
                    onToggled: if (repoSearchField.text.length > 0) win.runRepoSearch()
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                AppField {
                    id: repoReplaceField
                    objectName: "repoReplaceField"
                    Layout.fillWidth: true
                    placeholderText: qsTr("Replace with")
                    selectByMouse: true
                }
                SecondaryButton {
                    objectName: "repoReplaceButton"
                    dense: true
                    text: qsTr("Replace all in repository")
                    enabled: repoSearchField.text.length > 0 && !backend.searchRunning
                    onClicked: win.replaceAllInRepository()
                }
            }
            Label {
                Layout.fillWidth: true
                visible: backend.searchRunning
                text: qsTr("Searching…")
                color: win.mutedText
            }
            Label {
                Layout.fillWidth: true
                visible: !backend.searchRunning && backend.searchError !== ""
                wrapMode: Text.Wrap
                text: backend.searchError
                color: win.dangerColor
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: win.panelBackground
                border.width: 1
                border.color: win.borderColor
                radius: Math.min(6, theme.radius)
                clip: true

                ListView {
                    id: repoSearchList
                    objectName: "repoSearchList"
                    anchors.fill: parent
                    anchors.margins: 4
                    clip: true
                    spacing: 1
                    visible: backend.searchResults.length > 0
                    model: backend.searchResults
                    ScrollBar.vertical: ScrollBar {}
                    delegate: Rectangle {
                        id: searchRow
                        required property var modelData
                        width: ListView.view.width
                        height: Math.max(42, theme.textSize * 2 + 18)
                        radius: Math.min(6, theme.radius)
                        color: searchMouse.containsMouse ? win.hoverFill : "transparent"
                        MouseArea {
                            id: searchMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: win.openSearchResult(searchRow.modelData.path, searchRow.modelData.line, repoSearchField.text)
                        }
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 1
                            Label {
                                Layout.fillWidth: true
                                text: searchRow.modelData.path + ":" + searchRow.modelData.line
                                elide: Text.ElideMiddle
                                font.family: "monospace"
                                font.pixelSize: Math.max(9, theme.textSize - 1)
                                color: theme.accent
                            }
                            Label {
                                Layout.fillWidth: true
                                text: searchRow.modelData.text
                                elide: Text.ElideRight
                                font.family: "monospace"
                                font.pixelSize: theme.textSize
                                color: theme.foreground
                            }
                        }
                    }
                }
                Label {
                    anchors.centerIn: parent
                    width: parent.width - 32
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    visible: !backend.searchRunning && backend.searchError === ""
                             && repoSearchField.text.length > 0 && backend.searchResults.length === 0
                    text: qsTr("No matches")
                    color: win.mutedText
                }
                Label {
                    anchors.centerIn: parent
                    width: parent.width - 48
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    visible: !backend.searchRunning && backend.searchError === ""
                             && repoSearchField.text.length === 0
                    text: qsTr("Type something to search every file in the repository.")
                    color: win.mutedText
                    font.pixelSize: theme.textSize
                }
            }
        }
    }

    AppDialog {
        id: conflictDialog
        objectName: "conflictDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: Math.min(860, win.width - 28)
        implicitHeight: Math.min(600, win.height - 28)
        title: qsTr("Resolve conflict: %1").arg(win.conflictTarget)
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 10
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Choose which side to keep. You can continue the merge from the Changes tab once every conflict is resolved.")
                color: win.mutedText
            }
            RowLayout {
                visible: backend.conflictSides.path === win.conflictTarget
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 8

                Repeater {
                    model: [
                        { title: qsTr("Mine"), key: "ours" },
                        { title: qsTr("Base"), key: "base" },
                        { title: qsTr("Theirs"), key: "theirs" }
                    ]
                    delegate: ColumnLayout {
                        id: conflictSidePane
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 4

                        Label {
                            text: conflictSidePane.modelData.title
                            font.bold: true
                            font.pixelSize: theme.textSize
                            color: win.mutedText
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            color: win.panelBackground
                            border.width: 1
                            border.color: win.borderColor
                            radius: Math.min(6, theme.radius)
                            clip: true

                            ScrollView {
                                anchors.fill: parent
                                clip: true

                                TextArea {
                                    objectName: "conflictSide_" + conflictSidePane.modelData.key
                                    readOnly: true
                                    wrapMode: TextEdit.NoWrap
                                    selectByMouse: true
                                    text: String(backend.conflictSides[conflictSidePane.modelData.key] || "")
                                    font.family: "monospace"
                                    font.pixelSize: Math.max(9, theme.textSize - 1)
                                    color: theme.foreground
                                    selectionColor: theme.accent
                                    selectedTextColor: theme.accentForeground
                                    leftPadding: 8
                                    rightPadding: 8
                                    topPadding: 6
                                    bottomPadding: 6
                                    background: Rectangle { color: "transparent" }
                                }
                            }
                        }
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                text: qsTr("File with conflict markers")
                font.pixelSize: Math.max(9, theme.textSize - 1)
                color: win.subtleText
            }
            ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: 140
                clip: true

                TextArea {
                    id: conflictContentArea
                    objectName: "conflictContentArea"
                    readOnly: true
                    wrapMode: TextEdit.NoWrap
                    selectByMouse: true
                    font.family: "monospace"
                    font.pixelSize: theme.textSize
                    color: theme.foreground
                    selectionColor: theme.accent
                    selectedTextColor: theme.accentForeground
                    leftPadding: 12
                    rightPadding: 12
                    topPadding: 10
                    bottomPadding: 10
                    background: Rectangle {
                        color: win.panelBackground
                        border.width: 1
                        border.color: win.borderColor
                        radius: Math.min(6, theme.radius)
                    }
                    text: win.conflictTarget !== "" ? backend.conflictContent(win.conflictTarget) : ""
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                SecondaryButton {
                    objectName: "conflictOursButton"
                    text: qsTr("Use mine")
                    onClicked: win.resolveOpenConflict("ours")
                }
                SecondaryButton {
                    objectName: "conflictTheirsButton"
                    text: qsTr("Use theirs")
                    onClicked: win.resolveOpenConflict("theirs")
                }
                SecondaryButton {
                    objectName: "conflictBothButton"
                    text: qsTr("Keep both")
                    onClicked: win.resolveOpenConflict("both")
                }
                Item { Layout.fillWidth: true }
                SecondaryButton {
                    text: qsTr("Cancel")
                    onClicked: conflictDialog.close()
                }
            }
        }
    }

    AppDialog {
        id: confirmUndoDialog
        objectName: "confirmUndoDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 500
        title: qsTr("Undo last commit")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 16
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Undo the last commit? Its changes stay in the working tree.")
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                SecondaryButton {
                    text: qsTr("Cancel")
                    onClicked: confirmUndoDialog.close()
                }
                PrimaryButton {
                    objectName: "confirmUndoCommitButton"
                    text: qsTr("Undo commit")
                    onClicked: {
                        confirmUndoDialog.close()
                        backend.undoLastCommit()
                    }
                }
            }
        }
    }

    AppDialog {
        id: amendDialog
        objectName: "amendDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 500
        title: qsTr("Amend last commit")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 14
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("New message for the last commit:")
                color: win.mutedText
            }
            AppField {
                id: amendField
                objectName: "amendField"
                Layout.fillWidth: true
                placeholderText: qsTr("Commit message")
                selectByMouse: true
                onAccepted: if (amendField.text.trim() !== "" && !backend.busy) {
                    backend.amendCommit(amendField.text)
                    amendDialog.close()
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                SecondaryButton {
                    text: qsTr("Cancel")
                    onClicked: amendDialog.close()
                }
                PrimaryButton {
                    objectName: "confirmAmendButton"
                    text: qsTr("Amend commit")
                    enabled: amendField.text.trim() !== "" && !backend.busy
                    onClicked: {
                        backend.amendCommit(amendField.text)
                        amendDialog.close()
                    }
                }
            }
        }
    }

    // Command palette: every action in one searchable list (Ctrl+Shift+P).
    AppDialog {
        id: commandPalette
        objectName: "commandPalette"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: Math.min(580, win.width - 32)
        implicitHeight: Math.min(460, win.height - 60)
        padding: 14
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 8
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            AppField {
                id: paletteField
                objectName: "paletteField"
                Layout.fillWidth: true
                placeholderText: qsTr("Type a command…")
                selectByMouse: true
                font.pixelSize: theme.textSize + 1
                onTextChanged: {
                    win.paletteIndex = 0
                    win.updatePalette()
                }
                onAccepted: win.runPaletteSelection()
                Keys.onDownPressed: function (event) {
                    win.movePalette(1)
                    event.accepted = true
                }
                Keys.onUpPressed: function (event) {
                    win.movePalette(-1)
                    event.accepted = true
                }
                Keys.onEscapePressed: function (event) {
                    commandPalette.close()
                    event.accepted = true
                }
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: win.panelBackground
                border.width: 1
                border.color: win.borderColor
                radius: Math.min(6, theme.radius)
                clip: true

                ListView {
                    id: paletteList
                    objectName: "paletteList"
                    anchors.fill: parent
                    anchors.margins: 4
                    clip: true
                    spacing: 1
                    model: win.paletteRows
                    currentIndex: win.paletteIndex
                    highlightFollowsCurrentItem: true
                    ScrollBar.vertical: ScrollBar {}
                    delegate: Rectangle {
                        id: paletteRow
                        required property var modelData
                        required property int index
                        readonly property bool selected: paletteRow.index === win.paletteIndex
                        width: ListView.view.width
                        height: Math.max(32, theme.textSize + 18)
                        radius: Math.min(6, theme.radius)
                        color: paletteRow.selected ? win.selectedRowFill
                               : (paletteMouse.containsMouse ? win.hoverFill : "transparent")

                        MouseArea {
                            id: paletteMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                win.paletteIndex = paletteRow.index
                                win.runPaletteSelection()
                            }
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 8

                            Label {
                                Layout.fillWidth: true
                                text: String(paletteRow.modelData.label)
                                elide: Text.ElideRight
                                font.pixelSize: theme.textSize
                                font.bold: paletteRow.selected
                                color: paletteRow.selected ? theme.accent : theme.foreground
                            }
                            Label {
                                visible: String(paletteRow.modelData.hint || "") !== ""
                                text: String(paletteRow.modelData.hint || "")
                                font.pixelSize: Math.max(9, theme.textSize - 1)
                                color: win.subtleText
                            }
                        }
                    }
                }
                Label {
                    anchors.centerIn: parent
                    width: parent.width - 24
                    visible: win.paletteRows.length === 0
                    text: qsTr("No matching commands")
                    horizontalAlignment: Text.AlignHCenter
                    color: win.mutedText
                }
            }
        }
    }

    // Go to a specific line in the active editor (Ctrl+G).
    AppDialog {
        id: goToLineDialog
        objectName: "goToLineDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: Math.min(360, win.width - 32)
        title: qsTr("Go to line")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 12
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            AppField {
                id: goToLineField
                objectName: "goToLineField"
                Layout.fillWidth: true
                placeholderText: qsTr("Line number")
                selectByMouse: true
                validator: IntValidator { bottom: 1; top: 1000000 }
                onAccepted: win.confirmGoToLine()
                onTextChanged: win.goToLineError = ""
                Keys.onEscapePressed: goToLineDialog.close()
            }
            Label {
                Layout.fillWidth: true
                visible: win.goToLineError !== ""
                wrapMode: Text.Wrap
                text: win.goToLineError
                color: win.dangerColor
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                SecondaryButton {
                    text: qsTr("Cancel")
                    onClicked: goToLineDialog.close()
                }
                PrimaryButton {
                    objectName: "goToLineButton"
                    text: qsTr("Go")
                    onClicked: win.confirmGoToLine()
                }
            }
        }
    }

    // New project wizard with the starter templates.
    AppDialog {
        id: projectWizard
        objectName: "projectWizard"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: Math.min(560, win.width - 32)
        title: qsTr("New project")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 12
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                text: qsTr("Project name")
                font.bold: true
                color: theme.foreground
            }
            AppField {
                id: projectNameField
                objectName: "projectNameField"
                Layout.fillWidth: true
                placeholderText: qsTr("my-project")
                selectByMouse: true
                text: win.projectName
                onTextChanged: {
                    win.projectName = text
                    win.projectError = ""
                }
                onAccepted: win.confirmProjectWizard()
            }
            Label {
                text: qsTr("Parent folder")
                font.bold: true
                color: theme.foreground
            }
            AppField {
                id: projectParentField
                objectName: "projectParentField"
                Layout.fillWidth: true
                placeholderText: qsTr("~/Projects")
                selectByMouse: true
                text: win.projectParent
                onTextChanged: win.projectParent = text
                onAccepted: win.confirmProjectWizard()
            }
            Label {
                text: qsTr("Template")
                font.bold: true
                color: theme.foreground
            }
            Flow {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: backend.projectTemplates()
                    delegate: CompactButton {
                        id: templateButton
                        objectName: "projectTemplateButton"
                        required property string modelData
                        dense: true
                        outline: true
                        text: win.templateLabel(templateButton.modelData)
                        accentText: win.projectTemplate === templateButton.modelData
                        onClicked: win.projectTemplate = templateButton.modelData
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                visible: win.projectError !== ""
                wrapMode: Text.Wrap
                text: win.projectError
                color: win.dangerColor
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                SecondaryButton {
                    text: qsTr("Cancel")
                    onClicked: projectWizard.close()
                }
                PrimaryButton {
                    objectName: "projectCreateButton"
                    text: qsTr("Create project")
                    enabled: win.projectName.trim() !== ""
                    onClicked: win.confirmProjectWizard()
                }
            }
        }
    }

    // Stashes, remotes and tags in one compact dialog.
    AppDialog {
        id: gitExtrasDialog
        objectName: "gitExtrasDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: Math.min(700, win.width - 32)
        implicitHeight: Math.min(620, win.height - 40)
        title: qsTr("Stashes, remotes and tags")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 10
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            ScrollView {
                id: gitExtrasScroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                ColumnLayout {
                    width: gitExtrasScroll.availableWidth
                    spacing: 14

                    Label {
                        text: qsTr("Stashes")
                        font.bold: true
                        font.pixelSize: theme.textSize + 1
                        color: theme.foreground
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        AppField {
                            id: stashMessageField
                            objectName: "stashMessageField"
                            Layout.fillWidth: true
                            placeholderText: qsTr("Stash message (optional)")
                            selectByMouse: true
                            text: win.stashMessage
                            onTextChanged: win.stashMessage = text
                        }
                        SecondaryButton {
                            objectName: "stashSaveButton"
                            dense: true
                            text: qsTr("Stash changes")
                            enabled: !backend.busy && backend.changes.length > 0
                            onClicked: {
                                backend.stashSave(stashMessageField.text)
                                stashMessageField.text = ""
                            }
                        }
                    }
                    Repeater {
                        model: backend.stashes
                        delegate: RowLayout {
                            id: stashRow
                            required property string modelData
                            required property int index
                            Layout.fillWidth: true
                            spacing: 6

                            Label {
                                Layout.fillWidth: true
                                text: stashRow.modelData
                                elide: Text.ElideRight
                                font.pixelSize: theme.textSize
                                color: theme.foreground
                            }
                            CompactButton {
                                objectName: "stashPopButton"
                                dense: true
                                text: qsTr("Restore")
                                enabled: !backend.busy
                                onClicked: backend.stashPop(stashRow.index)
                            }
                            CompactButton {
                                objectName: "stashDropButton"
                                dense: true
                                dangerText: true
                                text: qsTr("Drop")
                                enabled: !backend.busy
                                onClicked: backend.stashDrop(stashRow.index)
                            }
                        }
                    }
                    Label {
                        visible: backend.stashes.length === 0
                        text: qsTr("No stashes")
                        color: win.mutedText
                        font.pixelSize: theme.textSize
                    }
                    HDivider {}

                    Label {
                        text: qsTr("Remotes")
                        font.bold: true
                        font.pixelSize: theme.textSize + 1
                        color: theme.foreground
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        AppField {
                            id: remoteNameField
                            objectName: "remoteNameField"
                            Layout.preferredWidth: 130
                            placeholderText: qsTr("Name (origin)")
                            selectByMouse: true
                            text: win.newRemoteName
                            onTextChanged: win.newRemoteName = text
                        }
                        AppField {
                            id: remoteUrlField
                            objectName: "remoteUrlField"
                            Layout.fillWidth: true
                            placeholderText: qsTr("URL or path")
                            selectByMouse: true
                            text: win.newRemoteUrl
                            onTextChanged: win.newRemoteUrl = text
                        }
                        SecondaryButton {
                            objectName: "remoteAddButton"
                            dense: true
                            text: qsTr("Add")
                            enabled: remoteNameField.text.trim() !== ""
                                     && remoteUrlField.text.trim() !== ""
                            onClicked: {
                                backend.addRemote(remoteNameField.text, remoteUrlField.text)
                                remoteNameField.text = ""
                                remoteUrlField.text = ""
                            }
                        }
                    }
                    Repeater {
                        model: backend.remotes
                        delegate: RowLayout {
                            id: remoteRow
                            required property string modelData
                            Layout.fillWidth: true
                            spacing: 6

                            Label {
                                Layout.fillWidth: true
                                text: remoteRow.modelData
                                elide: Text.ElideMiddle
                                font.family: "monospace"
                                font.pixelSize: theme.textSize
                                color: theme.foreground
                            }
                            CompactButton {
                                objectName: "remoteRemoveButton"
                                dense: true
                                dangerText: true
                                text: qsTr("Remove")
                                enabled: !backend.busy
                                onClicked: backend.removeRemote(remoteRow.modelData)
                            }
                        }
                    }
                    Label {
                        visible: backend.remotes.length === 0
                        text: qsTr("No remotes")
                        color: win.mutedText
                        font.pixelSize: theme.textSize
                    }
                    HDivider {}

                    Label {
                        text: qsTr("Tags")
                        font.bold: true
                        font.pixelSize: theme.textSize + 1
                        color: theme.foreground
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        AppField {
                            id: tagNameField
                            objectName: "tagNameField"
                            Layout.fillWidth: true
                            placeholderText: qsTr("Tag name (v1.0.0)")
                            selectByMouse: true
                            text: win.newTagName
                            onTextChanged: win.newTagName = text
                            onAccepted: if (text.trim() !== "") backend.createTag(text)
                        }
                        SecondaryButton {
                            objectName: "tagCreateButton"
                            dense: true
                            text: qsTr("Create tag")
                            enabled: tagNameField.text.trim() !== ""
                            onClicked: {
                                backend.createTag(tagNameField.text)
                                tagNameField.text = ""
                            }
                        }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: backend.tags
                            delegate: RowLayout {
                                id: tagRow
                                required property string modelData
                                spacing: 2

                                Label {
                                    text: tagRow.modelData
                                    font.family: "monospace"
                                    font.pixelSize: theme.textSize
                                    color: theme.foreground
                                }
                                CompactButton {
                                    objectName: "tagDeleteButton"
                                    dense: true
                                    dangerText: true
                                    text: qsTr("Delete")
                                    enabled: !backend.busy
                                    onClicked: backend.deleteTag(tagRow.modelData)
                                }
                            }
                        }
                    }
                    Label {
                        visible: backend.tags.length === 0
                        text: qsTr("No tags")
                        color: win.mutedText
                        font.pixelSize: theme.textSize
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Item { Layout.fillWidth: true }
                SecondaryButton {
                    text: qsTr("Close")
                    onClicked: gitExtrasDialog.close()
                }
            }
        }
    }

    // Per-file commit history and diffs.
    AppDialog {
        id: fileHistoryDialog
        objectName: "fileHistoryDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: Math.min(640, win.width - 32)
        implicitHeight: Math.min(500, win.height - 60)
        title: qsTr("File history: %1").arg(win.fileHistoryTarget)
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 10
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: win.panelBackground
                border.width: 1
                border.color: win.borderColor
                radius: Math.min(6, theme.radius)
                clip: true

                ListView {
                    id: fileHistoryList
                    objectName: "fileHistoryList"
                    anchors.fill: parent
                    anchors.margins: 4
                    clip: true
                    spacing: 2
                    model: backend.fileHistory
                    ScrollBar.vertical: ScrollBar {}
                    delegate: Rectangle {
                        id: fileHistoryRow
                        required property var modelData
                        width: ListView.view.width
                        height: Math.max(44, theme.textSize * 2 + 16)
                        radius: Math.min(6, theme.radius)
                        color: historyMouse.containsMouse ? win.hoverFill : "transparent"

                        MouseArea {
                            id: historyMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: win.showCommitFromHistory(String(fileHistoryRow.modelData.hash))
                        }
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 1

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Label {
                                    text: String(fileHistoryRow.modelData.hash)
                                    font.family: "monospace"
                                    font.pixelSize: theme.textSize
                                    color: theme.accent
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: String(fileHistoryRow.modelData.subject)
                                    elide: Text.ElideRight
                                    font.pixelSize: theme.textSize
                                    color: theme.foreground
                                }
                                Label {
                                    text: String(fileHistoryRow.modelData.date)
                                    font.pixelSize: Math.max(9, theme.textSize - 1)
                                    color: win.mutedText
                                }
                            }
                            Label {
                                text: String(fileHistoryRow.modelData.author)
                                font.pixelSize: Math.max(9, theme.textSize - 1)
                                color: win.subtleText
                            }
                        }
                    }
                }
                Label {
                    anchors.centerIn: parent
                    width: parent.width - 32
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    visible: backend.fileHistory.length === 0
                    text: qsTr("No commits touch this file yet.")
                    color: win.mutedText
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Item { Layout.fillWidth: true }
                SecondaryButton {
                    text: qsTr("Close")
                    onClicked: fileHistoryDialog.close()
                }
            }
        }
    }

    // Files dropped on the window open in Taller; outside the repository only
    // images and PDFs are accepted so real student work stays safe.
    DropArea {
        id: dropArea
        objectName: "dropArea"
        anchors.fill: parent
        onEntered: function (drag) {
            drag.accepted = true
        }
        onDropped: function (drop) {
            for (let i = 0; i < drop.urls.length; ++i)
                win.handleDroppedUrl(drop.urls[i])
            drop.accept(Qt.CopyAction)
        }
    }

    Popup {
        id: help
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape
        padding: 24
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, theme.light ? 0.24 : 0.46)
        }
        background: Rectangle {
            color: theme.background
            border.color: win.borderColor
            border.width: 1
            radius: Math.min(8, Math.max(4, theme.radius))
        }

        ColumnLayout {
            spacing: 8
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                text: qsTr("Shortcuts")
                font.bold: true
                font.pixelSize: theme.textSize + 4
                color: theme.foreground
            }
            HDivider { Layout.topMargin: 2; Layout.bottomMargin: 4 }
            Repeater {
                model: [
                    { keys: "Ctrl+S", action: qsTr("Save the current file") },
                    { keys: "Ctrl+Z", action: qsTr("Undo") },
                    { keys: "Ctrl+Shift+Z", action: qsTr("Redo") },
                    { keys: "Ctrl+F", action: qsTr("Find in the file") },
                    { keys: "Ctrl+P", action: qsTr("Quick open a file") },
                    { keys: "Ctrl+Shift+F", action: qsTr("Search in the repository") },
                    { keys: "Ctrl+\\", action: qsTr("Switch between single and split view") },
                    { keys: "Ctrl+Shift+V", action: qsTr("Preview Markdown or HTML") },
                    { keys: "Ctrl+N", action: qsTr("New file") },
                    { keys: "Ctrl+O", action: qsTr("Open opencode in the repository") },
                    { keys: "Ctrl+Shift+O", action: qsTr("Open opencode with the current file") },
                    { keys: "Ctrl+Shift+T", action: qsTr("Open a terminal in the repository") },
                    { keys: "F5", action: qsTr("Open the current file in the browser") },
                    { keys: "Ctrl+= / Ctrl+-", action: qsTr("Change the editor font size") },
                    { keys: "Ctrl+R", action: qsTr("Reload git status and file list") },
                    { keys: "Ctrl+,", action: qsTr("Settings") },
                    { keys: "Ctrl+Q", action: qsTr("Quit") },
                    { keys: "F1", action: qsTr("Show or hide the shortcuts") }
                ]
                delegate: RowLayout {
                    required property var modelData
                    spacing: 24

                    Label {
                        Layout.preferredWidth: 136
                        text: modelData.keys
                        color: theme.accent
                        font.family: "monospace"
                        font.bold: true
                        font.pixelSize: theme.textSize
                    }
                    Label {
                        text: modelData.action
                        color: theme.foreground
                        font.pixelSize: theme.textSize
                    }
                }
            }
        }
    }
}
