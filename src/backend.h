#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QProcess>
#include <QStringList>
#include <QTimer>

#include <functional>

// The app's state and work: the repository's files, the open file, git status
// and the asynchronous git/opencode actions. No GUI here so tests can drive it.
class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString repoPath READ repoPath CONSTANT)
    Q_PROPERTY(QString repoName READ repoName CONSTANT)
    Q_PROPERTY(QString branch READ branch NOTIFY stateChanged)
    Q_PROPERTY(QString upstream READ upstream NOTIFY stateChanged)
    Q_PROPERTY(int ahead READ ahead NOTIFY stateChanged)
    Q_PROPERTY(int behind READ behind NOTIFY stateChanged)
    Q_PROPERTY(QStringList files READ files NOTIFY filesChanged)
    Q_PROPERTY(QStringList changes READ changes NOTIFY changesChanged)
    Q_PROPERTY(QStringList changedPaths READ changedPaths NOTIFY changesChanged)
    Q_PROPERTY(QString diffText READ diffText NOTIFY diffChanged)
    Q_PROPERTY(QString currentFile READ currentFile NOTIFY currentFileChanged)
    Q_PROPERTY(QString fileContent READ fileContent NOTIFY fileContentChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString message READ message NOTIFY messageChanged)

public:
    // Tests pass a temp repository; the app uses TALLER_REPO or ~/Projects/web-profesor.
    explicit Backend(const QString &repoPath = {}, QObject *parent = nullptr);

    QString repoPath() const { return m_repoPath; }
    QString repoName() const { return m_repoName; }
    QString branch() const { return m_branch; }
    QString upstream() const { return m_upstream; }
    int ahead() const { return m_ahead; }
    int behind() const { return m_behind; }
    QStringList files() const { return m_files; }
    QStringList changes() const { return m_changes; }
    QStringList changedPaths() const { return m_changedPaths; }
    QString diffText() const { return m_diffText; }
    QString currentFile() const { return m_currentFile; }
    QString fileContent() const { return m_fileContent; }
    bool busy() const { return m_busyCount > 0; }
    QString message() const { return m_message; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void openFile(const QString &path);
    Q_INVOKABLE bool saveFile(const QString &text);
    Q_INVOKABLE void commit(const QString &message);
    Q_INVOKABLE void push();
    Q_INVOKABLE void pull();
    Q_INVOKABLE void openAgent();

signals:
    void stateChanged();
    void filesChanged();
    void changesChanged();
    void diffChanged();
    void currentFileChanged();
    void fileContentChanged();
    void busyChanged();
    void messageChanged();
    void operationFinished(const QString &operation, bool ok);

private:
    using GitDone = std::function<void(int exitCode, const QByteArray &out, const QString &err)>;
    void runGit(const QStringList &args, GitDone done);
    void parseStatus(const QString &text);
    void watchRepo();
    bool validRepo() const;
    void setMessage(const QString &message);
    void setDiffText(const QString &text);

    QString m_repoPath;
    QString m_repoName;
    QString m_branch;
    QString m_upstream;
    int m_ahead = 0;
    int m_behind = 0;
    QStringList m_files;
    QStringList m_changes;
    QStringList m_changedPaths;
    QString m_diffText;
    QString m_currentFile;
    QString m_fileContent;
    QString m_message;
    int m_busyCount = 0;

    QFileSystemWatcher m_watcher;
    QTimer m_watchTimer;
};
