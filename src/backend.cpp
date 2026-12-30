#include "backend.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDesktopServices>
#include <QDir>
#include <QEventLoopLocker>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMimeDatabase>
#include <QMimeType>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTextDocument>
#include <QTextStream>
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

QString markupKindForFile(const QString &path, const QString &fileKind) {
    if (fileKind != QLatin1String("text"))
        return {};
    const QString suffix = QFileInfo(path).suffix().toLower();
    if (suffix == QLatin1String("md") || suffix == QLatin1String("markdown"))
        return QStringLiteral("markdown");
    if (suffix == QLatin1String("html") || suffix == QLatin1String("htm"))
        return QStringLiteral("html");
    return {};
}

bool conflictStatus(const QString &status) {
    static const QStringList conflicts{"DD", "AU", "UD", "UA", "DU", "AA", "UU"};
    return conflicts.contains(status);
}

bool isDiffHeader(const QString &line) {
    return line.startsWith(QLatin1String("diff --git ")) || line.startsWith(QLatin1String("index "))
           || line.startsWith(QLatin1String("--- ")) || line.startsWith(QLatin1String("+++ "))
           || line.startsWith(QLatin1String("new file mode")) || line.startsWith(QLatin1String("deleted file mode"))
           || line.startsWith(QLatin1String("old mode")) || line.startsWith(QLatin1String("new mode"))
           || line.startsWith(QLatin1String("similarity index")) || line.startsWith(QLatin1String("rename from"))
           || line.startsWith(QLatin1String("rename to")) || line.startsWith(QLatin1String("Binary files "));
}

// Unified diff lines keep both line numbers, so the Changes tab can show them
// beside the code instead of only coloring the raw patch.
QVariantList parseDiffLines(const QString &text) {
    QVariantList rows;
    if (text.isEmpty())
        return rows;
    QStringList lines = text.split('\n');
    if (!lines.isEmpty() && lines.last().isEmpty())
        lines.removeLast();
    static const QRegularExpression hunk(QStringLiteral("^@@ -(\\d+)(?:,\\d+)? \\+(\\d+)(?:,\\d+)? @@(.*)$"));
    int oldLine = 0, newLine = 0;
    for (const QString &line : lines) {
        QVariantMap row;
        row["text"] = line;
        if (line.startsWith(QLatin1String("@@"))) {
            const QRegularExpressionMatch match = hunk.match(line);
            oldLine = match.hasMatch() ? match.captured(1).toInt() : 0;
            newLine = match.hasMatch() ? match.captured(2).toInt() : 0;
            row["kind"] = "hunk";
            row["oldLine"] = oldLine;
            row["newLine"] = newLine;
        } else if (isDiffHeader(line)) {
            row["kind"] = "header";
            row["oldLine"] = 0;
            row["newLine"] = 0;
        } else if (line.startsWith('+')) {
            row["kind"] = "add";
            row["oldLine"] = 0;
            row["newLine"] = ++newLine;
            row["text"] = line.mid(1);
        } else if (line.startsWith('-')) {
            row["kind"] = "del";
            row["oldLine"] = ++oldLine;
            row["newLine"] = 0;
            row["text"] = line.mid(1);
        } else if (line.startsWith("\\")) {
            row["kind"] = "header";
            row["oldLine"] = 0;
            row["newLine"] = 0;
        } else {
            row["kind"] = "context";
            row["oldLine"] = ++oldLine;
            row["newLine"] = ++newLine;
            row["text"] = line.startsWith(' ') ? line.mid(1) : line;
        }
        rows << row;
    }
    return rows;
}

// Side-by-side rows pair each run of deletions with the additions that replace
// them; context lines share the same text on both sides.
QVariantList parseDiffRows(const QString &text) {
    QVariantList rows;
    if (text.isEmpty())
        return rows;
    QStringList lines = text.split('\n');
    if (!lines.isEmpty() && lines.last().isEmpty())
        lines.removeLast();
    static const QRegularExpression hunk(QStringLiteral("^@@ -(\\d+)(?:,\\d+)? \\+(\\d+)(?:,\\d+)? @@(.*)$"));
    int oldLine = 0, newLine = 0;
    QVariantList pendingDeletes, pendingAdds;
    auto headerRow = [&rows](const QString &value) {
        QVariantMap row;
        row["header"] = true;
        row["headerText"] = value;
        rows << row;
    };
    auto flushPending = [&] {
        const int count = qMax(pendingDeletes.size(), pendingAdds.size());
        for (int i = 0; i < count; ++i) {
            QVariantMap row;
            if (i < pendingDeletes.size()) {
                const QVariantMap left = pendingDeletes.at(i).toMap();
                row["leftKind"] = "del";
                row["leftLine"] = left.value("line");
                row["leftText"] = left.value("text");
            } else {
                row["leftKind"] = "empty";
                row["leftLine"] = 0;
                row["leftText"] = QString();
            }
            if (i < pendingAdds.size()) {
                const QVariantMap right = pendingAdds.at(i).toMap();
                row["rightKind"] = "add";
                row["rightLine"] = right.value("line");
                row["rightText"] = right.value("text");
            } else {
                row["rightKind"] = "empty";
                row["rightLine"] = 0;
                row["rightText"] = QString();
            }
            row["header"] = false;
            rows << row;
        }
        pendingDeletes.clear();
        pendingAdds.clear();
    };
    for (const QString &line : lines) {
        if (line.startsWith(QLatin1String("@@"))) {
            flushPending();
            const QRegularExpressionMatch match = hunk.match(line);
            oldLine = match.hasMatch() ? match.captured(1).toInt() : 0;
            newLine = match.hasMatch() ? match.captured(2).toInt() : 0;
            headerRow(line);
        } else if (isDiffHeader(line) || line.startsWith("\\")) {
            flushPending();
            headerRow(line);
        } else if (line.startsWith('+')) {
            QVariantMap add;
            add["line"] = ++newLine;
            add["text"] = line.mid(1);
            pendingAdds << add;
        } else if (line.startsWith('-')) {
            QVariantMap del;
            del["line"] = ++oldLine;
            del["text"] = line.mid(1);
            pendingDeletes << del;
        } else {
            flushPending();
            const QString value = line.startsWith(' ') ? line.mid(1) : line;
            QVariantMap row;
            row["header"] = false;
            row["leftKind"] = "context";
            row["leftLine"] = ++oldLine;
            row["leftText"] = value;
            row["rightKind"] = "context";
            row["rightLine"] = ++newLine;
            row["rightText"] = value;
            rows << row;
        }
    }
    flushPending();
    return rows;
}

// Keeps both sides of every conflict block, without the marker lines.
QString keepBothConflictSides(const QString &text) {
    QStringList output, ours, theirs;
    bool inOurs = false, inBase = false, inTheirs = false;
    const QStringList lines = text.split('\n');
    for (const QString &line : lines) {
        if (line.startsWith(QLatin1String("<<<<<<<"))) {
            inOurs = true;
            inBase = false;
            inTheirs = false;
            ours.clear();
            theirs.clear();
        } else if (line.startsWith(QLatin1String("======="))) {
            if (inOurs) {
                inOurs = false;
                inTheirs = true;
            } else if (inBase) {
                inBase = false;
                inTheirs = true;
            } else if (!inTheirs) {
                output << line;
            }
        } else if (inOurs && line.startsWith(QLatin1String("|||||||"))) {
            inOurs = false;
            inBase = true;
        } else if (inOurs) {
            ours << line;
        } else if (inBase) {
            // The common ancestor is informational; keep our and their sides.
        } else if (inTheirs) {
            if (line.startsWith(QLatin1String(">>>>>>>"))) {
                output << ours << theirs;
                inTheirs = false;
            } else {
                theirs << line;
            }
        } else {
            output << line;
        }
    }
    if (inOurs || inBase || inTheirs)
        return text;
    return output.join('\n');
}

QString githubApiBase() {
    QString base = qEnvironmentVariable("TALLER_GITHUB_API").trimmed();
    if (base.isEmpty())
        base = QStringLiteral("https://api.github.com");
    while (base.endsWith('/'))
        base.chop(1);
    return base;
}

QNetworkRequest githubRequest(const QUrl &url, const QString &token) {
    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("Taller"));
    request.setRawHeader("Accept", "application/vnd.github+json");
    request.setRawHeader("X-GitHub-Api-Version", "2022-11-28");
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setTransferTimeout(15000);
    if (!token.isEmpty())
        request.setRawHeader("Authorization", "Bearer " + token.toUtf8());
    return request;
}

QString normalizeGithubUser(QString user) {
    user = user.trimmed();
    if (user.startsWith("http://") || user.startsWith("https://")) {
        const QStringList parts = QUrl(user).path().split('/', Qt::SkipEmptyParts);
        user = parts.isEmpty() ? QString() : parts.last();
    } else if (user.startsWith("github.com/", Qt::CaseInsensitive)) {
        user = user.mid(11);
    } else if (user.startsWith("www.github.com/", Qt::CaseInsensitive)) {
        user = user.mid(15);
    }
    while (user.endsWith('/'))
        user.chop(1);
    if (user.startsWith('@'))
        user.remove(0, 1);
    return user;
}

QVariantMap githubRepoMap(const QJsonObject &object, const QString &projectsDir) {
    const QString name = object.value("name").toString();
    const QString localPath = name.isEmpty() ? QString() : QDir(projectsDir).filePath(name);
    QVariantMap repo;
    repo["name"] = name;
    repo["fullName"] = object.value("full_name").toString();
    repo["description"] = object.value("description").toString();
    repo["htmlUrl"] = object.value("html_url").toString();
    repo["cloneUrl"] = object.value("clone_url").toString();
    repo["isPrivate"] = object.value("private").toBool();
    repo["isFork"] = object.value("fork").toBool();
    repo["isArchived"] = object.value("archived").toBool();
    repo["language"] = object.value("language").toString();
    repo["defaultBranch"] = object.value("default_branch").toString();
    repo["updatedAt"] = object.value("updated_at").toString().left(10);
    repo["localPath"] = localPath;
    repo["cloned"] = !localPath.isEmpty() && QFileInfo::exists(localPath + "/.git");
    return repo;
}

QVariantMap defaultShortcuts() {
    return {
        {"save", "Ctrl+S"}, {"quit", "Ctrl+Q"}, {"refresh", "Ctrl+R"}, {"newFile", "Ctrl+N"},
        {"openAgent", "Ctrl+O"}, {"agentFile", "Ctrl+Shift+O"}, {"terminal", "Ctrl+Shift+T"},
        {"find", "Ctrl+F"}, {"replace", "Ctrl+H"}, {"findNext", "F3"}, {"quickOpen", "Ctrl+P"},
        {"repoSearch", "Ctrl+Shift+F"}, {"settings", "Ctrl+,"}, {"split", "Ctrl+\\"},
        {"commandPalette", "Ctrl+Shift+P"}, {"goToLine", "Ctrl+G"}, {"newProject", "Ctrl+Shift+N"},
        {"github", "Ctrl+Shift+G"}
    };
}

QStringList parseVersionParts(QString version) {
    version = version.trimmed();
    if (version.startsWith('v') || version.startsWith('V'))
        version.remove(0, 1);
    QStringList parts = version.split('.');
    QStringList numeric;
    for (const QString &part : parts) {
        QString digits;
        for (const QChar c : part) {
            if (c.isDigit())
                digits += c;
            else
                break;
        }
        numeric << digits;
    }
    return numeric;
}

bool versionNewer(const QString &candidate, const QString &current) {
    const QStringList a = parseVersionParts(candidate);
    const QStringList b = parseVersionParts(current);
    const int count = qMax(a.size(), b.size());
    for (int i = 0; i < count; ++i) {
        const int left = a.value(i).toInt();
        const int right = b.value(i).toInt();
        if (left != right)
            return left > right;
    }
    return false;
}

QString githubSlugFromRemote(const QString &remote) {
    QString value = remote.trimmed();
    if (value.startsWith("git@github.com:"))
        value = value.mid(15);
    else if (value.contains("github.com/"))
        value = value.mid(value.indexOf("github.com/") + 11);
    else
        return {};
    if (value.endsWith(".git"))
        value.chop(4);
    while (value.startsWith('/'))
        value.remove(0, 1);
    while (value.endsWith('/'))
        value.chop(1);
    const QStringList parts = value.split('/');
    if (parts.size() < 2 || parts.at(0).isEmpty() || parts.at(1).isEmpty())
        return {};
    return parts.at(0) + "/" + parts.at(1);
}

} // namespace

Backend::Backend(const QString &repoPath, QObject *parent) : QObject(parent) {
    m_projectsDir = expandHome(QDir::homePath() + "/Projects");
    if (repoPath.isEmpty()) {
        m_settings = std::make_unique<QSettings>(QSettings::IniFormat, QSettings::UserScope, "taller", "taller");
        const QString env = qEnvironmentVariable("TALLER_REPO");
        if (!env.isEmpty())
            m_repoPath = env;
        else
            m_repoPath = m_settings->value("repoPath").toString();
        m_githubUser = m_settings->value("githubUser").toString();
        m_githubToken = m_settings->value("githubToken").toString();
        const QString savedProjects = m_settings->value("projectsDir").toString();
        if (!savedProjects.isEmpty())
            m_projectsDir = expandHome(savedProjects);
    } else {
        // Tests pass their own repository, so they never read or write the user's settings.
        m_repoPath = repoPath;
    }
    m_repoPath = m_repoPath.isEmpty() ? QString() : expandHome(m_repoPath);
    m_repoName = m_repoPath.isEmpty() ? QString() : QFileInfo(m_repoPath).fileName();
    m_shortcuts = defaultShortcuts();
    if (m_settings) {
        m_formatOnSave = m_settings->value("formatOnSave", false).toBool();
        m_appLanguage = m_settings->value("language", "es").toString() == "en" ? "en" : "es";
        m_favoriteRepos = m_settings->value("favoriteRepos").toStringList();
        m_recentProjects = m_settings->value("recentProjects").toStringList();
        for (auto it = m_shortcuts.begin(); it != m_shortcuts.end(); ++it) {
            const QString saved = m_settings->value("shortcut_" + it.key()).toString();
            if (!saved.isEmpty())
                it.value() = saved;
        }
    }
    loadRepoPrefs();

    // The repository is touched from outside too (a commit from opencode, a
    // push): watch git's own files and refresh when they change, never poll.
    m_watchTimer.setSingleShot(true);
    m_watchTimer.setInterval(300);
    connect(&m_watchTimer, &QTimer::timeout, this, &Backend::refresh);
    // The open file can change from opencode, a script or another editor. The
    // short delay lets an atomic save finish before the file is read back.
    m_currentWatchTimer.setSingleShot(true);
    m_currentWatchTimer.setInterval(180);
    connect(&m_currentWatchTimer, &QTimer::timeout, this, &Backend::checkCurrentFileOnDisk);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this](const QString &path) {
        if (!m_watchedFilePath.isEmpty() && path == m_watchedFilePath) {
            m_currentWatchTimer.start();
            // Atomic saves replace the inode, so re-arm the watch on the new file.
            watchCurrentFile();
        }
        watchRepo();
        m_watchTimer.start();
    });
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this](const QString &path) {
        if (!m_watchedFileDir.isEmpty() && path == m_watchedFileDir) {
            m_currentWatchTimer.start();
            watchCurrentFile();
        }
        watchRepo();
        m_watchTimer.start();
    });
    watchRepo();
    refresh();
}

Backend::~Backend() {
    stopPdfProcess();
    stopPdfAuxProcess();
    const auto processes = findChildren<QProcess *>();
    for (QProcess *process : processes) {
        if (process->state() == QProcess::NotRunning)
            continue;
        process->disconnect(this);
        process->kill();
        process->waitForFinished(1000);
    }
}

