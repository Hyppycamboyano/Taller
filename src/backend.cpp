#include "backend.h"

#include <QDir>
#include <QEventLoopLocker>
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>
#include <QStandardPaths>

namespace {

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

} // namespace

Backend::Backend(const QString &repoPath, QObject *parent) : QObject(parent) {
    m_repoPath = repoPath.isEmpty()
        ? qEnvironmentVariable("TALLER_REPO", QDir::homePath() + "/Projects/web-profesor")
        : repoPath;
    m_repoName = QFileInfo(m_repoPath).fileName();

    // The repository is touched from outside too (a commit from opencode, a
    // push): watch git's own files and refresh when they change, never poll.
    m_watchTimer.setSingleShot(true);
    m_watchTimer.setInterval(300);
    connect(&m_watchTimer, &QTimer::timeout, this, &Backend::refresh);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this](const QString &) {
        watchRepo();
        m_watchTimer.start();
    });
    watchRepo();
    refresh();
}

bool Backend::validRepo() const {
    return QFileInfo::exists(m_repoPath + "/.git");
}

void Backend::watchRepo() {
    if (!validRepo())
        return;
    const QStringList wanted{m_repoPath + "/.git/HEAD", m_repoPath + "/.git/index"};
    for (const QString &path : wanted) {
        if (QFileInfo::exists(path) && !m_watcher.files().contains(path))
            m_watcher.addPath(path);
    }
}

void Backend::setMessage(const QString &message) {
    if (message == m_message)
        return;
    m_message = message;
    emit messageChanged();
}

void Backend::setDiffText(const QString &text) {
    if (text == m_diffText)
        return;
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
        done(-1, {}, tr("Could not run git."));
    });
    process->start("git", args);
}

void Backend::refresh() {
    if (!validRepo()) {
        m_files.clear();
        emit filesChanged();
        m_changes.clear();
        m_changedPaths.clear();
        emit changesChanged();
        setDiffText({});
        if (!m_branch.isEmpty() || !m_upstream.isEmpty() || m_ahead != 0 || m_behind != 0) {
            m_branch.clear();
            m_upstream.clear();
            m_ahead = m_behind = 0;
            emit stateChanged();
        }
        setMessage(tr("Not a git repository: %1").arg(m_repoPath));
        return;
    }
    watchRepo();

    runGit({"ls-files", "-z"}, [this](int code, const QByteArray &out, const QString &) {
        if (code != 0)
            return;
        QStringList list = QString::fromUtf8(out).split(QChar('\0'), Qt::SkipEmptyParts);
        list.sort();
        if (list != m_files) {
            m_files = list;
            emit filesChanged();
        }
    });
    runGit({"status", "--porcelain=v1", "-b"}, [this](int code, const QByteArray &out, const QString &) {
        if (code != 0)
            return;
        parseStatus(QString::fromUtf8(out));
    });
    runGit({"diff"}, [this](int code, const QByteArray &out, const QString &) {
        if (code != 0)
            return;
        setDiffText(QString::fromUtf8(out));
    });
}

void Backend::parseStatus(const QString &text) {
    QString branch, upstream;
    int ahead = 0, behind = 0;
    QStringList changes, paths;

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
            QString path = line.mid(3);
            if (path.contains(" -> "))
                path = path.mid(path.indexOf(" -> ") + 4);
            path = unquotePorcelainPath(path);
            changes << line;
            if (!path.isEmpty())
                paths << path;
        }
    }

    if (branch != m_branch || upstream != m_upstream || ahead != m_ahead || behind != m_behind) {
        m_branch = branch;
        m_upstream = upstream;
        m_ahead = ahead;
        m_behind = behind;
        emit stateChanged();
    }
    if (changes != m_changes || paths != m_changedPaths) {
        m_changes = changes;
        m_changedPaths = paths;
        emit changesChanged();
    }
}

void Backend::openFile(const QString &path) {
    const QString clean = QDir::cleanPath(path);
    if (path.isEmpty() || clean == ".." || clean.startsWith("../") || QDir::isAbsolutePath(clean)) {
        setMessage(tr("Invalid path: %1").arg(path));
        return;
    }
    QFile file(m_repoPath + "/" + clean);
    if (!file.open(QIODevice::ReadOnly)) {
        setMessage(tr("Could not read %1").arg(clean));
        return;
    }
    const QByteArray data = file.readAll();
    if (data.contains('\0')) {
        setMessage(tr("Binary files cannot be edited."));
        return;
    }
    if (clean != m_currentFile) {
        m_currentFile = clean;
        emit currentFileChanged();
    }
    m_fileContent = QString::fromUtf8(data);
    emit fileContentChanged();
    setMessage(QString());
}

