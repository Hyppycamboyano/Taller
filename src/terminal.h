#pragma once

#include <QByteArray>
#include <QObject>
#include <QStringList>
#include <QVariantList>
#include <QVector>

#ifdef Q_OS_WIN
#include <atomic>
#include <thread>
#endif

struct VTerm;
struct VTermScreen;
class QSocketNotifier;
class QTimer;

// A small embedded terminal: a real pseudo-terminal rendered with libvterm.
// The bottom dock uses one for a shell and one for opencode, so both stay in
// tabs instead of opening separate windows on a small laptop screen.
class TerminalSession : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString text READ text NOTIFY changed)
    Q_PROPERTY(int cursorRow READ cursorRow NOTIFY changed)
    Q_PROPERTY(int cursorCol READ cursorCol NOTIFY changed)
    Q_PROPERTY(int rows READ rows NOTIFY changed)
    Q_PROPERTY(int cols READ cols NOTIFY changed)
    Q_PROPERTY(bool running READ running NOTIFY runningChanged)
    Q_PROPERTY(bool cursorVisible READ cursorVisible NOTIFY changed)
    Q_PROPERTY(QString title READ title NOTIFY titleChanged)
    Q_PROPERTY(QString error READ error NOTIFY runningChanged)
    Q_PROPERTY(int historyRows READ historyRows NOTIFY changed)
    Q_PROPERTY(bool alternateScreen READ alternateScreen NOTIFY changed)
    Q_PROPERTY(int mouseMode READ mouseMode NOTIFY changed)

public:
    explicit TerminalSession(QObject *parent = nullptr);
    ~TerminalSession() override;

    QString text() const { return m_text; }
    int cursorRow() const { return m_cursorRow; }
    int cursorCol() const { return m_cursorCol; }
    int rows() const { return m_rows; }
    int cols() const { return m_cols; }
    bool running() const { return m_running; }
    bool cursorVisible() const { return m_cursorVisible; }
    QString title() const { return m_title; }
    QString error() const { return m_error; }
    int historyRows() const { return m_alternateScreen ? 0 : m_scrollback.size(); }
    bool alternateScreen() const { return m_alternateScreen; }
    int mouseMode() const { return m_mouseMode; }

    Q_INVOKABLE void startShell(const QString &workingDir, int cols = 100, int rows = 28);
    Q_INVOKABLE void startCommand(const QString &workingDir, const QString &program,
                                  const QStringList &args = {}, int cols = 100, int rows = 28);
    Q_INVOKABLE void sendText(const QString &text);
    Q_INVOKABLE void sendKey(const QString &key, int modifiers = 0);
    Q_INVOKABLE void sendWheel(int direction, int row, int col);
    Q_INVOKABLE void sendMouseButton(int button, bool pressed, int row, int col, int modifiers = 0);
    Q_INVOKABLE void sendMouseMove(int row, int col, int modifiers = 0);
    Q_INVOKABLE void resize(int cols, int rows);
    Q_INVOKABLE void restart();
    Q_INVOKABLE void stop();

signals:
    void changed();
    void runningChanged();
    void titleChanged();

private:
    friend struct TerminalCallbacks;

    bool startProcess(const QString &workingDir, const QString &program,
                      const QStringList &args, bool shell, int cols, int rows);
    void readOutput();
    void refresh();
    void closeFd();
    void setRunning(bool running, const QString &error = {});
    void setTitle(const QString &title);
    void applySize(int cols, int rows);
    void writePty(const QByteArray &data);
    void pushScrollback(int cols, const void *cells);
    static QString cellsToText(const void *cells, int cols);

    VTerm *m_vt = nullptr;
    VTermScreen *m_screen = nullptr;
    QTimer *m_exitTimer = nullptr;
#ifdef Q_OS_WIN
    // ConPTY handles, kept as void* so Windows headers stay out of this header.
    void *m_hpc = nullptr;
    void *m_inputWrite = nullptr;
    void *m_outputRead = nullptr;
    void *m_processHandle = nullptr;
    std::thread m_reader;
    std::atomic<bool> m_stopping{false};
#else
    QSocketNotifier *m_notifier = nullptr;
    int m_fd = -1;
    qint64 m_pid = -1;
#endif
    int m_rows = 28;
    int m_cols = 100;
    int m_cursorRow = 0;
    int m_cursorCol = 0;
    bool m_running = false;
    bool m_cursorVisible = true;
    bool m_dirty = false;
    bool m_shell = false;
    bool m_alternateScreen = false;
    int m_mouseMode = 0;
    QVector<QString> m_scrollback;
    QString m_workingDir;
    QString m_program;
    QStringList m_args;
    QString m_text;
    QString m_title;
    QString m_error;
};
