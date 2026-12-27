#include "backend.h"

#include <QCoreApplication>
#include <QDesktopServices>
#include <QDir>
#include <QEventLoopLocker>
#include <QFile>
#include <QFileInfo>
#include <QMimeDatabase>
#include <QMimeType>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QUrl>

namespace {

// Marks strings the Backend translates at read time, so a language switch
// re-renders the status line instead of keeping the old language.
const char *trSource(const char *source) {
    return source;
}

QString unquotePorcelainPath(QString path) {
    if (path.size() >= 2 && path.startsWith('"') && path.endsWith('"')) {
        QString unquoted;
        for (qsizetype i = 1; i < path.size() - 1; ++i) {
            if (path[i] == '\\' && i + 1 < path.size() - 1)
                ++i;
            unquoted += path[i];
        }
        return unquoted;
    }
    return path;
}

QString expandHome(QString path) {
    path = path.trimmed();
    if (path == "~" || path.startsWith("~/"))
        path = QDir::homePath() + path.mid(1);
    return QDir::cleanPath(path);
}

// Images and PDFs open in the preview surface instead of the text editor.
QString previewKindForFile(const QString &path) {
    const QMimeType mime = QMimeDatabase().mimeTypeForFile(QFileInfo(path));
    if (mime.name() == QLatin1String("application/pdf"))
        return QStringLiteral("pdf");
    if (mime.name().startsWith(QLatin1String("image/")))
        return QStringLiteral("image");
    return QStringLiteral("text");
}

} // namespace

Backend::Backend(const QString &repoPath, QObject *parent) : QObject(parent) {
    if (repoPath.isEmpty()) {
        m_settings = std::make_unique<QSettings>(QSettings::IniFormat, QSettings::UserScope, "taller", "taller");
        const QString env = qEnvironmentVariable("TALLER_REPO");
        m_repoPath = env.isEmpty()
            ? m_settings->value("repoPath", QDir::homePath() + "/Projects/web-profesor").toString()
            : env;
    } else {
        // Tests pass their own repository, so they never read or write the user's settings.
        m_repoPath = repoPath;
    }
    m_repoPath = expandHome(m_repoPath);
    m_repoName = QFileInfo(m_repoPath).fileName();
    loadRepoPrefs();

    // The repository is touched from outside too (a commit from opencode, a
    // push): watch git's own files and refresh when they change, never poll.
    m_watchTimer.setSingleShot(true);
    m_watchTimer.setInterval(300);
    connect(&m_watchTimer, &QTimer::timeout, this, &Backend::refresh);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this](const QString &) {
        watchRepo();
        m_watchTimer.start();
    });
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this](const QString &) {
        watchRepo();
        m_watchTimer.start();
    });
    watchRepo();
    refresh();
}

Backend::~Backend() {
    stopPdfProcess();
    if (m_scriptProcess) {
        m_scriptProcess->disconnect(this);
        m_scriptProcess->kill();
        m_scriptProcess->waitForFinished(1000);
    }
}

bool Backend::validRepo() const {
    return QFileInfo::exists(m_repoPath + "/.git");
}

bool Backend::validRelativePath(const QString &path, QString *clean) const {
    if (path.isEmpty() || QDir::isAbsolutePath(path))
        return false;
    const QString normalized = QDir::cleanPath(path);
    if (normalized == "." || normalized == ".." || normalized.startsWith("../") || normalized == "")
        return false;
    // Git's own directory is never an editable repository file.
    if (normalized == ".git" || normalized.startsWith(".git/"))
        return false;
    if (clean)
        *clean = normalized;
    return true;
}

void Backend::watchRepo() {
    if (!validRepo())
        return;
    const QString git = m_repoPath + "/.git";
    const QStringList wanted{git + "/HEAD", git + "/index", git + "/logs/HEAD"};
    for (const QString &path : wanted)
        if (QFileInfo::exists(path) && !m_watcher.files().contains(path))
            m_watcher.addPath(path);
    const QString refs = git + "/refs/heads";
    if (QFileInfo::exists(refs) && !m_watcher.directories().contains(refs))
        m_watcher.addPath(refs);
}

QString Backend::message() const {
    if (m_messageSource.isEmpty())
        return {};
    QString text = QCoreApplication::translate("Backend", m_messageSource.toUtf8().constData());
    for (int i = 0; i < m_messageArgs.size(); ++i)
        text.replace(QStringLiteral("%%1").arg(i + 1), m_messageArgs.at(i));
    return text;
}

void Backend::setMessage(const QString &source, const QStringList &args) {
    if (source == m_messageSource && args == m_messageArgs)
        return;
    m_messageSource = source;
    m_messageArgs = args;
    emit messageChanged();
}

QVariantMap Backend::savedUi() const {
    QVariantMap ui;
    ui["windowWidth"] = 1180;
    ui["windowHeight"] = 780;
    ui["windowX"] = -1;
    ui["windowY"] = -1;
    ui["sidebarWidth"] = 280;
    ui["changesHeight"] = 220;
    if (m_settings) {
        m_settings->beginGroup("ui");
        for (auto it = ui.begin(); it != ui.end(); ++it) {
            if (m_settings->contains(it.key()))
                it.value() = m_settings->value(it.key());
        }
        m_settings->endGroup();
    }
    return ui;
}

void Backend::saveUi(const QVariantMap &state) {
    if (!m_settings)
        return;
    m_settings->beginGroup("ui");
    for (auto it = state.begin(); it != state.end(); ++it)
        m_settings->setValue(it.key(), it.value());
    m_settings->endGroup();
    m_settings->sync();
}

void Backend::setEditorFontDelta(int delta) {
    delta = qBound(-6, delta, 20);
    if (delta == m_editorFontDelta)
        return;
    m_editorFontDelta = delta;
    if (m_settings) {
        m_settings->setValue("editorFontDelta", delta);
        m_settings->sync();
    }
    emit editorFontChanged();
}