bool Backend::validRepo() const {
    return !m_repoPath.isEmpty() && QFileInfo::exists(m_repoPath + "/.git");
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
    const QStringList wanted{git + "/HEAD", git + "/index", git + "/logs/HEAD", git + "/MERGE_HEAD"};
    for (const QString &path : wanted)
        if (QFileInfo::exists(path) && !m_watcher.files().contains(path))
            m_watcher.addPath(path);
    const QString refs = git + "/refs/heads";
    if (QFileInfo::exists(refs) && !m_watcher.directories().contains(refs))
        m_watcher.addPath(refs);
}

QString Backend::currentFilePath() const {
    return m_externalPath.isEmpty() ? m_repoPath + "/" + m_currentFile : m_externalPath;
}

QString Backend::markupKind() const {
    return markupKindForFile(m_currentFile, m_currentFileKind);
}

void Backend::watchCurrentFile() {
    if (!m_watchedFilePath.isEmpty() || !m_watchedFileDir.isEmpty()) {
        QStringList remove;
        if (!m_watchedFilePath.isEmpty() && m_watcher.files().contains(m_watchedFilePath))
            remove << m_watchedFilePath;
        if (!m_watchedFileDir.isEmpty() && m_watcher.directories().contains(m_watchedFileDir))
            remove << m_watchedFileDir;
        if (!remove.isEmpty())
            m_watcher.removePaths(remove);
        m_watchedFilePath.clear();
        m_watchedFileDir.clear();
    }
    if (m_currentFile.isEmpty())
        return;
    const QString full = currentFilePath();
    m_watchedFileDir = QFileInfo(full).absolutePath();
    if (QFileInfo::exists(m_watchedFileDir) && !m_watcher.directories().contains(m_watchedFileDir))
        m_watcher.addPath(m_watchedFileDir);
    if (QFileInfo::exists(full)) {
        if (!m_watcher.files().contains(full))
            m_watcher.addPath(full);
        m_watchedFilePath = full;
    }
}

void Backend::setDiskState(bool changed, bool missing) {
    if (changed == m_diskChanged && missing == m_diskMissing)
        return;
    m_diskChanged = changed;
    m_diskMissing = missing;
    emit diskChangedChanged();
}

void Backend::dismissDiskChange() {
    setDiskState(false, false);
}

void Backend::checkCurrentFileOnDisk() {
    if (m_currentFile.isEmpty())
        return;
    const QString full = currentFilePath();
    const QFileInfo info(full);
    if (!info.exists() || !info.isFile()) {
        setDiskState(true, true);
        return;
    }
    bool changed = false;
    if (m_currentFileKind == "text") {
        QFile file(full);
        if (file.open(QIODevice::ReadOnly)) {
            const QByteArray data = file.readAll();
            changed = data.contains('\0') || QString::fromUtf8(data) != m_fileContent;
        }
    } else {
        const QString stamp = QString::number(info.size()) + ":"
                              + QString::number(info.lastModified().toMSecsSinceEpoch());
        changed = stamp != m_diskStamp;
    }
    if (changed)
        setDiskState(true, false);
}

QString Backend::draftRoot() const {
    const QString override = qEnvironmentVariable("TALLER_DRAFT_DIR");
    if (!override.isEmpty())
        return override;
    if (m_settings)
        return QFileInfo(m_settings->fileName()).absolutePath() + "/drafts";
    const QByteArray hash = QCryptographicHash::hash(m_repoPath.toUtf8(), QCryptographicHash::Sha1).toHex().left(12);
    return QDir::tempPath() + "/taller-drafts-" + QString::fromLatin1(hash);
}

QString Backend::draftFileFor(const QString &path) const {
    const QByteArray repoHash = QCryptographicHash::hash(m_repoPath.toUtf8(), QCryptographicHash::Sha1).toHex().left(12);
    const QByteArray pathHash = QCryptographicHash::hash(path.toUtf8(), QCryptographicHash::Sha1).toHex();
    return draftRoot() + "/" + QString::fromLatin1(repoHash) + "/" + QString::fromLatin1(pathHash) + ".txt";
}

QString Backend::draftFor(const QString &path) const {
    if (path.isEmpty() || QDir::isAbsolutePath(path))
        return {};
    QFile file(draftFileFor(path));
    if (!file.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(file.readAll());
}

bool Backend::hasDraft(const QString &path) const {
    return !path.isEmpty() && !QDir::isAbsolutePath(path) && QFileInfo::exists(draftFileFor(path));
}

void Backend::saveDraft(const QString &path, const QString &text) {
    if (path.isEmpty() || QDir::isAbsolutePath(path))
        return;
    const QString filePath = draftFileFor(path);
    if (!QDir().mkpath(QFileInfo(filePath).absolutePath()))
        return;
    QSaveFile file(filePath);
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly))
        return;
    const QByteArray data = text.toUtf8();
    if (file.write(data) == data.size())
        file.commit();
}

void Backend::discardDraft(const QString &path) {
    if (path.isEmpty() || QDir::isAbsolutePath(path))
        return;
    const QString filePath = draftFileFor(path);
    if (QFileInfo::exists(filePath))
        QFile::remove(filePath);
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
    ui["splitView"] = false;
    ui["diffSideBySide"] = false;
    ui["dockTab"] = 0;
    ui["openTabs"] = QStringList{};
    ui["agentModel"] = QString();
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

QObject *Backend::createSecondary() {
    return new Backend(m_repoPath, this);
}

void Backend::setDiff(const QString &path, const QString &text) {
    if (path == m_diffPath && text == m_diffText)
        return;
    m_diffPath = path;
    m_diffText = text;
    m_diffLines = parseDiffLines(text);
    m_diffRows = parseDiffRows(text);
    emit diffChanged();
}

void Backend::updateMergeState() {
    const bool merging = QFileInfo::exists(m_repoPath + "/.git/MERGE_HEAD");
    if (merging == m_mergeInProgress)
        return;
    m_mergeInProgress = merging;
    emit stateChanged();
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
    rebuildTasks();
}

void Backend::refresh() {
    const int generation = ++m_generation;
    const bool nowValid = validRepo();
    if (nowValid != m_repoValid) {
        m_repoValid = nowValid;
        emit repoChanged();
    }
    updateMergeState();
    if (!nowValid) {
        const bool hadFiles = !m_files.isEmpty(), hadChanges = !m_changes.isEmpty();
        m_files.clear();
        m_scripts.clear();
        m_changes.clear();
        m_changedPaths.clear();
        m_changeList.clear();
        m_untrackedPaths.clear();
        const bool hadConflicts = !m_conflictPaths.isEmpty() || m_hasStaged;
        m_conflictPaths.clear();
        m_hasStaged = false;
        if (hadFiles || hadChanges)
            emit filesChanged();
        if (hadFiles || hadChanges || hadConflicts)
            emit changesChanged();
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
        if (m_repoPath.isEmpty())
            setMessage(trSource("No repository open."));
        else
            setMessage(trSource("Not a git repository: %1"), {m_repoPath});
        refreshGitExtras();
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
        if (generation != m_generation)
            return;
        if (code != 0) {
            // A repository whose only commit was undone has no HEAD yet.
            if (!m_commits.isEmpty()) {
                m_commits.clear();
                emit historyChanged();
            }
            return;
        }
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
    refreshGitExtras();
}

void Backend::parseStatus(const QString &text) {
    QString branch, upstream;
    int ahead = 0, behind = 0;
    QStringList changes, paths, untracked, conflicts;
    QVariantList changeList;
    bool hasStaged = false;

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
                const bool isUntracked = status == "??";
                const bool isConflict = conflictStatus(status);
                const bool staged = !isUntracked && !isConflict && !status.at(0).isSpace()
                                    && status.at(0) != '?';
                const bool unstaged = isConflict || isUntracked || status.at(1) != ' ';
                if (isUntracked)
                    untracked << path;
                if (isConflict)
                    conflicts << path;
                if (staged)
                    hasStaged = true;
                QVariantMap item;
                item["path"] = path;
                item["status"] = status.trimmed().isEmpty() ? QString("M") : status.trimmed();
                item["line"] = line;
                item["staged"] = staged;
                item["unstaged"] = unstaged;
                item["conflict"] = isConflict;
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
    if (changes != m_changes || paths != m_changedPaths || changeList != m_changeList
        || conflicts != m_conflictPaths || hasStaged != m_hasStaged) {
        m_changes = changes;
        m_changedPaths = paths;
        m_changeList = changeList;
        m_conflictPaths = conflicts;
        m_hasStaged = hasStaged;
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
#ifdef Q_OS_WIN
        const QString nullDevice = QStringLiteral("NUL");
#else
        const QString nullDevice = QStringLiteral("/dev/null");
#endif
        runGit({"diff", "--no-index", "--", nullDevice, path},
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

void Backend::searchRepository(const QString &query, bool matchCase) {
    const int generation = ++m_searchGeneration;
    const QString term = query;
    if (term.isEmpty()) {
        const bool had = !m_searchResults.isEmpty() || m_searchRunning || !m_searchError.isEmpty();
        m_searchResults.clear();
        m_searchRunning = false;
        m_searchError.clear();
        if (had)
            emit searchChanged();
        return;
    }
    if (!validRepo()) {
        m_searchResults.clear();
        m_searchRunning = false;
        m_searchError = tr("Not a git repository.");
        emit searchChanged();
        return;
    }
    m_searchRunning = true;
    m_searchError.clear();
    m_searchResults.clear();
    emit searchChanged();
    QStringList args{"grep", "-n", "-I", "-F", "--untracked", "--no-color"};
    if (!matchCase)
        args << "-i";
    args << "-e" << term;
    runGit(args, [this, generation](int code, const QByteArray &out, const QString &err) {
        if (generation != m_searchGeneration)
            return;
        m_searchRunning = false;
        if (code == 1) {
            m_searchResults.clear();
            m_searchError.clear();
            emit searchChanged();
            return;
        }
        if (code != 0) {
            m_searchResults.clear();
            m_searchError = err.isEmpty() ? QString::fromUtf8(out).trimmed() : err;
            emit searchChanged();
            return;
        }
        QVariantList results;
        for (const QString &line : QString::fromUtf8(out).split('\n', Qt::SkipEmptyParts)) {
            const int first = line.indexOf(':');
            if (first <= 0)
                continue;
            const int second = line.indexOf(':', first + 1);
            if (second <= first)
                continue;
            bool ok = false;
            const int lineNumber = line.mid(first + 1, second - first - 1).toInt(&ok);
            if (!ok)
                continue;
            QVariantMap entry;
            entry["path"] = line.left(first);
            entry["line"] = lineNumber;
            entry["text"] = line.mid(second + 1);
            results << entry;
            if (results.size() >= 400)
                break;
        }
        m_searchResults = results;
        m_searchError.clear();
        emit searchChanged();
    });
}

QString Backend::conflictContent(const QString &path) const {
    QString clean;
    if (!validRelativePath(path, &clean))
        return {};
    QFile file(m_repoPath + "/" + clean);
    if (!file.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(file.readAll());
}

void Backend::resolveConflict(const QString &path, const QString &strategy) {
    if (!validRepo())
        return;
    QString clean;
    if (!validRelativePath(path, &clean)) {
        setMessage(trSource("Invalid path: %1"), {path});
        return;
    }
    if (!m_conflictPaths.contains(clean)) {
        setMessage(trSource("%1 has no conflict."), {clean});
        return;
    }
    if (strategy == "both") {
        const QString merged = keepBothConflictSides(conflictContent(clean));
        QSaveFile file(m_repoPath + "/" + clean);
        file.setDirectWriteFallback(false);
        if (!file.open(QIODevice::WriteOnly)) {
            setMessage(trSource("Could not write %1."), {clean});
            return;
        }
        const QByteArray data = merged.toUtf8();
        if (file.write(data) != data.size() || !file.commit()) {
            setMessage(trSource("Could not write %1."), {clean});
            return;
        }
        runGit({"add", "--", clean}, [this, clean](int code, const QByteArray &, const QString &err) {
            if (code != 0) {
                setMessage(trSource("Could not mark %1 as resolved: %2"), {clean, err});
                return;
            }
            setMessage(trSource("Resolved %1"), {clean});
            if (m_currentFile == clean)
                reloadCurrent();
            refresh();
        });
        return;
    }
    if (strategy != "ours" && strategy != "theirs") {
        setMessage(trSource("Unknown conflict choice: %1"), {strategy});
        return;
    }
    const QString flag = strategy == "ours" ? "--ours" : "--theirs";
    runGit({"checkout", flag, "--", clean}, [this, clean, flag](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(trSource("Could not resolve %1: %2"), {clean, err});
            return;
        }
        runGit({"add", "--", clean}, [this, clean](int addCode, const QByteArray &, const QString &addErr) {
            if (addCode != 0) {
                setMessage(trSource("Could not mark %1 as resolved: %2"), {clean, addErr});
                return;
            }
            setMessage(trSource("Resolved %1"), {clean});
            if (m_currentFile == clean)
                reloadCurrent();
            refresh();
        });
    });
}

void Backend::continueMerge() {
    if (!validRepo())
        return;
    if (!m_mergeInProgress) {
        setMessage(trSource("No merge is in progress."));
        return;
    }
    if (!m_conflictPaths.isEmpty()) {
        setMessage(trSource("Resolve the remaining conflicts first."));
        return;
    }
    setMessage(trSource("Finishing the merge…"));
    runGit({"commit", "--no-edit"}, [this](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(trSource("Could not finish the merge: %1"), {err});
            emit operationFinished("merge", false);
            return;
        }
        setMessage(trSource("Merge completed."));
        emit operationFinished("merge", true);
        refresh();
    });
}

void Backend::abortMerge() {
    if (!validRepo())
        return;
    setMessage(trSource("Aborting the merge…"));
    runGit({"merge", "--abort"}, [this](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(trSource("Could not abort the merge: %1"), {err});
            emit operationFinished("merge", false);
            return;
        }
        setMessage(trSource("Merge aborted."));
        emit operationFinished("merge", true);
        if (!m_currentFile.isEmpty())
            reloadCurrent();
        refresh();
    });
}

void Backend::showCommit(const QString &hash) {
    const QString clean = hash.trimmed();
    static const QRegularExpression valid(QStringLiteral("^[0-9a-fA-F]{4,40}$"));
    if (!validRepo() || !valid.match(clean).hasMatch()) {
        setMessage(trSource("Invalid commit: %1"), {hash});
        return;
    }
    const int generation = ++m_commitGeneration;
    runGit({"show", "--format=fuller", "--stat", "--patch", "--no-color", clean},
           [this, generation, clean](int code, const QByteArray &out, const QString &err) {
               if (generation != m_commitGeneration)
                   return;
               if (code != 0) {
                   setMessage(trSource("Could not read commit %1: %2"), {clean, err});
                   return;
               }
               m_commitDetailHash = clean;
               m_commitDetailText = QString::fromUtf8(out);
               emit commitDetailChanged();
           });
}

void Backend::closeCommit() {
    ++m_commitGeneration;
    if (m_commitDetailHash.isEmpty() && m_commitDetailText.isEmpty())
        return;
    m_commitDetailHash.clear();
    m_commitDetailText.clear();
    emit commitDetailChanged();
}

void Backend::undoLastCommit() {
    if (!validRepo())
        return;
    setMessage(trSource("Undoing the last commit…"));
    runGit({"rev-parse", "--verify", "HEAD~1"}, [this](int parentCode, const QByteArray &, const QString &) {
        const QStringList args = parentCode == 0 ? QStringList{"reset", "--soft", "HEAD~1"}
                                                 : QStringList{"update-ref", "-d", "HEAD"};
        runGit(args, [this](int code, const QByteArray &, const QString &err) {
            if (code != 0) {
                setMessage(trSource("Could not undo the last commit: %1"), {err});
                emit operationFinished("undo", false);
                return;
            }
            closeCommit();
            setMessage(trSource("Last commit undone; its changes are back in the working tree."));
            emit operationFinished("undo", true);
            refresh();
        });
    });
}

void Backend::amendCommit(const QString &message) {
    if (!validRepo())
        return;
    const QString text = message.trimmed();
    if (text.isEmpty()) {
        setMessage(trSource("Write a commit message."));
        emit operationFinished("amend", false);
        return;
    }
    setMessage(trSource("Amending the last commit…"));
    auto runAmend = [this, text]() {
        runGit({"commit", "--amend", "-m", text}, [this, text](int code, const QByteArray &, const QString &err) {
            if (code != 0) {
                setMessage(trSource("Amend failed: %1"), {err});
                emit operationFinished("amend", false);
                return;
            }
            closeCommit();
            setMessage(trSource("Amended the last commit: %1"), {text});
            emit operationFinished("amend", true);
            refresh();
        });
    };
    if (m_hasStaged) {
        runAmend();
        return;
    }
    runGit({"add", "-A"}, [this, runAmend](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(trSource("git add failed: %1"), {err});
            emit operationFinished("amend", false);
            return;
        }
        runAmend();
    });
}

QString Backend::renderMarkup(const QString &text, const QString &kind) const {
    QTextDocument document;
    const QString clean = kind.trimmed().toLower();
    if (clean == "markdown" || clean == "md")
        document.setMarkdown(text);
    else if (clean == "html" || clean == "htm")
        document.setHtml(text);
    else
        return text.toHtmlEscaped().replace('\n', QLatin1String("<br>"));
    return document.toHtml();
}

bool Backend::openExternalFile(const QString &fullPath, const QString &kind) {
    QFile file(fullPath);
    if (!file.open(QIODevice::ReadOnly)) {
        setMessage(trSource("Could not read %1"), {fullPath});
        return false;
    }
    file.close();
    stopPdfProcess();
    ++m_previewGeneration;
    resetPdfState();
    const bool changedFile = fullPath != m_currentFile || m_externalPath.isEmpty()
                             || kind != m_currentFileKind;
    m_externalPath = QDir::cleanPath(fullPath);
    m_currentFile = QDir::cleanPath(fullPath);
    m_currentFileKind = kind;
    m_currentFileUrl = QUrl::fromLocalFile(m_externalPath).toString();
    ++m_fileRevision;
    m_fileContent.clear();
    const QFileInfo info(m_externalPath);
    m_diskStamp = QString::number(info.size()) + ":" + QString::number(info.lastModified().toMSecsSinceEpoch());
    setDiskState(false, false);
    watchCurrentFile();
    if (changedFile)
        emit currentFileChanged();
    emit fileContentChanged();
    emit previewChanged();
    setMessage({});
    if (kind == "pdf")
        startPdfPreview();
    return true;
}

bool Backend::openPath(const QString &path) {
    QString raw = path.trimmed();
    if (raw.isEmpty()) {
        setMessage(trSource("No file to preview."));
        return false;
    }
    if (raw.startsWith(QLatin1String("file://")))
        raw = QUrl(raw).toLocalFile();
    raw = expandHome(raw);
    if (!QDir::isAbsolutePath(raw)) {
        const QString repoRelative = QDir::cleanPath(raw);
        QString clean;
        if (validRelativePath(repoRelative, &clean) && QFileInfo(m_repoPath + "/" + clean).isFile()) {
            openFile(clean);
            return true;
        }
        raw = QDir::current().absoluteFilePath(raw);
    }
    const QString full = QDir::cleanPath(raw);
    const QFileInfo info(full);
    if (!info.exists() || !info.isFile()) {
        setMessage(trSource("Could not read %1"), {path});
        return false;
    }
    const QString relative = QDir(m_repoPath).relativeFilePath(full);
    if (!QDir::isAbsolutePath(relative) && relative != ".." && !relative.startsWith("../")
        && relative != "." && (m_repoPath + "/" + relative == full)) {
        openFile(relative);
        return true;
    }
    const QString kind = previewKindForFile(full);
    if (kind == "text") {
        setMessage(trSource("Only images and PDFs can be opened from outside the repository."));
        return false;
    }
    return openExternalFile(full, kind);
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
    const bool changedFile = clean != m_currentFile || kind != m_currentFileKind || !m_externalPath.isEmpty();
    m_externalPath.clear();
    m_currentFile = clean;
    m_currentFileKind = kind;
    m_currentFileUrl = QUrl::fromLocalFile(full).toString();
    ++m_fileRevision;
    m_fileContent = kind == "text" ? QString::fromUtf8(data) : QString();
    const QFileInfo info(full);
    m_diskStamp = QString::number(info.size()) + ":" + QString::number(info.lastModified().toMSecsSinceEpoch());
    setDiskState(false, false);
    watchCurrentFile();
    rememberFile(clean);
    if (changedFile)
        emit currentFileChanged();
    emit fileContentChanged();
    emit previewChanged();
    setMessage({});
    if (kind == "pdf")
        startPdfPreview();
    runDiagnostics();
}

void Backend::clearCurrentFile() {
    stopPdfProcess();
    ++m_previewGeneration;
    resetPdfState();
    m_currentWatchTimer.stop();
    const bool hadFile = !m_currentFile.isEmpty() || m_currentFileKind != "none";
    m_currentFile.clear();
    m_externalPath.clear();
    m_currentFileKind = "none";
    m_currentFileUrl.clear();
    ++m_fileRevision;
    m_fileContent.clear();
    m_diskStamp.clear();
    setDiskState(false, false);
    watchCurrentFile();
    if (hadFile)
        emit currentFileChanged();
    emit fileContentChanged();
    emit previewChanged();
}

void Backend::reloadCurrent() {
    if (m_currentFile.isEmpty())
        return;
    const QString full = currentFilePath();
    QFile file(full);
    if (!file.open(QIODevice::ReadOnly)) {
        // The file may be gone after a branch switch, pull, script or deletion.
        clearCurrentFile();
        return;
    }
    const QFileInfo info(full);
    m_diskStamp = QString::number(info.size()) + ":" + QString::number(info.lastModified().toMSecsSinceEpoch());
    if (m_currentFileKind != "text") {
        stopPdfProcess();
        ++m_previewGeneration;
        resetPdfState();
        m_currentFileUrl = QUrl::fromLocalFile(full).toString();
        ++m_fileRevision;
        setDiskState(false, false);
        watchCurrentFile();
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
    setDiskState(false, false);
    watchCurrentFile();
}

bool Backend::saveFile(const QString &text) {
    if (m_currentFile.isEmpty()) {
        setMessage(trSource("No file is open."));
        return false;
    }
    if (m_currentFileKind != "text" || !m_externalPath.isEmpty()) {
        setMessage(trSource("This file cannot be edited."));
        return false;
    }
    const QString full = m_repoPath + "/" + m_currentFile;
    const QString finalText = m_formatOnSave ? formatText(m_currentFile, text) : text;
    QSaveFile file(full);
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly)) {
        setMessage(trSource("Could not save %1: %2"), {m_currentFile, file.errorString()});
        return false;
    }
    const QByteArray data = finalText.toUtf8();
    if (file.write(data) != data.size() || !file.commit()) {
        setMessage(trSource("Could not save %1: %2"), {m_currentFile, file.errorString()});
        return false;
    }
    m_fileContent = finalText;
    discardDraft(m_currentFile);
    const QFileInfo info(full);
    m_diskStamp = QString::number(info.size()) + ":" + QString::number(info.lastModified().toMSecsSinceEpoch());
    setDiskState(false, false);
    watchCurrentFile();
    emit fileContentChanged();
    setMessage(trSource("Saved %1"), {m_currentFile});
    refresh();
    runDiagnostics();
    return true;
}

void Backend::resetPdfState() {
    stopPdfAuxProcess();
    ++m_pdfSearchGeneration;
    const bool hadSearch = !m_pdfMatches.isEmpty() || m_pdfSearching || m_pdfMatchIndex != -1;
    m_pdfPage = 0;
    m_pdfPageCount = 0;
    m_pdfImageUrl.clear();
    m_pdfLoading = false;
    m_pdfError.clear();
    m_pdfRotation = 0;
    m_pdfMatches.clear();
    m_pdfSearching = false;
    m_pdfMatchIndex = -1;
    m_pdfTempDir.reset();
    m_pdfRenderCounter = 0;
    if (hadSearch)
        emit pdfSearchChanged();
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

void Backend::stopPdfAuxProcess() {
    if (m_pdfAuxProcess) {
        QProcess *process = m_pdfAuxProcess;
        m_pdfAuxProcess = nullptr;
        process->disconnect(this);
        process->kill();
        process->deleteLater();
    }
    if (m_pdfAuxLocker) {
        delete m_pdfAuxLocker;
        m_pdfAuxLocker = nullptr;
    }
}

void Backend::runPdfAuxProcess(const QString &program, const QStringList &args,
                               std::function<void(int, const QByteArray &, const QString &)> done) {
    stopPdfAuxProcess();
    auto *process = new QProcess(this);
    m_pdfAuxProcess = process;
    m_pdfAuxLocker = new QEventLoopLocker;
    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process, done](int code, QProcess::ExitStatus status) {
                const QByteArray out = process->readAllStandardOutput();
                const QString err = QString::fromUtf8(process->readAllStandardError()).trimmed();
                if (m_pdfAuxProcess == process) {
                    m_pdfAuxProcess = nullptr;
                    delete m_pdfAuxLocker;
                    m_pdfAuxLocker = nullptr;
                }
                process->deleteLater();
                done(status == QProcess::NormalExit ? code : -1, out, err);
            });
    connect(process, &QProcess::errorOccurred, this, [this, process, done](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart)
            return;
        const QString message = process->errorString();
        if (m_pdfAuxProcess == process) {
            m_pdfAuxProcess = nullptr;
            delete m_pdfAuxLocker;
            m_pdfAuxLocker = nullptr;
        }
        process->deleteLater();
        done(-1, {}, message);
    });
    process->start(program, args);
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
    const QString full = currentFilePath();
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
    const QString full = currentFilePath();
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

