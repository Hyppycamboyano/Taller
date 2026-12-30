#include "terminal.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMetaObject>
#include <QStandardPaths>
#include <QTimer>

#ifdef Q_OS_WIN
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#ifndef NTDDI_VERSION
#define NTDDI_VERSION 0x0A000006
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <algorithm>
#include <cwchar>
#include <string>
#include <vector>
#else
#include <QSocketNotifier>

#include <cerrno>
#include <csignal>
#include <cstring>
#include <fcntl.h>
#include <pty.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>
#endif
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

#ifdef Q_OS_WIN
std::wstring quoteWindowsArg(const std::wstring &arg) {
    if (arg.empty())
        return L"\"\"";
    if (arg.find_first_of(L" \t\n\v\"") == std::wstring::npos)
        return arg;
    std::wstring quoted = L"\"";
    size_t backslashes = 0;
    for (wchar_t c : arg) {
        if (c == L'\\') {
            ++backslashes;
        } else if (c == L'"') {
            quoted.append(backslashes * 2 + 1, L'\\');
            quoted.push_back(L'"');
            backslashes = 0;
        } else {
            quoted.append(backslashes, L'\\');
            backslashes = 0;
            quoted.push_back(c);
        }
    }
    quoted.append(backslashes * 2, L'\\');
    quoted.push_back(L'"');
    return quoted;
}

std::vector<wchar_t> windowsEnvironment() {
    std::vector<std::wstring> entries;
    LPWCH environment = GetEnvironmentStringsW();
    if (environment) {
        for (const wchar_t *entry = environment; *entry; entry += wcslen(entry) + 1) {
            const std::wstring line(entry);
            if (line.rfind(L"TERM=", 0) == 0 || line.rfind(L"COLORTERM=", 0) == 0
                || line.rfind(L"QML2_IMPORT_PATH=", 0) == 0)
                continue;
            entries.push_back(line);
        }
        FreeEnvironmentStringsW(environment);
    }
    entries.emplace_back(L"TERM=xterm-256color");
    entries.emplace_back(L"COLORTERM=truecolor");
    std::sort(entries.begin(), entries.end(), [](const std::wstring &a, const std::wstring &b) {
        return CompareStringOrdinal(a.c_str(), int(a.size()), b.c_str(), int(b.size()), TRUE)
               == CSTR_LESS_THAN;
    });
    std::vector<wchar_t> block;
    for (const std::wstring &line : entries) {
        block.insert(block.end(), line.begin(), line.end());
        block.push_back(L'\0');
    }
    block.push_back(L'\0');
    return block;
}
#endif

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
#ifdef Q_OS_WIN
        if (!m_running || !m_processHandle)
            return;
        void *process = m_processHandle;
        if (WaitForSingleObject(HANDLE(process), 0) != WAIT_OBJECT_0)
            return;
        // Let the reader thread drain the last ConPTY output, then clean up.
        m_exitTimer->stop();
        QTimer::singleShot(200, this, [this, process] {
            if (m_processHandle == process && m_running) {
                closeFd();
                setRunning(false);
            }
        });
#else
        if (!m_running || m_pid <= 0)
            return;
        int status = 0;
        const pid_t result = waitpid(pid_t(m_pid), &status, WNOHANG);
        if (result == pid_t(m_pid)) {
            m_pid = -1;
            readOutput();
            setRunning(false);
        }
#endif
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
#ifdef Q_OS_WIN
    m_stopping = true;
    if (m_processHandle)
        TerminateProcess(HANDLE(m_processHandle), 0);
    if (m_hpc) {
        ClosePseudoConsole(HPCON(m_hpc));
        m_hpc = nullptr;
    }
    if (m_inputWrite) {
        CloseHandle(HANDLE(m_inputWrite));
        m_inputWrite = nullptr;
    }
    if (m_reader.joinable())
        m_reader.join();
    if (m_outputRead) {
        CloseHandle(HANDLE(m_outputRead));
        m_outputRead = nullptr;
    }
    if (m_processHandle) {
        WaitForSingleObject(HANDLE(m_processHandle), 1000);
        CloseHandle(HANDLE(m_processHandle));
        m_processHandle = nullptr;
    }
#else
    if (m_notifier) {
        m_notifier->setEnabled(false);
        m_notifier->deleteLater();
        m_notifier = nullptr;
    }
    if (m_fd >= 0) {
        ::close(m_fd);
        m_fd = -1;
    }