void Backend::loadRepoPrefs() {
    m_recentFiles.clear();
    m_lastFile.clear();
    if (!m_settings)
        return;
    if (m_settings->value("recentRepo").toString() == m_repoPath) {
        m_recentFiles = m_settings->value("recentFiles").toStringList();
        m_lastFile = m_settings->value("lastFile").toString();
    }
    m_editorFontDelta = qBound(-6, m_settings->value("editorFontDelta", 0).toInt(), 20);
}

void Backend::persistRecent() {
    if (!m_settings)
        return;
    m_settings->setValue("recentRepo", m_repoPath);
    m_settings->setValue("recentFiles", m_recentFiles);
    m_settings->setValue("lastFile", m_lastFile);
    m_settings->sync();
}

void Backend::rememberFile(const QString &path) {
    m_lastFile = path;
    m_recentFiles.removeAll(path);
    m_recentFiles.prepend(path);
    while (m_recentFiles.size() > 8)
        m_recentFiles.removeLast();
    persistRecent();
    emit recentFilesChanged();
}

QString Backend::defaultFileToOpen() const {
    if (!m_lastFile.isEmpty() && m_files.contains(m_lastFile))
        return m_lastFile;
    const int readme = m_files.indexOf("README.md");
    if (readme >= 0)
        return m_files.at(readme);
    return m_files.value(0);
}

void Backend::setDiff(const QString &path, const QString &text) {
    if (path == m_diffPath && text == m_diffText)
        return;
    m_diffPath = path;
    m_diffText = text;
    emit diffChanged();
}

void Backend::runGit(const QStringList &args, GitDone done) {
    auto *process = new QProcess(this);
    process->setWorkingDirectory(m_repoPath);
    // Keep the app alive until git finishes, even if the window is closed.
    auto *locker = new QEventLoopLocker;
    ++m_busyCount;
    emit busyChanged();

    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process, locker, done](int code, QProcess::ExitStatus status) {
                const QByteArray out = process->readAllStandardOutput();
                const QString err = QString::fromUtf8(process->readAllStandardError()).trimmed();
                delete locker;
                process->deleteLater();
                if (--m_busyCount == 0)
                    emit busyChanged();
                done(status == QProcess::NormalExit ? code : -1, out, err);
            });
    connect(process, &QProcess::errorOccurred, this, [this, process, locker, done](QProcess::ProcessError error) {
        // A process that failed to start never emits finished; any other error
        // is followed by finished and handled there.
        if (error != QProcess::FailedToStart)
            return;
        delete locker;
        process->deleteLater();
        if (--m_busyCount == 0)
            emit busyChanged();
        done(-1, {}, QString::fromUtf8(trSource("Could not run git.")));
    });
    process->start("git", args);
}

void Backend::updateDerivedFiles() {
    QStringList next;
    for (const QString &path : m_files) {
        if (path.startsWith("scripts/") && (path.endsWith(".py") || path.endsWith(".sh")))
            next << path;
    }
    m_scripts = next;
}

void Backend::refresh() {
    const int generation = ++m_generation;
    if (!validRepo()) {
        const bool hadFiles = !m_files.isEmpty(), hadChanges = !m_changes.isEmpty();
        m_files.clear();
        m_scripts.clear();
        m_changes.clear();
        m_changedPaths.clear();
        m_changeList.clear();
        m_untrackedPaths.clear();
        if (hadFiles || hadChanges) {
            emit filesChanged();
            emit changesChanged();
        }
        setDiff({}, {});
        const bool hadState = !m_branch.isEmpty() || !m_upstream.isEmpty() || m_ahead != 0 || m_behind != 0
                              || !m_branches.isEmpty() || !m_commits.isEmpty();
        m_branch.clear();
        m_upstream.clear();
        m_ahead = m_behind = 0;
        m_branches.clear();
        m_commits.clear();
        if (hadState) {
            emit stateChanged();
            emit branchesChanged();
            emit historyChanged();
        }
        setMessage(trSource("Not a git repository: %1"), {m_repoPath});
        return;
    }
    watchRepo();

    runGit({"ls-files", "--cached", "--others", "--exclude-standard", "-z"}, [this, generation](int code, const QByteArray &out, const QString &) {
        if (code != 0 || generation != m_generation)
            return;
        const QStringList raw = QString::fromUtf8(out).split(QChar('\0'), Qt::SkipEmptyParts);
        QStringList list;
        list.reserve(raw.size());
        for (const QString &path : raw) {
            if (QFileInfo(m_repoPath + "/" + path).isFile())
                list << path;
        }
        list.removeDuplicates();
        list.sort();
        if (list != m_files) {
            m_files = list;
            updateDerivedFiles();
            emit filesChanged();
        }
    });
    runGit({"status", "--porcelain=v1", "-b", "--untracked-files=all"}, [this, generation](int code, const QByteArray &out, const QString &) {
        if (code != 0 || generation != m_generation)
            return;
        parseStatus(QString::fromUtf8(out));
    });
    refreshDiff();
    runGit({"branch", "--format=%(refname:short)"}, [this, generation](int code, const QByteArray &out, const QString &) {
        if (code != 0 || generation != m_generation)
            return;
        QStringList list = QString::fromUtf8(out).split('\n', Qt::SkipEmptyParts);
        for (QString &name : list)
            name = name.trimmed();
        list.sort();
        if (list != m_branches) {
            m_branches = list;
            emit branchesChanged();
        }
    });
    runGit({"log", "-n", "40", "--pretty=format:%h%x1f%s%x1f%an%x1f%ar"}, [this, generation](int code, const QByteArray &out, const QString &) {
        if (code != 0 || generation != m_generation)
            return;
        QVariantList list;
        const QString text = QString::fromUtf8(out);
        for (const QString &line : text.split('\n', Qt::SkipEmptyParts)) {
            const QStringList parts = line.split(QChar('\x1f'));
            if (parts.size() < 4)
                continue;
            QVariantMap entry;
            entry["hash"] = parts.at(0);
            entry["subject"] = parts.at(1);
            entry["author"] = parts.at(2);
            entry["date"] = parts.at(3);
            list << entry;
        }
        if (list != m_commits) {
            m_commits = list;
            emit historyChanged();
        }
    });
}