void Backend::rotatePdfPage() {
    if (m_currentFileKind != "pdf")
        return;
    m_pdfRotation = (m_pdfRotation + 90) % 360;
    emit previewChanged();
}

void Backend::searchPdf(const QString &query) {
    if (m_currentFileKind != "pdf" || m_currentFile.isEmpty())
        return;
    const QString term = query.trimmed();
    const int generation = ++m_pdfSearchGeneration;
    stopPdfAuxProcess();
    const bool hadSearch = !m_pdfMatches.isEmpty() || m_pdfSearching || m_pdfMatchIndex != -1;
    m_pdfMatches.clear();
    m_pdfMatchIndex = -1;
    m_pdfSearching = false;
    if (term.isEmpty()) {
        if (hadSearch)
            emit pdfSearchChanged();
        return;
    }
    if (QStandardPaths::findExecutable("pdftotext").isEmpty()) {
        emit pdfSearchChanged();
        setMessage(trSource("PDF text search needs pdftotext from poppler."));
        return;
    }
    m_pdfSearching = true;
    emit pdfSearchChanged();
    runPdfAuxProcess("pdftotext", {"-layout", currentFilePath(), "-"},
                     [this, generation, term](int code, const QByteArray &out, const QString &err) {
                         if (generation != m_pdfSearchGeneration)
                             return;
                         m_pdfSearching = false;
                         if (code != 0) {
                             emit pdfSearchChanged();
                             setMessage(trSource("Could not read the PDF text: %1"),
                                        {err.isEmpty() ? tr("unknown error") : err});
                             return;
                         }
                         const QString text = QString::fromUtf8(out);
                         const QStringList pages = text.split(QChar('\f'));
                         QVariantList matches;
                         for (int p = 0; p < pages.size() && matches.size() < 300; ++p) {
                             const QString &pageText = pages.at(p);
                             int from = 0;
                             while (from <= pageText.size() && matches.size() < 300) {
                                 const int at = pageText.indexOf(term, from, Qt::CaseInsensitive);
                                 if (at < 0)
                                     break;
                                 const int start = pageText.lastIndexOf('\n', at) + 1;
                                 int end = pageText.indexOf('\n', at);
                                 if (end < 0)
                                     end = pageText.size();
                                 QVariantMap match;
                                 match["page"] = p;
                                 match["snippet"] = pageText.mid(start, end - start).trimmed();
                                 match["column"] = at - start;
                                 matches << match;
                                 from = at + qMax(1, term.size());
                             }
                         }
                         if (generation != m_pdfSearchGeneration)
                             return;
                         m_pdfMatches = matches;
                         m_pdfMatchIndex = matches.isEmpty() ? -1 : 0;
                         emit pdfSearchChanged();
                         if (matches.isEmpty()) {
                             setMessage(trSource("No matches for %1."), {term});
                         } else if (matches.size() == 1) {
                             setMessage(trSource("1 match for %1"), {term});
                             selectPdfMatch(0);
                         } else {
                             setMessage(trSource("%1 matches for %2"),
                                        {QString::number(matches.size()), term});
                             selectPdfMatch(0);
                         }
                     });
}

void Backend::selectPdfMatch(int index) {
    if (index < 0 || index >= m_pdfMatches.size())
        return;
    m_pdfMatchIndex = index;
    emit pdfSearchChanged();
    const int page = m_pdfMatches.at(index).toMap().value("page").toInt();
    if (page != m_pdfPage)
        renderPdfPage(page);
}

void Backend::copyPdfPageText() {
    if (m_currentFileKind != "pdf" || m_currentFile.isEmpty())
        return;
    if (QStandardPaths::findExecutable("pdftotext").isEmpty()) {
        setMessage(trSource("Copying PDF text needs pdftotext from poppler."));
        return;
    }
    if (m_pdfSearching) {
        ++m_pdfSearchGeneration;
        stopPdfAuxProcess();
        m_pdfSearching = false;
        emit pdfSearchChanged();
    }
    const int page = m_pdfPage;
    runPdfAuxProcess("pdftotext",
                     {"-layout", "-f", QString::number(page + 1), "-l", QString::number(page + 1),
                      currentFilePath(), "-"},
                     [this, page](int code, const QByteArray &out, const QString &err) {
                         if (code != 0) {
                             setMessage(trSource("Could not copy the page text: %1"),
                                        {err.isEmpty() ? tr("unknown error") : err});
                             return;
                         }
                         const QString text = QString::fromUtf8(out);
                         if (text.trimmed().isEmpty()) {
                             setMessage(trSource("Page %1 has no selectable text."), {QString::number(page + 1)});
                             return;
                         }
                         if (QClipboard *clipboard = QGuiApplication::clipboard()) {
                             clipboard->setText(text);
                             setMessage(trSource("Copied the text of page %1."), {QString::number(page + 1)});
                         }
                     });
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
    pushFileUndo({{"type", "rename"}, {"from", from}, {"to", to}});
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
    QFile backup(full);
    QByteArray content;
    if (backup.open(QIODevice::ReadOnly))
        content = backup.readAll();
    backup.close();
    if (!QFile::remove(full)) {
        setMessage(trSource("Could not delete %1"), {clean});
        return false;
    }
    pushFileUndo({{"type", "delete"}, {"path", clean}, {"content", content}});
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
            // A newly added file is not in HEAD, so restore cannot remove it.
            runGit({"rm", "-f", "--cached", "--ignore-unmatch", "--", clean},
                   [this, clean, err](int rmCode, const QByteArray &, const QString &) {
                       if (rmCode != 0) {
                           setMessage(trSource("Could not discard changes in %1: %2"), {clean, err});
                           return;
                       }
                       const QString full = m_repoPath + "/" + clean;
                       if (QFileInfo::exists(full) && !QFile::remove(full)) {
                           setMessage(trSource("Could not discard changes in %1"), {clean});
                           return;
                       }
                       if (m_currentFile == clean)
                           clearCurrentFile();
                       setMessage(trSource("Discarded changes in %1"), {clean});
                       refresh();
                   });
            return;
        }
        setMessage(trSource("Discarded changes in %1"), {clean});
        if (m_currentFile == clean)
            reloadCurrent();
        refresh();
    });
    return true;
}

