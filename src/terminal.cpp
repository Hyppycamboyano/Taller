#include "terminal.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSocketNotifier>
#include <QStandardPaths>
#include <QTimer>

#include <cerrno>
#include <csignal>
#include <cstring>
#include <fcntl.h>
#include <pty.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>
#include <vterm.h>

namespace {

VTermModifier vtermModifier(int modifiers) {
    int result = VTERM_MOD_NONE;
    if (modifiers & Qt::ShiftModifier)
        result |= VTERM_MOD_SHIFT;
    if (modifiers & Qt::AltModifier)
        result |= VTERM_MOD_ALT;
    if (modifiers & Qt::ControlModifier)
        result |= VTERM_MOD_CTRL;
    return static_cast<VTermModifier>(result);
}

} // namespace

struct TerminalCallbacks {
    static int damage(VTermRect, void *user) {
        static_cast<TerminalSession *>(user)->m_dirty = true;
        return 1;
    }
    static int setTermProp(VTermProp prop, VTermValue *value, void *user) {
        auto *self = static_cast<TerminalSession *>(user);
        if (prop == VTERM_PROP_TITLE && value && value->string.str) {
            self->setTitle(QString::fromUtf8(value->string.str, int(value->string.len)).trimmed());
        } else if (prop == VTERM_PROP_CURSORVISIBLE && value) {
            const bool visible = value->boolean != 0;
            if (visible != self->m_cursorVisible) {
                self->m_cursorVisible = visible;
                emit self->changed();
            }
        } else if (prop == VTERM_PROP_ALTSCREEN && value) {
            const bool alt = value->boolean != 0;
            if (alt != self->m_alternateScreen) {
                self->m_alternateScreen = alt;
                self->m_dirty = true;
                emit self->changed();
            }
        } else if (prop == VTERM_PROP_MOUSE && value) {
            const int mode = int(value->number);
            if (mode != self->m_mouseMode) {
                self->m_mouseMode = mode;
                emit self->changed();
            }
        }
        return 1;
    }
    static int sbPushline(int cols, const VTermScreenCell *cells, void *user) {
        auto *self = static_cast<TerminalSession *>(user);
        self->pushScrollback(cols, cells);
        return 1;
    }
    static int sbPopline(int, VTermScreenCell *, void *) {
        return 0;
    }
    static int sbClear(void *user) {
        auto *self = static_cast<TerminalSession *>(user);
        if (!self->m_scrollback.isEmpty()) {
            self->m_scrollback.clear();
            self->m_dirty = true;
        }
        return 1;
    }
    static void output(const char *data, size_t len, void *user) {
        auto *self = static_cast<TerminalSession *>(user);
        self->writePty(QByteArray(data, int(len)));
    }
    static const VTermScreenCallbacks callbacks;
};

const VTermScreenCallbacks TerminalCallbacks::callbacks = {
    &TerminalCallbacks::damage,
    nullptr,
    nullptr,
    &TerminalCallbacks::setTermProp,
    nullptr,
    nullptr,
    &TerminalCallbacks::sbPushline,
    &TerminalCallbacks::sbPopline,
    &TerminalCallbacks::sbClear,
};

TerminalSession::TerminalSession(QObject *parent) : QObject(parent) {
    m_exitTimer = new QTimer(this);
    m_exitTimer->setInterval(250);
    connect(m_exitTimer, &QTimer::timeout, this, [this] {
        if (!m_running || m_pid <= 0)
            return;
        int status = 0;
        const pid_t result = waitpid(pid_t(m_pid), &status, WNOHANG);
        if (result == pid_t(m_pid)) {
            m_pid = -1;
            readOutput();
            setRunning(false);
        }
    });
}

TerminalSession::~TerminalSession() {
    stop();
}

void TerminalSession::setRunning(bool running, const QString &error) {
    const bool changedRunning = running != m_running;
    const bool changedError = error != m_error;
    m_running = running;
    m_error = error;
    if (running)
        m_exitTimer->start();
    else
        m_exitTimer->stop();
    if (changedRunning || changedError)
        emit runningChanged();
}

void TerminalSession::setTitle(const QString &title) {
    if (title == m_title)
        return;
    m_title = title;
    emit titleChanged();
}