void Backend::parseStatus(const QString &text) {
    QString branch, upstream;
    int ahead = 0, behind = 0;
    QStringList changes, paths, untracked;
    QVariantList changeList;

    const QStringList lines = text.split('\n', Qt::SkipEmptyParts);
    for (QString line : lines) {
        if (line.endsWith('\r'))
            line.chop(1);
        if (line.startsWith("## ")) {
            QString head = line.mid(3);
            if (head.startsWith("No commits yet on ")) {
                branch = head.mid(QStringLiteral("No commits yet on ").size());
                continue;
            }
            const int bracket = head.indexOf(" [");
            if (bracket >= 0) {
                const QString track = head.mid(bracket + 2, head.size() - bracket - 3);
                const QStringList parts = track.split(',', Qt::SkipEmptyParts);
                for (const QString &part : parts) {
                    const QString p = part.trimmed();
                    if (p.startsWith("ahead "))
                        ahead = p.mid(6).toInt();
                    else if (p.startsWith("behind "))
                        behind = p.mid(7).toInt();
                }
                head = head.left(bracket);
            }
            const int dots = head.indexOf("...");
            if (dots >= 0) {
                branch = head.left(dots);
                upstream = head.mid(dots + 3);
            } else {
                branch = head;
            }
        } else if (line.size() >= 4) {
            const QString status = line.left(2);
            QString path = line.mid(3);
            if (path.contains(" -> "))
                path = path.mid(path.indexOf(" -> ") + 4);
            path = unquotePorcelainPath(path);
            changes << line;
            if (!path.isEmpty()) {
                paths << path;
                if (status == "??")
                    untracked << path;
                QVariantMap item;
                item["path"] = path;
                item["status"] = status.trimmed().isEmpty() ? QString("M") : status.trimmed();
                item["line"] = line;
                changeList << item;
            }
        }
    }

    if (branch != m_branch || upstream != m_upstream || ahead != m_ahead || behind != m_behind) {
        m_branch = branch;
        m_upstream = upstream;
        m_ahead = ahead;
        m_behind = behind;
        emit stateChanged();
    }
    m_untrackedPaths = untracked;
    if (changes != m_changes || paths != m_changedPaths || changeList != m_changeList) {
        m_changes = changes;
        m_changedPaths = paths;
        m_changeList = changeList;
        emit changesChanged();
    }
    if (!m_diffPath.isEmpty() && !m_changedPaths.contains(m_diffPath)) {
        m_diffPath.clear();
        emit diffChanged();
        refreshDiff();
    }
}

void Backend::runDiffFor(const QString &path, const std::function<void(const QString &)> &done) {
    if (m_untrackedPaths.contains(path)) {
        runGit({"diff", "--no-index", "--", "/dev/null", path},
               [done](int, const QByteArray &out, const QString &) { done(QString::fromUtf8(out)); });
        return;
    }
    runGit({"diff", "HEAD", "--", path}, [this, path, done](int code, const QByteArray &out, const QString &) {
        if (code == 0) {
            done(QString::fromUtf8(out));
            return;
        }
        runGit({"diff", "--", path}, [done](int, const QByteArray &fallback, const QString &) {
            done(QString::fromUtf8(fallback));
        });
    });
}

void Backend::refreshDiff() {
    const int generation = m_generation;
    if (m_diffPath.isEmpty()) {
        runGit({"diff", "HEAD"}, [this, generation](int code, const QByteArray &out, const QString &) {
            if (code == 0) {
                if (generation == m_generation && m_diffPath.isEmpty())
                    setDiff({}, QString::fromUtf8(out));
                return;
            }
            runGit({"diff"}, [this, generation](int fallbackCode, const QByteArray &fallback, const QString &) {
                if (fallbackCode == 0 && generation == m_generation && m_diffPath.isEmpty())
                    setDiff({}, QString::fromUtf8(fallback));
            });
        });
        return;
    }
    const QString path = m_diffPath;
    runDiffFor(path, [this, path, generation](const QString &text) {
        if (generation == m_generation && m_diffPath == path)
            setDiff(path, text);
    });
}

void Backend::showDiff(const QString &path) {
    if (path.isEmpty()) {
        if (!m_diffPath.isEmpty()) {
            m_diffPath.clear();
            emit diffChanged();
        }
        refreshDiff();
        return;
    }
    QString clean;
    if (!validRelativePath(path, &clean)) {
        setMessage(trSource("Invalid path: %1"), {path});
        return;
    }
    if (!m_changedPaths.contains(clean)) {
        setMessage(trSource("No changes in %1."), {clean});
        return;
    }
    if (m_diffPath != clean) {
        m_diffPath = clean;
        m_diffText.clear();
        emit diffChanged();
    }
    refreshDiff();
}

