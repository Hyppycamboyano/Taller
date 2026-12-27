import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 1180
    height: 780
    minimumWidth: 820
    minimumHeight: 560
    visible: true
    title: qsTr("%1 — Taller").arg(backend.repoName)
    color: theme.background
    font.pixelSize: theme.textSize + 1

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    // Unsaved means the editor text differs from what was last loaded or saved.
    property bool dirty: editor.text !== backend.fileContent
    property string pendingFile: ""
    property bool quitApproved: false

    function openDefaultFile() {
        if (backend.currentFile !== "" || backend.files.length === 0)
            return
        var i = backend.files.indexOf("README.md")
        backend.openFile(i >= 0 ? "README.md" : backend.files[0])
    }

    function selectFile(path) {
        if (path === backend.currentFile)
            return
        if (win.dirty) {
            win.pendingFile = path
            discardDialog.open()
        } else {
            backend.openFile(path)
        }
    }

    function saveCurrent() {
        if (win.dirty && backend.currentFile !== "")
            backend.saveFile(editor.text)
    }

    function requestQuit() {
        if (win.dirty)
            quitDialog.open()
        else
            Qt.quit()
    }

    onClosing: function (close) {
        if (win.dirty && !win.quitApproved) {
            close.accepted = false
            quitDialog.open()
        }
    }

    onActiveChanged: if (active) backend.refresh()

    Component.onCompleted: win.openDefaultFile()

    Connections {
        target: backend

        function onFilesChanged() {
            win.openDefaultFile()
        }

        function onFileContentChanged() {
            if (editor.text !== backend.fileContent)
                editor.text = backend.fileContent
        }

        function onCurrentFileChanged() {
            if (editor.text !== backend.fileContent)
                editor.text = backend.fileContent
        }

        function onOperationFinished(operation, ok) {
            if (operation === "commit" && ok)
                commitField.text = ""
        }
    }

    // This is an app you type into most of the time, so shortcuts live on Ctrl
    // and F1 instead of bare letters.
    Shortcut { sequences: [StandardKey.Save]; onActivated: win.saveCurrent() }
    Shortcut { sequences: [StandardKey.Quit]; onActivated: win.requestQuit() }
    Shortcut { sequence: "Ctrl+R"; onActivated: backend.refresh() }
    Shortcut { sequence: "Ctrl+O"; onActivated: backend.openAgent() }
    Shortcut { sequence: "F1"; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "Ctrl+?"; onActivated: help.opened ? help.close() : help.open() }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // Top bar: repository, branch, git actions and opencode.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 56
                color: theme.colors.lighter_background || theme.background

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 10

                    Label {
                        text: "Taller"
                        font.bold: true
                        font.pixelSize: theme.textSize + 6
                    }
                    Label {
                        Layout.maximumWidth: 200
                        text: backend.repoName
                        elide: Text.ElideRight
                        color: theme.colors.muted || theme.foreground
                    }
                    Label {
                        text: backend.branch === "" ? "" : (backend.upstream === ""
                              ? backend.branch : backend.branch + " → " + backend.upstream)
                        elide: Text.ElideRight
                        color: theme.colors.muted || theme.foreground
                    }
                    Label {
                        visible: backend.ahead > 0 || backend.behind > 0
                        text: "↑" + backend.ahead + " ↓" + backend.behind
                        color: theme.accent
                        font.bold: true
                    }
                    Item { Layout.fillWidth: true }

                    Button {
                        objectName: "pullButton"
                        text: qsTr("Pull")
                        enabled: !backend.busy
                        focusPolicy: Qt.NoFocus
                        Material.roundedScale: theme.radius
                        onClicked: backend.pull()
                    }
                    Button {
                        objectName: "pushButton"
                        text: qsTr("Push")
                        enabled: !backend.busy
                        focusPolicy: Qt.NoFocus
                        Material.roundedScale: theme.radius
                        onClicked: backend.push()
                    }
                    Button {
                        objectName: "refreshButton"
                        text: qsTr("Refresh")
                        enabled: !backend.busy
                        focusPolicy: Qt.NoFocus
                        Material.roundedScale: theme.radius
                        onClicked: backend.refresh()
                    }
                    Button {
                        id: agentButton
                        objectName: "agentButton"
                        text: qsTr("Open opencode")
                        highlighted: true
                        focusPolicy: Qt.NoFocus
                        Material.roundedScale: theme.radius
                        onClicked: backend.openAgent()
                        contentItem: Label {
                            text: agentButton.text
                            font: agentButton.font
                            color: theme.accentForeground
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Left pane: the tracked files of the repository.
                Rectangle {
                    Layout.preferredWidth: 280
                    Layout.fillHeight: true
                    color: theme.colors.lighter_background || theme.background

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 6

                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Files")
                            font.bold: true
                            font.pixelSize: theme.textSize + 1
                            color: theme.colors.muted || theme.foreground
                            leftPadding: 8
                            topPadding: 4
                        }
                        ListView {
                            id: fileList
                            objectName: "fileList"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 1
                            model: backend.files
                            ScrollBar.vertical: ScrollBar {}
                            delegate: Rectangle {
                                id: fileRow
                                required property string modelData
                                required property int index
                                width: ListView.view.width
                                height: 34
                                radius: Math.min(4, theme.radius)
                                color: modelData === backend.currentFile
                                       ? (theme.colors.selection || theme.accent) : "transparent"

                                Label {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    verticalAlignment: Text.AlignVCenter
                                    text: fileRow.modelData
                                    elide: Text.ElideMiddle
                                    font.pixelSize: theme.textSize + 1
                                    font.bold: backend.changedPaths.indexOf(fileRow.modelData) >= 0
                                    color: fileRow.modelData === backend.currentFile
                                           ? theme.accentForeground
                                           : (backend.changedPaths.indexOf(fileRow.modelData) >= 0
                                              ? theme.accent : theme.foreground)
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: {
                                        fileList.currentIndex = index
                                        win.selectFile(fileRow.modelData)
                                    }
                                }
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: backend.files.length === 0
                            text: qsTr("No files")
                            horizontalAlignment: Text.AlignHCenter
                            color: theme.colors.muted || theme.foreground
                        }
                    }
                }

                // Right side: open file, editor, and the git changes panel.
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 0

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 44
                        color: theme.background

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 10

                            Label {
                                objectName: "fileTitle"
                                Layout.fillWidth: true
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
                            Button {
                                objectName: "saveButton"
                                text: qsTr("Save")
                                enabled: win.dirty && backend.currentFile !== "" && !backend.busy
                                focusPolicy: Qt.NoFocus
                                Material.roundedScale: theme.radius
                                onClicked: win.saveCurrent()
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        color: theme.colors.darker_background || theme.background

                        ScrollView {
                            anchors.fill: parent
                            anchors.margins: 8
                            clip: true

                            TextArea {
                                id: editor
                                objectName: "editor"
                                readOnly: backend.currentFile === ""
                                wrapMode: TextEdit.Wrap
                                selectByMouse: true
                                font.family: "monospace"
                                font.pixelSize: theme.textSize + 2
                                color: theme.foreground
                                selectionColor: theme.accent
                                selectedTextColor: theme.accentForeground
                                background: Rectangle { color: "transparent" }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 200
                        color: theme.colors.lighter_background || theme.background

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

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
                                    Layout.preferredWidth: 300
                                    placeholderText: qsTr("Commit message")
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
                            }

                            ScrollView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true

                                TextArea {
                                    id: diffArea
                                    objectName: "diffArea"
                                    readOnly: true
                                    wrapMode: TextEdit.NoWrap
                                    font.family: "monospace"
                                    font.pixelSize: theme.textSize
                                    color: theme.colors.muted || theme.foreground
                                    selectionColor: theme.accent
                                    selectedTextColor: theme.accentForeground
                                    text: backend.changes.length === 0 ? "" : backend.changes.join("\n")
                                          + (backend.diffText !== "" ? "\n\n" + backend.diffText : "")
                                    background: Rectangle { color: "transparent" }
                                }
                            }
                        }
                    }
                }
            }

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

    Dialog {
        id: discardDialog
        objectName: "discardDialog"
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
        onClosed: if (!win.quitApproved) win.pendingFile = ""

        contentItem: ColumnLayout {
            spacing: 16
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("You have unsaved changes in %1.").arg(backend.currentFile)
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight
                spacing: 8

                Button {
                    text: qsTr("Cancel")
                    Material.roundedScale: theme.radius
                    onClicked: {
                        win.pendingFile = ""
                        discardDialog.close()
                    }
                }
                Button {
                    text: qsTr("Discard")
                    Material.roundedScale: theme.radius
                    onClicked: {
                        let target = win.pendingFile
                        win.pendingFile = ""
                        discardDialog.close()
                        backend.openFile(target)
                    }
                }
                Button {
                    id: saveAndOpenButton
                    text: qsTr("Save and open")
                    highlighted: true
                    Material.roundedScale: theme.radius
                    onClicked: {
                        if (backend.saveFile(editor.text)) {
                            let target = win.pendingFile
                            win.pendingFile = ""
                            discardDialog.close()
                            backend.openFile(target)
                        }
                    }
                    contentItem: Label {
                        text: saveAndOpenButton.text
                        font: saveAndOpenButton.font
                        color: theme.accentForeground
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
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

    Popup {
        id: help
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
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
                    { keys: "Ctrl+O", action: qsTr("Open opencode in the repository") },
                    { keys: "Ctrl+R", action: qsTr("Reload git status and file list") },
                    { keys: "Ctrl+Q", action: qsTr("Quit") },
                    { keys: "F1", action: qsTr("Show or hide the shortcuts") }
                ]
                delegate: RowLayout {
                    required property var modelData
                    spacing: 24

                    Label {
                        Layout.preferredWidth: 80
                        text: modelData.keys
                        color: theme.accent
                        font.bold: true
                    }
                    Label { text: modelData.action }
                }
            }
        }
    }
}