void TerminalSession::closeFd() {
    if (m_notifier) {
        m_notifier->setEnabled(false);
        m_notifier->deleteLater();
        m_notifier = nullptr;
    }
    if (m_fd >= 0) {
        ::close(m_fd);
        m_fd = -1;
    }
}

void TerminalSession::applySize(int cols, int rows) {
    cols = qBound(20, cols, 400);
    rows = qBound(5, rows, 200);
    if (cols == m_cols && rows == m_rows && m_vt)
        return;
    m_cols = cols;
    m_rows = rows;
    if (m_vt)
        vterm_set_size(m_vt, rows, cols);
    if (m_fd >= 0) {
        struct winsize size {};
        size.ws_col = ushort(cols);
        size.ws_row = ushort(rows);
        ioctl(m_fd, TIOCSWINSZ, &size);
    }
    m_dirty = true;
}

bool TerminalSession::startProcess(const QString &workingDir, const QString &program,
                                   const QStringList &args, bool shell, int cols, int rows) {
    stop();
    m_workingDir = workingDir;
    m_program = program;
    m_args = args;
    m_shell = shell;
    m_error.clear();
    m_title.clear();
    m_text.clear();
    m_cursorRow = 0;
    m_cursorCol = 0;
    m_cursorVisible = true;
    m_alternateScreen = false;
    m_mouseMode = 0;
    m_scrollback.clear();

    if (m_vt) {
        vterm_free(m_vt);
        m_vt = nullptr;
        m_screen = nullptr;
    }
    cols = qBound(20, cols, 400);
    rows = qBound(5, rows, 200);
    m_cols = cols;
    m_rows = rows;
    m_vt = vterm_new(rows, cols);
    if (!m_vt) {
        setRunning(false, tr("Could not create the terminal."));
        return false;
    }
    vterm_set_utf8(m_vt, 1);
    vterm_output_set_callback(m_vt, &TerminalCallbacks::output, this);
    m_screen = vterm_obtain_screen(m_vt);
    vterm_screen_set_callbacks(m_screen, &TerminalCallbacks::callbacks, this);
    vterm_screen_enable_altscreen(m_screen, 1);
    vterm_screen_reset(m_screen, 1);

    QString executable = program;
    if (shell) {
        const QByteArray envShell = qgetenv("SHELL");
        executable = envShell.isEmpty() ? QStringLiteral("/bin/bash") : QString::fromLocal8Bit(envShell);
        if (!QFileInfo::exists(executable))
            executable = QStandardPaths::findExecutable("bash");
        if (executable.isEmpty())
            executable = QStringLiteral("/bin/sh");
    } else if (!program.contains('/')) {
        const QString found = QStandardPaths::findExecutable(program);
        if (!found.isEmpty())
            executable = found;
    }
    if (!QFileInfo(workingDir).isDir()) {
        setRunning(false, tr("The folder does not exist: %1").arg(workingDir));
        return false;
    }

    struct winsize size {};
    size.ws_col = ushort(cols);
    size.ws_row = ushort(rows);
    int master = -1;
    const pid_t pid = forkpty(&master, nullptr, nullptr, &size);
    if (pid < 0) {
        setRunning(false, tr("Could not start the terminal: %1").arg(QString::fromLocal8Bit(strerror(errno))));
        return false;
    }
    if (pid == 0) {
        if (!workingDir.isEmpty() && chdir(QFile::encodeName(workingDir).constData()) != 0)
            _exit(126);
        qputenv("TERM", "xterm-256color");
        qputenv("COLORTERM", "truecolor");
        qunsetenv("QML2_IMPORT_PATH");
        QByteArray exe = QFile::encodeName(executable);
        QList<QByteArray> encoded;
        encoded << exe;
        if (shell)
            encoded << "-l";
        for (const QString &arg : args)
            encoded << arg.toUtf8();
        QVector<char *> argv;
        for (QByteArray &item : encoded)
            argv << item.data();
        argv << nullptr;
        execv(exe.constData(), argv.data());
        _exit(127);
    }

    m_fd = master;
    m_pid = pid;
    const int flags = fcntl(m_fd, F_GETFL, 0);
    fcntl(m_fd, F_SETFL, flags | O_NONBLOCK);
    m_notifier = new QSocketNotifier(m_fd, QSocketNotifier::Read, this);
    connect(m_notifier, &QSocketNotifier::activated, this, [this] { readOutput(); });
    setRunning(true);
    refresh();
    return true;
}