void Backend::openFile(const QString &path) {
    QString clean;
    if (!validRelativePath(path, &clean)) {
        setMessage(trSource("Invalid path: %1"), {path});
        return;
    }
    const QString full = m_repoPath + "/" + clean;
    QFile file(full);
    if (!file.open(QIODevice::ReadOnly)) {
        setMessage(trSource("Could not read %1"), {clean});
        return;
    }
    const QString kind = previewKindForFile(full);
    QByteArray data;
    if (kind == "text") {
        data = file.readAll();
        if (data.contains('\0')) {
            setMessage(trSource("Binary files cannot be edited."));
            return;
        }
    }
    stopPdfProcess();
    ++m_previewGeneration;
    resetPdfState();
    const bool changedFile = clean != m_currentFile || kind != m_currentFileKind;
    m_currentFile = clean;
    m_currentFileKind = kind;
    m_currentFileUrl = QUrl::fromLocalFile(full).toString();
    ++m_fileRevision;
    m_fileContent = kind == "text" ? QString::fromUtf8(data) : QString();
    rememberFile(clean);
    if (changedFile)
        emit currentFileChanged();
    emit fileContentChanged();
    emit previewChanged();
    setMessage({});
    if (kind == "pdf")
        startPdfPreview();
}

void Backend::clearCurrentFile() {
    stopPdfProcess();
    ++m_previewGeneration;
    resetPdfState();
    const bool hadFile = !m_currentFile.isEmpty() || m_currentFileKind != "none";
    m_currentFile.clear();
    m_currentFileKind = "none";
    m_currentFileUrl.clear();
    ++m_fileRevision;
    m_fileContent.clear();
    if (hadFile)
        emit currentFileChanged();
    emit fileContentChanged();
    emit previewChanged();
}

void Backend::reloadCurrent() {
    if (m_currentFile.isEmpty())
        return;
    const QString full = m_repoPath + "/" + m_currentFile;
    QFile file(full);
    if (!file.open(QIODevice::ReadOnly)) {
        // The file may be gone after a branch switch, pull or script.
        clearCurrentFile();
        return;
    }
    if (m_currentFileKind != "text") {
        stopPdfProcess();
        ++m_previewGeneration;
        resetPdfState();
        m_currentFileUrl = QUrl::fromLocalFile(full).toString();
        ++m_fileRevision;
        emit previewChanged();
        if (m_currentFileKind == "pdf")
            startPdfPreview();
        return;
    }
    const QByteArray data = file.readAll();
    if (data.contains('\0'))
        return;
    const QString text = QString::fromUtf8(data);
    if (text != m_fileContent) {
        m_fileContent = text;
        emit fileContentChanged();
    }
}

bool Backend::saveFile(const QString &text) {
    if (m_currentFile.isEmpty()) {
        setMessage(trSource("No file is open."));
        return false;
    }
    if (m_currentFileKind != "text") {
        setMessage(trSource("This file cannot be edited."));
        return false;
    }
    const QString full = m_repoPath + "/" + m_currentFile;
    QSaveFile file(full);
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly)) {
        setMessage(trSource("Could not save %1: %2"), {m_currentFile, file.errorString()});
        return false;
    }
    const QByteArray data = text.toUtf8();
    if (file.write(data) != data.size() || !file.commit()) {
        setMessage(trSource("Could not save %1: %2"), {m_currentFile, file.errorString()});
        return false;
    }
    m_fileContent = text;
    emit fileContentChanged();
    setMessage(trSource("Saved %1"), {m_currentFile});
    refresh();
    return true;
}

void Backend::resetPdfState() {
    m_pdfPage = 0;
    m_pdfPageCount = 0;
    m_pdfImageUrl.clear();
    m_pdfLoading = false;
    m_pdfError.clear();
    m_pdfTempDir.reset();
    m_pdfRenderCounter = 0;
}

void Backend::stopPdfProcess() {
    if (m_pdfProcess) {
        QProcess *process = m_pdfProcess;
        m_pdfProcess = nullptr;
        process->disconnect(this);
        process->kill();
        process->deleteLater();
    }
    if (m_pdfLocker) {
        delete m_pdfLocker;
        m_pdfLocker = nullptr;
    }
}

void Backend::runPdfProcess(const QString &program, const QStringList &args, int generation,
                            std::function<void(int, const QByteArray &, const QString &)> done) {
    auto *process = new QProcess(this);
    m_pdfProcess = process;
    m_pdfLocker = new QEventLoopLocker;
    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process, generation, done](int code, QProcess::ExitStatus status) {
                const QByteArray out = process->readAllStandardOutput();
                const QString err = QString::fromUtf8(process->readAllStandardError()).trimmed();
                if (m_pdfProcess == process) {
                    m_pdfProcess = nullptr;
                    delete m_pdfLocker;
                    m_pdfLocker = nullptr;
                }
                process->deleteLater();
                if (generation != m_previewGeneration)
                    return;
                done(status == QProcess::NormalExit ? code : -1, out, err);
            });
    connect(process, &QProcess::errorOccurred, this, [this, process, generation, done](QProcess::ProcessError error) {
        // A process that failed to start never emits finished.
        if (error != QProcess::FailedToStart)
            return;
        const QString message = process->errorString();
        if (m_pdfProcess == process) {
            m_pdfProcess = nullptr;
            delete m_pdfLocker;
            m_pdfLocker = nullptr;
        }
        process->deleteLater();
        if (generation != m_previewGeneration)
            return;
        done(-1, {}, message);
    });
    process->start(program, args);
}