void Backend::stageFile(const QString &path) {
    if (!validRepo())
        return;
    QString clean;
    if (!validRelativePath(path, &clean)) {
        setMessage(trSource("Invalid path: %1"), {path});
        return;
    }
    if (!m_changedPaths.contains(clean)) {
        setMessage(trSource("No changes in %1."), {clean});
        return;
    }
    runGit({"add", "-A", "--", clean}, [this, clean](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(trSource("Could not stage %1: %2"), {clean, err});
            return;
        }
        setMessage(trSource("Staged %1"), {clean});
        refresh();
    });
}

void Backend::unstageFile(const QString &path) {
    if (!validRepo())
        return;
    QString clean;
    if (!validRelativePath(path, &clean)) {
        setMessage(trSource("Invalid path: %1"), {path});
        return;
    }
    if (!m_changedPaths.contains(clean)) {
        setMessage(trSource("No changes in %1."), {clean});
        return;
    }
    runGit({"restore", "--staged", "--", clean}, [this, clean](int code, const QByteArray &, const QString &err) {
        if (code == 0) {
            setMessage(trSource("Unstaged %1"), {clean});
            refresh();
            return;
        }
        // The first commit has no HEAD to restore from.
        runGit({"rm", "--cached", "-r", "--ignore-unmatch", "--", clean},
               [this, clean, err](int rmCode, const QByteArray &, const QString &) {
                   if (rmCode != 0) {
                       setMessage(trSource("Could not unstage %1: %2"), {clean, err});
                       return;
                   }
                   setMessage(trSource("Unstaged %1"), {clean});
                   refresh();
               });
    });
}

void Backend::stageAll() {
    if (!validRepo())
        return;
    runGit({"add", "-A"}, [this](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(trSource("Could not stage changes: %1"), {err});
            return;
        }
        setMessage(trSource("Staged all changes"));
        refresh();
    });
}