#endif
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
#ifdef Q_OS_WIN
    if (m_hpc)
        ResizePseudoConsole(HPCON(m_hpc), COORD{SHORT(cols), SHORT(rows)});
#else
    if (m_fd >= 0) {
        struct winsize size {};
        size.ws_col = ushort(cols);
        size.ws_row = ushort(rows);
        ioctl(m_fd, TIOCSWINSZ, &size);
    }
#endif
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
    QStringList finalArgs = args;
#ifdef Q_OS_WIN
    if (shell) {
        const QString powershell = QStandardPaths::findExecutable("powershell.exe");
        const QString pwsh = QStandardPaths::findExecutable("pwsh.exe");
        const QString comspec = QString::fromLocal8Bit(qgetenv("COMSPEC"));
        if (!powershell.isEmpty()) {
            executable = powershell;
            finalArgs.prepend("-NoLogo");
        } else if (!pwsh.isEmpty()) {
            executable = pwsh;
            finalArgs.prepend("-NoLogo");
        } else if (!comspec.isEmpty()) {
            executable = comspec;
        } else {
            executable = QStringLiteral("cmd.exe");
        }
    } else if (!QDir::isAbsolutePath(program)) {
        QString found = QStandardPaths::findExecutable(program);
        if (found.isEmpty()) {
            static const QStringList extensions{".exe", ".cmd", ".bat", ".com"};
            for (const QString &extension : extensions) {
                found = QStandardPaths::findExecutable(program + extension);
                if (!found.isEmpty())
                    break;
            }
        }
        if (!found.isEmpty())
            executable = found;
    }
#else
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
#endif
    if (!QFileInfo(workingDir).isDir()) {
        setRunning(false, tr("The folder does not exist: %1").arg(workingDir));
        return false;
    }