void Backend::startPdfPreview() {
    stopPdfProcess();
    const int generation = ++m_previewGeneration;
    resetPdfState();
    if (m_currentFile.isEmpty() || m_currentFileKind != "pdf")
        return;
    if (QStandardPaths::findExecutable("pdfinfo").isEmpty()
        || QStandardPaths::findExecutable("pdftoppm").isEmpty()) {
        m_pdfError = tr("PDF preview needs pdfinfo and pdftoppm from poppler.");
        emit previewChanged();
        return;
    }
    m_pdfLoading = true;
    emit previewChanged();
    const QString full = m_repoPath + "/" + m_currentFile;
    runPdfProcess("pdfinfo", {full}, generation,
                  [this, generation](int code, const QByteArray &out, const QString &err) {
                      if (generation != m_previewGeneration)
                          return;
                      if (code != 0) {
                          m_pdfLoading = false;
                          m_pdfError = tr("Could not read the PDF: %1")
                                           .arg(err.isEmpty() ? tr("unknown error") : err);
                          emit previewChanged();
                          return;
                      }
                      static const QRegularExpression pagesPattern(QStringLiteral("^Pages:\\s*(\\d+)"),
                                                                   QRegularExpression::MultilineOption);
                      const QRegularExpressionMatch match = pagesPattern.match(QString::fromUtf8(out));
                      const int pages = match.hasMatch() ? match.captured(1).toInt() : 0;
                      if (pages <= 0) {
                          m_pdfLoading = false;
                          m_pdfError = tr("The PDF has no pages.");
                          emit previewChanged();
                          return;
                      }
                      m_pdfPageCount = pages;
                      m_pdfLoading = false;
                      renderPdfPage(0);
                  });
}

void Backend::renderPdfPage(int page) {
    if (m_currentFileKind != "pdf" || m_pdfPageCount <= 0)
        return;
    page = qBound(0, page, m_pdfPageCount - 1);
    stopPdfProcess();
    const int generation = ++m_previewGeneration;
    m_pdfPage = page;
    m_pdfImageUrl.clear();
    m_pdfError.clear();
    m_pdfLoading = true;
    emit previewChanged();
    if (QStandardPaths::findExecutable("pdftoppm").isEmpty()) {
        m_pdfLoading = false;
        m_pdfError = tr("PDF preview needs pdftoppm from poppler.");
        emit previewChanged();
        return;
    }
    if (!m_pdfTempDir || !m_pdfTempDir->isValid()) {
        m_pdfTempDir = std::make_unique<QTemporaryDir>(QDir::tempPath() + "/taller-pdf-XXXXXX");
        if (!m_pdfTempDir->isValid()) {
            m_pdfLoading = false;
            m_pdfError = tr("Could not create a temporary folder for the PDF preview.");
            emit previewChanged();
            return;
        }
    }
    const QString full = m_repoPath + "/" + m_currentFile;
    const QString base = m_pdfTempDir->filePath(
        QStringLiteral("page-%1-%2").arg(page + 1).arg(++m_pdfRenderCounter));
    const QString pngPath = base + ".png";
    runPdfProcess("pdftoppm",
                  {"-png", "-singlefile", "-r", "144", "-f", QString::number(page + 1),
                   "-l", QString::number(page + 1), full, base},
                  generation,
                  [this, generation, page, pngPath](int code, const QByteArray &, const QString &err) {
                      if (generation != m_previewGeneration)
                          return;
                      m_pdfLoading = false;
                      if (code != 0 || !QFileInfo::exists(pngPath)) {
                          m_pdfImageUrl.clear();
                          m_pdfError = tr("Could not render page %1: %2")
                                           .arg(page + 1)
                                           .arg(err.isEmpty() ? tr("unknown error") : err);
                          emit previewChanged();
                          return;
                      }
                      m_pdfImageUrl = QUrl::fromLocalFile(pngPath).toString();
                      emit previewChanged();
                  });
}

void Backend::goToPdfPage(int page) {
    if (m_currentFileKind != "pdf" || m_pdfPageCount <= 0)
        return;
    const int target = qBound(0, page, m_pdfPageCount - 1);
    if (target == m_pdfPage && (m_pdfLoading || !m_pdfImageUrl.isEmpty()))
        return;
    renderPdfPage(target);
}

bool Backend::createFile(const QString &path) {
    if (!validRepo())
        return false;
    QString clean;
    if (!validRelativePath(path, &clean)) {
        setMessage(trSource("Invalid path: %1"), {path});
        return false;
    }
    const QString full = m_repoPath + "/" + clean;
    if (QFileInfo::exists(full)) {
        setMessage(trSource("Already exists: %1"), {clean});
        return false;
    }
    if (!QDir().mkpath(QFileInfo(full).absolutePath())) {
        setMessage(trSource("Could not create %1"), {clean});
        return false;
    }
    QSaveFile file(full);
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly) || !file.commit()) {
        setMessage(trSource("Could not create %1"), {clean});
        return false;
    }
    setMessage(trSource("Created %1"), {clean});
    refresh();
    return true;
}

bool Backend::renameFile(const QString &oldPath, const QString &newPath) {
    if (!validRepo())
        return false;
    QString from, to;
    if (!validRelativePath(oldPath, &from) || !validRelativePath(newPath, &to)) {
        setMessage(trSource("Invalid path: %1"), {oldPath + " → " + newPath});
        return false;
    }
    const QString fromFull = m_repoPath + "/" + from;
    const QString toFull = m_repoPath + "/" + to;
    if (!QFileInfo(fromFull).isFile()) {
        setMessage(trSource("Could not read %1"), {from});
        return false;
    }
    if (from == to)
        return true;
    if (QFileInfo::exists(toFull)) {
        setMessage(trSource("Already exists: %1"), {to});
        return false;
    }
    if (!QDir().mkpath(QFileInfo(toFull).absolutePath())) {
        setMessage(trSource("Could not rename %1 to %2"), {from, to});
        return false;
    }
    if (!QFile::rename(fromFull, toFull)) {
        setMessage(trSource("Could not rename %1 to %2"), {from, to});
        return false;
    }
    for (QString &recent : m_recentFiles)
        if (recent == from)
            recent = to;
    if (m_lastFile == from)
        m_lastFile = to;
    persistRecent();
    emit recentFilesChanged();
    if (m_currentFile == from) {
        m_currentFile = to;
        m_currentFileUrl = QUrl::fromLocalFile(toFull).toString();
        ++m_fileRevision;
        emit currentFileChanged();
        if (m_currentFileKind == "pdf")
            startPdfPreview();
        else
            emit previewChanged();
    }
    setMessage(trSource("Renamed %1 to %2"), {from, to});
    refresh();
    return true;
}