void Backend::unstageAll() {
    if (!validRepo())
        return;
    runGit({"reset"}, [this](int code, const QByteArray &, const QString &err) {
        if (code == 0) {
            setMessage(trSource("Unstaged all changes"));
            refresh();
            return;
        }
        runGit({"rm", "--cached", "-r", "--ignore-unmatch", "."},
               [this, err](int rmCode, const QByteArray &, const QString &) {
                   if (rmCode != 0) {
                       setMessage(trSource("Could not unstage changes: %1"), {err});
                       return;
                   }
                   setMessage(trSource("Unstaged all changes"));
                   refresh();
               });
    });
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
    auto runCommit = [this, text, pushAfter]() {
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
    };
    // When files were staged explicitly, commit exactly those; otherwise keep
    // the one-step flow and stage everything first.
    if (m_hasStaged) {
        runCommit();
        return;
    }
    runGit({"add", "-A"}, [this, runCommit](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(trSource("git add failed: %1"), {err});
            emit operationFinished("commit", false);
            return;
        }
        runCommit();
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
    // A merge keeps local divergence recoverable through the conflict resolver
    // in the Changes tab instead of stopping at a fast-forward error.
    runGit({"pull", "--no-rebase", "--no-edit"}, [this](int code, const QByteArray &out, const QString &err) {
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
    runGit({"switch", "--merge", branchName}, [this, branchName](int code, const QByteArray &out, const QString &err) {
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

QString Backend::agentPromptForFile() const {
    if (m_currentFile.isEmpty())
        return {};
    return tr("Work on the file %1. Read it and help me with the changes I need.").arg(m_currentFile);
}

void Backend::openAgentWithFile() {
    if (m_currentFile.isEmpty()) {
        setMessage(trSource("No file is open."));
        return;
    }
    openAgentWithPrompt(agentPromptForFile());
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
    startTaskProcess(interpreter, {clean}, clean);
}

void Backend::runTask(const QString &id) {
    if (m_scriptProcess) {
        setMessage(trSource("A script is already running."));
        return;
    }
    QVariantMap found;
    for (const QVariant &value : m_tasks) {
        const QVariantMap task = value.toMap();
        if (task.value("id").toString() == id) {
            found = task;
            break;
        }
    }
    if (found.isEmpty()) {
        setMessage(trSource("Task not found: %1"), {id});
        return;
    }
    const QString program = found.value("program").toString();
    const QStringList args = found.value("args").toStringList();
    const QString label = found.value("label").toString();
    if (program.isEmpty() || QStandardPaths::findExecutable(program).isEmpty()) {
        setMessage(trSource("Could not run %1: %2 was not found in PATH."), {label, program});
        return;
    }
    startTaskProcess(program, args, label);
}

void Backend::startTaskProcess(const QString &program, const QStringList &args, const QString &label) {
    m_output.clear();
    m_scriptStopped = false;
    emit outputChanged();
    auto *process = new QProcess(this);
    auto *locker = new QEventLoopLocker;
    m_scriptProcess = process;
    m_runningScript = label;
    emit scriptChanged();
    setMessage(trSource("Running %1…"), {label});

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
    process->start(program, args);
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
    m_watchedFilePath.clear();
    m_watchedFileDir.clear();
    m_currentWatchTimer.stop();

    m_repoPath = clean;
    m_repoName = QFileInfo(clean).fileName();
    m_repoValid = validRepo();
    m_branch.clear();
    m_upstream.clear();
    m_ahead = m_behind = 0;
    m_files.clear();
    m_scripts.clear();
    m_changes.clear();
    m_changedPaths.clear();
    m_changeList.clear();
    m_untrackedPaths.clear();
    m_conflictPaths.clear();
    m_hasStaged = false;
    m_mergeInProgress = false;
    m_branches.clear();
    m_commits.clear();
    m_diffText.clear();
    m_diffPath.clear();
    m_diffLines.clear();
    m_diffRows.clear();
    m_currentFile.clear();
    m_externalPath.clear();
    m_currentFileKind = "none";
    m_currentFileUrl.clear();
    ++m_fileRevision;
    m_fileContent.clear();
    m_diskStamp.clear();
    m_diskChanged = false;
    m_diskMissing = false;
    ++m_searchGeneration;
    m_searchResults.clear();
    m_searchRunning = false;
    m_searchError.clear();
    closeCommit();
    m_agentReviewActive = false;
    m_agentBaselineFiles.clear();
    m_agentBaselineAbsent.clear();
    m_agentBaselineChanged.clear();
    emit agentReviewChanged();
    const bool recentChanged = clean != m_recentProjects.value(0);
    if (recentChanged) {
        m_recentProjects.removeAll(clean);
        m_recentProjects.prepend(clean);
        while (m_recentProjects.size() > 12)
            m_recentProjects.removeLast();
        if (m_settings) {
            m_settings->setValue("recentProjects", m_recentProjects);
            m_settings->sync();
        }
        emit recentProjectsChanged();
    }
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
    emit diskChangedChanged();
    emit searchChanged();
    setMessage({});
    refresh();
    return true;
}

QString Backend::githubError() const {
    if (m_githubErrorSource.isEmpty())
        return {};
    QString text = QCoreApplication::translate("Backend", m_githubErrorSource.toUtf8().constData());
    for (int i = 0; i < m_githubErrorArgs.size(); ++i)
        text.replace(QStringLiteral("%%1").arg(i + 1), m_githubErrorArgs.at(i));
    return text;
}

void Backend::setGithubError(const QString &source, const QStringList &args) {
    if (source == m_githubErrorSource && args == m_githubErrorArgs)
        return;
    m_githubErrorSource = source;
    m_githubErrorArgs = args;
    emit githubChanged();
}

QNetworkAccessManager *Backend::network() {
    if (!m_network)
        m_network = new QNetworkAccessManager(this);
    return m_network;
}

bool Backend::saveGithubSettings(const QString &user, const QString &token, const QString &projectsDir) {
    const QString normalized = normalizeGithubUser(user);
    static const QRegularExpression validUser(QStringLiteral("^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})$"));
    if (normalized.isEmpty()) {
        setGithubError(trSource("Write a GitHub user first."));
        return false;
    }
    if (!validUser.match(normalized).hasMatch()) {
        setGithubError(trSource("Invalid GitHub user: %1"), {user.trimmed()});
        return false;
    }
    QString rawDir = projectsDir.trimmed();
    if (rawDir.isEmpty())
        rawDir = QDir::homePath() + "/Projects";
    QString dir = expandHome(rawDir);
    if (!QDir::isAbsolutePath(dir))
        dir = QDir::cleanPath(QDir::homePath() + "/" + dir);

    const bool changedUser = normalized != m_githubUser;
    const QString trimmedToken = token.trimmed();
    if (!trimmedToken.isEmpty())
        m_githubToken = trimmedToken;
    m_githubUser = normalized;
    m_projectsDir = dir;
    if (m_settings) {
        m_settings->setValue("githubUser", m_githubUser);
        if (!m_githubToken.isEmpty())
            m_settings->setValue("githubToken", m_githubToken);
        m_settings->setValue("projectsDir", m_projectsDir);
        m_settings->sync();
    }
    if (changedUser) {
        ++m_githubGeneration;
        m_githubLoading = false;
        m_githubRepos.clear();
    }
    m_githubErrorSource.clear();
    m_githubErrorArgs.clear();
    refreshGithubLocalState();
    return true;
}

void Backend::clearGithubToken() {
    if (m_githubToken.isEmpty())
        return;
    m_githubToken.clear();
    if (m_settings) {
        m_settings->remove("githubToken");
        m_settings->sync();
    }
    emit githubChanged();
}

void Backend::fetchGithubRepos() {
    const int generation = ++m_githubGeneration;
    m_githubRepos.clear();
    m_githubLoading = false;
    m_githubErrorSource.clear();
    m_githubErrorArgs.clear();
    const QString user = m_githubUser.trimmed();
    if (user.isEmpty()) {
        setGithubError(trSource("Write a GitHub user first."));
        return;
    }
    m_githubLoading = true;
    emit githubChanged();

    if (!m_githubToken.isEmpty()) {
        QNetworkReply *reply = network()->get(githubRequest(QUrl(githubApiBase() + "/user"), m_githubToken));
        connect(reply, &QNetworkReply::finished, this, [this, reply, generation, user] {
            reply->deleteLater();
            if (generation != m_githubGeneration)
                return;
            const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if (status != 200 || reply->error() != QNetworkReply::NoError) {
                m_githubLoading = false;
                if (status == 401 || status == 403)
                    setGithubError(trSource("GitHub rejected the token."));
                else if (status == 404)
                    setGithubError(trSource("GitHub user not found: %1"), {user});
                else
                    setGithubError(trSource("Could not reach GitHub: %1"), {reply->errorString()});
                return;
            }
            const QJsonObject object = QJsonDocument::fromJson(reply->readAll()).object();
            const QString login = object.value("login").toString();
            const QString endpoint = login.compare(user, Qt::CaseInsensitive) == 0
                ? QStringLiteral("/user/repos?affiliation=owner&sort=updated")
                : QStringLiteral("/users/%1/repos?sort=updated")
                      .arg(QString::fromLatin1(QUrl::toPercentEncoding(user)));
            requestGithubPage(generation, endpoint, 1, {});
        });
        return;
    }

    const QString endpoint = QStringLiteral("/users/%1/repos?sort=updated")
                                 .arg(QString::fromLatin1(QUrl::toPercentEncoding(user)));
    requestGithubPage(generation, endpoint, 1, {});
}

void Backend::requestGithubPage(int generation, const QString &endpoint, int page,
                                const QVariantList &accumulated) {
    if (generation != m_githubGeneration)
        return;
    const QString separator = endpoint.contains('?') ? QStringLiteral("&") : QStringLiteral("?");
    const QUrl url(githubApiBase() + endpoint + separator + "per_page=100&page=" + QString::number(page));
    QNetworkReply *reply = network()->get(githubRequest(url, m_githubToken));
    connect(reply, &QNetworkReply::finished, this, [this, reply, generation, endpoint, page, accumulated] {
        reply->deleteLater();
        if (generation != m_githubGeneration)
            return;
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status != 200 || reply->error() != QNetworkReply::NoError) {
            m_githubLoading = false;
            if (status == 404)
                setGithubError(trSource("GitHub user not found: %1"), {m_githubUser});
            else if (status == 401)
                setGithubError(trSource("GitHub rejected the token."));
            else if (status == 403)
                setGithubError(trSource("GitHub refused the request. Check the token or try again later."));
            else
                setGithubError(trSource("Could not reach GitHub: %1"), {reply->errorString()});
            return;
        }
        QJsonParseError parseError;
        const QJsonDocument document = QJsonDocument::fromJson(reply->readAll(), &parseError);
        if (parseError.error != QJsonParseError::NoError || !document.isArray()) {
            m_githubLoading = false;
            setGithubError(trSource("GitHub returned an unexpected response."));
            return;
        }
        const QJsonArray array = document.array();
        QVariantList next = accumulated;
        for (const QJsonValue &value : array)
            next << githubRepoMap(value.toObject(), m_projectsDir);
        if (array.size() == 100) {
            requestGithubPage(generation, endpoint, page + 1, next);
            return;
        }
        m_githubLoading = false;
        m_githubRepos = next;
        m_githubErrorSource.clear();
        m_githubErrorArgs.clear();
        emit githubChanged();
    });
}

void Backend::refreshGithubLocalState() {
    if (!m_githubRepos.isEmpty()) {
        QVariantList updated;
        for (const QVariant &value : m_githubRepos) {
            QVariantMap repo = value.toMap();
            const QString name = repo.value("name").toString();
            const QString localPath = name.isEmpty() ? QString() : QDir(m_projectsDir).filePath(name);
            repo["localPath"] = localPath;
            const bool cloned = !localPath.isEmpty() && QFileInfo::exists(localPath + "/.git");
            repo["cloned"] = cloned;
            repo["dirty"] = cloned && localRepoDirty(repo.value("fullName").toString());
            repo["favorite"] = m_favoriteRepos.contains(repo.value("fullName").toString());
            updated << repo;
        }
        m_githubRepos = updated;
    }
    emit githubChanged();
}

void Backend::cloneRepository(const QString &fullName) {
    cloneWithOptions(fullName, {}, false);
}

void Backend::cloneRepositoryWithOptions(const QString &fullName, const QString &branch, bool shallow) {
    cloneWithOptions(fullName, branch.trimmed(), shallow);
}

void Backend::cloneWithOptions(const QString &fullName, const QString &branch, bool shallow) {
    if (m_cloneProcess) {
        setGithubError(trSource("A clone is already running."));
        return;
    }
    QVariantMap found;
    for (const QVariant &value : m_githubRepos) {
        const QVariantMap repo = value.toMap();
        if (repo.value("fullName").toString() == fullName) {
            found = repo;
            break;
        }
    }
    if (found.isEmpty()) {
        setGithubError(trSource("Repository not found: %1"), {fullName});
        return;
    }
    const QString name = found.value("name").toString();
    if (name.isEmpty() || name.contains('/') || name == "." || name == "..") {
        setGithubError(trSource("Invalid repository name: %1"), {name});
        return;
    }
    const QString dest = QDir(m_projectsDir).filePath(name);
    if (QFileInfo::exists(dest + "/.git")) {
        refreshGithubLocalState();
        emit cloneFinished(fullName, dest, true, {});
        return;
    }
    if (QFileInfo::exists(dest)) {
        setGithubError(trSource("Folder already exists and is not a git repository: %1"), {dest});
        emit cloneFinished(fullName, dest, false, githubError());
        return;
    }
    if (!QDir().mkpath(m_projectsDir)) {
        setGithubError(trSource("Could not create the projects folder: %1"), {m_projectsDir});
        emit cloneFinished(fullName, dest, false, githubError());
        return;
    }
    const QString cloneUrl = found.value("cloneUrl").toString();
    const QUrl parsedUrl(cloneUrl);
    const QString scheme = parsedUrl.scheme().toLower();
    if (!parsedUrl.isValid() || cloneUrl.isEmpty()
        || (scheme != "https" && scheme != "http" && scheme != "file")) {
        setGithubError(trSource("The repository has no valid clone URL."));
        emit cloneFinished(fullName, dest, false, githubError());
        return;
    }
    if (QStandardPaths::findExecutable("git").isEmpty()) {
        setGithubError(trSource("Could not run git."));
        emit cloneFinished(fullName, dest, false, githubError());
        return;
    }

    auto *process = new QProcess(this);
    auto *locker = new QEventLoopLocker;
    m_cloneProcess = process;
    m_cloningRepo = fullName;
    m_cloningDest = dest;
    m_cloningProgress = 0.0;
    m_cloningStage.clear();
    m_cloneCanceled = false;
    m_cloneBranch = branch;
    m_cloneShallow = shallow;
    m_cloneUrl = cloneUrl;
    m_cloneRequestedFullName = fullName;
    m_lastCloneFullName = fullName;
    m_lastCloneBranch = branch;
    m_lastCloneShallow = shallow;
    m_cloneOutput.clear();
    m_githubErrorSource.clear();
    m_githubErrorArgs.clear();
    emit cloneChanged();
    process->setWorkingDirectory(m_projectsDir);
    process->setProcessChannelMode(QProcess::MergedChannels);
    QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
    environment.insert("GIT_TERMINAL_PROMPT", "0");
    process->setProcessEnvironment(environment);
    auto readProgress = [this](const QByteArray &data) {
        if (data.isEmpty())
            return;
        m_cloneOutput += QString::fromUtf8(data);
        if (m_cloneOutput.size() > 4000)
            m_cloneOutput = m_cloneOutput.right(4000);
        static const QRegularExpression progressRe(
            QStringLiteral("(Receiving objects|Resolving deltas|Compressing objects|Counting objects):\\s+(\\d+)%"));
        QRegularExpressionMatch match;
        const QString text = QString::fromUtf8(data);
        auto it = progressRe.globalMatch(text);
        while (it.hasNext())
            match = it.next();
        if (match.hasMatch()) {
            const double next = match.captured(2).toDouble() / 100.0;
            const QString stage = match.captured(1);
            if (next != m_cloningProgress || stage != m_cloningStage) {
                m_cloningProgress = next;
                m_cloningStage = stage;
                emit cloneChanged();
            }
        }
    };
    connect(process, &QProcess::readyReadStandardOutput, this, [this, process, readProgress] {
        readProgress(process->readAllStandardOutput());
    });
    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process, locker](int code, QProcess::ExitStatus status) {
                finishClone(process, locker, code == 0 && status == QProcess::NormalExit);
            });
    connect(process, &QProcess::errorOccurred, this, [this, process, locker](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart)
            return;
        finishClone(process, locker, false, process->errorString());
    });
    QStringList args{"clone", "--progress"};
    if (!branch.isEmpty())
        args << "--branch" << branch;
    if (shallow)
        args << "--depth" << "1";
    args << "--" << cloneUrl << dest;
    process->start("git", args);
}

void Backend::cancelClone() {
    if (!m_cloneProcess)
        return;
    m_cloneCanceled = true;
    m_cloneProcess->kill();
}

void Backend::retryClone() {
    if (m_lastCloneFullName.isEmpty() || m_cloneProcess)
        return;
    cloneWithOptions(m_lastCloneFullName, m_lastCloneBranch, m_lastCloneShallow);
}

void Backend::finishClone(QProcess *process, QEventLoopLocker *locker, bool ok, const QString &error) {
    if (process != m_cloneProcess)
        return;
    const QString fullName = m_cloningRepo;
    const QString dest = m_cloningDest;
    const bool canceled = m_cloneCanceled;
    const QByteArray rest = process->readAllStandardOutput();
    if (!rest.isEmpty()) {
        m_cloneOutput += QString::fromUtf8(rest);
        if (m_cloneOutput.size() > 4000)
            m_cloneOutput = m_cloneOutput.right(4000);
    }
    m_cloneProcess = nullptr;
    m_cloningRepo.clear();
    m_cloningDest.clear();
    m_cloneCanceled = false;
    m_cloningProgress = 0.0;
    m_cloningStage.clear();
    delete locker;
    process->deleteLater();
    QString detail = error.trimmed();
    if (detail.isEmpty())
        detail = m_cloneOutput.trimmed();
    m_cloneOutput.clear();
    if (canceled) {
        if (QFileInfo::exists(dest))
            QDir(dest).removeRecursively();
        setGithubError(trSource("Clone canceled."));
        emit cloneChanged();
        emit cloneFinished(fullName, dest, false, githubError());
        return;
    }
    emit cloneChanged();
    if (ok) {
        refreshGithubLocalState();
        setMessage(trSource("Cloned %1"), {fullName});
        emit cloneFinished(fullName, dest, true, {});
        return;
    }
    const QStringList lines = detail.split('\n', Qt::SkipEmptyParts);
    const QString last = lines.isEmpty()
        ? QCoreApplication::translate("Backend", trSource("Could not run git."))
        : lines.last().trimmed();
    setGithubError(trSource("Could not clone %1: %2"), {fullName, last});
    emit cloneFinished(fullName, dest, false, githubError());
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

// ---------------------------------------------------------------- settings

QString Backend::shortcut(const QString &action) const {
    return m_shortcuts.value(action).toString();
}

void Backend::setShortcut(const QString &action, const QString &sequence) {
    const QVariantMap defaults = defaultShortcuts();
    if (!defaults.contains(action))
        return;
    QString clean = sequence.trimmed();
    if (clean.isEmpty())
        clean = defaults.value(action).toString();
    if (m_shortcuts.value(action).toString() == clean)
        return;
    m_shortcuts[action] = clean;
    if (m_settings) {
        m_settings->setValue("shortcut_" + action, clean);
        m_settings->sync();
    }
    emit shortcutsChanged();
}

void Backend::resetShortcuts() {
    const QVariantMap defaults = defaultShortcuts();
    if (m_shortcuts == defaults)
        return;
    m_shortcuts = defaults;
    if (m_settings) {
        for (auto it = defaults.begin(); it != defaults.end(); ++it)
            m_settings->remove("shortcut_" + it.key());
        m_settings->sync();
    }
    emit shortcutsChanged();
}

void Backend::setFormatOnSave(bool enabled) {
    if (m_formatOnSave == enabled)
        return;
    m_formatOnSave = enabled;
    if (m_settings) {
        m_settings->setValue("formatOnSave", enabled);
        m_settings->sync();
    }
    emit settingsChanged();
}

void Backend::setAppLanguage(const QString &language) {
    const QString clean = language == "en" ? "en" : "es";
    if (m_appLanguage == clean)
        return;
    m_appLanguage = clean;
    if (m_settings) {
        m_settings->setValue("language", clean);
        m_settings->sync();
    }
    emit settingsChanged();
}

QString Backend::formatText(const QString &path, const QString &text) const {
    const QString suffix = QFileInfo(path).suffix().toLower();
    QString program;
    QStringList args;
    if (suffix == "c" || suffix == "cc" || suffix == "cpp" || suffix == "cxx" || suffix == "h"
        || suffix == "hh" || suffix == "hpp" || suffix == "hxx") {
        program = QStandardPaths::findExecutable("clang-format");
        if (program.isEmpty())
            return text;
        args << ("--assume-filename=" + path);
    } else if (suffix == "js" || suffix == "mjs" || suffix == "cjs" || suffix == "jsx" || suffix == "ts"
               || suffix == "tsx" || suffix == "json" || suffix == "css" || suffix == "scss"
               || suffix == "html" || suffix == "htm" || suffix == "md" || suffix == "markdown") {
        program = QStandardPaths::findExecutable("prettier");
        if (program.isEmpty())
            return text;
        args << "--stdin-filepath" << path;
    } else if (suffix == "py") {
        program = QStandardPaths::findExecutable("black");
        if (program.isEmpty())
            return text;
        args << "-q" << "-";
    } else if (suffix == "rs") {
        program = QStandardPaths::findExecutable("rustfmt");
        if (program.isEmpty())
            return text;
        args << "--emit" << "stdout";
    } else if (suffix == "go") {
        program = QStandardPaths::findExecutable("gofmt");
        if (program.isEmpty())
            return text;
    } else {
        return text;
    }
    QProcess process;
    process.start(program, args);
    if (!process.waitForStarted(800))
        return text;
    process.write(text.toUtf8());
    process.closeWriteChannel();
    if (!process.waitForFinished(3000)) {
        process.kill();
        process.waitForFinished(300);
        return text;
    }
    if (process.exitStatus() != QProcess::NormalExit || process.exitCode() != 0)
        return text;
    const QString formatted = QString::fromUtf8(process.readAllStandardOutput());
    return formatted.trimmed().isEmpty() ? text : formatted;
}

// ------------------------------------------------------------ tasks/wizard

void Backend::rebuildTasks() {
    QVariantList tasks;
    QSet<QString> seen;
    auto add = [&tasks, &seen](const QString &id, const QString &label, const QString &kind,
                               const QString &program, const QStringList &args) {
        if (id.isEmpty() || label.isEmpty() || seen.contains(id))
            return;
        seen.insert(id);
        tasks << QVariantMap{{"id", id}, {"label", label}, {"kind", kind},
                             {"program", program}, {"args", args}};
    };
    if (!validRepo()) {
        if (!m_tasks.isEmpty()) {
            m_tasks.clear();
            emit tasksChanged();
        }
        return;
    }

    // package.json scripts.
    QFile package(m_repoPath + "/package.json");
    if (package.open(QIODevice::ReadOnly)) {
        const QJsonDocument doc = QJsonDocument::fromJson(package.readAll());
        const QJsonObject scripts = doc.object().value("scripts").toObject();
        for (auto it = scripts.begin(); it != scripts.end(); ++it) {
            const QString name = it.key();
            if (name.isEmpty())
                continue;
            add("npm:" + name, "npm run " + name, "npm", "npm", {"run", name});
        }
    }
    // Makefile targets.
    for (const QString &makefile : {QStringLiteral("Makefile"), QStringLiteral("makefile"),
                                    QStringLiteral("GNUmakefile")}) {
        QFile file(m_repoPath + "/" + makefile);
        if (!file.open(QIODevice::ReadOnly))
            continue;
        static const QRegularExpression target(QStringLiteral("^([A-Za-z0-9][A-Za-z0-9_.-]*):(?!=)"));
        int count = 0;
        while (!file.atEnd() && count < 24) {
            const QString line = QString::fromUtf8(file.readLine()).trimmed();
            if (line.startsWith('#') || line.startsWith('\t'))
                continue;
            const QRegularExpressionMatch match = target.match(line);
            if (!match.hasMatch())
                continue;
            const QString name = match.captured(1);
            if (name == "Makefile" || name == "makefile")
                continue;
            add("make:" + name, "make " + name, "make", "make", {name});
            ++count;
        }
        break;
    }
    if (QFileInfo::exists(m_repoPath + "/Cargo.toml")) {
        add("cargo:build", "cargo build", "cargo", "cargo", {"build"});
        add("cargo:test", "cargo test", "cargo", "cargo", {"test"});
    }
    if (QFileInfo::exists(m_repoPath + "/pyproject.toml")) {
        add("pytest", "pytest", "python", "python3", {"-m", "pytest"});
    }
    if (tasks != m_tasks) {
        m_tasks = tasks;
        emit tasksChanged();
    }
}

QStringList Backend::projectTemplates() const {
    return {"empty", "web", "python", "node", "qt", "rust"};
}

bool Backend::createProject(const QString &parentDir, const QString &name, const QString &templateId) {
    static const QRegularExpression validName(QStringLiteral("^[A-Za-z0-9][A-Za-z0-9._-]*$"));
    const QString projectName = name.trimmed();
    if (!validName.match(projectName).hasMatch()) {
        setMessage(trSource("Invalid project name: %1"), {name});
        return false;
    }
    QString parent = parentDir.trimmed();
    if (parent.isEmpty())
        parent = m_projectsDir;
    parent = expandHome(parent);
    if (!QDir::isAbsolutePath(parent))
        parent = QDir::cleanPath(QDir::homePath() + "/" + parent);
    const QString dest = QDir(parent).filePath(projectName);
    if (QFileInfo::exists(dest) && !QDir(dest).entryList(QDir::AllEntries | QDir::NoDotAndDotDot).isEmpty()) {
        setMessage(trSource("Folder already exists: %1"), {dest});
        return false;
    }
    if (!QDir().mkpath(dest)) {
        setMessage(trSource("Could not create folder: %1"), {dest});
        return false;
    }
    auto writeFile = [&dest](const QString &path, const QString &content) {
        const QString full = dest + "/" + path;
        QDir().mkpath(QFileInfo(full).absolutePath());
        QFile file(full);
        if (!file.open(QIODevice::WriteOnly))
            return false;
        file.write(content.toUtf8());
        return true;
    };
    const QString kind = projectTemplates().contains(templateId) ? templateId : QStringLiteral("empty");
    writeFile("README.md", "# " + projectName + "\n");
    if (kind == "web") {
        writeFile("index.html", "<!doctype html>\n<html lang=\"en\">\n<head>\n"
                  "  <meta charset=\"utf-8\">\n  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
                  "  <title>" + projectName + "</title>\n  <link rel=\"stylesheet\" href=\"style.css\">\n"
                  "</head>\n<body>\n  <h1>" + projectName + "</h1>\n  <script src=\"app.js\"></script>\n</body>\n</html>\n");
        writeFile("style.css", "body {\n  font-family: sans-serif;\n  margin: 2rem;\n}\n");
        writeFile("app.js", "console.log(\"" + projectName + "\");\n");
    } else if (kind == "python") {
        writeFile("main.py", "def main():\n    print(\"Hello from " + projectName + "\")\n\n\n"
                  "if __name__ == \"__main__\":\n    main()\n");
        writeFile("pyproject.toml", "[project]\nname = \"" + projectName + "\"\nversion = \"0.1.0\"\n"
                  "requires-python = \">=3.10\"\n");
    } else if (kind == "node") {
        writeFile("package.json", "{\n  \"name\": \"" + projectName + "\",\n  \"version\": \"0.1.0\",\n"
                  "  \"private\": true,\n  \"scripts\": {\n    \"start\": \"node index.js\"\n  }\n}\n");
        writeFile("index.js", "console.log(\"" + projectName + "\");\n");
    } else if (kind == "qt") {
        writeFile("CMakeLists.txt", "cmake_minimum_required(VERSION 3.21)\nproject(" + projectName
                  + " LANGUAGES CXX)\n\nset(CMAKE_CXX_STANDARD 17)\nset(CMAKE_AUTOMOC ON)\n\n"
                  "find_package(Qt6 REQUIRED COMPONENTS Widgets)\n\nadd_executable(" + projectName
                  + " src/main.cpp)\ntarget_link_libraries(" + projectName + " PRIVATE Qt6::Widgets)\n");
        writeFile("src/main.cpp", "#include <QApplication>\n#include <QLabel>\n\nint main(int argc, char **argv) {\n"
                  "    QApplication app(argc, argv);\n    QLabel label(\"" + projectName + "\");\n"
                  "    label.resize(320, 120);\n    label.show();\n    return app.exec();\n}\n");
    } else if (kind == "rust") {
        writeFile("Cargo.toml", "[package]\nname = \"" + projectName + "\"\nversion = \"0.1.0\"\n"
                  "edition = \"2021\"\n");
        writeFile("src/main.rs", "fn main() {\n    println!(\"Hello from " + projectName + "\");\n}\n");
    }
    QString git = QStandardPaths::findExecutable("git");
    if (!git.isEmpty()) {
        QProcess init;
        init.setWorkingDirectory(dest);
        init.start(git, {"init", "-q"});
        init.waitForFinished(2000);
    }
    if (git.isEmpty() || !QFileInfo::exists(dest + "/.git")) {
        setMessage(trSource("Created folder %1, but git could not initialize a repository."), {dest});
        return false;
    }
    if (!setRepoPath(dest)) {
        return false;
    }
    setMessage(trSource("Created project %1"), {projectName});
    return true;
}

// ------------------------------------------------------------- diagnostics

void Backend::finishDiagnostics() {
    m_diagProcess = nullptr;
    m_diagnosticsRunning = false;
    emit diagnosticsChanged();
}

void Backend::runDiagnostics() {
    const int generation = ++m_diagnosticsGeneration;
    if (m_diagProcess) {
        m_diagProcess->disconnect(this);
        m_diagProcess->kill();
        m_diagProcess->deleteLater();
        m_diagProcess = nullptr;
    }
    m_diagnosticsRunning = false;
    QVariantList base;
    if (m_currentFile.isEmpty() || m_currentFileKind != "text" || !m_externalPath.isEmpty()) {
        if (!m_diagnostics.isEmpty()) {
            m_diagnostics.clear();
            emit diagnosticsChanged();
        }
        return;
    }
    const QString full = m_repoPath + "/" + m_currentFile;

    // Conflict markers are always worth showing, whatever the language.
    QFile source(full);
    QStringList contentLines;
    if (source.open(QIODevice::ReadOnly)) {
        const QString content = QString::fromUtf8(source.readAll());
        contentLines = content.split('\n');
        for (int i = 0; i < contentLines.size(); ++i) {
            if (contentLines.at(i).startsWith("<<<<<<<")) {
                base << QVariantMap{{"path", m_currentFile}, {"line", i + 1},
                                    {"message", tr("Merge conflict marker")},
                                    {"severity", "error"}, {"source", "conflict"}};
            }
        }
    }

    const QString suffix = QFileInfo(full).suffix().toLower();
    if (suffix == "json") {
        QJsonParseError error;
        QJsonDocument::fromJson(source.isOpen() ? QByteArray() : QByteArray(), &error);
        QFile jsonFile(full);
        if (jsonFile.open(QIODevice::ReadOnly)) {
            const QByteArray raw = jsonFile.readAll();
            QJsonParseError parseError;
            QJsonDocument::fromJson(raw, &parseError);
            if (parseError.error != QJsonParseError::NoError) {
                int line = 1;
                const QByteArray before = raw.left(int(parseError.offset));
                for (char c : before)
                    if (c == '\n')
                        ++line;
                base << QVariantMap{{"path", m_currentFile}, {"line", line},
                                    {"message", tr("Invalid JSON: %1").arg(parseError.errorString())},
                                    {"severity", "error"}, {"source", "json"}};
            }
        }
        m_diagnostics = base;
        finishDiagnostics();
        return;
    }

    QString program;
    QStringList args;
    if (suffix == "py") {
        program = QStandardPaths::findExecutable("python3");
        args = {"-m", "py_compile", full};
    } else if (suffix == "js" || suffix == "mjs" || suffix == "cjs") {
        program = QStandardPaths::findExecutable("node");
        args = {"--check", full};
    } else if (suffix == "sh" || suffix == "bash") {
        program = QStandardPaths::findExecutable("bash");
        args = {"-n", full};
    }
    if (program.isEmpty()) {
        m_diagnostics = base;
        finishDiagnostics();
        return;
    }
    auto *process = new QProcess(this);
    m_diagProcess = process;
    m_diagnosticsRunning = true;
    emit diagnosticsChanged();
    auto handle = [this, generation, base, process, suffix](int code, QProcess::ExitStatus status,
                                                             const QString &rawError) {
        if (process == m_diagProcess) {
            m_diagProcess = nullptr;
            process->deleteLater();
        }
        if (generation != m_diagnosticsGeneration)
            return;
        QVariantList result = base;
        const QString text = rawError.trimmed();
        if (code != 0 || status != QProcess::NormalExit) {
            bool matched = false;
            if (suffix == "py") {
                static const QRegularExpression where(QStringLiteral("line (\\d+)"));
                static const QRegularExpression what(QStringLiteral("([A-Za-z_]+Error: .*)"));
                const QRegularExpressionMatch w = where.match(text);
                const QRegularExpressionMatch m = what.match(text);
                if (w.hasMatch() || m.hasMatch()) {
                    matched = true;
                    result << QVariantMap{{"path", m_currentFile},
                                          {"line", w.hasMatch() ? w.captured(1).toInt() : 1},
                                          {"message", m.hasMatch() ? m.captured(1)
                                                                   : text.split('\n').last().trimmed()},
                                          {"severity", "error"}, {"source", "python"}};
                }
            } else if (suffix == "sh" || suffix == "bash") {
                static const QRegularExpression where(QStringLiteral(": line (\\d+): (.*)"));
                const QRegularExpressionMatch w = where.match(text);
                if (w.hasMatch()) {
                    matched = true;
                    result << QVariantMap{{"path", m_currentFile}, {"line", w.captured(1).toInt()},
                                          {"message", w.captured(2).trimmed()},
                                          {"severity", "error"}, {"source", "bash"}};
                }
            } else {
                static const QRegularExpression where(QStringLiteral(":(\\d+)\\n"));
                static const QRegularExpression what(QStringLiteral("((?:SyntaxError|ReferenceError|TypeError): .*|Unexpected .*)"));
                const QRegularExpressionMatch w = where.match(text);
                const QRegularExpressionMatch m = what.match(text);
                if (w.hasMatch() || m.hasMatch()) {
                    matched = true;
                    result << QVariantMap{{"path", m_currentFile},
                                          {"line", w.hasMatch() ? w.captured(1).toInt() : 1},
                                          {"message", m.hasMatch() ? m.captured(1)
                                                                   : text.split('\n').last().trimmed()},
                                          {"severity", "error"}, {"source", "node"}};
                }
            }
            if (!matched && !text.isEmpty()) {
                result << QVariantMap{{"path", m_currentFile}, {"line", 1},
                                      {"message", text.split('\n').first().trimmed()},
                                      {"severity", "error"}, {"source", suffix}};
            }
        }
        m_diagnostics = result;
        finishDiagnostics();
    };
    process->setProcessChannelMode(QProcess::MergedChannels);
    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [handle, process](int code, QProcess::ExitStatus status) {
                handle(code, status, QString::fromUtf8(process->readAllStandardOutput()));
            });
    connect(process, &QProcess::errorOccurred, this, [handle, process](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            handle(-1, QProcess::CrashExit, process->errorString());
    });
    process->start(program, args);
}

// --------------------------------------------------------------- git extras

void Backend::refreshGitExtras() {
    if (!validRepo()) {
        if (!m_stashes.isEmpty() || !m_remotes.isEmpty() || !m_tags.isEmpty()) {
            m_stashes.clear();
            m_remotes.clear();
            m_tags.clear();
            emit gitExtrasChanged();
        }
        return;
    }
    const int generation = m_generation;
    runGit({"stash", "list"}, [this, generation](int code, const QByteArray &out, const QString &) {
        if (generation != m_generation)
            return;
        QStringList list;
        if (code == 0) {
            for (const QString &line : QString::fromUtf8(out).split('\n', Qt::SkipEmptyParts))
                list << line.trimmed();
        }
        if (list != m_stashes) {
            m_stashes = list;
            emit gitExtrasChanged();
        }
    });
    runGit({"remote"}, [this, generation](int code, const QByteArray &out, const QString &) {
        if (generation != m_generation)
            return;
        QStringList list;
        if (code == 0)
            list = QString::fromUtf8(out).split('\n', Qt::SkipEmptyParts);
        list.sort();
        if (list != m_remotes) {
            m_remotes = list;
            emit gitExtrasChanged();
        }
    });
    runGit({"tag"}, [this, generation](int code, const QByteArray &out, const QString &) {
        if (generation != m_generation)
            return;
        QStringList list;
        if (code == 0) {
            list = QString::fromUtf8(out).split('\n', Qt::SkipEmptyParts);
            list.sort();
        }
        if (list != m_tags) {
            m_tags = list;
            emit gitExtrasChanged();
        }
    });
}

void Backend::runGitWithInput(const QStringList &args, const QByteArray &input, GitDone done) {
    auto *process = new QProcess(this);
    process->setWorkingDirectory(m_repoPath);
    auto *locker = new QEventLoopLocker;
    ++m_busyCount;
    emit busyChanged();
    auto finish = [this, process, locker, done](int code, QProcess::ExitStatus status) {
        const QByteArray out = process->readAllStandardOutput();
        const QString err = QString::fromUtf8(process->readAllStandardError()).trimmed();
        delete locker;
        process->deleteLater();
        if (--m_busyCount == 0)
            emit busyChanged();
        done(status == QProcess::NormalExit ? code : -1, out, err);
    };
    connect(process, &QProcess::started, this, [process, input] {
        process->write(input);
        process->closeWriteChannel();
    });
    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this, finish);
    connect(process, &QProcess::errorOccurred, this, [this, process, locker, done](QProcess::ProcessError error) {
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

static QStringList splitHunks(const QString &diff, QStringList *header)
{
    QStringList headerLines, hunks, current;
    bool inHunks = false;
    const QStringList lines = diff.split('\n');
    for (const QString &line : lines) {
        if (line.startsWith("@@")) {
            if (inHunks && !current.isEmpty())
                hunks << current.join('\n');
            current.clear();
            current << line;
            inHunks = true;
        } else if (inHunks) {
            current << line;
        } else {
            headerLines << line;
        }
    }
    if (inHunks && !current.isEmpty())
        hunks << current.join('\n');
    if (header)
        *header = headerLines;
    return hunks;
}

void Backend::stageHunk(const QString &path, int hunkIndex) {
    if (!validRepo())
        return;
    QString clean;
    if (!validRelativePath(path, &clean)) {
        setMessage(trSource("Invalid path: %1"), {path});
        return;
    }
    runGit({"diff", "--no-color", "--", clean}, [this, clean, hunkIndex](int code, const QByteArray &out, const QString &err) {
        if (code != 0) {
            setMessage(trSource("Could not stage the hunk: %1"), {err});
            return;
        }
        QStringList header;
        const QStringList hunks = splitHunks(QString::fromUtf8(out), &header);
        if (hunkIndex < 0 || hunkIndex >= hunks.size()) {
            setMessage(trSource("No changes in %1."), {clean});
            return;
        }
        const QByteArray patch = (header.join('\n') + "\n" + hunks.at(hunkIndex) + "\n").toUtf8();
        runGitWithInput({"apply", "--cached", "--whitespace=nowarn", "-"}, patch,
                        [this, clean](int applyCode, const QByteArray &, const QString &applyErr) {
                            if (applyCode != 0) {
                                setMessage(trSource("Could not stage the hunk: %1"), {applyErr});
                                return;
                            }
                            setMessage(trSource("Staged hunk in %1"), {clean});
                            refresh();
                        });
    });
}

void Backend::unstageHunk(const QString &path, int hunkIndex) {
    if (!validRepo())
        return;
    QString clean;
    if (!validRelativePath(path, &clean)) {
        setMessage(trSource("Invalid path: %1"), {path});
        return;
    }
    runGit({"diff", "--cached", "--no-color", "--", clean}, [this, clean, hunkIndex](int code, const QByteArray &out, const QString &err) {
        if (code != 0) {
            setMessage(trSource("Could not unstage the hunk: %1"), {err});
            return;
        }
        QStringList header;
        const QStringList hunks = splitHunks(QString::fromUtf8(out), &header);
        if (hunkIndex < 0 || hunkIndex >= hunks.size()) {
            setMessage(trSource("No changes in %1."), {clean});
            return;
        }
        const QByteArray patch = (header.join('\n') + "\n" + hunks.at(hunkIndex) + "\n").toUtf8();
        runGitWithInput({"apply", "--cached", "--reverse", "--whitespace=nowarn", "-"}, patch,
                        [this, clean](int applyCode, const QByteArray &, const QString &applyErr) {
                            if (applyCode != 0) {
                                setMessage(trSource("Could not unstage the hunk: %1"), {applyErr});
                                return;
                            }
                            setMessage(trSource("Unstaged hunk in %1"), {clean});
                            refresh();
                        });
    });
}

void Backend::stashSave(const QString &message) {
    if (!validRepo())
        return;
    QStringList args{"stash", "push", "-u"};
    const QString text = message.trimmed();
    if (!text.isEmpty())
        args << "-m" << text;
    setMessage(trSource("Stashing changes…"));
    runGit(args, [this](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(trSource("Could not stash changes: %1"), {err});
            return;
        }
        setMessage(trSource("Changes stashed."));
        refresh();
    });
}

void Backend::stashPop(int index) {
    if (!validRepo() || index < 0 || index > 999)
        return;
    runGit({"stash", "pop", QStringLiteral("stash@{%1}").arg(index)},
           [this](int code, const QByteArray &, const QString &err) {
               if (code != 0) {
                   setMessage(trSource("Could not pop the stash: %1"), {err});
                   return;
               }
               setMessage(trSource("Stash restored."));
               if (!m_currentFile.isEmpty())
                   reloadCurrent();
               refresh();
           });
}

void Backend::stashDrop(int index) {
    if (!validRepo() || index < 0 || index > 999)
        return;
    runGit({"stash", "drop", QStringLiteral("stash@{%1}").arg(index)},
           [this](int code, const QByteArray &, const QString &err) {
               if (code != 0) {
                   setMessage(trSource("Could not drop the stash: %1"), {err});
                   return;
               }
               setMessage(trSource("Stash dropped."));
               refresh();
           });
}

void Backend::addRemote(const QString &name, const QString &url) {
    static const QRegularExpression validName(QStringLiteral("^[A-Za-z0-9][A-Za-z0-9._-]*$"));
    const QString remoteName = name.trimmed();
    const QString remoteUrl = url.trimmed();
    if (!validRepo() || !validName.match(remoteName).hasMatch() || remoteUrl.isEmpty()
        || remoteUrl.startsWith('-')) {
        setMessage(trSource("Invalid remote name or URL."));
        return;
    }
    runGit({"remote", "add", remoteName, remoteUrl}, [this, remoteName](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(trSource("Could not add the remote: %1"), {err});
            return;
        }
        setMessage(trSource("Remote %1 added."), {remoteName});
        refresh();
    });
}

void Backend::removeRemote(const QString &name) {
    if (!validRepo() || !m_remotes.contains(name))
        return;
    runGit({"remote", "remove", name}, [this, name](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(trSource("Could not remove the remote: %1"), {err});
            return;
        }
        setMessage(trSource("Remote %1 removed."), {name});
        refresh();
    });
}

void Backend::createTag(const QString &name) {
    const QString tag = name.trimmed();
    if (!validRepo() || tag.isEmpty() || tag.startsWith('-') || tag.contains(' ')
        || tag.contains('~') || tag.contains('^') || tag.contains(':')) {
        setMessage(trSource("Invalid tag name: %1"), {name});
        return;
    }
    runGit({"tag", tag}, [this, tag](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(trSource("Could not create the tag: %1"), {err});
            return;
        }
        setMessage(trSource("Tag %1 created."), {tag});
        refresh();
    });
}