bool Backend::saveFile(const QString &text) {
    if (m_currentFile.isEmpty()) {
        setMessage(tr("No file is open."));
        return false;
    }
    const QString full = m_repoPath + "/" + m_currentFile;
    QSaveFile file(full);
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly)) {
        setMessage(tr("Could not save %1: %2").arg(m_currentFile, file.errorString()));
        return false;
    }
    const QByteArray data = text.toUtf8();
    if (file.write(data) != data.size() || !file.commit()) {
        setMessage(tr("Could not save %1: %2").arg(m_currentFile, file.errorString()));
        return false;
    }
    m_fileContent = text;
    emit fileContentChanged();
    setMessage(tr("Saved %1").arg(m_currentFile));
    refresh();
    return true;
}

void Backend::commit(const QString &message) {
    const QString text = message.trimmed();
    if (text.isEmpty()) {
        setMessage(tr("Write a commit message."));
        emit operationFinished("commit", false);
        return;
    }
    if (m_changes.isEmpty()) {
        setMessage(tr("There are no changes to commit."));
        emit operationFinished("commit", false);
        return;
    }
    setMessage(tr("Committing changes…"));
    runGit({"add", "-A"}, [this, text](int code, const QByteArray &, const QString &err) {
        if (code != 0) {
            setMessage(tr("git add failed: %1").arg(err));
            emit operationFinished("commit", false);
            return;
        }
        runGit({"commit", "-m", text}, [this, text](int commitCode, const QByteArray &, const QString &commitErr) {
            if (commitCode != 0) {
                setMessage(tr("Commit failed: %1").arg(commitErr));
                emit operationFinished("commit", false);
                return;
            }
            setMessage(tr("Committed: %1").arg(text));
            emit operationFinished("commit", true);
            refresh();
        });
    });
}

void Backend::push() {
    if (!validRepo()) {
        setMessage(tr("Not a git repository: %1").arg(m_repoPath));
        emit operationFinished("push", false);
        return;
    }
    setMessage(tr("Pushing changes…"));
    runGit({"push"}, [this](int code, const QByteArray &out, const QString &err) {
        if (code != 0) {
            const QString detail = err.isEmpty() ? QString::fromUtf8(out).trimmed() : err;
            setMessage(tr("Push failed: %1").arg(detail));
        } else {
            setMessage(tr("Changes pushed to GitHub."));
        }
        emit operationFinished("push", code == 0);
        refresh();
    });
}

void Backend::pull() {
    if (!validRepo()) {
        setMessage(tr("Not a git repository: %1").arg(m_repoPath));
        emit operationFinished("pull", false);
        return;
    }
    setMessage(tr("Pulling changes…"));
    runGit({"pull", "--ff-only"}, [this](int code, const QByteArray &out, const QString &err) {
        if (code != 0) {
            const QString detail = err.isEmpty() ? QString::fromUtf8(out).trimmed() : err;
            setMessage(tr("Pull failed: %1").arg(detail));
        } else {
            setMessage(tr("Changes pulled."));
        }
        emit operationFinished("pull", code == 0);
        refresh();
    });
}

void Backend::openAgent() {
    if (QStandardPaths::findExecutable("opencode").isEmpty()) {
        setMessage(tr("opencode was not found in PATH."));
        return;
    }
    if (!QFileInfo(m_repoPath).isDir()) {
        setMessage(tr("The repository does not exist: %1").arg(m_repoPath));
        return;
    }
    bool ok = false;
    const QString terminal = QStandardPaths::findExecutable("xdg-terminal-exec");
    if (!terminal.isEmpty()) {
        ok = QProcess::startDetached(terminal, {"--dir=" + m_repoPath, "--title=Taller", "opencode"});
    } else if (const QString foot = QStandardPaths::findExecutable("foot"); !foot.isEmpty()) {
        ok = QProcess::startDetached(foot, {"-T", "Taller", "-e", "opencode"}, m_repoPath);
    }
    if (!ok) {
        setMessage(tr("Could not open a terminal for opencode."));
        return;
    }
    setMessage(tr("Opening opencode in %1…").arg(m_repoPath));
}