bool Backend::deleteFile(const QString &path) {
    if (!validRepo())
        return false;
    QString clean;
    if (!validRelativePath(path, &clean)) {
        setMessage(trSource("Invalid path: %1"), {path});
        return false;
    }
    const QString full = m_repoPath + "/" + clean;
    if (!QFileInfo(full).isFile()) {
        setMessage(trSource("Could not read %1"), {clean});
        return false;
    }
    if (!QFile::remove(full)) {
        setMessage(trSource("Could not delete %1"), {clean});
        return false;
    }
    m_recentFiles.removeAll(clean);
    if (m_lastFile == clean)
        m_lastFile.clear();
    persistRecent();
    emit recentFilesChanged();
    if (m_currentFile == clean)
        clearCurrentFile();
    setMessage(trSource("Deleted %1"), {clean});
    refresh();
    return true;
}

bool Backend::discardFile(const QString &path) {
    if (!validRepo())
        return false;
    QString clean;
    if (!validRelativePath(path, &clean)) {
        setMessage(trSource("Invalid path: %1"), {path});
        return false;
    }
    if (!m_changedPaths.contains(clean)) {
        setMessage(trSource("No changes in %1."), {clean});
        return false;
    }
    const QString full = m_repoPath + "/" + clean;
    if (m_untrackedPaths.contains(clean) || !QFileInfo::exists(m_repoPath + "/.git/HEAD")) {
        if (!QFileInfo::exists(full) || QFile::remove(full)) {
            m_recentFiles.removeAll(clean);
            if (m_lastFile == clean)
                m_lastFile.clear();
            persistRecent();
            emit recentFilesChanged();
            if (m_currentFile == clean)
                clearCurrentFile();
            setMessage(trSource("Discarded changes in %1"), {clean});
            refresh();
            return true;
        }
        setMessage(trSource("Could not discard changes in %1"), {clean});
        return false;
    }
    runGit({"restore", "--source=HEAD", "--staged", "--worktree", "--", clean}, [this, clean](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(trSource("Could not discard changes in %1: %2"), {clean, err});
            return;
        }
        setMessage(trSource("Discarded changes in %1"), {clean});
        if (m_currentFile == clean)
            reloadCurrent();
        refresh();
    });
    return true;
}

void Backend::commitInternal(const QString &message, bool pushAfter) {
    const QString text = message.trimmed();
    if (text.isEmpty()) {
        setMessage(trSource("Write a commit message."));
        emit operationFinished("commit", false);
        return;
    }
    if (m_changes.isEmpty()) {
        setMessage(trSource("There are no changes to commit."));
        emit operationFinished("commit", false);
        return;
    }
    setMessage(trSource("Committing changes…"));
    runGit({"add", "-A"}, [this, text, pushAfter](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(trSource("git add failed: %1"), {err});
            emit operationFinished("commit", false);
            return;
        }
        runGit({"commit", "-m", text}, [this, text, pushAfter](int commitCode, const QByteArray &, const QString &commitErr) {
            if (commitCode != 0) {
                setMessage(trSource("Commit failed: %1"), {commitErr});
                emit operationFinished("commit", false);
                return;
            }
            setMessage(trSource("Committed: %1"), {text});
            emit operationFinished("commit", true);
            refresh();
            if (pushAfter)
                push();
        });
    });
}

void Backend::commit(const QString &message) {
    commitInternal(message, false);
}

void Backend::commitAndPush(const QString &message) {
    commitInternal(message, true);
}

void Backend::push() {
    if (!validRepo()) {
        setMessage(trSource("Not a git repository: %1"), {m_repoPath});
        emit operationFinished("push", false);
        return;
    }
    setMessage(trSource("Pushing changes…"));
    runGit({"push"}, [this](int code, const QByteArray &out, const QString &err) {
        if (code != 0) {
            const QString detail = err.isEmpty() ? QString::fromUtf8(out).trimmed() : err;
            setMessage(trSource("Push failed: %1"), {detail});
        } else {
            setMessage(trSource("Changes pushed to GitHub."));
        }
        emit operationFinished("push", code == 0);
        refresh();
    });
}

void Backend::pull() {
    if (!validRepo()) {
        setMessage(trSource("Not a git repository: %1"), {m_repoPath});
        emit operationFinished("pull", false);
        return;
    }
    setMessage(trSource("Pulling changes…"));
    runGit({"pull", "--ff-only"}, [this](int code, const QByteArray &out, const QString &err) {
        if (code != 0) {
            const QString detail = err.isEmpty() ? QString::fromUtf8(out).trimmed() : err;
            setMessage(trSource("Pull failed: %1"), {detail});
        } else {
            setMessage(trSource("Changes pulled."));
            reloadCurrent();
        }
        emit operationFinished("pull", code == 0);
        refresh();
    });
}

void Backend::fetch() {
    if (!validRepo()) {
        setMessage(trSource("Not a git repository: %1"), {m_repoPath});
        emit operationFinished("fetch", false);
        return;
    }
    setMessage(trSource("Fetching from GitHub…"));
    runGit({"fetch", "--prune"}, [this](int code, const QByteArray &out, const QString &err) {
        if (code != 0) {
            const QString detail = err.isEmpty() ? QString::fromUtf8(out).trimmed() : err;
            setMessage(trSource("Fetch failed: %1"), {detail});
        } else {
            setMessage(trSource("Remote changes checked."));
        }
        emit operationFinished("fetch", code == 0);
        refresh();
    });
}