void Backend::deleteTag(const QString &name) {
    if (!validRepo() || !m_tags.contains(name))
        return;
    runGit({"tag", "-d", name}, [this, name](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(trSource("Could not delete the tag: %1"), {err});
            return;
        }
        setMessage(trSource("Tag %1 deleted."), {name});
        refresh();
    });
}

void Backend::compareBranches(const QString &base, const QString &head) {
    static const QRegularExpression validRef(QStringLiteral("^[A-Za-z0-9._/@-]+$"));
    const QString from = base.trimmed();
    const QString to = head.trimmed();
    if (!validRepo() || !validRef.match(from).hasMatch() || !validRef.match(to).hasMatch()
        || from.startsWith('-') || to.startsWith('-')) {
        setMessage(trSource("Choose two branches to compare."));
        return;
    }
    QVariantMap result{{"loading", true}, {"title", from + " → " + to}, {"base", from}, {"head", to},
                       {"commits", ""}, {"stat", ""}, {"error", ""}};
    m_branchCompare = result;
    emit branchCompareChanged();
    runGit({"log", "--oneline", "--no-color", from + ".." + to},
           [this, result, from, to](int code, const QByteArray &out, const QString &err) {
               if (code != 0) {
                   QVariantMap failed = result;
                   failed["loading"] = false;
                   failed["error"] = err.isEmpty() ? tr("Could not compare the branches.") : err;
                   m_branchCompare = failed;
                   emit branchCompareChanged();
                   return;
               }
               const QString commits = QString::fromUtf8(out).trimmed();
               runGit({"diff", "--stat", "--no-color", from + "..." + to},
                      [this, result, commits](int statCode, const QByteArray &statOut, const QString &) {
                          QVariantMap done = result;
                          done["loading"] = false;
                          done["commits"] = commits;
                          done["stat"] = statCode == 0 ? QString::fromUtf8(statOut).trimmed() : QString();
                          m_branchCompare = done;
                          emit branchCompareChanged();
                      });
           });
}