void TerminalSession::startShell(const QString &workingDir, int cols, int rows) {
    startProcess(workingDir, QStringLiteral("bash"), {}, true, cols, rows);
}

void TerminalSession::startCommand(const QString &workingDir, const QString &program,
                                   const QStringList &args, int cols, int rows) {
    startProcess(workingDir, program, args, false, cols, rows);
}

void TerminalSession::readOutput() {
    if (m_fd < 0 || !m_vt)
        return;
    bool eof = false;
    for (;;) {
        char buffer[8192];
        const ssize_t count = ::read(m_fd, buffer, sizeof(buffer));
        if (count > 0) {
            vterm_input_write(m_vt, buffer, size_t(count));
            m_dirty = true;
            continue;
        }
        if (count == 0) {
            eof = true;
            break;
        }
        if (errno == EAGAIN || errno == EWOULDBLOCK)
            break;
        if (errno == EINTR)
            continue;
        if (errno == EIO) {
            eof = true;
            break;
        }
        break;
    }
    if (m_dirty)
        refresh();
    if (eof && m_running) {
        closeFd();
        setRunning(false);
    }
}

QString TerminalSession::cellsToText(const void *rawCells, int cols) {
    const auto *cells = static_cast<const VTermScreenCell *>(rawCells);
    QString line;
    line.reserve(cols);
    for (int col = 0; col < cols; ++col) {
        const VTermScreenCell &cell = cells[col];
        if (cell.chars[0] == 0) {
            line += ' ';
            continue;
        }
        for (int i = 0; i < VTERM_MAX_CHARS_PER_CELL && cell.chars[i] != 0; ++i)
            line += QString::fromUcs4(reinterpret_cast<const char32_t *>(&cell.chars[i]), 1);
        if (cell.width > 1)
            col += cell.width - 1;
    }
    while (line.endsWith(' '))
        line.chop(1);
    return line;
}

void TerminalSession::pushScrollback(int cols, const void *cells) {
    if (!cells || cols <= 0)
        return;
    m_scrollback.append(cellsToText(cells, cols));
    // Keep a generous but bounded history so long sessions stay responsive.
    const int limit = 5000;
    if (m_scrollback.size() > limit)
        m_scrollback.remove(0, m_scrollback.size() - limit);
    m_dirty = true;
}

void TerminalSession::refresh() {
    if (!m_vt || !m_screen)
        return;
    m_dirty = false;
    const bool showHistory = !m_alternateScreen;
    QStringList lines;
    lines.reserve((showHistory ? m_scrollback.size() : 0) + m_rows);
    if (showHistory) {
        for (const QString &line : m_scrollback)
            lines << line;
    }
    for (int row = 0; row < m_rows; ++row) {
        QString line;
        line.reserve(m_cols);
        for (int col = 0; col < m_cols; ++col) {
            VTermScreenCell cell {};
            const VTermPos pos{row, col};
            if (!vterm_screen_get_cell(m_screen, pos, &cell) || cell.chars[0] == 0) {
                line += ' ';
                continue;
            }
            for (int i = 0; i < VTERM_MAX_CHARS_PER_CELL && cell.chars[i] != 0; ++i)
                line += QString::fromUcs4(reinterpret_cast<const char32_t *>(&cell.chars[i]), 1);
            if (cell.width > 1)
                col += cell.width - 1;
        }
        // Keep every screen row (including blank ones) so the cursor stays on
        // the right line and the full TUI fits inside the terminal viewport.
        while (line.endsWith(' '))
            line.chop(1);
        lines << line;
    }
    const QString next = lines.join('\n');
    VTermPos cursor{0, 0};
    VTermState *state = vterm_obtain_state(m_vt);
    if (state)
        vterm_state_get_cursorpos(state, &cursor);
    const bool changedText = next != m_text;
    const bool changedCursor = cursor.row != m_cursorRow || cursor.col != m_cursorCol;
    m_text = next;
    m_cursorRow = cursor.row;
    m_cursorCol = cursor.col;
    if (changedText || changedCursor)
        emit changed();
}