void Backend::checkoutBranch(const QString &name) {
    if (!validRepo())
        return;
    const QString branchName = name.trimmed();
    if (branchName.isEmpty() || branchName.startsWith('-')) {
        setMessage(trSource("Invalid branch name: %1"), {name});
        emit operationFinished("checkout", false);
        return;
    }
    setMessage(trSource("Switching to %1…"), {branchName});
    runGit({"switch", branchName}, [this, branchName](int code, const QByteArray &out, const QString &err) {
        if (code != 0) {
            const QString detail = err.isEmpty() ? QString::fromUtf8(out).trimmed() : err;
            setMessage(trSource("Could not switch branch: %1"), {detail});
        } else {
            setMessage(trSource("On branch %1"), {branchName});
            reloadCurrent();
        }
        emit operationFinished("checkout", code == 0);
        refresh();
    });
}

void Backend::createBranch(const QString &name) {
    if (!validRepo())
        return;
    const QString branchName = name.trimmed();
    if (branchName.isEmpty() || branchName.startsWith('-')) {
        setMessage(trSource("Invalid branch name: %1"), {name});
        emit operationFinished("branch", false);
        return;
    }
    setMessage(trSource("Creating branch %1…"), {branchName});
    runGit({"switch", "-c", branchName}, [this, branchName](int code, const QByteArray &out, const QString &err) {
        if (code != 0) {
            const QString detail = err.isEmpty() ? QString::fromUtf8(out).trimmed() : err;
            setMessage(trSource("Could not create branch: %1"), {detail});
        } else {
            setMessage(trSource("Created branch %1"), {branchName});
        }
        emit operationFinished("branch", code == 0);
        refresh();
    });
}

void Backend::openAgent() {
    openAgentWithPrompt({});
}

void Backend::openAgentWithFile() {
    if (m_currentFile.isEmpty()) {
        setMessage(trSource("No file is open."));
        return;
    }
    openAgentWithPrompt(tr("Work on the file %1. Read it and help me with the changes I need.").arg(m_currentFile));
}

void Backend::openAgentWithPrompt(const QString &prompt) {
    if (QStandardPaths::findExecutable("opencode").isEmpty()) {
        setMessage(trSource("opencode was not found in PATH."));
        return;
    }
    if (!QFileInfo(m_repoPath).isDir()) {
        setMessage(trSource("The repository does not exist: %1"), {m_repoPath});
        return;
    }
    QStringList command{"opencode"};
    if (!prompt.trimmed().isEmpty())
        command << "--prompt" << prompt.trimmed();
    command << m_repoPath;
    bool ok = false;
    const QString terminal = QStandardPaths::findExecutable("xdg-terminal-exec");
    if (!terminal.isEmpty()) {
        QStringList args{"--dir=" + m_repoPath, "--title=Taller"};
        args << command;
        ok = QProcess::startDetached(terminal, args);
    } else if (const QString foot = QStandardPaths::findExecutable("foot"); !foot.isEmpty()) {
        QStringList args{"-D", m_repoPath, "-T", "Taller"};
        args << command;
        ok = QProcess::startDetached(foot, args);
    }
    if (!ok) {
        setMessage(trSource("Could not open a terminal for opencode."));
        return;
    }
    setMessage(trSource("Opening opencode in %1…"), {m_repoPath});
}

void Backend::openTerminal() {
    if (!QFileInfo(m_repoPath).isDir()) {
        setMessage(trSource("The repository does not exist: %1"), {m_repoPath});
        return;
    }
    bool ok = false;
    const QString terminal = QStandardPaths::findExecutable("xdg-terminal-exec");
    if (!terminal.isEmpty()) {
        ok = QProcess::startDetached(terminal, {"--dir=" + m_repoPath, "--title=Taller"});
    } else if (const QString foot = QStandardPaths::findExecutable("foot"); !foot.isEmpty()) {
        ok = QProcess::startDetached(foot, {"-D", m_repoPath, "-T", "Taller"});
    }
    if (!ok) {
        setMessage(trSource("Could not open a terminal."));
        return;
    }
    setMessage(trSource("Opening a terminal in %1…"), {m_repoPath});
}

bool Backend::openInBrowser(const QString &path) {
    QString clean;
    const QString wanted = path.isEmpty() ? m_currentFile : path;
    if (!validRelativePath(wanted, &clean)) {
        setMessage(trSource("No file to preview."));
        return false;
    }
    const QString full = m_repoPath + "/" + clean;
    if (!QFileInfo(full).isFile()) {
        setMessage(trSource("Could not read %1"), {clean});
        return false;
    }
    if (!QDesktopServices::openUrl(QUrl::fromLocalFile(full))) {
        setMessage(trSource("Could not open %1 in the browser."), {clean});
        return false;
    }
    setMessage(trSource("Opening %1 in the browser…"), {clean});
    return true;
}

void Backend::runScript(const QString &path) {
    if (m_scriptProcess) {
        setMessage(trSource("A script is already running."));
        return;
    }
    QString clean;
    if (!validRelativePath(path, &clean) || !m_scripts.contains(clean)) {
        setMessage(trSource("Script not found: %1"), {path});
        return;
    }
    const QString interpreter = clean.endsWith(".py") ? "python3" : "bash";
    if (QStandardPaths::findExecutable(interpreter).isEmpty()) {
        setMessage(trSource("Could not run %1: %2 was not found in PATH."), {clean, interpreter});
        return;
    }

    m_output.clear();
    m_scriptStopped = false;
    emit outputChanged();
    auto *process = new QProcess(this);
    auto *locker = new QEventLoopLocker;
    m_scriptProcess = process;
    m_runningScript = clean;
    emit scriptChanged();
    setMessage(trSource("Running %1…"), {clean});

    process->setWorkingDirectory(m_repoPath);
    process->setProcessChannelMode(QProcess::MergedChannels);
    // Python buffers stdout when it is not a terminal; scripts should show
    // their progress in the output panel while they run.
    QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
    environment.insert("PYTHONUNBUFFERED", "1");
    process->setProcessEnvironment(environment);
    connect(process, &QProcess::readyReadStandardOutput, this, [this, process] {
        const QByteArray data = process->readAllStandardOutput();
        if (!data.isEmpty()) {
            m_output += QString::fromUtf8(data);
            emit outputChanged();
        }
    });
    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process, locker](int code, QProcess::ExitStatus status) {
                const QByteArray rest = process->readAllStandardOutput();
                if (!rest.isEmpty()) {
                    m_output += QString::fromUtf8(rest);
                    emit outputChanged();
                }
                finishScript(process, locker, code == 0 && status == QProcess::NormalExit);
            });
    connect(process, &QProcess::errorOccurred, this, [this, process, locker](QProcess::ProcessError error) {
        // A process that failed to start never emits finished; any other error
        // is followed by finished and handled there.
        if (error != QProcess::FailedToStart)
            return;
        finishScript(process, locker, false, process->errorString());
    });
    process->start(interpreter, {clean});
}