void Backend::loadConflictSides(const QString &path) {
    QString clean;
    if (!validRelativePath(path, &clean)) {
        m_conflictSides.clear();
        emit conflictSidesChanged();
        return;
    }
    const QString text = conflictContent(clean);
    QStringList oursLines, baseLines, theirsLines;
    QStringList current;
    enum Mode { Normal, Ours, Base, Theirs };
    Mode mode = Normal;
    bool hasBase = false;
    const QStringList lines = text.split('\n');
    for (const QString &line : lines) {
        if (line.startsWith("<<<<<<<")) {
            mode = Ours;
            current.clear();
        } else if (line.startsWith("|||||||") && mode == Ours) {
            oursLines << current;
            current.clear();
            mode = Base;
            hasBase = true;
        } else if (line.startsWith("=======") && (mode == Ours || mode == Base)) {
            if (mode == Ours)
                oursLines << current;
            else
                baseLines << current;
            current.clear();
            mode = Theirs;
        } else if (line.startsWith(">>>>>>>") && mode == Theirs) {
            theirsLines << current;
            current.clear();
            mode = Normal;
        } else {
            if (mode == Ours)
                current << line;
            else if (mode == Base)
                current << line;
            else if (mode == Theirs)
                current << line;
            else {
                oursLines << line;
                baseLines << line;
                theirsLines << line;
            }
        }
    }
    if (mode != Normal) {
        oursLines << current;
        theirsLines << current;
    }
    m_conflictSides = QVariantMap{{"path", clean},
                                  {"ours", oursLines.join('\n')},
                                  {"base", hasBase ? baseLines.join('\n') : QString()},
                                  {"theirs", theirsLines.join('\n')}};
    emit conflictSidesChanged();
}

QStringList Backend::commitMessageSuggestions() const {
    QStringList out;
    if (m_changedPaths.isEmpty())
        return out;
    QStringList names;
    for (int i = 0; i < m_changedPaths.size() && i < 2; ++i)
        names << QFileInfo(m_changedPaths.at(i)).fileName();
    QString summary = names.join(", ");
    if (m_changedPaths.size() > 2)
        summary += QStringLiteral(", …");
    bool allAdded = true, allDeleted = true;
    for (const QVariant &value : m_changeList) {
        const QString status = value.toMap().value("status").toString();
        if (!(status == "A" || status == "??"))
            allAdded = false;
        if (status != "D")
            allDeleted = false;
    }
    const QString verb = allAdded ? QStringLiteral("Add") : (allDeleted ? QStringLiteral("Delete") : QStringLiteral("Update"));
    out << verb + " " + summary;
    if (m_changedPaths.size() == 1)
        out << QStringLiteral("Refine ") + summary;
    else
        out << QStringLiteral("Refactor ") + summary;
    out << QStringLiteral("WIP: ") + summary;
    return out;
}

void Backend::pushFileUndo(const QVariantMap &entry) {
    m_fileUndo.append(entry);
    while (m_fileUndo.size() > 12)
        m_fileUndo.removeFirst();
    emit fileUndoChanged();
}

QString Backend::fileUndoLabel() const {
    if (m_fileUndo.isEmpty())
        return {};
    const QVariantMap entry = m_fileUndo.last();
    if (entry.value("type").toString() == "delete")
        return tr("Undo delete of %1").arg(entry.value("path").toString());
    return tr("Undo rename of %1 to %2").arg(entry.value("from").toString(), entry.value("to").toString());
}

void Backend::undoFileOperation() {
    if (m_fileUndo.isEmpty() || !validRepo())
        return;
    const QVariantMap entry = m_fileUndo.takeLast();
    const QString type = entry.value("type").toString();
    if (type == "delete") {
        const QString path = entry.value("path").toString();
        QString clean;
        if (!validRelativePath(path, &clean)) {
            emit fileUndoChanged();
            return;
        }
        const QString full = m_repoPath + "/" + clean;
        QDir().mkpath(QFileInfo(full).absolutePath());
        QSaveFile file(full);
        const QByteArray data = entry.value("content").toByteArray();
        if (!file.open(QIODevice::WriteOnly) || file.write(data) != data.size() || !file.commit()) {
            setMessage(trSource("Could not undo the file change."));
            m_fileUndo.append(entry);
            emit fileUndoChanged();
            return;
        }
        setMessage(trSource("Undid delete of %1"), {clean});
        if (m_currentFile.isEmpty())
            openFile(clean);
    } else if (type == "rename") {
        const QString from = entry.value("from").toString();
        const QString to = entry.value("to").toString();
        const QString fromFull = m_repoPath + "/" + from;
        const QString toFull = m_repoPath + "/" + to;
        if (QFileInfo::exists(toFull) && !QFileInfo::exists(fromFull)) {
            QDir().mkpath(QFileInfo(fromFull).absolutePath());
            if (!QFile::rename(toFull, fromFull)) {
                setMessage(trSource("Could not undo the file change."));
                m_fileUndo.append(entry);
                emit fileUndoChanged();
                return;
            }
            for (QString &recent : m_recentFiles)
                if (recent == to)
                    recent = from;
            if (m_lastFile == to)
                m_lastFile = from;
            persistRecent();
            emit recentFilesChanged();
            if (m_currentFile == to) {
                m_currentFile = from;
                m_currentFileUrl = QUrl::fromLocalFile(fromFull).toString();
                ++m_fileRevision;
                emit currentFileChanged();
                if (m_currentFileKind == "pdf")
                    startPdfPreview();
                else
                    emit previewChanged();
            }
            setMessage(trSource("Undid rename of %1 to %2"), {to, from});
        }
    }
    emit fileUndoChanged();
    refresh();
}

void Backend::showFileHistory(const QString &path) {
    QString clean;
    if (!validRelativePath(path, &clean) || !validRepo())
        return;
    const int generation = ++m_fileHistoryGeneration;
    m_fileHistoryPath = clean;
    emit fileHistoryChanged();
    runGit({"log", "-n", "30", "--pretty=format:%h%x1f%s%x1f%an%x1f%ar", "--", clean},
           [this, generation, clean](int code, const QByteArray &out, const QString &) {
               if (generation != m_fileHistoryGeneration)
                   return;
               QVariantList list;
               if (code == 0) {
                   for (const QString &line : QString::fromUtf8(out).split('\n', Qt::SkipEmptyParts)) {
                       const QStringList parts = line.split(QChar('\x1f'));
                       if (parts.size() < 4)
                           continue;
                       list << QVariantMap{{"hash", parts.at(0)}, {"subject", parts.at(1)},
                                           {"author", parts.at(2)}, {"date", parts.at(3)}};
                   }
               }
               m_fileHistory = list;
               m_fileHistoryPath = clean;
               emit fileHistoryChanged();
           });
}

int Backend::replaceInRepository(const QString &query, const QString &replacement, bool matchCase) {
    if (!validRepo() || query.isEmpty())
        return 0;
    int total = 0;
    int filesChanged = 0;
    const QStringList files = m_files;
    for (const QString &path : files) {
        const QString full = m_repoPath + "/" + path;
        QFile file(full);
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QByteArray raw = file.readAll();
        file.close();
        if (raw.contains('\0'))
            continue;
        const QString text = QString::fromUtf8(raw);
        QString result;
        result.reserve(text.size());
        int count = 0;
        if (matchCase) {
            qsizetype from = 0;
            for (;;) {
                const qsizetype at = text.indexOf(query, from);
                if (at < 0)
                    break;
                result += text.mid(from, at - from);
                result += replacement;
                from = at + query.size();
                ++count;
            }
            result += text.mid(from);
        } else {
            const QString lowerText = text.toLower();
            const QString lowerQuery = query.toLower();
            qsizetype from = 0;
            for (;;) {
                const qsizetype at = lowerText.indexOf(lowerQuery, from);
                if (at < 0)
                    break;
                result += text.mid(from, at - from);
                result += replacement;
                from = at + query.size();
                ++count;
            }
            result += text.mid(from);
        }
        if (count == 0)
            continue;
        QSaveFile out(full);
        out.setDirectWriteFallback(false);
        if (!out.open(QIODevice::WriteOnly))
            continue;
        const QByteArray data = result.toUtf8();
        if (out.write(data) != data.size() || !out.commit())
            continue;
        total += count;
        ++filesChanged;
        if (m_currentFile == path)
            reloadCurrent();
    }
    if (total > 0) {
        setMessage(trSource("Replaced %1 occurrences in %2 files"), {QString::number(total), QString::number(filesChanged)});
        refresh();
    } else {
        setMessage(trSource("No matches to replace."));
    }
    return total;
}

// ------------------------------------------------------------- GitHub extras

bool Backend::localRepoDirty(const QString &fullName) const {
    QString localPath;
    for (const QVariant &value : m_githubRepos) {
        const QVariantMap repo = value.toMap();
        if (repo.value("fullName").toString() == fullName) {
            localPath = repo.value("localPath").toString();
            break;
        }
    }
    if (localPath.isEmpty()) {
        const QString name = fullName.section('/', -1);
        if (name.isEmpty())
            return false;
        localPath = QDir(m_projectsDir).filePath(name);
    }
    if (!QFileInfo::exists(localPath + "/.git"))
        return false;
    QProcess process;
    process.setWorkingDirectory(localPath);
    process.start("git", {"status", "--porcelain"});
    if (!process.waitForFinished(700))
        return false;
    return process.exitStatus() == QProcess::NormalExit && process.exitCode() == 0
           && !process.readAllStandardOutput().trimmed().isEmpty();
}

void Backend::toggleFavorite(const QString &fullName) {
    const QString name = fullName.trimmed();
    if (name.isEmpty())
        return;
    if (m_favoriteRepos.contains(name))
        m_favoriteRepos.removeAll(name);
    else
        m_favoriteRepos.prepend(name);
    while (m_favoriteRepos.size() > 30)
        m_favoriteRepos.removeLast();
    if (m_settings) {
        m_settings->setValue("favoriteRepos", m_favoriteRepos);
        m_settings->sync();
    }
    emit favoritesChanged();
    refreshGithubLocalState();
}

void Backend::publishRepository(const QString &description, bool isPrivate) {
    if (m_publishing)
        return;
    if (!validRepo()) {
        setGithubError(trSource("Open a git repository before publishing."));
        emit operationFinished("publish", false);
        return;
    }
    if (m_githubToken.isEmpty()) {
        setGithubError(trSource("A token is required to publish to GitHub."));
        emit operationFinished("publish", false);
        return;
    }
    if (m_repoName.isEmpty()) {
        setGithubError(trSource("The repository has no name."));
        emit operationFinished("publish", false);
        return;
    }
    m_publishing = true;
    m_publishStatus = tr("Creating repository on GitHub…");
    emit publishChanged();
    QJsonObject payload;
    payload["name"] = m_repoName;
    payload["description"] = description.trimmed();
    payload["private"] = isPrivate;
    const QByteArray body = QJsonDocument(payload).toJson(QJsonDocument::Compact);
    QNetworkRequest request = githubRequest(QUrl(githubApiBase() + "/user/repos"), m_githubToken);
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    QNetworkReply *reply = network()->post(request, body);
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray response = reply->readAll();
        const QJsonObject object = QJsonDocument::fromJson(response).object();
        if (status != 200 && status != 201) {
            QString detail = object.value("message").toString();
            if (detail.isEmpty())
                detail = reply->errorString();
            if (status == 401 || status == 403)
                setGithubError(trSource("GitHub rejected the token."));
            else
                setGithubError(trSource("GitHub could not create the repository: %1"), {detail});
            m_publishing = false;
            m_publishStatus.clear();
            emit publishChanged();
            emit operationFinished("publish", false);
            return;
        }
        const QString cloneUrl = object.value("clone_url").toString();
        const QString htmlUrl = object.value("html_url").toString();
        if (cloneUrl.isEmpty()) {
            setGithubError(trSource("GitHub returned an unexpected response."));
            m_publishing = false;
            m_publishStatus.clear();
            emit publishChanged();
            emit operationFinished("publish", false);
            return;
        }
        m_publishStatus = tr("Pushing to GitHub…");
        emit publishChanged();
        auto push = [this, cloneUrl, htmlUrl]() {
            setMessage(trSource("Pushing to GitHub…"));
            runGit({"push", "-u", "origin", "HEAD"}, [this, htmlUrl](int code, const QByteArray &, const QString &err) {
                m_publishing = false;
                if (code != 0) {
                    m_publishStatus.clear();
                    setMessage(trSource("Could not push to GitHub: %1"), {err});
                    emit publishChanged();
                    emit operationFinished("publish", false);
                    return;
                }
                m_publishStatus = tr("Published at %1").arg(htmlUrl);
                setMessage(trSource("Published at %1"), {htmlUrl});
                emit publishChanged();
                emit operationFinished("publish", true);
                refresh();
            });
        };
        runGit({"remote", "add", "origin", cloneUrl}, [this, cloneUrl, push](int code, const QByteArray &, const QString &) {
            if (code == 0) {
                push();
                return;
            }
            runGit({"remote", "set-url", "origin", cloneUrl}, [this, push](int setCode, const QByteArray &, const QString &err) {
                if (setCode != 0) {
                    m_publishing = false;
                    m_publishStatus.clear();
                    setMessage(trSource("Could not add the remote: %1"), {err});
                    emit publishChanged();
                    emit operationFinished("publish", false);
                    return;
                }
                push();
            });
        });
    });
}