void TerminalSession::writePty(const QByteArray &data) {
    if (m_fd < 0 || data.isEmpty())
        return;
    const char *ptr = data.constData();
    qsizetype left = data.size();
    while (left > 0) {
        const ssize_t written = ::write(m_fd, ptr, size_t(left));
        if (written > 0) {
            ptr += written;
            left -= written;
        } else if (written < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR)) {
            if (errno == EAGAIN || errno == EWOULDBLOCK)
                break;
        } else {
            break;
        }
    }
}

void TerminalSession::sendText(const QString &text) {
    if (m_fd < 0 || text.isEmpty())
        return;
    writePty(text.toUtf8());
}

void TerminalSession::sendWheel(int direction, int row, int col) {
    if (!m_running || !m_vt || direction == 0)
        return;
    // Wheel buttons are 4 (up) and 5 (down) in xterm mouse reporting. Apps
    // that asked for mouse tracking (like opencode) scroll themselves.
    const int button = direction > 0 ? 4 : 5;
    vterm_mouse_move(m_vt, qBound(0, row, m_rows - 1), qBound(0, col, m_cols - 1), VTERM_MOD_NONE);
    vterm_mouse_button(m_vt, button, true, VTERM_MOD_NONE);
    vterm_mouse_button(m_vt, button, false, VTERM_MOD_NONE);
}

void TerminalSession::sendMouseButton(int button, bool pressed, int row, int col, int modifiers) {
    if (!m_running || !m_vt || button < 1 || button > 5)
        return;
    const VTermModifier mod = vtermModifier(modifiers);
    vterm_mouse_move(m_vt, qBound(0, row, m_rows - 1), qBound(0, col, m_cols - 1), mod);
    vterm_mouse_button(m_vt, button, pressed, mod);
}

void TerminalSession::sendMouseMove(int row, int col, int modifiers) {
    if (!m_running || !m_vt)
        return;
    vterm_mouse_move(m_vt, qBound(0, row, m_rows - 1), qBound(0, col, m_cols - 1),
                     vtermModifier(modifiers));
}

