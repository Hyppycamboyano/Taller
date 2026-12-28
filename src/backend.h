#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QProcess>
#include <QSettings>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <functional>
#include <memory>

class QEventLoopLocker;
class QNetworkAccessManager;
class QTemporaryDir;

// The app's state and work: the repository's files, the open file, git status
// and history, GitHub repositories, scripts and the asynchronous
// git/opencode/terminal/script actions. No GUI here so tests can drive it.
class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString repoPath READ repoPath NOTIFY repoChanged)
    Q_PROPERTY(QString repoName READ repoName NOTIFY repoChanged)
    Q_PROPERTY(bool repoValid READ repoValid NOTIFY repoChanged)
    Q_PROPERTY(QString branch READ branch NOTIFY stateChanged)
    Q_PROPERTY(QString upstream READ upstream NOTIFY stateChanged)
    Q_PROPERTY(int ahead READ ahead NOTIFY stateChanged)
    Q_PROPERTY(int behind READ behind NOTIFY stateChanged)
    Q_PROPERTY(QStringList files READ files NOTIFY filesChanged)
    Q_PROPERTY(QStringList scripts READ scripts NOTIFY filesChanged)
    Q_PROPERTY(QStringList changes READ changes NOTIFY changesChanged)
    Q_PROPERTY(QStringList changedPaths READ changedPaths NOTIFY changesChanged)
    Q_PROPERTY(QVariantList changeList READ changeList NOTIFY changesChanged)
    Q_PROPERTY(QStringList branches READ branches NOTIFY branchesChanged)
    Q_PROPERTY(QVariantList commits READ commits NOTIFY historyChanged)
    Q_PROPERTY(QString diffText READ diffText NOTIFY diffChanged)
    Q_PROPERTY(QString diffPath READ diffPath NOTIFY diffChanged)
    Q_PROPERTY(QVariantList diffLines READ diffLines NOTIFY diffChanged)
    Q_PROPERTY(QVariantList diffRows READ diffRows NOTIFY diffChanged)
    Q_PROPERTY(QString currentFile READ currentFile NOTIFY currentFileChanged)
    Q_PROPERTY(bool externalFile READ externalFile NOTIFY currentFileChanged)
    Q_PROPERTY(QString currentFileKind READ currentFileKind NOTIFY previewChanged)
    Q_PROPERTY(QString markupKind READ markupKind NOTIFY previewChanged)
    Q_PROPERTY(QString currentFileUrl READ currentFileUrl NOTIFY previewChanged)
    Q_PROPERTY(int fileRevision READ fileRevision NOTIFY previewChanged)
    Q_PROPERTY(bool diskChanged READ diskChanged NOTIFY diskChangedChanged)
    Q_PROPERTY(bool diskMissing READ diskMissing NOTIFY diskChangedChanged)
    Q_PROPERTY(int pdfPage READ pdfPage NOTIFY previewChanged)
    Q_PROPERTY(int pdfPageCount READ pdfPageCount NOTIFY previewChanged)
    Q_PROPERTY(QString pdfImageUrl READ pdfImageUrl NOTIFY previewChanged)
    Q_PROPERTY(bool pdfLoading READ pdfLoading NOTIFY previewChanged)
    Q_PROPERTY(QString pdfError READ pdfError NOTIFY previewChanged)
    Q_PROPERTY(int pdfRotation READ pdfRotation NOTIFY previewChanged)
    Q_PROPERTY(QVariantList pdfMatches READ pdfMatches NOTIFY pdfSearchChanged)
    Q_PROPERTY(bool pdfSearching READ pdfSearching NOTIFY pdfSearchChanged)
    Q_PROPERTY(int pdfMatchIndex READ pdfMatchIndex NOTIFY pdfSearchChanged)
    Q_PROPERTY(QVariantList searchResults READ searchResults NOTIFY searchChanged)
    Q_PROPERTY(bool searchRunning READ searchRunning NOTIFY searchChanged)
    Q_PROPERTY(QString searchError READ searchError NOTIFY searchChanged)
    Q_PROPERTY(QStringList conflictPaths READ conflictPaths NOTIFY changesChanged)
    Q_PROPERTY(bool mergeInProgress READ mergeInProgress NOTIFY stateChanged)
    Q_PROPERTY(bool hasStaged READ hasStaged NOTIFY changesChanged)
    Q_PROPERTY(QString commitDetailHash READ commitDetailHash NOTIFY commitDetailChanged)
    Q_PROPERTY(QString commitDetailText READ commitDetailText NOTIFY commitDetailChanged)
    Q_PROPERTY(QString fileContent READ fileContent NOTIFY fileContentChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString message READ message NOTIFY messageChanged)
    Q_PROPERTY(QString output READ output NOTIFY outputChanged)
    Q_PROPERTY(QString runningScript READ runningScript NOTIFY scriptChanged)
    Q_PROPERTY(bool scriptRunning READ scriptRunning NOTIFY scriptChanged)
    Q_PROPERTY(QStringList recentFiles READ recentFiles NOTIFY recentFilesChanged)
    Q_PROPERTY(int editorFontDelta READ editorFontDelta WRITE setEditorFontDelta NOTIFY editorFontChanged)
    Q_PROPERTY(QVariantMap savedUi READ savedUi CONSTANT)
    Q_PROPERTY(QString githubUser READ githubUser NOTIFY githubChanged)
    Q_PROPERTY(QString projectsDir READ projectsDir NOTIFY githubChanged)
    Q_PROPERTY(bool githubTokenSaved READ githubTokenSaved NOTIFY githubChanged)
    Q_PROPERTY(QVariantList githubRepos READ githubRepos NOTIFY githubChanged)
    Q_PROPERTY(bool githubLoading READ githubLoading NOTIFY githubChanged)
    Q_PROPERTY(QString githubError READ githubError NOTIFY githubChanged)
    Q_PROPERTY(bool cloning READ cloning NOTIFY cloneChanged)
    Q_PROPERTY(QString cloningRepo READ cloningRepo NOTIFY cloneChanged)

