import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import Taller 1.0

ApplicationWindow {
    id: win
    width: 1180
    height: 780
    minimumWidth: 960
    minimumHeight: 600
    visible: true
    title: qsTr("%1 — Taller").arg(backend.repoName)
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

    // Bottom dock: 0 changes, 1 history, 2 output.
    property int dockTab: 0

    // Dialogs.
    property string settingsError: ""
    property string avisosError: ""

    // Pane sizes are restored once in Component.onCompleted and saved on close.
    property real sidebarPreferred: 280
    property real dockPreferred: 250

    readonly property int editorPixelSize: Math.max(8, theme.textSize + 2 + backend.editorFontDelta)
    readonly property bool hasAvisos: backend.files.indexOf("avisos/avisos.txt") >= 0
                              || backend.scripts.indexOf("scripts/generar-entregas.py") >= 0
    readonly property bool hasEntregasScript: backend.scripts.indexOf("scripts/generar-entregas.py") >= 0
    readonly property var highlightColors: ({
        "comment": theme.colors.muted || theme.foreground,
        "string": theme.colors.green || theme.foreground,
        "keyword": theme.colors.magenta || theme.accent,
        "number": theme.colors.orange || theme.colors.yellow || theme.foreground,
        "tag": theme.colors.red || theme.foreground,
        "attr": theme.colors.cyan || theme.colors.blue || theme.foreground,
        "heading": theme.colors.blue || theme.accent
    })

    // Small shared buttons: compact flat buttons for toolbars, and primary
    // buttons whose caption reads on the accent color.
    component CompactButton: Button {
        id: compact
        flat: true
        focusPolicy: Qt.NoFocus
        Material.roundedScale: theme.radius
        leftPadding: 10
        rightPadding: 10
        topPadding: 6
        bottomPadding: 6
    }

    component PrimaryButton: Button {
        id: primary
        highlighted: true
        focusPolicy: Qt.NoFocus
        Material.roundedScale: theme.radius
        leftPadding: 14
        rightPadding: 14
        contentItem: Label {
            text: primary.text
            font: primary.font
            color: theme.accentForeground
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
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

    function saveCurrent() {
        if (win.dirty && win.isEditable && backend.currentFile !== "")
            backend.saveFile(editor.text)
    }

    function requestQuit() {
        if (win.dirty)
            quitDialog.open()
        else
            Qt.quit()
    }

    function saveGeometry() {
        backend.saveUi({
            windowWidth: win.width,
            windowHeight: win.height,
            windowX: win.x,
            windowY: win.y,
            sidebarWidth: sidebarPane.width > 0 ? sidebarPane.width : win.sidebarPreferred,
            changesHeight: dockPane.height > 0 ? dockPane.height : win.dockPreferred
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
        if (editor.text !== backend.fileContent)
            editor.text = backend.fileContent
    }

    // --------------------------------------------------------------- find bar

    function openFind() {
        if (!win.isEditable)
            return
        win.findVisible = true
        findField.forceActiveFocus()
        findField.selectAll()
        win.updateFind(true)
    }

    function closeFind() {
        win.findVisible = false
        win.findPositions = []
        win.findPos = 0
        editor.forceActiveFocus()
    }

    function updateFind(reset) {
        var needle = findField.text
        var text = editor.text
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
            const start = editor.cursorPosition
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
        editor.select(at, at + findField.text.length)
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
        var flick = editorFlick
        var r = editor.cursorRectangle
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
        branchDialog.open()
    }

    function openAvisosDialog() {
        // If the main editor has unsaved edits to avisos.txt, start from them
        // instead of the older copy on disk.
        avisosArea.text = (backend.currentFile === "avisos/avisos.txt" && win.dirty)
                ? editor.text : backend.readAvisos()
        win.avisosError = ""
        avisosDialog.open()
        Qt.callLater(function () { avisosArea.forceActiveFocus() })
    }

    function pad2(value) {
        return value < 10 ? "0" + value : "" + value
    }

    function insertAvisoHeader() {
        var now = new Date()
        var header = "### [" + win.pad2(now.getDate()) + "/" + win.pad2(now.getMonth() + 1)
                + "/" + now.getFullYear() + " " + win.pad2(now.getHours()) + ":"
                + win.pad2(now.getMinutes()) + "] "
        if (avisosArea.text.length > 0)
            avisosArea.text = header + "\n\n" + avisosArea.text
        else
            avisosArea.text = header
        avisosArea.cursorPosition = header.length
        avisosArea.forceActiveFocus()
    }

    function saveAvisos(generate) {
        if (!backend.saveAvisos(avisosArea.text)) {
            win.avisosError = backend.message
            return
        }
        avisosDialog.close()
        if (generate && win.hasEntregasScript)
            win.runGuarded("script", "scripts/generar-entregas.py")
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
        if (win.dirty && !win.quitApproved) {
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
        win.rebuildFileRows()
        win.openDefaultFile()
    }

    Connections {
        target: backend

        function onFilesChanged() {
            win.openDefaultFile()
            win.rebuildFileRows()
        }

        function onFileContentChanged() {
            if (editor.text !== backend.fileContent)
                editor.text = backend.fileContent
        }

        function onCurrentFileChanged() {
            // Text is refreshed by onFileContentChanged; a rename only changes
            // the path, so unsaved edits must stay in the editor.
            if (win.isPreview) {
                win.findVisible = false
                win.findPositions = []
                win.findPos = 0
            } else if (win.findVisible) {
                win.updateFind(true)
            }
            win.previewFit = true
            win.previewZoom = 1.0
            if (win.fileFilter.trim() === "")
                win.expandAncestors(backend.currentFile)
        }

        function onRepoChanged() {
            searchField.text = ""
            win.expandedDirs = ({})
            win.rebuildFileRows()
        }

        function onOperationFinished(operation, ok) {
            if (operation === "commit" && ok)
                commitField.text = ""
        }

        function onScriptChanged() {
            if (backend.scriptRunning)
                win.dockTab = 2
        }

        function onOutputChanged() {
            Qt.callLater(function () {
                outputArea.cursorPosition = outputArea.text.length
                outputFlick.contentY = Math.max(0, outputFlick.contentHeight - outputFlick.height)
            })
        }
    }

    // This is an app you type into most of the time, so shortcuts live on Ctrl
    // and F1 instead of bare letters.
    Shortcut { sequences: [StandardKey.Save]; onActivated: win.saveCurrent() }
    Shortcut { sequences: [StandardKey.Quit]; onActivated: win.requestQuit() }
    Shortcut { sequence: "Ctrl+R"; onActivated: backend.refresh() }
    Shortcut { sequence: "Ctrl+O"; onActivated: backend.openAgent() }
    Shortcut { sequence: "Ctrl+Shift+O"; onActivated: backend.openAgentWithFile() }
    Shortcut { sequence: "Ctrl+Shift+T"; onActivated: backend.openTerminal() }
    Shortcut { sequence: "Ctrl+F"; onActivated: win.openFind() }
    Shortcut { sequence: "Ctrl+N"; onActivated: win.openNewFileDialog() }
    Shortcut { sequence: "Ctrl+,"; onActivated: win.openSettings() }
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
                Layout.preferredHeight: 56
                color: theme.colors.lighter_background || theme.background

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 6

                    Label {
                        text: "Taller"
                        font.bold: true
                        font.pixelSize: theme.textSize + 6
                    }
                    CompactButton {
                        id: repoButton
                        objectName: "repoButton"
                        Layout.maximumWidth: 170
                        text: backend.repoName + " ▾"
                        font.pixelSize: theme.textSize + 1
                        onClicked: win.openSettings()
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Change repository")
                    }
                    CompactButton {
                        id: branchButton
                        objectName: "branchButton"
                        Layout.maximumWidth: 190
                        text: (backend.branch === "" ? qsTr("No branch") : backend.branch) + " ▾"
                        font.pixelSize: theme.textSize + 1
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
                    }
                    Item { Layout.fillWidth: true }

                    CompactButton {
                        objectName: "pullButton"
                        text: qsTr("Pull")
                        enabled: !backend.busy && backend.branch !== ""
                        onClicked: win.requestPull()
                    }
                    CompactButton {
                        objectName: "pushButton"
                        text: qsTr("Push")
                        enabled: !backend.busy && backend.branch !== ""
                        onClicked: backend.push()
                    }
                    CompactButton {
                        objectName: "refreshButton"
                        text: qsTr("Refresh")
                        enabled: !backend.busy
                        onClicked: backend.refresh()
                    }
                    CompactButton {
                        objectName: "terminalButton"
                        text: qsTr("Terminal")
                        enabled: backend.repoPath !== ""
                        onClicked: backend.openTerminal()
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Open a terminal in the repository")
                    }
                    CompactButton {
                        objectName: "avisosButton"
                        visible: win.hasAvisos
                        text: qsTr("Avisos")
                        onClicked: win.openAvisosDialog()
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Edit the notices in avisos/avisos.txt")
                    }
                    CompactButton {
                        objectName: "settingsButton"
                        text: qsTr("Settings")
                        onClicked: win.openSettings()
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Repository path and editor font size")
                    }
                    PrimaryButton {
                        objectName: "agentButton"
                        text: "opencode"
                        onClicked: backend.openAgent()
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Open opencode in the repository")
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
                         : (SplitHandle.hovered ? (theme.colors.selection || theme.accent) : "transparent")
                }

                // Left pane: the repository files, as a folder tree or a flat
                // list, filtered by the search field.
                Rectangle {
                    id: sidebarPane
                    SplitView.minimumWidth: 220
                    SplitView.preferredWidth: win.sidebarPreferred
                    SplitView.maximumWidth: 560
                    SplitView.fillHeight: true
                    color: theme.colors.lighter_background || theme.background

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Label {
                                Layout.fillWidth: true
                                text: qsTr("Files")
                                font.bold: true
                                font.pixelSize: theme.textSize + 1
                                color: theme.colors.muted || theme.foreground
                                leftPadding: 6
                                topPadding: 4
                            }
                            CompactButton {
                                id: newFileButton
                                objectName: "newFileButton"
                                text: "+"
                                font.pixelSize: theme.textSize + 3
                                font.bold: true
                                leftPadding: 8
                                rightPadding: 8
                                onClicked: win.openNewFileDialog()
                                ToolTip.visible: hovered
                                ToolTip.text: qsTr("New file")
                            }
                            CompactButton {
                                id: recentButton
                                objectName: "recentButton"
                                text: qsTr("Recent")
                                font.pixelSize: theme.textSize
                                enabled: backend.recentFiles.length > 0
                                onClicked: recentMenu.open()
                                ToolTip.visible: hovered
                                ToolTip.text: qsTr("Recent files")

                                Menu {
                                    id: recentMenu
                                    y: recentButton.height
                                    x: win.rightToLeft ? recentButton.width - width : 0
                                    width: 280
                                    Repeater {
                                        model: backend.recentFiles
                                        delegate: MenuItem {
                                            required property string modelData
                                            text: modelData
                                            onTriggered: win.selectFile(modelData)
                                        }
                                    }
                                }
                            }
                            CompactButton {
                                id: viewButton
                                objectName: "viewButton"
                                text: win.treeMode ? qsTr("Tree") : qsTr("Flat")
                                font.pixelSize: theme.textSize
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
                            spacing: 2

                            TextField {
                                id: searchField
                                objectName: "fileSearchField"
                                Layout.fillWidth: true
                                placeholderText: qsTr("Search files")
                                selectByMouse: true
                                font.pixelSize: theme.textSize + 1
                                Material.roundedScale: theme.radius
                                onTextChanged: win.fileFilter = text
                                Keys.onEscapePressed: text = ""
                            }
                            CompactButton {
                                objectName: "clearSearchButton"
                                visible: searchField.text !== ""
                                text: "×"
                                font.pixelSize: theme.textSize + 3
                                leftPadding: 8
                                rightPadding: 8
                                onClicked: searchField.text = ""
                                ToolTip.visible: hovered
                                ToolTip.text: qsTr("Clear search")
                            }
                        }

                        ListView {
                            id: fileList
                            objectName: "fileList"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 1
                            model: win.fileRows
                            ScrollBar.vertical: ScrollBar {}
                            delegate: Rectangle {
                                id: fileRow
                                required property var modelData
                                required property int index
                                width: ListView.view.width
                                height: 32
                                radius: Math.min(4, theme.radius)
                                color: !fileRow.modelData.isDir && fileRow.modelData.path === backend.currentFile
                                       ? theme.accent
                                       : (rowMouse.containsMouse
                                          ? Qt.rgba(theme.colors.selection.r, theme.colors.selection.g,
                                                    theme.colors.selection.b, 0.35)
                                          : "transparent")

                                Label {
                                    anchors.fill: parent
                                    leftPadding: win.rightToLeft ? 8 : 8 + fileRow.modelData.depth * 14
                                    rightPadding: win.rightToLeft ? 8 + fileRow.modelData.depth * 14 : 8
                                    verticalAlignment: Text.AlignVCenter
                                    text: fileRow.modelData.isDir
                                          ? (fileRow.modelData.expanded ? "▾ " : "▸ ") + fileRow.modelData.name
                                          : ((win.treeMode && win.fileFilter.trim() === "")
                                             ? fileRow.modelData.name : fileRow.modelData.path)
                                    elide: Text.ElideMiddle
                                    font.pixelSize: theme.textSize + 1
                                    font.bold: fileRow.modelData.isDir
                                              || backend.changedPaths.indexOf(fileRow.modelData.path) >= 0
                                    color: (!fileRow.modelData.isDir && fileRow.modelData.path === backend.currentFile)
                                           ? theme.accentForeground
                                           : (backend.changedPaths.indexOf(fileRow.modelData.path) >= 0
                                              ? theme.accent : theme.foreground)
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
                                            win.selectFile(fileRow.modelData.path)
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
                            Layout.fillWidth: true
                            visible: win.fileRows.length === 0
                            text: win.fileFilter.trim() !== "" ? qsTr("No matching files") : qsTr("No files")
                            horizontalAlignment: Text.AlignHCenter
                            color: theme.colors.muted || theme.foreground
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: backend.files.length > 0
                            wrapMode: Text.Wrap
                            font.pixelSize: Math.max(9, theme.textSize - 1)
                            color: theme.colors.muted || theme.foreground
                            text: qsTr("Right-click a file to rename or delete it.")
                            leftPadding: 6
                            bottomPadding: 2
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
                             : (SplitHandle.hovered ? (theme.colors.selection || theme.accent) : "transparent")
                    }

                    ColumnLayout {
                        SplitView.fillWidth: true
                        SplitView.fillHeight: true
                        SplitView.minimumHeight: 170
                        spacing: 0

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 44
                            color: theme.background

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 4

                                Label {
                                    objectName: "fileTitle"
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 80
                                    text: backend.currentFile !== "" ? backend.currentFile : qsTr("No file open")
                                    elide: Text.ElideMiddle
                                    font.bold: true
                                }
                                Label {
                                    objectName: "dirtyLabel"
                                    visible: win.dirty
                                    text: qsTr("Unsaved")
                                    color: theme.colors.red || theme.accent
                                    font.bold: true
                                    font.pixelSize: theme.textSize
                                }
                                CompactButton {
                                    objectName: "undoButton"
                                    text: qsTr("Undo")
                                    font.pixelSize: theme.textSize
                                    enabled: win.isEditable && editor.canUndo
                                    onClicked: editor.undo()
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Undo (Ctrl+Z)")
                                }
                                CompactButton {
                                    objectName: "redoButton"
                                    text: qsTr("Redo")
                                    font.pixelSize: theme.textSize
                                    enabled: win.isEditable && editor.canRedo
                                    onClicked: editor.redo()
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Redo (Ctrl+Shift+Z)")
                                }
                                CompactButton {
                                    objectName: "findButton"
                                    text: qsTr("Find")
                                    font.pixelSize: theme.textSize
                                    enabled: win.isEditable && backend.currentFile !== ""
                                    onClicked: win.openFind()
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Find in the file (Ctrl+F)")
                                }
                                CompactButton {
                                    objectName: "previewButton"
                                    text: qsTr("Preview")
                                    font.pixelSize: theme.textSize
                                    enabled: backend.currentFile !== "" && !backend.busy
                                    onClicked: win.previewCurrent()
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Open the current file in the browser (F5)")
                                }
                                CompactButton {
                                    objectName: "agentFileButton"
                                    text: qsTr("Ask opencode")
                                    font.pixelSize: theme.textSize
                                    enabled: backend.currentFile !== "" && !backend.busy
                                    onClicked: backend.openAgentWithFile()
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Open opencode with the current file as context (Ctrl+Shift+O)")
                                }
                                CompactButton {
                                    id: fileActionsButton
                                    objectName: "fileActionsButton"
                                    text: qsTr("File") + " ▾"
                                    font.pixelSize: theme.textSize
                                    onClicked: editorFileMenu.open()

                                    Menu {
                                        id: editorFileMenu
                                        y: fileActionsButton.height
                                        x: win.rightToLeft ? fileActionsButton.width - width : 0
                                        MenuItem {
                                            text: qsTr("Rename…")
                                            enabled: backend.currentFile !== ""
                                            onTriggered: win.openRenameDialog(backend.currentFile)
                                        }
                                        MenuItem {
                                            text: qsTr("Delete…")
                                            enabled: backend.currentFile !== ""
                                            onTriggered: win.askDelete(backend.currentFile)
                                        }
                                        MenuSeparator {}
                                        MenuItem {
                                            text: qsTr("Discard changes")
                                            enabled: backend.changedPaths.indexOf(backend.currentFile) >= 0
                                            onTriggered: win.askDiscard(backend.currentFile)
                                        }
                                        MenuItem {
                                            text: qsTr("Reload from disk")
                                            enabled: backend.currentFile !== ""
                                            onTriggered: win.runGuarded("reload", "")
                                        }
                                    }
                                }
                                Button {
                                    objectName: "saveButton"
                                    text: qsTr("Save")
                                    enabled: win.dirty && win.isEditable && backend.currentFile !== "" && !backend.busy
                                    focusPolicy: Qt.NoFocus
                                    Material.roundedScale: theme.radius
                                    onClicked: win.saveCurrent()
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Save the current file (Ctrl+S)")
                                }
                            }
                        }

                        Rectangle {
                            visible: win.findVisible
                            Layout.fillWidth: true
                            Layout.preferredHeight: visible ? 58 : 0
                            color: theme.colors.lighter_background || theme.background

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                anchors.topMargin: 4
                                anchors.bottomMargin: 4
                                spacing: 6

                                TextField {
                                    id: findField
                                    objectName: "findField"
                                    Layout.preferredWidth: 240
                                    placeholderText: qsTr("Find in file")
                                    selectByMouse: true
                                    font.pixelSize: theme.textSize + 1
                                    Material.roundedScale: theme.radius
                                    onTextChanged: if (win.findVisible) win.updateFind(true)
                                    onAccepted: win.findNext()
                                    Keys.onEscapePressed: win.closeFind()
                                }
                                CheckBox {
                                    id: matchCaseBox
                                    objectName: "matchCaseBox"
                                    text: qsTr("Match case")
                                    font.pixelSize: theme.textSize
                                    onCheckedChanged: if (win.findVisible) win.updateFind(true)
                                }
                                Label {
                                    id: findCount
                                    objectName: "findCount"
                                    Layout.preferredWidth: 90
                                    font.pixelSize: theme.textSize
                                    color: (win.findPositions.length === 0 && findField.text !== "")
                                           ? (theme.colors.red || theme.accent)
                                           : (theme.colors.muted || theme.foreground)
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
                                    objectName: "findCloseButton"
                                    text: qsTr("Close")
                                    font.pixelSize: theme.textSize
                                    onClicked: win.closeFind()
                                }
                            }
                        }

                        // Editor with a fixed gutter of line numbers; the code
                        // scrolls horizontally and the gutter follows vertical scroll.
                        Rectangle {
                            visible: !win.isPreview
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            color: theme.colors.darker_background || theme.background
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
                                width: Math.max(42, Math.ceil(digitMetrics.advanceWidth
                                        * Math.max(2, String(Math.max(1, editor.lineCount)).length) / 4) + 22)
                                color: theme.colors.lighter_background || theme.background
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
                                    topPadding: 12
                                    bottomPadding: 12
                                    color: theme.colors.muted || theme.foreground
                                    background: null
                                }
                                Rectangle {
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: 1
                                    color: theme.colors.selection || "transparent"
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
                                    leftPadding: 14
                                    rightPadding: 14
                                    topPadding: 12
                                    bottomPadding: 12
                                    background: Rectangle { color: "transparent" }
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

                        // Preview for images and PDF pages, with zoom and PDF
                        // page navigation.
                        Rectangle {
                            id: previewPane
                            objectName: "previewPane"
                            visible: win.isPreview
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            color: theme.colors.darker_background || theme.background
                            clip: true

                            ColumnLayout {
                                anchors.fill: parent
                                spacing: 0

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 44
                                    color: theme.background

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        spacing: 6

                                        Label {
                                            objectName: "previewTitle"
                                            text: win.isPdfPreview ? qsTr("PDF") : qsTr("Image")
                                            font.bold: true
                                            color: theme.colors.muted || theme.foreground
                                        }
                                        CompactButton {
                                            objectName: "pdfPreviousButton"
                                            visible: win.isPdfPreview
                                            text: qsTr("Previous")
                                            font.pixelSize: theme.textSize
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
                                            color: theme.colors.muted || theme.foreground
                                        }
                                        CompactButton {
                                            objectName: "pdfNextButton"
                                            visible: win.isPdfPreview
                                            text: qsTr("Next")
                                            font.pixelSize: theme.textSize
                                            enabled: !backend.pdfLoading && backend.pdfPage + 1 < backend.pdfPageCount
                                            onClicked: backend.goToPdfPage(backend.pdfPage + 1)
                                        }
                                        Item { Layout.fillWidth: true }
                                        Label {
                                            objectName: "previewInfo"
                                            visible: win.isImagePreview && previewImage.status === Image.Ready
                                            text: previewImage.sourceSize.width + " × " + previewImage.sourceSize.height + " px"
                                            font.pixelSize: theme.textSize
                                            color: theme.colors.muted || theme.foreground
                                        }
                                        CompactButton {
                                            objectName: "previewFitButton"
                                            text: qsTr("Fit")
                                            font.pixelSize: theme.textSize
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
                                            enabled: previewImage.status === Image.Ready && win.previewScale > 0.25
                                            onClicked: win.changePreviewZoom(-1)
                                            ToolTip.visible: hovered
                                            ToolTip.text: qsTr("Zoom out (Ctrl+-)")
                                        }
                                        Label {
                                            objectName: "previewZoomLabel"
                                            Layout.minimumWidth: 46
                                            horizontalAlignment: Text.AlignHCenter
                                            text: Math.round(win.previewScale * 100) + "%"
                                            font.pixelSize: theme.textSize
                                        }
                                        CompactButton {
                                            objectName: "previewZoomInButton"
                                            text: "+"
                                            font.pixelSize: theme.textSize
                                            enabled: previewImage.status === Image.Ready && win.previewScale < 4
                                            onClicked: win.changePreviewZoom(1)
                                            ToolTip.visible: hovered
                                            ToolTip.text: qsTr("Zoom in (Ctrl+=)")
                                        }
                                    }
                                }

                                Rectangle {
                                    id: previewFrame
                                    objectName: "previewFrame"
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    color: theme.colors.darker_background || theme.background
                                    clip: true

                                    Canvas {
                                        id: checkerboard
                                        anchors.fill: parent
                                        visible: win.isImagePreview && previewImage.status === Image.Ready
                                        property color colorA: theme.light ? "#f0f0f0" : "#26262b"
                                        property color colorB: theme.light ? "#dcdcdc" : "#1d1d21"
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
                                        color: theme.colors.red || theme.accent
                                    }
                                    Label {
                                        objectName: "previewLoading"
                                        anchors.centerIn: parent
                                        visible: win.isPdfPreview && backend.pdfLoading && backend.pdfImageUrl === ""
                                        text: qsTr("Rendering page…")
                                        color: theme.colors.muted || theme.foreground
                                    }
                                    Label {
                                        objectName: "imageErrorLabel"
                                        anchors.centerIn: parent
                                        width: Math.min(parent.width - 48, 520)
                                        visible: win.isImagePreview && previewImage.status === Image.Error
                                        text: qsTr("Could not load this image.")
                                        wrapMode: Text.Wrap
                                        horizontalAlignment: Text.AlignHCenter
                                        color: theme.colors.red || theme.accent
                                    }

                                    Flickable {
                                        id: previewFlick
                                        objectName: "previewFlick"
                                        anchors.fill: parent
                                        clip: true
                                        contentWidth: Math.max(width, previewImage.width + 48)
                                        contentHeight: Math.max(height, previewImage.height + 48)
                                        boundsBehavior: Flickable.StopAtBounds
                                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                        ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }

                                        Image {
                                            id: previewImage
                                            objectName: "previewImage"
                                            x: Math.max(24, (previewFlick.width - width) / 2)
                                            y: Math.max(24, (previewFlick.height - height) / 2)
                                            source: win.isImagePreview
                                                    ? backend.currentFileUrl + "?v=" + backend.fileRevision
                                                    : (win.isPdfPreview ? backend.pdfImageUrl : "")
                                            cache: false
                                            asynchronous: true
                                            smooth: true
                                            fillMode: Image.PreserveAspectFit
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
                            Layout.preferredHeight: 38
                            color: theme.colors.lighter_background || theme.background

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 0

                                Repeater {
                                    model: [
                                        { label: qsTr("Changes") },
                                        { label: qsTr("History") },
                                        { label: backend.scriptRunning ? qsTr("Output ●") : qsTr("Output") }
                                    ]
                                    delegate: Item {
                                        id: dockTabItem
                                        required property var modelData
                                        required property int index
                                        Layout.preferredWidth: dockTabLabel.implicitWidth + 28
                                        Layout.fillHeight: true

                                        Label {
                                            id: dockTabLabel
                                            anchors.centerIn: parent
                                            text: dockTabItem.modelData.label
                                            font.bold: win.dockTab === dockTabItem.index
                                            font.pixelSize: theme.textSize + 1
                                            color: win.dockTab === dockTabItem.index
                                                   ? theme.foreground : (theme.colors.muted || theme.foreground)
                                        }
                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            height: 2
                                            color: theme.accent
                                            visible: win.dockTab === dockTabItem.index
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            onClicked: win.dockTab = dockTabItem.index
                                        }
                                    }
                                }
                                Item { Layout.fillWidth: true }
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
                                    spacing: 8

                                    Label {
                                        objectName: "changesLabel"
                                        text: backend.changes.length === 0
                                              ? qsTr("No changes")
                                              : qsTr("%Ln changed files", "", backend.changes.length)
                                        font.bold: true
                                        font.pixelSize: theme.textSize + 1
                                    }
                                    Item { Layout.fillWidth: true }
                                    TextField {
                                        id: commitField
                                        objectName: "commitField"
                                        Layout.preferredWidth: 280
                                        placeholderText: qsTr("Commit message")
                                        selectByMouse: true
                                        Material.roundedScale: theme.radius
                                        onAccepted: if (commitButton.enabled) backend.commit(text)
                                    }
                                    Button {
                                        id: commitButton
                                        objectName: "commitButton"
                                        text: qsTr("Commit")
                                        enabled: backend.changes.length > 0
                                                 && commitField.text.trim() !== "" && !backend.busy
                                        focusPolicy: Qt.NoFocus
                                        Material.roundedScale: theme.radius
                                        onClicked: backend.commit(commitField.text)
                                    }
                                    PrimaryButton {
                                        id: commitPushButton
                                        objectName: "commitPushButton"
                                        text: qsTr("Commit and push")
                                        enabled: backend.changes.length > 0
                                                 && commitField.text.trim() !== "" && !backend.busy
                                        onClicked: backend.commitAndPush(commitField.text)
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    spacing: 10

                                    Rectangle {
                                        Layout.preferredWidth: 270
                                        Layout.fillHeight: true
                                        color: theme.colors.darker_background || theme.background
                                        radius: Math.min(4, theme.radius)
                                        clip: true

                                        ListView {
                                            id: changesList
                                            objectName: "changesList"
                                            anchors.fill: parent
                                            clip: true
                                            spacing: 1
                                            model: backend.changeList
                                            ScrollBar.vertical: ScrollBar {}
                                            delegate: Rectangle {
                                                id: changeRow
                                                required property var modelData
                                                width: ListView.view.width
                                                height: 34
                                                radius: Math.min(4, theme.radius)
                                                color: backend.diffPath === changeRow.modelData.path
                                                       ? theme.accent
                                                       : (changeMouse.containsMouse
                                                          ? Qt.rgba(theme.colors.selection.r, theme.colors.selection.g,
                                                                    theme.colors.selection.b, 0.35)
                                                          : "transparent")

                                                MouseArea {
                                                    id: changeMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    onClicked: {
                                                        if (backend.diffPath === changeRow.modelData.path)
                                                            backend.showDiff("")
                                                        else
                                                            backend.showDiff(changeRow.modelData.path)
                                                    }
                                                }
                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 8
                                                    anchors.rightMargin: 4
                                                    spacing: 6

                                                    Label {
                                                        Layout.preferredWidth: 20
                                                        text: changeRow.modelData.status
                                                        font.bold: true
                                                        font.family: "monospace"
                                                        horizontalAlignment: Text.AlignHCenter
                                                        color: backend.diffPath === changeRow.modelData.path
                                                               ? theme.accentForeground : theme.accent
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: changeRow.modelData.path
                                                        elide: Text.ElideMiddle
                                                        font.pixelSize: theme.textSize
                                                        color: backend.diffPath === changeRow.modelData.path
                                                               ? theme.accentForeground
                                                               : theme.foreground
                                                    }
                                                    Button {
                                                        id: discardChangeButton
                                                        objectName: "discardFileButton"
                                                        text: qsTr("Discard")
                                                        flat: true
                                                        focusPolicy: Qt.NoFocus
                                                        leftPadding: 6
                                                        rightPadding: 6
                                                        topPadding: 2
                                                        bottomPadding: 2
                                                        font.pixelSize: Math.max(9, theme.textSize - 1)
                                                        Material.roundedScale: theme.radius
                                                        enabled: !backend.busy
                                                        onClicked: win.askDiscard(changeRow.modelData.path)
                                                        contentItem: Label {
                                                            text: discardChangeButton.text
                                                            font: discardChangeButton.font
                                                            color: backend.diffPath === changeRow.modelData.path
                                                                   ? theme.accentForeground : theme.accent
                                                            horizontalAlignment: Text.AlignHCenter
                                                            verticalAlignment: Text.AlignVCenter
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        Label {
                                            anchors.centerIn: parent
                                            visible: backend.changes.length === 0
                                            text: qsTr("No changes")
                                            color: theme.colors.muted || theme.foreground
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        color: theme.colors.darker_background || theme.background
                                        radius: Math.min(4, theme.radius)
                                        clip: true
                                        LayoutMirroring.enabled: false

                                        ScrollView {
                                            id: diffScroll
                                            anchors.fill: parent
                                            clip: true

                                            TextArea {
                                                id: diffArea
                                                objectName: "diffArea"
                                                readOnly: true
                                                wrapMode: TextEdit.NoWrap
                                                selectByMouse: true
                                                font.family: "monospace"
                                                font.pixelSize: theme.textSize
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
                                        Label {
                                            anchors.centerIn: parent
                                            visible: backend.changes.length > 0 && backend.diffText === ""
                                            text: qsTr("No text diff to show.")
                                            color: theme.colors.muted || theme.foreground
                                        }
                                    }
                                }
                            }
                        }

                        // History tab: recent commits and fetch.
                        Item {
                            visible: win.dockTab === 1
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Label {
                                        text: qsTr("Recent commits")
                                        font.bold: true
                                        font.pixelSize: theme.textSize + 1
                                    }
                                    Label {
                                        visible: backend.branch !== ""
                                        text: backend.upstream === ""
                                              ? backend.branch
                                              : qsTr("%1 → %2").arg(backend.branch).arg(backend.upstream)
                                        color: theme.colors.muted || theme.foreground
                                        font.pixelSize: theme.textSize
                                        elide: Text.ElideRight
                                    }
                                    Item { Layout.fillWidth: true }
                                    CompactButton {
                                        objectName: "fetchButton"
                                        text: qsTr("Fetch")
                                        enabled: !backend.busy && backend.branch !== ""
                                        onClicked: backend.fetch()
                                        ToolTip.visible: hovered
                                        ToolTip.text: qsTr("Check GitHub for changes without merging them")
                                    }
                                }

                                ListView {
                                    id: historyList
                                    objectName: "historyList"
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    clip: true
                                    spacing: 2
                                    model: backend.commits
                                    ScrollBar.vertical: ScrollBar {}
                                    delegate: Rectangle {
                                        id: commitRow
                                        required property var modelData
                                        width: ListView.view.width
                                        height: 32
                                        radius: Math.min(4, theme.radius)
                                        color: commitMouse.containsMouse
                                               ? Qt.rgba(theme.colors.selection.r, theme.colors.selection.g,
                                                         theme.colors.selection.b, 0.35)
                                               : "transparent"

                                        MouseArea {
                                            id: commitMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                        }
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 8
                                            spacing: 10

                                            Label {
                                                Layout.preferredWidth: 66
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
                                            }
                                            Label {
                                                text: commitRow.modelData.author
                                                elide: Text.ElideRight
                                                Layout.maximumWidth: 150
                                                font.pixelSize: theme.textSize
                                                color: theme.colors.muted || theme.foreground
                                            }
                                            Label {
                                                text: commitRow.modelData.date
                                                font.pixelSize: theme.textSize
                                                color: theme.colors.muted || theme.foreground
                                            }
                                        }
                                    }
                                }
                                Label {
                                    Layout.fillWidth: true
                                    visible: backend.commits.length === 0
                                    text: qsTr("No commits yet")
                                    horizontalAlignment: Text.AlignHCenter
                                    color: theme.colors.muted || theme.foreground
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
                                    }
                                    Repeater {
                                        model: backend.scripts
                                        delegate: Button {
                                            id: scriptButton
                                            objectName: "scriptButton"
                                            required property string modelData
                                            text: scriptButton.modelData.replace(/^scripts\//, "")
                                            enabled: !backend.scriptRunning
                                            focusPolicy: Qt.NoFocus
                                            font.pixelSize: theme.textSize
                                            Material.roundedScale: theme.radius
                                            onClicked: win.runScript(scriptButton.modelData)
                                            ToolTip.visible: hovered
                                            ToolTip.text: qsTr("Run %1 in the repository").arg(scriptButton.modelData)
                                        }
                                    }
                                    Label {
                                        visible: backend.scripts.length === 0
                                        text: qsTr("No scripts in scripts/")
                                        color: theme.colors.muted || theme.foreground
                                        font.pixelSize: theme.textSize
                                    }
                                    Item { Layout.fillWidth: true }
                                    CompactButton {
                                        objectName: "stopScriptButton"
                                        visible: backend.scriptRunning
                                        text: qsTr("Stop")
                                        onClicked: backend.stopScript()
                                    }
                                    CompactButton {
                                        objectName: "clearOutputButton"
                                        text: qsTr("Clear")
                                        enabled: backend.output !== ""
                                        onClicked: backend.clearOutput()
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    color: theme.colors.darker_background || theme.background
                                    radius: Math.min(4, theme.radius)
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
                                            placeholderText: qsTr("Script output will appear here.")
                                            text: backend.output
                                            background: Rectangle { color: "transparent" }
                                        }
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
                Layout.preferredHeight: 30
                color: theme.colors.lighter_background || theme.background

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 12

                    Label {
                        objectName: "statusLabel"
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        font.pixelSize: theme.textSize
                        color: theme.colors.muted || theme.foreground
                        text: backend.busy ? qsTr("Working…")
                                           : (backend.message !== "" ? backend.message : qsTr("Ready"))
                    }
                    Label {
                        objectName: "fileCount"
                        font.pixelSize: theme.textSize
                        color: theme.colors.muted || theme.foreground
                        text: qsTr("%Ln files", "", backend.files.length)
                    }
                }
            }
        }
    }

    // Right-click menu for a file in the tree.
    Menu {
        id: fileMenu
        MenuItem {
            text: qsTr("Open")
            onTriggered: win.selectFile(win.fileMenuTarget)
        }
        MenuItem {
            text: qsTr("Rename…")
            onTriggered: win.openRenameDialog(win.fileMenuTarget)
        }
        MenuItem {
            text: qsTr("Delete…")
            onTriggered: win.askDelete(win.fileMenuTarget)
        }
        MenuSeparator {}
        MenuItem {
            text: qsTr("Discard changes")
            enabled: backend.changedPaths.indexOf(win.fileMenuTarget) >= 0
            onTriggered: win.askDiscard(win.fileMenuTarget)
        }
    }

    // Asked when leaving a file with unsaved edits, and before an action that
    // would replace those edits (pull, branch switch, script, reload).
    Dialog {
        id: discardDialog
        objectName: "discardDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 500
        title: qsTr("Unsaved changes")
        closePolicy: Popup.CloseOnEscape
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection || theme.accent
            radius: theme.radius
        }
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

                Button {
                    objectName: "discardCancelButton"
                    text: qsTr("Cancel")
                    Material.roundedScale: theme.radius
                    onClicked: {
                        win.pendingFile = ""
                        win.pendingAction = ""
                        win.pendingArg = ""
                        discardDialog.close()
                    }
                }
                Button {
                    objectName: "discardConfirmButton"
                    text: win.pendingFile !== "" ? qsTr("Discard") : qsTr("Discard and continue")
                    Material.roundedScale: theme.radius
                    onClicked: {
                        if (win.pendingFile !== "") {
                            const target = win.pendingFile
                            win.pendingFile = ""
                            win.pendingAction = ""
                            win.pendingArg = ""
                            discardDialog.close()
                            backend.openFile(target)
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

    Dialog {
        id: quitDialog
        objectName: "quitDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 468
        title: qsTr("Unsaved changes")
        closePolicy: Popup.CloseOnEscape
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection || theme.accent
            radius: theme.radius
        }

        contentItem: ColumnLayout {
            spacing: 16
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("You have unsaved changes in %1. Quit anyway?").arg(backend.currentFile)
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                Button {
                    text: qsTr("Cancel")
                    Material.roundedScale: theme.radius
                    onClicked: quitDialog.close()
                }
                Button {
                    text: qsTr("Discard and quit")
                    Material.roundedScale: theme.radius
                    onClicked: {
                        win.quitApproved = true
                        quitDialog.close()
                        Qt.quit()
                    }
                }
            }
        }
    }

    // New file and rename share one dialog.
    Dialog {
        id: fileDialog
        objectName: "fileDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 480
        title: win.fileDialogMode === "new" ? qsTr("New file") : qsTr("Rename file")
        closePolicy: Popup.CloseOnEscape
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection || theme.accent
            radius: theme.radius
        }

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
                color: theme.colors.muted || theme.foreground
            }
            TextField {
                id: fileDialogField
                objectName: "fileDialogField"
                Layout.fillWidth: true
                placeholderText: qsTr("folder/file.ext")
                selectByMouse: true
                Material.roundedScale: theme.radius
                onAccepted: win.confirmFileDialog()
                onTextChanged: win.fileDialogError = ""
            }
            Label {
                objectName: "fileDialogError"
                Layout.fillWidth: true
                visible: win.fileDialogError !== ""
                wrapMode: Text.Wrap
                text: win.fileDialogError
                color: theme.colors.red || theme.accent
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                Button {
                    text: qsTr("Cancel")
                    Material.roundedScale: theme.radius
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

    Dialog {
        id: deleteDialog
        objectName: "deleteDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 480
        title: qsTr("Delete file")
        closePolicy: Popup.CloseOnEscape
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection || theme.accent
            radius: theme.radius
        }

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
                color: theme.colors.red || theme.accent
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                Button {
                    text: qsTr("Cancel")
                    Material.roundedScale: theme.radius
                    onClicked: deleteDialog.close()
                }
                Button {
                    id: deleteConfirmButton
                    objectName: "deleteConfirmButton"
                    text: qsTr("Delete")
                    Material.roundedScale: theme.radius
                    onClicked: win.confirmDelete()
                    contentItem: Label {
                        text: deleteConfirmButton.text
                        font: deleteConfirmButton.font
                        color: theme.colors.red || theme.foreground
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }

    Dialog {
        id: confirmDiscardDialog
        objectName: "confirmDiscardDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 480
        title: qsTr("Discard changes")
        closePolicy: Popup.CloseOnEscape
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection || theme.accent
            radius: theme.radius
        }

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
                color: theme.colors.red || theme.accent
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                Button {
                    text: qsTr("Cancel")
                    Material.roundedScale: theme.radius
                    onClicked: confirmDiscardDialog.close()
                }
                Button {
                    objectName: "confirmDiscardButton"
                    text: qsTr("Discard")
                    Material.roundedScale: theme.radius
                    onClicked: win.confirmDiscardFile()
                }
            }
        }
    }

    Dialog {
        id: branchDialog
        objectName: "branchDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 480
        title: qsTr("Branches")
        closePolicy: Popup.CloseOnEscape
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection || theme.accent
            radius: theme.radius
        }

        contentItem: ColumnLayout {
            spacing: 12
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: backend.upstream !== ""
                      ? qsTr("Current branch %1 tracks %2.").arg(backend.branch).arg(backend.upstream)
                      : qsTr("Current branch: %1").arg(backend.branch === "" ? qsTr("none") : backend.branch)
                color: theme.colors.muted || theme.foreground
            }
            ListView {
                id: branchList
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(240, Math.max(40, contentHeight))
                clip: true
                spacing: 2
                model: backend.branches
                ScrollBar.vertical: ScrollBar {}
                delegate: Rectangle {
                    id: branchRow
                    required property string modelData
                    width: ListView.view.width
                    height: 36
                    radius: Math.min(4, theme.radius)
                    color: branchRow.modelData === backend.branch
                           ? (theme.colors.selection || theme.accent) : "transparent"

                    Label {
                        anchors.left: parent.left
                        anchors.right: branchAction.left
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: branchRow.modelData + (branchRow.modelData === backend.branch
                                                     ? "  ✓" : "")
                        elide: Text.ElideMiddle
                        font.bold: branchRow.modelData === backend.branch
                        color: branchRow.modelData === backend.branch
                               ? theme.accentForeground : theme.foreground
                    }
                    CompactButton {
                        id: branchAction
                        anchors.right: parent.right
                        anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        visible: branchRow.modelData !== backend.branch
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
                color: theme.colors.muted || theme.foreground
            }
            Label {
                text: qsTr("Create a new branch")
                font.bold: true
                color: theme.colors.muted || theme.foreground
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TextField {
                    id: newBranchField
                    objectName: "newBranchField"
                    Layout.fillWidth: true
                    placeholderText: qsTr("Branch name")
                    selectByMouse: true
                    Material.roundedScale: theme.radius
                    onAccepted: if (createBranchButton.enabled) backend.createBranch(text)
                }
                Button {
                    id: createBranchButton
                    objectName: "createBranchButton"
                    text: qsTr("Create branch")
                    enabled: newBranchField.text.trim() !== "" && !backend.busy
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    onClicked: {
                        var name = newBranchField.text.trim()
                        branchDialog.close()
                        backend.createBranch(name)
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
                Button {
                    text: qsTr("Close")
                    Material.roundedScale: theme.radius
                    onClicked: branchDialog.close()
                }
            }
        }
    }

    Dialog {
        id: settingsDialog
        objectName: "settingsDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 520
        title: qsTr("Settings")
        closePolicy: Popup.CloseOnEscape
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection || theme.accent
            radius: theme.radius
        }

        contentItem: ColumnLayout {
            spacing: 14
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                text: qsTr("Repository path")
                font.bold: true
            }
            TextField {
                id: settingsRepoField
                objectName: "settingsRepoField"
                Layout.fillWidth: true
                placeholderText: qsTr("~/Projects/web-profesor")
                selectByMouse: true
                Material.roundedScale: theme.radius
                onAccepted: win.applySettings()
                onTextChanged: win.settingsError = ""
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("The folder must contain a .git directory.")
                color: theme.colors.muted || theme.foreground
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: theme.colors.selection || theme.accent
                opacity: 0.5
            }
            Label {
                text: qsTr("Editor font size")
                font.bold: true
            }
            RowLayout {
                spacing: 8

                Button {
                    objectName: "fontSmallerButton"
                    text: "−"
                    enabled: backend.editorFontDelta > -6
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    onClicked: win.adjustFont(-1)
                }
                Label {
                    objectName: "fontSizeLabel"
                    Layout.preferredWidth: 42
                    horizontalAlignment: Text.AlignHCenter
                    text: String(win.editorPixelSize)
                }
                Button {
                    objectName: "fontBiggerButton"
                    text: "+"
                    enabled: backend.editorFontDelta < 20
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    onClicked: win.adjustFont(1)
                }
                CompactButton {
                    text: qsTr("Reset")
                    enabled: backend.editorFontDelta !== 0
                    onClicked: backend.setEditorFontDelta(0)
                }
                Item { Layout.fillWidth: true }
            }
            Label {
                Layout.fillWidth: true
                visible: win.settingsError !== ""
                wrapMode: Text.Wrap
                text: win.settingsError
                color: theme.colors.red || theme.accent
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                Button {
                    text: qsTr("Cancel")
                    Material.roundedScale: theme.radius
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

    Dialog {
        id: avisosDialog
        objectName: "avisosDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: 660
        title: qsTr("Avisos")
        closePolicy: Popup.CloseOnEscape
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection || theme.accent
            radius: theme.radius
        }

        contentItem: ColumnLayout {
            spacing: 12
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Each notice starts with a line like ### [dd/mm/yyyy hh:mm] Title, followed by its text. Newest notices go first.")
                color: theme.colors.muted || theme.foreground
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Button {
                    objectName: "insertAvisoHeaderButton"
                    text: qsTr("Insert notice header")
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    onClicked: win.insertAvisoHeader()
                }
                Label {
                    text: qsTr("avisos/avisos.txt")
                    color: theme.colors.muted || theme.foreground
                    font.family: "monospace"
                    font.pixelSize: theme.textSize
                }
                Item { Layout.fillWidth: true }
            }
            ScrollView {
                Layout.fillWidth: true
                Layout.preferredHeight: 300
                clip: true

                TextArea {
                    id: avisosArea
                    objectName: "avisosArea"
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    font.family: "monospace"
                    font.pixelSize: theme.textSize + 1
                    color: theme.foreground
                    selectionColor: theme.accent
                    selectedTextColor: theme.accentForeground
                    leftPadding: 10
                    rightPadding: 10
                    topPadding: 10
                    bottomPadding: 10
                    background: Rectangle {
                        color: theme.colors.darker_background || theme.background
                        border.color: theme.colors.selection || theme.accent
                        radius: Math.min(4, theme.radius)
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                visible: win.avisosError !== ""
                wrapMode: Text.Wrap
                text: win.avisosError
                color: theme.colors.red || theme.accent
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Button {
                    text: qsTr("Cancel")
                    Material.roundedScale: theme.radius
                    onClicked: avisosDialog.close()
                }
                Item { Layout.fillWidth: true }
                Button {
                    objectName: "saveAvisosButton"
                    text: qsTr("Save")
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    onClicked: win.saveAvisos(false)
                }
                PrimaryButton {
                    objectName: "saveAndGenerateAvisosButton"
                    visible: win.hasEntregasScript
                    text: qsTr("Save and update the site")
                    onClicked: win.saveAvisos(true)
                }
            }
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
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection || theme.accent
            radius: theme.radius
        }

        ColumnLayout {
            spacing: 10
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                text: qsTr("Shortcuts")
                font.bold: true
                font.pixelSize: theme.textSize + 4
            }
            Repeater {
                model: [
                    { keys: "Ctrl+S", action: qsTr("Save the current file") },
                    { keys: "Ctrl+Z", action: qsTr("Undo") },
                    { keys: "Ctrl+Shift+Z", action: qsTr("Redo") },
                    { keys: "Ctrl+F", action: qsTr("Find in the file") },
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
                        Layout.preferredWidth: 122
                        text: modelData.keys
                        color: theme.accent
                        font.bold: true
                        font.pixelSize: theme.textSize
                    }
                    Label {
                        text: modelData.action
                        font.pixelSize: theme.textSize
                    }
                }
            }
        }
    }
}