bool Backend::detectGithubAuth() {
    QString token = qEnvironmentVariable("GITHUB_TOKEN").trimmed();
    if (token.isEmpty())
        token = qEnvironmentVariable("GH_TOKEN").trimmed();
    if (token.isEmpty()) {
        const QString gh = QStandardPaths::findExecutable("gh");
        if (!gh.isEmpty()) {
            QProcess process;
            process.start(gh, {"auth", "token"});
            if (process.waitForFinished(2500) && process.exitStatus() == QProcess::NormalExit
                && process.exitCode() == 0)
                token = QString::fromUtf8(process.readAllStandardOutput()).trimmed();
        }
    }
    if (token.isEmpty()) {
        setGithubError(trSource("No GitHub token found. Install gh and run gh auth login, or paste a token."));
        return false;
    }
    m_githubToken = token;
    if (m_settings) {
        m_settings->setValue("githubToken", m_githubToken);
        m_settings->sync();
    }
    m_githubErrorSource.clear();
    m_githubErrorArgs.clear();
    setMessage(trSource("GitHub token detected."));
    emit githubChanged();
    return true;
}

void Backend::githubGetJson(const QString &endpoint, int generation,
                            const std::function<void(int, const QJsonObject &, const QJsonArray &, const QString &)> &done) {
    QNetworkReply *reply = network()->get(githubRequest(QUrl(githubApiBase() + endpoint), m_githubToken));
    connect(reply, &QNetworkReply::finished, this, [reply, generation, done] {
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray body = reply->readAll();
        QJsonParseError parseError;
        const QJsonDocument document = QJsonDocument::fromJson(body, &parseError);
        QString error;
        if (status < 200 || status >= 300) {
            error = document.object().value("message").toString();
            if (error.isEmpty())
                error = status == 401 ? QStringLiteral("GitHub rejected the token.")
                                      : QStringLiteral("HTTP %1").arg(status);
        } else if (parseError.error != QJsonParseError::NoError) {
            error = QStringLiteral("GitHub returned an unexpected response.");
        }
        done(status, document.object(), document.array(), error);
    });
    Q_UNUSED(generation);
}

void Backend::fetchGithubActivity() {
    const int generation = ++m_githubActivityGeneration;
    QVariantMap activity;
    activity["loading"] = true;
    activity["error"] = "";
    activity["notifications"] = QVariantList{};
    activity["issues"] = QVariantList{};
    activity["pulls"] = QVariantList{};
    activity["actions"] = QVariantList{};
    m_githubActivity = activity;
    m_githubActivityPending = 0;
    emit githubActivityChanged();
    const QString user = m_githubUser.trimmed();
    if (user.isEmpty()) {
        activity["loading"] = false;
        activity["error"] = tr("Write a GitHub user first.");
        m_githubActivity = activity;
        emit githubActivityChanged();
        return;
    }
    auto finishOne = [this, generation]() {
        if (generation != m_githubActivityGeneration)
            return;
        if (m_githubActivityPending > 0)
            --m_githubActivityPending;
        if (m_githubActivityPending == 0) {
            QVariantMap done = m_githubActivity;
            done["loading"] = false;
            m_githubActivity = done;
            emit githubActivityChanged();
        }
    };
    auto fail = [this, generation, finishOne](const QString &error) {
        if (generation != m_githubActivityGeneration)
            return;
        QVariantMap act = m_githubActivity;
        const QString current = act.value("error").toString();
        if (current.isEmpty())
            act["error"] = tr("Could not load GitHub activity: %1").arg(error);
        m_githubActivity = act;
        finishOne();
    };
    auto storeList = [this, generation](const QString &key, const QVariantList &list) {
        if (generation != m_githubActivityGeneration)
            return;
        QVariantMap act = m_githubActivity;
        act[key] = list;
        m_githubActivity = act;
    };
    auto parseSearch = [](const QJsonArray &array) {
        QVariantList list;
        for (const QJsonValue &value : array) {
            const QJsonObject item = value.toObject();
            const QString repoUrl = item.value("repository_url").toString();
            QString repo;
            const int marker = repoUrl.indexOf("/repos/");
            if (marker >= 0)
                repo = repoUrl.mid(marker + 7);
            list << QVariantMap{{"title", item.value("title").toString()},
                                {"number", item.value("number").toInt()},
                                {"url", item.value("html_url").toString()},
                                {"repo", repo},
                                {"state", item.value("state").toString()},
                                {"updatedAt", item.value("updated_at").toString().left(10)}};
        }
        return list;
    };

    ++m_githubActivityPending;
    githubGetJson("/search/issues?q=" + QString::fromLatin1(QUrl::toPercentEncoding("author:" + user + " type:issue state:open"))
                  + "&per_page=20", generation,
                  [generation, this, storeList, parseSearch, fail, finishOne](int, const QJsonObject &object, const QJsonArray &, const QString &error) {
                      if (generation != m_githubActivityGeneration)
                          return;
                      if (!error.isEmpty())
                          fail(error);
                      else
                          storeList("issues", parseSearch(object.value("items").toArray()));
                      finishOne();
                  });
    ++m_githubActivityPending;
    githubGetJson("/search/issues?q=" + QString::fromLatin1(QUrl::toPercentEncoding("author:" + user + " type:pr state:open"))
                  + "&per_page=20", generation,
                  [generation, this, storeList, parseSearch, fail, finishOne](int, const QJsonObject &object, const QJsonArray &, const QString &error) {
                      if (generation != m_githubActivityGeneration)
                          return;
                      if (!error.isEmpty())
                          fail(error);
                      else
                          storeList("pulls", parseSearch(object.value("items").toArray()));
                      finishOne();
                  });
    if (!m_githubToken.isEmpty()) {
        ++m_githubActivityPending;
        githubGetJson("/notifications?all=false&per_page=30", generation,
                      [generation, this, storeList, fail, finishOne](int, const QJsonObject &, const QJsonArray &array, const QString &error) {
                          if (generation != m_githubActivityGeneration)
                              return;
                          if (!error.isEmpty()) {
                              fail(error);
                              finishOne();
                              return;
                          }
                          QVariantList list;
                          for (const QJsonValue &value : array) {
                              const QJsonObject item = value.toObject();
                              const QJsonObject repo = item.value("repository").toObject();
                              const QJsonObject subject = item.value("subject").toObject();
                              list << QVariantMap{{"title", subject.value("title").toString()},
                                                  {"type", item.value("type").toString()},
                                                  {"reason", item.value("reason").toString()},
                                                  {"repo", repo.value("full_name").toString()},
                                                  {"url", repo.value("html_url").toString()},
                                                  {"updatedAt", item.value("updated_at").toString().left(10)}};
                          }
                          storeList("notifications", list);
                          finishOne();
                      });
    }
    QString slug;
    if (validRepo()) {
        QProcess remote;
        remote.setWorkingDirectory(m_repoPath);
        remote.start("git", {"config", "--get", "remote.origin.url"});
        if (remote.waitForFinished(700) && remote.exitCode() == 0)
            slug = githubSlugFromRemote(QString::fromUtf8(remote.readAllStandardOutput()));
    }
    if (slug.isEmpty() && !m_githubRepos.isEmpty())
        slug = m_githubRepos.first().toMap().value("fullName").toString();
    if (!slug.isEmpty()) {
        ++m_githubActivityPending;
        githubGetJson("/repos/" + slug + "/actions/runs?per_page=5", generation,
                      [generation, this, storeList, fail, finishOne](int, const QJsonObject &object, const QJsonArray &, const QString &error) {
                          if (generation != m_githubActivityGeneration)
                              return;
                          if (!error.isEmpty()) {
                              fail(error);
                              finishOne();
                              return;
                          }
                          QVariantList list;
                          const QJsonArray runs = object.value("workflow_runs").toArray();
                          for (const QJsonValue &value : runs) {
                              const QJsonObject run = value.toObject();
                              list << QVariantMap{{"name", run.value("name").toString()},
                                                  {"title", run.value("display_title").toString()},
                                                  {"status", run.value("status").toString()},
                                                  {"conclusion", run.value("conclusion").toString()},
                                                  {"branch", run.value("head_branch").toString()},
                                                  {"url", run.value("html_url").toString()},
                                                  {"updatedAt", run.value("updated_at").toString().left(10)}};
                          }
                          storeList("actions", list);
                          finishOne();
                      });
    }
    if (m_githubActivityPending == 0) {
        QVariantMap done = m_githubActivity;
        done["loading"] = false;
        m_githubActivity = done;
        emit githubActivityChanged();
    }
}

void Backend::searchGithub(const QString &query) {
    const QString term = query.trimmed();
    const int generation = ++m_githubSearchGeneration;
    QVariantMap act = m_githubActivity;
    act["searchQuery"] = term;
    act["searchLoading"] = !term.isEmpty();
    act["searchError"] = "";
    if (term.isEmpty())
        act["searchResults"] = QVariantList{};
    m_githubActivity = act;
    emit githubActivityChanged();
    if (term.isEmpty())
        return;
    const QString endpoint = "/search/repositories?q=" + QString::fromLatin1(QUrl::toPercentEncoding(term))
                             + "&per_page=30";
    QNetworkReply *reply = network()->get(githubRequest(QUrl(githubApiBase() + endpoint), m_githubToken));
    connect(reply, &QNetworkReply::finished, this, [this, reply, generation] {
        reply->deleteLater();
        if (generation != m_githubSearchGeneration)
            return;
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QJsonDocument document = QJsonDocument::fromJson(reply->readAll());
        QVariantMap act = m_githubActivity;
        act["searchLoading"] = false;
        if (status != 200) {
            QString detail = document.object().value("message").toString();
            if (detail.isEmpty())
                detail = reply->errorString();
            act["searchError"] = tr("Could not search GitHub: %1").arg(detail);
            act["searchResults"] = QVariantList{};
        } else {
            QVariantList results;
            const QJsonArray items = document.object().value("items").toArray();
            for (const QJsonValue &value : items) {
                QVariantMap repo = githubRepoMap(value.toObject(), m_projectsDir);
                repo["favorite"] = m_favoriteRepos.contains(repo.value("fullName").toString());
                repo["dirty"] = localRepoDirty(repo.value("fullName").toString());
                results << repo;
            }
            act["searchResults"] = results;
        }
        m_githubActivity = act;
        emit githubActivityChanged();
    });
}

void Backend::checkForUpdates(bool force) {
    if (m_updateInfo.value("checking").toBool())
        return;
    if (!force && m_updateInfo.value("checked").toBool())
        return;
    const int generation = ++m_updateGeneration;
    m_updateInfo = QVariantMap{{"checking", true}, {"checked", false}, {"available", false},
                               {"latest", m_updateInfo.value("latest")}, {"url", m_updateInfo.value("url")},
                               {"error", ""}};
    emit updateChanged();
    QNetworkReply *reply = network()->get(githubRequest(
        QUrl(githubApiBase() + "/repos/Hyppycamboyano/Taller/releases/latest"), {}));
    connect(reply, &QNetworkReply::finished, this, [this, reply, generation] {
        reply->deleteLater();
        if (generation != m_updateGeneration)
            return;
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QJsonObject object = QJsonDocument::fromJson(reply->readAll()).object();
        QVariantMap info{{"checking", false}, {"checked", true}, {"available", false},
                         {"latest", ""}, {"url", ""}, {"error", ""}};
        if (status != 200) {
            info["error"] = tr("Could not check for updates: %1")
                                .arg(reply->errorString().isEmpty() ? QStringLiteral("HTTP %1").arg(status)
                                                                    : reply->errorString());
        } else {
            const QString tag = object.value("tag_name").toString();
            info["latest"] = tag;
            info["url"] = object.value("html_url").toString();
            info["available"] = versionNewer(tag, appVersion());
        }
        m_updateInfo = info;
        emit updateChanged();
    });
}

QString Backend::appVersion() const {
    return QCoreApplication::applicationVersion().isEmpty()
               ? QStringLiteral("0.6.2")
               : QCoreApplication::applicationVersion();
}

// ------------------------------------------------------------ agent review

void Backend::beginAgentReview() {
    if (!validRepo())
        return;
    m_agentBaselineFiles.clear();
    m_agentBaselineAbsent.clear();
    m_agentBaselineChanged = m_changedPaths;
    for (const QString &path : m_agentBaselineChanged) {
        const QString full = m_repoPath + "/" + path;
        QFile file(full);
        if (file.open(QIODevice::ReadOnly))
            m_agentBaselineFiles.insert(path, file.readAll());
        else
            m_agentBaselineAbsent.insert(path);
    }
    m_agentReviewActive = true;
    emit agentReviewChanged();
}

QStringList Backend::agentChangedPaths() const {
    return m_changedPaths;
}

void Backend::acceptAgentChanges() {
    if (!m_agentReviewActive)
        return;
    m_agentReviewActive = false;
    m_agentBaselineFiles.clear();
    m_agentBaselineAbsent.clear();
    m_agentBaselineChanged.clear();
    setMessage(trSource("Kept opencode changes."));
    emit agentReviewChanged();
}

void Backend::discardAgentChanges() {
    if (!m_agentReviewActive)
        return;
    const QSet<QString> baseline = QSet<QString>(m_agentBaselineChanged.begin(), m_agentBaselineChanged.end());
    const QStringList currentChanged = m_changedPaths;
    const QStringList currentUntracked = m_untrackedPaths;
    QProcess reset;
    reset.setWorkingDirectory(m_repoPath);
    reset.start("git", {"checkout", "--", "."});
    reset.waitForFinished(2000);
    for (auto it = m_agentBaselineFiles.begin(); it != m_agentBaselineFiles.end(); ++it) {
        const QString full = m_repoPath + "/" + it.key();
        QDir().mkpath(QFileInfo(full).absolutePath());
        QSaveFile file(full);
        if (file.open(QIODevice::WriteOnly)) {
            file.write(it.value());
            file.commit();
        }
    }
    for (const QString &path : m_agentBaselineAbsent) {
        const QString full = m_repoPath + "/" + path;
        if (QFileInfo::exists(full))
            QFile::remove(full);
    }
    for (const QString &path : currentUntracked) {
        if (baseline.contains(path))
            continue;
        const QString full = m_repoPath + "/" + path;
        if (QFileInfo::exists(full))
            QFile::remove(full);
    }
    for (const QString &path : currentChanged) {
        if (baseline.contains(path))
            continue;
        // Tracked files changed by the agent were reset above; directories left
        // empty by removed untracked files are harmless.
        Q_UNUSED(path);
    }
    m_agentReviewActive = false;
    m_agentBaselineFiles.clear();
    m_agentBaselineAbsent.clear();
    m_agentBaselineChanged.clear();
    setMessage(trSource("Discarded opencode changes."));
    emit agentReviewChanged();
    if (!m_currentFile.isEmpty())
        reloadCurrent();
    refresh();
}