public:
    // Tests pass a temp repository; the app uses TALLER_REPO or the saved path,
    // starts without a repository otherwise, and remembers settings in
    // ~/.config/taller.
    explicit Backend(const QString &repoPath = {}, QObject *parent = nullptr);
    ~Backend() override;

    QString repoPath() const { return m_repoPath; }
    QString repoName() const { return m_repoName; }
    bool repoValid() const { return m_repoValid; }
    QString branch() const { return m_branch; }
    QString upstream() const { return m_upstream; }
    int ahead() const { return m_ahead; }
    int behind() const { return m_behind; }
    QStringList files() const { return m_files; }
    QStringList scripts() const { return m_scripts; }
    QStringList changes() const { return m_changes; }
    QStringList changedPaths() const { return m_changedPaths; }
    QVariantList changeList() const { return m_changeList; }
    QStringList branches() const { return m_branches; }
    QVariantList commits() const { return m_commits; }
    QString diffText() const { return m_diffText; }
    QString diffPath() const { return m_diffPath; }
    QVariantList diffLines() const { return m_diffLines; }
    QVariantList diffRows() const { return m_diffRows; }
    QString currentFile() const { return m_currentFile; }
    bool externalFile() const { return !m_externalPath.isEmpty(); }
    QString currentFileKind() const { return m_currentFileKind; }
    QString markupKind() const;
    QString currentFileUrl() const { return m_currentFileUrl; }
    int fileRevision() const { return m_fileRevision; }
    bool diskChanged() const { return m_diskChanged; }
    bool diskMissing() const { return m_diskMissing; }
    int pdfPage() const { return m_pdfPage; }
    int pdfPageCount() const { return m_pdfPageCount; }
    QString pdfImageUrl() const { return m_pdfImageUrl; }
    bool pdfLoading() const { return m_pdfLoading; }
    QString pdfError() const { return m_pdfError; }
    int pdfRotation() const { return m_pdfRotation; }
    QVariantList pdfMatches() const { return m_pdfMatches; }
    bool pdfSearching() const { return m_pdfSearching; }
    int pdfMatchIndex() const { return m_pdfMatchIndex; }
    QVariantList searchResults() const { return m_searchResults; }
    bool searchRunning() const { return m_searchRunning; }
    QString searchError() const { return m_searchError; }
    QStringList conflictPaths() const { return m_conflictPaths; }
    bool mergeInProgress() const { return m_mergeInProgress; }
    bool hasStaged() const { return m_hasStaged; }
    QString commitDetailHash() const { return m_commitDetailHash; }
    QString commitDetailText() const { return m_commitDetailText; }
    QString fileContent() const { return m_fileContent; }
    bool busy() const { return m_busyCount > 0; }
    QString message() const;
    QString output() const { return m_output; }
    QString runningScript() const { return m_runningScript; }
    bool scriptRunning() const { return m_scriptProcess != nullptr; }
    QStringList recentFiles() const { return m_recentFiles; }
    int editorFontDelta() const { return m_editorFontDelta; }
    QVariantMap savedUi() const;
    QString githubUser() const { return m_githubUser; }
    QString projectsDir() const { return m_projectsDir; }
    bool githubTokenSaved() const { return !m_githubToken.isEmpty(); }
    QVariantList githubRepos() const { return m_githubRepos; }
    bool githubLoading() const { return m_githubLoading; }
    QString githubError() const;
    bool cloning() const { return m_cloneProcess != nullptr; }
    QString cloningRepo() const { return m_cloningRepo; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void openFile(const QString &path);
    Q_INVOKABLE bool openPath(const QString &path);
    Q_INVOKABLE void reloadCurrent();
    Q_INVOKABLE void dismissDiskChange();
    Q_INVOKABLE void goToPdfPage(int page);
    Q_INVOKABLE void rotatePdfPage();
    Q_INVOKABLE void searchPdf(const QString &query);
    Q_INVOKABLE void selectPdfMatch(int index);
    Q_INVOKABLE void copyPdfPageText();
    Q_INVOKABLE bool saveFile(const QString &text);
    Q_INVOKABLE QString draftFor(const QString &path) const;
    Q_INVOKABLE bool hasDraft(const QString &path) const;
    Q_INVOKABLE void saveDraft(const QString &path, const QString &text);
    Q_INVOKABLE void discardDraft(const QString &path);
    Q_INVOKABLE bool createFile(const QString &path);
    Q_INVOKABLE bool renameFile(const QString &oldPath, const QString &newPath);
    Q_INVOKABLE bool deleteFile(const QString &path);
    Q_INVOKABLE bool discardFile(const QString &path);
    Q_INVOKABLE void stageFile(const QString &path);
    Q_INVOKABLE void unstageFile(const QString &path);
    Q_INVOKABLE void stageAll();
    Q_INVOKABLE void unstageAll();
    Q_INVOKABLE void showDiff(const QString &path);
    Q_INVOKABLE void searchRepository(const QString &query, bool matchCase);
    Q_INVOKABLE void commit(const QString &message);
    Q_INVOKABLE void commitAndPush(const QString &message);
    Q_INVOKABLE void push();
    Q_INVOKABLE void pull();
    Q_INVOKABLE void fetch();
    Q_INVOKABLE void checkoutBranch(const QString &name);
    Q_INVOKABLE void createBranch(const QString &name);
    Q_INVOKABLE QString conflictContent(const QString &path) const;
    Q_INVOKABLE void resolveConflict(const QString &path, const QString &strategy);
    Q_INVOKABLE void continueMerge();
    Q_INVOKABLE void abortMerge();
    Q_INVOKABLE void showCommit(const QString &hash);
    Q_INVOKABLE void closeCommit();
    Q_INVOKABLE void undoLastCommit();
    Q_INVOKABLE void amendCommit(const QString &message);
    Q_INVOKABLE QString renderMarkup(const QString &text, const QString &kind) const;
    Q_INVOKABLE void openAgent();
    Q_INVOKABLE void openAgentWithFile();
    Q_INVOKABLE void openTerminal();
    Q_INVOKABLE bool saveGithubSettings(const QString &user, const QString &token, const QString &projectsDir);
    Q_INVOKABLE void clearGithubToken();
    Q_INVOKABLE void fetchGithubRepos();
    Q_INVOKABLE void refreshGithubLocalState();
    Q_INVOKABLE void cloneRepository(const QString &fullName);
    Q_INVOKABLE bool openInBrowser(const QString &path);
    Q_INVOKABLE void runScript(const QString &path);
    Q_INVOKABLE void stopScript();
    Q_INVOKABLE void clearOutput();
    Q_INVOKABLE bool setRepoPath(const QString &path);
    Q_INVOKABLE void saveUi(const QVariantMap &state);
    Q_INVOKABLE QString languageFor(const QString &path) const;
    Q_INVOKABLE void setEditorFontDelta(int delta);
    Q_INVOKABLE QString defaultFileToOpen() const;
    // A second, independent buffer for the optional split view. It shares the
    // repository but not the main window's settings or open file.
    Q_INVOKABLE QObject *createSecondary();

signals:
    void stateChanged();
    void filesChanged();
    void changesChanged();
    void diffChanged();
    void currentFileChanged();
    void previewChanged();
    void diskChangedChanged();
    void pdfSearchChanged();
    void searchChanged();
    void commitDetailChanged();
    void fileContentChanged();
    void busyChanged();
    void messageChanged();
    void repoChanged();
    void branchesChanged();
    void historyChanged();
    void outputChanged();
    void scriptChanged();
    void scriptFinished(bool ok);
    void recentFilesChanged();
    void editorFontChanged();
    void githubChanged();
    void cloneChanged();
    void cloneFinished(const QString &fullName, const QString &path, bool ok, const QString &error);
    void operationFinished(const QString &operation, bool ok);

private:
    using GitDone = std::function<void(int exitCode, const QByteArray &out, const QString &err)>;
    void runGit(const QStringList &args, GitDone done);
    void runDiffFor(const QString &path, const std::function<void(const QString &)> &done);
    void refreshDiff();
    void parseStatus(const QString &text);
    void watchRepo();
    bool validRepo() const;
    bool validRelativePath(const QString &path, QString *clean = nullptr) const;
    void updateDerivedFiles();
    void rememberFile(const QString &path);
    void persistRecent();
    void loadRepoPrefs();
    void commitInternal(const QString &message, bool pushAfter);
    void openAgentWithPrompt(const QString &prompt);
    void finishScript(QProcess *process, QEventLoopLocker *locker, bool ok, const QString &error = {});
    void finishClone(QProcess *process, QEventLoopLocker *locker, bool ok, const QString &error = {});
    QNetworkAccessManager *network();
    void requestGithubPage(int generation, const QString &endpoint, int page, const QVariantList &accumulated);
    void setGithubError(const QString &source, const QStringList &args = {});
    void setMessage(const QString &source, const QStringList &args = {});
    void setDiff(const QString &path, const QString &text);
    void clearCurrentFile();
    QString currentFilePath() const;
    void watchCurrentFile();
    void checkCurrentFileOnDisk();
    void setDiskState(bool changed, bool missing);
    QString draftRoot() const;
    QString draftFileFor(const QString &path) const;
    void updateMergeState();
    void resetPdfState();
    void stopPdfProcess();
    void stopPdfAuxProcess();
    void startPdfPreview();
    void renderPdfPage(int page);
    void runPdfProcess(const QString &program, const QStringList &args, int generation,
                       std::function<void(int, const QByteArray &, const QString &)> done);
    void runPdfAuxProcess(const QString &program, const QStringList &args,
                          std::function<void(int, const QByteArray &, const QString &)> done);
    bool openExternalFile(const QString &fullPath, const QString &kind);

    QString m_repoPath;
    QString m_repoName;
    bool m_repoValid = false;
    QString m_branch;
    QString m_upstream;
    int m_ahead = 0;
    int m_behind = 0;
    QStringList m_files;
    QStringList m_scripts;
    QStringList m_changes;
    QStringList m_changedPaths;
    QVariantList m_changeList;
    QStringList m_untrackedPaths;
    QStringList m_branches;
    QVariantList m_commits;
    QString m_diffText;
    QString m_diffPath;
    QVariantList m_diffLines;
    QVariantList m_diffRows;
    QString m_currentFile;
    QString m_externalPath;
    QString m_currentFileKind = "none";
    QString m_currentFileUrl;
    int m_fileRevision = 0;
    bool m_diskChanged = false;
    bool m_diskMissing = false;
    QString m_diskStamp;
    QString m_watchedFilePath;
    QString m_watchedFileDir;
    QString m_fileContent;
    int m_previewGeneration = 0;
    int m_pdfPage = 0;
    int m_pdfPageCount = 0;
    QString m_pdfImageUrl;
    bool m_pdfLoading = false;
    QString m_pdfError;
    int m_pdfRotation = 0;
    QVariantList m_pdfMatches;
    bool m_pdfSearching = false;
    int m_pdfMatchIndex = -1;
    int m_pdfSearchGeneration = 0;
    QProcess *m_pdfProcess = nullptr;
    QEventLoopLocker *m_pdfLocker = nullptr;
    QProcess *m_pdfAuxProcess = nullptr;
    QEventLoopLocker *m_pdfAuxLocker = nullptr;
    std::unique_ptr<QTemporaryDir> m_pdfTempDir;
    int m_pdfRenderCounter = 0;
    QVariantList m_searchResults;
    bool m_searchRunning = false;
    QString m_searchError;
    int m_searchGeneration = 0;
    QStringList m_conflictPaths;
    bool m_mergeInProgress = false;
    bool m_hasStaged = false;
    QString m_commitDetailHash;
    QString m_commitDetailText;
    int m_commitGeneration = 0;
    QString m_messageSource;
    QStringList m_messageArgs;
    int m_busyCount = 0;
    int m_generation = 0;

    QProcess *m_scriptProcess = nullptr;
    QString m_runningScript;
    QString m_output;
    bool m_scriptStopped = false;

    QStringList m_recentFiles;
    QString m_lastFile;
    int m_editorFontDelta = 0;

    QNetworkAccessManager *m_network = nullptr;
    QString m_githubUser;
    QString m_githubToken;
    QString m_projectsDir;
    QVariantList m_githubRepos;
    bool m_githubLoading = false;
    QString m_githubErrorSource;
    QStringList m_githubErrorArgs;
    int m_githubGeneration = 0;
    QProcess *m_cloneProcess = nullptr;
    QString m_cloningRepo;
    QString m_cloningDest;
    QString m_cloneOutput;

    std::unique_ptr<QSettings> m_settings;

    QFileSystemWatcher m_watcher;
    QTimer m_watchTimer;
    QTimer m_currentWatchTimer;
};
