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
    minimumWidth: 960
    minimumHeight: 600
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

    // Bottom dock: 0 changes, 1 history, 2 output.
    property int dockTab: 0

    // Dialogs.
    property string settingsError: ""
    property string githubFilter: ""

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

    readonly property int editorPixelSize: Math.max(8, theme.textSize + 2 + backend.editorFontDelta)
    readonly property var githubRows: {
        const query = win.githubFilter.trim().toLowerCase()
        const rows = []
        const repos = backend.githubRepos
        for (const repo of repos) {
            const haystack = (String(repo.fullName) + " " + String(repo.description) + " "
                              + String(repo.language)).toLowerCase()
            if (query === "" || haystack.indexOf(query) >= 0)
                rows.push(repo)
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
        if (win.dirty && win.isEditable && backend.currentFile !== "")
            backend.saveFile(editor.text)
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
            diffSideBySide: win.diffSideBySide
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
        win.findVisible = true
        findField.forceActiveFocus()
        findField.selectAll()
        win.updateFind(true)
    }

    function closeFind() {
        win.findVisible = false
        win.findPositions = []
        win.findPos = 0
        win.activeEditor().forceActiveFocus()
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
        if (win.suppressDraft)
            return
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
        conflictDialog.open()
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
        githubUserField.text = backend.githubUser
        githubTokenField.text = ""
        githubProjectsDirField.text = backend.projectsDir
        githubFilterField.text = ""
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
        } else {
            backend.cloneRepository(String(repo.fullName))
        }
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
        win.rebuildFileRows()
        win.openDefaultFile()
        if (String(ui.splitView) === "true")
            win.enableSplitView()
    }

    Connections {
        target: backend

        function onFilesChanged() {
            win.openDefaultFile()
            win.rebuildFileRows()
            if (win.splitView && win.altBackend !== null && win.altBackend.currentFile === "")
                win.openAltDefaultFile()
        }

        function onFileContentChanged() {
            if (editor.text !== backend.fileContent) {
                win.suppressDraft = true
                editor.text = backend.fileContent
                win.suppressDraft = false
            }
            if (backend.currentFile !== "" && !win.isPreview) {
                const path = backend.currentFile
                Qt.callLater(function () { win.checkDraftFor(path) })
            }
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
            win.rebuildFileRows()
            win.altPendingFile = ""
            if (win.altBackend !== null)
                win.altBackend.setRepoPath(backend.repoPath)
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
    Shortcut { sequences: [StandardKey.Save]; onActivated: win.saveCurrent() }
    Shortcut { sequences: [StandardKey.Quit]; onActivated: win.requestQuit() }
    Shortcut { sequence: "Ctrl+R"; onActivated: backend.refresh() }
    Shortcut { sequence: "Ctrl+O"; onActivated: backend.openAgent() }
    Shortcut { sequence: "Ctrl+Shift+O"; onActivated: backend.openAgentWithFile() }
    Shortcut { sequence: "Ctrl+Shift+T"; onActivated: backend.openTerminal() }
    Shortcut { sequence: "Ctrl+F"; onActivated: win.openFind() }
    Shortcut { sequence: "Ctrl+P"; onActivated: win.openQuickOpen() }
    Shortcut { sequence: "Ctrl+Shift+F"; onActivated: win.openRepoSearch() }
    Shortcut { sequence: "Ctrl+N"; onActivated: win.openNewFileDialog() }
    Shortcut { sequence: "Ctrl+,"; onActivated: win.openSettings() }
    Shortcut { objectName: "splitShortcut"; sequence: "Ctrl+\\"; onActivated: win.toggleSplitView() }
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
                    VDivider {}
                    CompactButton {
                        objectName: "refreshButton"
                        text: qsTr("Refresh")
                        enabled: !backend.busy
                        onClicked: backend.refresh()
                    }
                    CompactButton {
                        objectName: "terminalButton"
                        text: qsTr("Terminal")
                        enabled: backend.repoValid
                        onClicked: backend.openTerminal()
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Open a terminal in the repository")
                    }
                    VDivider {}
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
                        Layout.leftMargin: 2
                        enabled: backend.repoValid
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
                                    onClicked: backend.openAgentWithFile()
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
                            Layout.preferredHeight: visible ? Math.max(44, win.controlHeight + 14) : 0
                            color: win.mix(win.chromeBackground, theme.background, 0.45)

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
                                    id: findField
                                    objectName: "findField"
                                    Layout.preferredWidth: 240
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
                                    objectName: "findCloseButton"
                                    text: qsTr("Close")
                                    font.pixelSize: theme.textSize
                                    onClicked: win.closeFind()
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
                                            Keys.onEscapePressed: {
                                                text = ""
                                                backend.searchPdf("")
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
                                        { label: backend.scriptRunning ? qsTr("Output ●") : qsTr("Output") }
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
                                            anchors.fill: parent
                                            hoverEnabled: true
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
                                        Layout.preferredWidth: 250
                                        placeholderText: qsTr("Commit message")
                                        selectByMouse: true
                                        onAccepted: if (commitButton.enabled) backend.commit(text)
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
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 8
                                                    spacing: 8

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
        implicitWidth: 480
        title: qsTr("Branches")
        closePolicy: Popup.CloseOnEscape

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
                color: win.mutedText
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
        implicitWidth: 520
        title: qsTr("Settings")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 14
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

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
                text: qsTr("Editor font size")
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
        implicitWidth: 780
        title: qsTr("GitHub projects")
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 12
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
                spacing: 8

                AppField {
                    id: githubUserField
                    objectName: "githubUserField"
                    Layout.preferredWidth: 220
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
                spacing: 8

                AppField {
                    id: githubFilterField
                    objectName: "githubFilterField"
                    Layout.fillWidth: true
                    placeholderText: qsTr("Filter projects by name, description or language")
                    selectByMouse: true
                    onTextChanged: win.githubFilter = text
                }
                Label {
                    objectName: "githubCountLabel"
                    visible: backend.githubUser !== "" && !backend.githubLoading
                    text: qsTr("%Ln projects", "", backend.githubRepos.length)
                    color: win.mutedText
                }
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 360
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
                            spacing: 10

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
                                        Layout.maximumWidth: 360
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
                Label {
                    visible: backend.githubError !== "" && win.githubRows.length > 0
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: backend.githubError
                    color: win.dangerColor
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
                Keys.onDownPressed: {
                    win.moveQuickOpen(1)
                    event.accepted = true
                }
                Keys.onUpPressed: {
                    win.moveQuickOpen(-1)
                    event.accepted = true
                }
                Keys.onEscapePressed: {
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
                    Keys.onEscapePressed: {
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
        implicitWidth: 760
        implicitHeight: 560
        title: qsTr("Resolve conflict: %1").arg(win.conflictTarget)
        closePolicy: Popup.CloseOnEscape

        contentItem: ColumnLayout {
            spacing: 12
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Choose which side to keep. You can continue the merge from the Changes tab once every conflict is resolved.")
                color: win.mutedText
            }
            ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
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