void TerminalSession::sendKey(const QString &key, int modifiers) {
    if (!m_running)
        return;
    const bool shift = (modifiers & Qt::ShiftModifier) != 0;
    const bool alt = (modifiers & Qt::AltModifier) != 0;
    const bool ctrl = (modifiers & Qt::ControlModifier) != 0;
    const int mod = 1 + (shift ? 1 : 0) + (alt ? 2 : 0) + (ctrl ? 4 : 0);
    auto csi = [&](char finalChar) {
        QByteArray sequence = "\x1b[1;";
        sequence += QByteArray::number(mod);
        sequence += finalChar;
        return sequence;
    };
    auto tilde = [&](int code) {
        QByteArray sequence = "\x1b[";
        sequence += QByteArray::number(code);
        if (mod > 1) {
            sequence += ';';
            sequence += QByteArray::number(mod);
        }
        sequence += '~';
        return sequence;
    };
    // Kitty's CSI-u form gives full-screen TUIs (opencode) a distinct code for
    // Ctrl+Tab, Ctrl+Shift+Tab, Ctrl+number and other modified keys.
    auto kitty = [&](int codepoint) {
        QByteArray sequence = "\x1b[";
        sequence += QByteArray::number(codepoint);
        sequence += ';';
        sequence += QByteArray::number(mod);
        sequence += 'u';
        return sequence;
    };
    QByteArray out;
    if (key == "Enter" || key == "Return")
        out = "\r";
    else if (key == "Tab") {
        if (ctrl || alt || shift)
            out = kitty(9);
        else
            out = "\t";
    } else if (key == "Backtab") {
        if (ctrl || alt)
            out = kitty(9);
        else
            out = "\x1b[Z";
    } else if (key == "Backspace")
        out = "\x7f";
    else if (key == "Escape")
        out = "\x1b";
    else if (key == "Up" || key == "Down" || key == "Right" || key == "Left") {
        const char finalChar = key == "Up" ? 'A' : key == "Down" ? 'B' : key == "Right" ? 'C' : 'D';
        if (mod > 1) {
            out = csi(finalChar);
        } else {
            out = "\x1b[";
            out += finalChar;
        }
    } else if (key == "Home" || key == "End") {
        const char finalChar = key == "Home" ? 'H' : 'F';
        if (mod > 1) {
            out = csi(finalChar);
        } else {
            out = "\x1b[";
            out += finalChar;
        }
    } else if (key == "PageUp")
        out = tilde(5);
    else if (key == "PageDown")
        out = tilde(6);
    else if (key == "Insert")
        out = tilde(2);
    else if (key == "Delete")
        out = tilde(3);
    else if (key == "Ctrl+C") {
        out = "\x03";
    } else if (key == "Ctrl+D") {
        out = "\x04";
    } else if (key == "Ctrl+L") {
        out = "\x0c";
    } else if (key == "Ctrl+Z") {
        out = "\x1a";
    } else if (key == "Ctrl+A") {
        out = "\x01";
    } else if (key == "Ctrl+E") {
        out = "\x05";
    } else if (key == "Ctrl+U") {
        out = "\x15";
    } else if (key == "Ctrl+K") {
        out = "\x0b";
    } else if (key == "Ctrl+W") {
        out = "\x17";
    } else if (key == "Ctrl+R") {
        out = "\x12";
    } else if (key == "Ctrl+P") {
        out = "\x10";
    } else if (key == "Ctrl+N") {
        out = "\x0e";
    } else if (key == "Ctrl+B") {
        out = "\x02";
    } else if (key == "Ctrl+F") {
        out = "\x06";
    } else if (key == "Space") {
        if (ctrl)
            out = QByteArray(1, '\0');
        else if (alt)
            out = "\x1b ";
        else
            out = " ";
    } else if (key.startsWith("F") && key.size() <= 3 && key.mid(1).toInt() >= 1 && key.mid(1).toInt() <= 12) {
        const int n = key.mid(1).toInt();
        static const char *fn[] = {"\x1bOP", "\x1bOQ", "\x1bOR", "\x1bOS", "\x1b[15~", "\x1b[17~",
                                   "\x1b[18~", "\x1b[19~", "\x1b[20~", "\x1b[21~", "\x1b[23~", "\x1b[24~"};
        if (n <= 4 && mod > 1) {
            QByteArray sequence = "\x1b[1;";
            sequence += QByteArray::number(mod);
            sequence += "PQRS"[n - 1];
            out = sequence;
        } else if (n > 4 && mod > 1) {
            static const int codes[] = {15, 17, 18, 19, 20, 21, 23, 24};
            out = tilde(codes[n - 5]);
        } else {
            out = fn[n - 1];
        }
    } else if (key.size() == 1) {
        const QChar ch = key.at(0);
        const char c = ch.toLatin1();
        const bool digit = c >= '0' && c <= '9';
        if (ctrl) {
            if (digit || shift || alt) {
                int codepoint = c;
                if (c >= 'A' && c <= 'Z')
                    codepoint = c - 'A' + 'a';
                out = kitty(codepoint);
            } else {
                const char upper = ch.toUpper().toLatin1();
                if (upper >= '@' && upper <= '_')
                    out = QByteArray(1, char(upper & 0x1f));
                else
                    out = kitty(int(uchar(c)));
            }
        } else if (alt) {
            out = QByteArray("\x1b") + key.toUtf8();
        } else {
            out = key.toUtf8();
        }
    }
    if (!out.isEmpty())
        sendText(QString::fromLatin1(out));
}

void TerminalSession::resize(int cols, int rows) {
    if (cols == m_cols && rows == m_rows)
        return;
    applySize(cols, rows);
    if (m_running)
        readOutput();
    if (m_dirty)
        refresh();
}

void TerminalSession::restart() {
    if (m_workingDir.isEmpty())
        return;
    const QString dir = m_workingDir;
    const QString program = m_program;
    const QStringList args = m_args;
    const bool shell = m_shell;
    const int cols = m_cols;
    const int rows = m_rows;
    startProcess(dir, program, args, shell, cols, rows);
}

void TerminalSession::stop() {
    m_exitTimer->stop();
    closeFd();
    if (m_pid > 0) {
        ::kill(pid_t(m_pid), SIGHUP);
        int status = 0;
        for (int i = 0; i < 20; ++i) {
            if (waitpid(pid_t(m_pid), &status, WNOHANG) == pid_t(m_pid))
                break;
            usleep(10000);
        }
        if (waitpid(pid_t(m_pid), &status, WNOHANG) == 0) {
            ::kill(pid_t(m_pid), SIGKILL);
            waitpid(pid_t(m_pid), &status, 0);
        }
        m_pid = -1;
    }
    setRunning(false);
}