void Backend::finishScript(QProcess *process, QEventLoopLocker *locker, bool ok, const QString &error) {
    const QString name = m_runningScript;
    const bool stopped = m_scriptStopped;
    m_scriptStopped = false;
    m_scriptProcess = nullptr;
    m_runningScript.clear();
    delete locker;
    process->deleteLater();
    if (!error.isEmpty())
        setMessage(trSource("Script failed: %1"), {error});
    else if (stopped)
        setMessage(trSource("Script stopped: %1"), {name});
    else if (ok)
        setMessage(trSource("Script finished: %1"), {name});
    else
        setMessage(trSource("Script failed: %1"), {name});
    emit scriptChanged();
    emit scriptFinished(ok);
    // A script usually writes generated pages, so the file list and git
    // status have to follow it.
    refresh();
}

void Backend::stopScript() {
    if (!m_scriptProcess)
        return;
    m_scriptStopped = true;
    m_scriptProcess->kill();
}

void Backend::clearOutput() {
    if (m_output.isEmpty())
        return;
    m_output.clear();
    emit outputChanged();
}

bool Backend::setRepoPath(const QString &path) {
    const QString clean = expandHome(path);
    if (clean.isEmpty()) {
        setMessage(trSource("Write a repository path."));
        return false;
    }
    if (!QFileInfo::exists(clean + "/.git")) {
        setMessage(trSource("Not a git repository: %1"), {clean});
        return false;
    }
    if (clean == m_repoPath) {
        setMessage({});
        return true;
    }
    if (m_scriptProcess)
        stopScript();
    stopPdfProcess();
    ++m_previewGeneration;
    resetPdfState();

    const QStringList watched = m_watcher.files() + m_watcher.directories();
    if (!watched.isEmpty())
        m_watcher.removePaths(watched);

    m_repoPath = clean;
    m_repoName = QFileInfo(clean).fileName();
    m_branch.clear();
    m_upstream.clear();
    m_ahead = m_behind = 0;
    m_files.clear();
    m_scripts.clear();
    m_changes.clear();
    m_changedPaths.clear();
    m_changeList.clear();
    m_untrackedPaths.clear();
    m_branches.clear();
    m_commits.clear();
    m_diffText.clear();
    m_diffPath.clear();
    m_currentFile.clear();
    m_currentFileKind = "none";
    m_currentFileUrl.clear();
    ++m_fileRevision;
    m_fileContent.clear();
    if (m_settings) {
        m_settings->setValue("repoPath", clean);
        m_settings->sync();
    }
    loadRepoPrefs();
    watchRepo();

    emit repoChanged();
    emit stateChanged();
    emit filesChanged();
    emit changesChanged();
    emit branchesChanged();
    emit historyChanged();
    emit diffChanged();
    emit currentFileChanged();
    emit previewChanged();
    emit fileContentChanged();
    emit recentFilesChanged();
    emit editorFontChanged();
    setMessage({});
    refresh();
    return true;
}

QString Backend::readAvisos() const {
    QFile file(m_repoPath + "/avisos/avisos.txt");
    if (!file.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(file.readAll());
}

bool Backend::saveAvisos(const QString &text) {
    if (!validRepo()) {
        setMessage(trSource("Not a git repository: %1"), {m_repoPath});
        return false;
    }
    const QString relative = QStringLiteral("avisos/avisos.txt");
    const QString full = m_repoPath + "/" + relative;
    if (!QDir().mkpath(QFileInfo(full).absolutePath())) {
        setMessage(trSource("Could not save %1: %2"), {relative, QStringLiteral("avisos")});
        return false;
    }
    QSaveFile file(full);
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly)) {
        setMessage(trSource("Could not save %1: %2"), {relative, file.errorString()});
        return false;
    }
    const QByteArray data = text.toUtf8();
    if (file.write(data) != data.size() || !file.commit()) {
        setMessage(trSource("Could not save %1: %2"), {relative, file.errorString()});
        return false;
    }
    if (m_currentFile == relative)
        reloadCurrent();
    setMessage(trSource("Saved %1"), {relative});
    refresh();
    return true;
}

QString Backend::languageFor(const QString &path) const {
    const QString suffix = QFileInfo(path).suffix().toLower();
    if (suffix == "html" || suffix == "htm")
        return "html";
    if (suffix == "xml" || suffix == "svg")
        return "xml";
    if (suffix == "css")
        return "css";
    if (suffix == "js" || suffix == "mjs" || suffix == "cjs" || suffix == "jsx" || suffix == "ts" || suffix == "tsx")
        return "js";
    if (suffix == "json")
        return "json";
    if (suffix == "py")
        return "python";
    if (suffix == "sh" || suffix == "bash" || suffix == "zsh")
        return "shell";
    if (suffix == "md" || suffix == "markdown")
        return "markdown";
    if (suffix == "diff" || suffix == "patch")
        return "diff";
    return "text";
}