#ifdef Q_OS_WIN
    // Windows has no forkpty; ConPTY gives opencode a real pseudo-terminal.
    const bool isBatch = executable.endsWith(".cmd", Qt::CaseInsensitive)
                         || executable.endsWith(".bat", Qt::CaseInsensitive);
    const std::wstring appPath = QDir::toNativeSeparators(executable).toStdWString();
    std::wstring commandLine;
    std::wstring application;
    if (isBatch) {
        const QString comspec = QString::fromLocal8Bit(qgetenv("COMSPEC"));
        const std::wstring cmdExe = QDir::toNativeSeparators(
            comspec.isEmpty() ? QStringLiteral("cmd.exe") : comspec).toStdWString();
        std::wstring inner = quoteWindowsArg(appPath);
        for (const QString &arg : finalArgs)
            inner += L" " + quoteWindowsArg(arg.toStdWString());
        commandLine = quoteWindowsArg(cmdExe) + L" /d /s /c \"" + inner + L"\"";
    } else {
        application = appPath;
        commandLine = quoteWindowsArg(appPath);
        for (const QString &arg : finalArgs)
            commandLine += L" " + quoteWindowsArg(arg.toStdWString());
    }
    const std::wstring workDir = workingDir.isEmpty()
        ? std::wstring() : QDir::toNativeSeparators(workingDir).toStdWString();

    HANDLE inputRead = nullptr, inputWrite = nullptr, outputRead = nullptr, outputWrite = nullptr;
    const auto closePipes = [&] {
        if (inputRead) CloseHandle(inputRead);
        if (inputWrite) CloseHandle(inputWrite);
        if (outputRead) CloseHandle(outputRead);
        if (outputWrite) CloseHandle(outputWrite);
        inputRead = inputWrite = outputRead = outputWrite = nullptr;
    };
    if (!CreatePipe(&inputRead, &inputWrite, nullptr, 0)
        || !CreatePipe(&outputRead, &outputWrite, nullptr, 0)) {
        const DWORD error = GetLastError();
        closePipes();
        setRunning(false, tr("Could not start the terminal: %1").arg(QString::number(error)));
        return false;
    }
    HPCON hpc = nullptr;
    const COORD size{SHORT(cols), SHORT(rows)};
    const HRESULT hr = CreatePseudoConsole(size, inputRead, outputWrite, 0, &hpc);
    if (FAILED(hr) || !hpc) {
        closePipes();
        setRunning(false, tr("Could not start the terminal: %1").arg(QString::number(GetLastError())));
        return false;
    }

    SIZE_T attrSize = 0;
    InitializeProcThreadAttributeList(nullptr, 1, 0, &attrSize);
    std::vector<unsigned char> attrBuffer(attrSize ? attrSize : 1);
    auto *attrList = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(attrBuffer.data());
    const bool attrInitialized = InitializeProcThreadAttributeList(attrList, 1, 0, &attrSize);
    const bool attrReady = attrInitialized
        && UpdateProcThreadAttribute(attrList, 0, PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE,
                                     hpc, sizeof(hpc), nullptr, nullptr) != FALSE;
    if (!attrReady) {
        const DWORD error = GetLastError();
        if (attrInitialized)
            DeleteProcThreadAttributeList(attrList);
        ClosePseudoConsole(hpc);
        closePipes();
        setRunning(false, tr("Could not start the terminal: %1").arg(QString::number(error)));
        return false;
    }

    STARTUPINFOEXW startup{};
    startup.StartupInfo.cb = sizeof(startup);
    startup.lpAttributeList = attrList;
    PROCESS_INFORMATION process{};
    std::vector<wchar_t> command(commandLine.begin(), commandLine.end());
    command.push_back(L'\0');
    std::vector<wchar_t> environment = windowsEnvironment();
    const wchar_t *appName = application.empty() ? nullptr : application.c_str();
    const BOOL started = CreateProcessW(appName, command.data(), nullptr, nullptr, FALSE,
                                        EXTENDED_STARTUPINFO_PRESENT | CREATE_UNICODE_ENVIRONMENT,
                                        environment.data(), workDir.empty() ? nullptr : workDir.c_str(),
                                        &startup.StartupInfo, &process);
    DeleteProcThreadAttributeList(attrList);
    CloseHandle(inputRead);
    CloseHandle(outputWrite);
    inputRead = nullptr;
    outputWrite = nullptr;
    if (!started) {
        const DWORD error = GetLastError();
        ClosePseudoConsole(hpc);
        closePipes();
        setRunning(false, tr("Could not start the terminal: %1").arg(QString::number(error)));
        return false;
    }
    CloseHandle(process.hThread);
    m_hpc = hpc;
    m_inputWrite = inputWrite;
    m_outputRead = outputRead;
    m_processHandle = process.hProcess;
    inputWrite = nullptr;
    outputRead = nullptr;
    m_stopping = false;

    HANDLE readerPipe = HANDLE(m_outputRead);
    m_reader = std::thread([this, readerPipe] {
        char buffer[8192];
        for (;;) {
            DWORD count = 0;
            const BOOL ok = ReadFile(readerPipe, buffer, sizeof(buffer), &count, nullptr);
            if (!ok || count == 0)
                break;
            const QByteArray data(buffer, int(count));
            QMetaObject::invokeMethod(this, [this, data] {
                if (!m_vt)
                    return;
                vterm_input_write(m_vt, data.constData(), size_t(data.size()));
                m_dirty = true;
                refresh();
            }, Qt::QueuedConnection);
        }
        if (!m_stopping) {
            QMetaObject::invokeMethod(this, [this] {
                if (!m_running)
                    return;
                closeFd();
                setRunning(false);
            }, Qt::QueuedConnection);
        }
    });
    setRunning(true);
    refresh();
    return true;
#else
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
#endif
}

void TerminalSession::startShell(const QString &workingDir, int cols, int rows) {
    startProcess(workingDir, QStringLiteral("bash"), {}, true, cols, rows);
}

void TerminalSession::startCommand(const QString &workingDir, const QString &program,
                                   const QStringList &args, int cols, int rows) {
    startProcess(workingDir, program, args, false, cols, rows);
}

void TerminalSession::readOutput() {
#ifdef Q_OS_WIN
    // Output arrives on the main thread from the ConPTY reader thread.
    return;
#else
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
#endif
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
    if (data.isEmpty())
        return;
#ifdef Q_OS_WIN
    if (!m_inputWrite)
        return;
    const char *ptr = data.constData();
    qsizetype left = data.size();
    while (left > 0) {
        DWORD written = 0;
        if (!WriteFile(HANDLE(m_inputWrite), ptr, DWORD(left), &written, nullptr) || written == 0)
            break;
        ptr += written;
        left -= written;
    }
#else
    if (m_fd < 0)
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
#endif
}

void TerminalSession::sendText(const QString &text) {
    if (text.isEmpty())
        return;
#ifdef Q_OS_WIN
    if (!m_inputWrite)
        return;
#else
    if (m_fd < 0)
        return;
#endif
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
#ifndef Q_OS_WIN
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
#endif
    setRunning(false);
}
