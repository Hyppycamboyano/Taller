#include <QClipboard>
#include <QDir>
#include <QFile>
#include <QHostAddress>
#include <QImage>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QPageSize>
#include <QPainter>
#include <QPdfWriter>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTextBlock>
#include <QTextDocument>
#include <QTextFragment>
#include <QTextLayout>
#include <QTcpServer>
#include <QTcpSocket>
#include <QtTest>
#include <functional>
#include <memory>

#include "backend.h"
#include "highlighter.h"
#include "qmltypes.h"
#include "terminal.h"
#include "theme.h"
#include "translator.h"

namespace {

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

// Tests set up their own repositories, so they never touch the user's.
bool runGit(const QString &directory, const QStringList &args) {
    QProcess process;
    process.setWorkingDirectory(directory);
    process.start("git", args);
    return process.waitForFinished(15000) && process.exitStatus() == QProcess::NormalExit
           && process.exitCode() == 0;
}

QString gitOutput(const QString &directory, const QStringList &args) {
    QProcess process;
    process.setWorkingDirectory(directory);
    process.start("git", args);
    if (!process.waitForFinished(15000) || process.exitStatus() != QProcess::NormalExit || process.exitCode() != 0)
        return {};
    return QString::fromUtf8(process.readAllStandardOutput()).trimmed();
}

QString makeRepo(const QString &path) {
    runGit(path, {"init", "-b", "main"});
    runGit(path, {"config", "user.email", "taller@example.test"});
    runGit(path, {"config", "user.name", "Taller Tests"});
    write(path + "/README.md", "# Demo\n");
    QDir(path).mkpath("sub");
    write(path + "/sub/code.txt", "hola\n");
    runGit(path, {"add", "-A"});
    runGit(path, {"commit", "-m", "Initial"});
    return path;
}

bool makeSampleImage(const QString &path) {
    QImage image(320, 180, QImage::Format_ARGB32);
    image.fill(QColor("#f38d70"));
    return image.save(path);
}

bool makeSamplePdf(const QString &path) {
    QPdfWriter pdf(path);
    pdf.setPageSize(QPageSize(QPageSize::A4));
    pdf.setResolution(72);
    QPainter painter(&pdf);
    painter.drawText(100, 100, "Primera pagina");
    pdf.newPage();
    painter.drawText(100, 100, "Segunda pagina");
    painter.end();
    return QFileInfo::exists(path) && QFileInfo(path).size() > 100;
}

struct EnvGuard {
    QByteArray name;
    QByteArray old;
    bool had = false;

    explicit EnvGuard(const char *variable)
        : name(variable), old(qgetenv(variable)), had(qEnvironmentVariableIsSet(variable)) {}
    ~EnvGuard() { restore(); }

    void set(const QByteArray &value) { qputenv(name.constData(), value); }
    void unset() { qunsetenv(name.constData()); }
    void restore() {
        if (had)
            qputenv(name.constData(), old);
        else
            qunsetenv(name.constData());
    }
};

struct MockReply {
    int status = 200;
    QByteArray body;
};

// A tiny local GitHub API: records every request (path and Authorization
// header) and answers with the test's handler, so no real network is used.
struct MockGithubServer {
    QTcpServer server;
    QList<QPair<QString, QByteArray>> requests;
    std::function<MockReply(const QString &path, const QByteArray &auth)> handler;

    MockGithubServer() {
        server.listen(QHostAddress::LocalHost, 0);
        QObject::connect(&server, &QTcpServer::newConnection, &server, [this] {
            while (QTcpSocket *socket = server.nextPendingConnection()) {
                auto buffer = std::make_shared<QByteArray>();
                QObject::connect(socket, &QTcpSocket::readyRead, socket, [this, socket, buffer] {
                    buffer->append(socket->readAll());
                    const int end = buffer->indexOf("\r\n\r\n");
                    if (end < 0)
                        return;
                    const QList<QByteArray> lines = buffer->left(end).split('\n');
                    const QList<QByteArray> first = lines.value(0).trimmed().split(' ');
                    const QString path = QString::fromLatin1(first.value(1));
                    QByteArray auth;
                    for (int i = 1; i < lines.size(); ++i) {
                        const QByteArray line = lines.at(i).trimmed();
                        if (line.toLower().startsWith("authorization:"))
                            auth = line.mid(line.indexOf(':') + 1).trimmed();
                    }
                    requests.append({path, auth});
                    const MockReply reply = handler ? handler(path, auth) : MockReply{};
                    const QByteArray statusText = reply.status == 404 ? "Not Found"
                        : (reply.status == 401 ? "Unauthorized"
                           : (reply.status == 403 ? "Forbidden" : "OK"));
                    socket->write("HTTP/1.1 " + QByteArray::number(reply.status) + " " + statusText
                                  + "\r\nContent-Type: application/json\r\nContent-Length: "
                                  + QByteArray::number(reply.body.size())
                                  + "\r\nConnection: close\r\n\r\n" + reply.body);
                    socket->disconnectFromHost();
                });
                QObject::connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
            }
        });
    }

    QString baseUrl() const {
        return QStringLiteral("http://127.0.0.1:%1").arg(server.serverPort());
    }
};

QJsonObject githubRepoJson(const QString &name, const QString &description,
                           const QString &cloneUrl, bool isPrivate = false,
                           bool isFork = false, bool isArchived = false) {
    return QJsonObject{
        {"name", name},
        {"full_name", "octocat/" + name},
        {"description", description},
        {"html_url", "https://github.com/octocat/" + name},
        {"clone_url", cloneUrl},
        {"private", isPrivate},
        {"fork", isFork},
        {"archived", isArchived},
        {"language", "C++"},
        {"default_branch", "main"},
        {"updated_at", "2026-12-27T10:00:00Z"},
    };
}

bool sawOperation(const QSignalSpy &spy, const QString &operation, bool ok) {
    for (const QList<QVariant> &call : spy) {
        if (call.at(0).toString() == operation && call.at(1).toBool() == ok)
            return true;
    }
    return false;
}

// The window's item with this objectName. What a Repeater, ListView or Loader
// makes isn't a QObject child of the window, so findChild never finds it; walk
// the items instead. Popups aren't items: find those with findChild.
QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

// A hyprctl that answers with response.json beside it and counts its calls.
QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, "#!/bin/bash\necho >> '" + directory.toUtf8() + "/calls'\ncat '" + directory.toUtf8()
                       + "/response.json'\n");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

// The placeholders in a text, sorted: %1 to %99, and the count (%n, %Ln).
QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

// Every text the sources hand to qsTr() or tr(), and whether a call passes it
// a count. It walks the code a token at a time, so a string never hides a
// comment or the other way round, C++'s adjacent literals join, and QML's
// single quotes count. A text that isn't a literal can't be in a catalog.
QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    for (const QFileInfo &info : QDir(folder).entryInfoList({"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                // trSource marks Backend texts that are translated when shown, so
                // switching the language re-renders the status line.
                if ((word != "qsTr" && word != "tr" && word != "trSource") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    // The definition of trSource itself is not a translated call.
                    if (word != "trSource")
                        *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                // The arguments after the text, to the call's closing parenthesis.
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

} // namespace

class TallerTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() {
        QQuickStyle::setStyle("Material");
        registerQmlTypes();
    }

    void backendLoadsRepository() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        Backend backend(repo);

        QTRY_VERIFY(backend.files().contains("README.md"));
        QVERIFY(backend.files().contains("sub/code.txt"));
        QTRY_COMPARE(backend.branch(), QString("main"));
        QCOMPARE(backend.changes().size(), 0);
        QCOMPARE(backend.currentFile(), QString());

        backend.openFile("README.md");
        QCOMPARE(backend.currentFile(), QString("README.md"));
        QCOMPARE(backend.fileContent(), QString("# Demo\n"));
    }

    void backendReportsAMissingRepository() {
        QTemporaryDir dir;
        Backend backend(dir.path() + "/nope");
        QTRY_VERIFY(backend.message().contains("Not a git repository"));
        QCOMPARE(backend.files().size(), 0);
    }

    void backendSavesAtomicallyAndShowsTheChange() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        Backend backend(repo);
        QTRY_VERIFY(backend.files().contains("README.md"));
        backend.openFile("README.md");

        QVERIFY(backend.saveFile("# Demo\n\nNueva línea\n"));
        QTRY_VERIFY(backend.changedPaths().contains("README.md"));
        QTRY_VERIFY(backend.diffText().contains("Nueva línea"));
        QCOMPARE(backend.fileContent(), QString("# Demo\n\nNueva línea\n"));

        QFile file(repo + "/README.md");
        QVERIFY(file.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(file.readAll()), QString("# Demo\n\nNueva línea\n"));
    }

    void backendCannotEditABinaryFile() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        write(repo + "/image.bin", QByteArray("abc\0def", 7));
        runGit(repo, {"add", "-A"});
        runGit(repo, {"commit", "-m", "Binary"});
        Backend backend(repo);
        QTRY_VERIFY(backend.files().contains("image.bin"));

        backend.openFile("image.bin");
        QCOMPARE(backend.currentFile(), QString());
        QVERIFY(backend.message().contains("Binary files cannot be edited."));
    }

    void backendPreviewsImagesAndPdfs() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        QVERIFY(makeSampleImage(repo + "/foto.png"));
        QVERIFY(makeSamplePdf(repo + "/documento.pdf"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Imagen y PDF"}));
        Backend backend(repo);
        QTRY_VERIFY(backend.files().contains("foto.png"));
        QVERIFY(backend.files().contains("documento.pdf"));

        backend.openFile("foto.png");
        QCOMPARE(backend.currentFile(), QString("foto.png"));
        QCOMPARE(backend.currentFileKind(), QString("image"));
        QCOMPARE(backend.fileContent(), QString());
        QVERIFY(backend.message().isEmpty());
        QVERIFY(backend.currentFileUrl().startsWith("file://"));
        QVERIFY(backend.currentFileUrl().contains("foto.png"));
        QVERIFY(!backend.saveFile("no se puede guardar"));
        QVERIFY(backend.message().contains("cannot be edited"));
        const int revision = backend.fileRevision();
        backend.reloadCurrent();
        QVERIFY(backend.fileRevision() > revision);
        QCOMPARE(backend.currentFileKind(), QString("image"));

        backend.openFile("README.md");
        QCOMPARE(backend.currentFileKind(), QString("text"));
        QCOMPARE(backend.fileContent(), QString("# Demo\n"));

        backend.openFile("documento.pdf");
        QCOMPARE(backend.currentFileKind(), QString("pdf"));
        QCOMPARE(backend.fileContent(), QString());
        QTRY_COMPARE(backend.pdfPageCount(), 2);
        QTRY_VERIFY(!backend.pdfLoading());
        QVERIFY(backend.pdfError().isEmpty());
        QCOMPARE(backend.pdfPage(), 0);
        QVERIFY(backend.pdfImageUrl().startsWith("file://"));
        const QString firstPage = QUrl(backend.pdfImageUrl()).toLocalFile();
        QVERIFY(QFileInfo::exists(firstPage));
        QImage rendered(firstPage);
        QVERIFY(!rendered.isNull());
        QVERIFY(rendered.width() > 100);

        backend.goToPdfPage(1);
        QTRY_COMPARE(backend.pdfPage(), 1);
        QTRY_VERIFY(!backend.pdfLoading());
        QVERIFY(backend.pdfError().isEmpty());
        const QString secondPage = QUrl(backend.pdfImageUrl()).toLocalFile();
        QVERIFY(QFileInfo::exists(secondPage));
        QVERIFY(secondPage != firstPage);
        backend.goToPdfPage(99);
        QCOMPARE(backend.pdfPage(), 1);
        backend.goToPdfPage(-5);
        QTRY_COMPARE(backend.pdfPage(), 0);
        QTRY_VERIFY(!backend.pdfLoading());
        QVERIFY(QFileInfo::exists(QUrl(backend.pdfImageUrl()).toLocalFile()));

        backend.openFile("foto.png");
        QCOMPARE(backend.currentFileKind(), QString("image"));
        QCOMPARE(backend.pdfPageCount(), 0);
        QVERIFY(backend.pdfImageUrl().isEmpty());
        QVERIFY(!backend.saveFile("x"));
        QVERIFY(backend.message().contains("cannot be edited"));
    }

    void backendCommitsAndPushes() {
        QTemporaryDir dir, remoteDir;
        runGit(remoteDir.path(), {"init", "--bare", "-b", "main"});
        const QString repo = makeRepo(dir.path());
        runGit(repo, {"remote", "add", "origin", remoteDir.path()});
        runGit(repo, {"push", "-u", "origin", "main"});

        Backend backend(repo);
        QTRY_COMPARE(backend.branch(), QString("main"));
        QTRY_COMPARE(backend.upstream(), QString("origin/main"));
        backend.openFile("README.md");
        QVERIFY(backend.saveFile("# Demo\nCambio\n"));
        QTRY_VERIFY(backend.changedPaths().contains("README.md"));

        QSignalSpy spy(&backend, &Backend::operationFinished);
        backend.commit("   ");
        QVERIFY(sawOperation(spy, "commit", false));
        QVERIFY(backend.message().contains("Write a commit message."));

        backend.commit("Cambio en README");
        QTRY_VERIFY(sawOperation(spy, "commit", true));
        QTRY_VERIFY(backend.changes().isEmpty());
        QTRY_COMPARE(backend.ahead(), 1);

        spy.clear();
        backend.push();
        QTRY_VERIFY(sawOperation(spy, "push", true));
        QTRY_COMPARE(backend.ahead(), 0);
        QVERIFY(backend.message().contains("Changes pushed to GitHub."));
    }

    void backendCreatesRenamesAndDeletesFiles() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        Backend backend(repo);
        QTRY_VERIFY(backend.files().contains("README.md"));

        QVERIFY(backend.createFile("docs/nota.txt"));
        QTRY_VERIFY(backend.files().contains("docs/nota.txt"));
        QVERIFY(QFileInfo::exists(repo + "/docs/nota.txt"));
        QVERIFY(!backend.createFile("docs/nota.txt"));
        QVERIFY(backend.message().contains("Already exists"));
        QVERIFY(!backend.createFile(".git/config"));
        QVERIFY(!backend.createFile("../fuera.txt"));
        QVERIFY(!QFileInfo::exists(dir.path() + "/fuera.txt"));

        backend.openFile("docs/nota.txt");
        QCOMPARE(backend.currentFile(), QString("docs/nota.txt"));
        QVERIFY(backend.saveFile("hola\n"));
        QVERIFY(backend.renameFile("docs/nota.txt", "docs/renombrada.txt"));
        QTRY_COMPARE(backend.currentFile(), QString("docs/renombrada.txt"));
        QVERIFY(backend.recentFiles().contains("docs/renombrada.txt"));
        QVERIFY(!backend.recentFiles().contains("docs/nota.txt"));
        QVERIFY(!QFileInfo::exists(repo + "/docs/nota.txt"));
        QVERIFY(QFileInfo::exists(repo + "/docs/renombrada.txt"));
        QTRY_VERIFY(backend.files().contains("docs/renombrada.txt"));
        QCOMPARE(backend.fileContent(), QString("hola\n"));

        QVERIFY(backend.deleteFile("docs/renombrada.txt"));
        QTRY_COMPARE(backend.currentFile(), QString());
        QVERIFY(!QFileInfo::exists(repo + "/docs/renombrada.txt"));
        QTRY_VERIFY(!backend.files().contains("docs/renombrada.txt"));
        QVERIFY(!backend.deleteFile("missing.txt"));
    }

    void backendDiscardsChangesPerFile() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        Backend backend(repo);
        QTRY_VERIFY(backend.files().contains("README.md"));
        backend.openFile("README.md");
        QVERIFY(backend.saveFile("# Demo\nCambio\n"));
        QTRY_VERIFY(backend.changedPaths().contains("README.md"));

        backend.showDiff("README.md");
        QTRY_COMPARE(backend.diffPath(), QString("README.md"));
        QTRY_VERIFY(backend.diffText().contains("Cambio"));
        backend.showDiff("");
        QTRY_COMPARE(backend.diffPath(), QString());
        QTRY_VERIFY(backend.diffText().contains("Cambio"));
        backend.showDiff("README.md");
        QTRY_COMPARE(backend.diffPath(), QString("README.md"));

        QVERIFY(backend.discardFile("README.md"));
        QTRY_VERIFY(!backend.changedPaths().contains("README.md"));
        QTRY_COMPARE(backend.fileContent(), QString("# Demo\n"));

        QVERIFY(backend.createFile("nuevo.txt"));
        backend.openFile("nuevo.txt");
        QVERIFY(backend.saveFile("contenido nuevo\n"));
        QTRY_VERIFY(backend.changedPaths().contains("nuevo.txt"));
        QVERIFY(!backend.changedPaths().contains("README.md"));
        backend.showDiff("nuevo.txt");
        QTRY_COMPARE(backend.diffPath(), QString("nuevo.txt"));
        QTRY_VERIFY(backend.diffText().contains("contenido nuevo"));

        QVERIFY(backend.discardFile("nuevo.txt"));
        QTRY_VERIFY(!backend.changedPaths().contains("nuevo.txt"));
        QVERIFY(!QFileInfo::exists(repo + "/nuevo.txt"));
        QTRY_COMPARE(backend.currentFile(), QString());
        backend.showDiff("nuevo.txt");
        QVERIFY(backend.message().contains("No changes in nuevo.txt."));
    }

    void backendBranchesAndHistory() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        Backend backend(repo);
        QTRY_COMPARE(backend.branch(), QString("main"));
        QTRY_COMPARE(backend.commits().size(), 1);
        QCOMPARE(backend.commits().value(0).toMap().value("subject").toString(), QString("Initial"));

        QSignalSpy spy(&backend, &Backend::operationFinished);
        backend.createBranch("-mal");
        QTRY_VERIFY(sawOperation(spy, "branch", false));
        backend.createBranch("feature");
        QTRY_VERIFY(sawOperation(spy, "branch", true));
        QTRY_COMPARE(backend.branch(), QString("feature"));
        QTRY_VERIFY(backend.branches().contains("main"));
        QTRY_VERIFY(backend.branches().contains("feature"));

        QVERIFY(backend.createFile("feature.txt"));
        backend.openFile("feature.txt");
        QVERIFY(backend.saveFile("solo en feature\n"));
        QTRY_VERIFY(backend.changedPaths().contains("feature.txt"));
        spy.clear();
        backend.commit("Trabajo en feature");
        QTRY_VERIFY(sawOperation(spy, "commit", true));
        QTRY_COMPARE(backend.changes().size(), 0);
        QTRY_COMPARE(backend.commits().size(), 2);
        QCOMPARE(backend.commits().value(0).toMap().value("subject").toString(), QString("Trabajo en feature"));

        spy.clear();
        backend.checkoutBranch("main");
        QTRY_VERIFY(sawOperation(spy, "checkout", true));
        QTRY_COMPARE(backend.branch(), QString("main"));
        QTRY_COMPARE(backend.commits().size(), 1);
        QTRY_COMPARE(backend.currentFile(), QString());
        QVERIFY(!QFileInfo::exists(repo + "/feature.txt"));

        // Creating a branch keeps the open file and any unsaved edits intact.
        backend.openFile("README.md");
        QTRY_COMPARE(backend.fileContent(), QString("# Demo\n"));
        spy.clear();
        backend.createBranch("otra");
        QTRY_VERIFY(sawOperation(spy, "branch", true));
        QTRY_COMPARE(backend.branch(), QString("otra"));
        QCOMPARE(backend.currentFile(), QString("README.md"));

        spy.clear();
        backend.checkoutBranch("nope");
        QTRY_VERIFY(sawOperation(spy, "checkout", false));
        QVERIFY(backend.message().contains("Could not switch branch"));
    }

    void backendCommitsAndPushesTogetherAndFetches() {
        QTemporaryDir dir, remoteDir, cloneDir;
        runGit(remoteDir.path(), {"init", "--bare", "-b", "main"});
        const QString repo = makeRepo(dir.path());
        runGit(repo, {"remote", "add", "origin", remoteDir.path()});
        runGit(repo, {"push", "-u", "origin", "main"});

        Backend backend(repo);
        QTRY_COMPARE(backend.upstream(), QString("origin/main"));
        backend.openFile("README.md");
        QVERIFY(backend.saveFile("# Demo\nJunto\n"));
        QTRY_VERIFY(backend.changedPaths().contains("README.md"));

        QSignalSpy spy(&backend, &Backend::operationFinished);
        backend.commitAndPush("Commit y push");
        QTRY_VERIFY(sawOperation(spy, "commit", true));
        QTRY_VERIFY(sawOperation(spy, "push", true));
        QTRY_COMPARE(backend.ahead(), 0);
        QTRY_VERIFY(backend.changes().isEmpty());
        QCOMPARE(gitOutput(remoteDir.path(), {"log", "-1", "--pretty=%s", "main"}), QString("Commit y push"));

        // A second clone pushes a commit; fetch sees it and pull brings it in.
        QVERIFY(runGit(cloneDir.path(), {"clone", remoteDir.path(), "."}));
        QVERIFY(runGit(cloneDir.path(), {"config", "user.email", "otro@example.test"}));
        QVERIFY(runGit(cloneDir.path(), {"config", "user.name", "Otro"}));
        QVERIFY(write(cloneDir.path() + "/README.md", "# Demo\nDesde el clon\n"));
        QVERIFY(runGit(cloneDir.path(), {"commit", "-am", "Cambio remoto"}));
        QVERIFY(runGit(cloneDir.path(), {"push"}));

        spy.clear();
        backend.fetch();
        QTRY_VERIFY(sawOperation(spy, "fetch", true));
        QTRY_COMPARE(backend.behind(), 1);
        spy.clear();
        backend.pull();
        QTRY_VERIFY(sawOperation(spy, "pull", true));
        QTRY_COMPARE(backend.behind(), 0);
        QTRY_VERIFY(backend.fileContent().contains("Desde el clon"));
    }

    void backendRunsScriptsAndShowsOutput() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        QVERIFY(QDir(repo).mkpath("scripts"));
        QVERIFY(write(repo + "/scripts/hola.py",
                      "import sys\nprint('hola desde script')\nprint('aviso', file=sys.stderr)\n"));
        QVERIFY(write(repo + "/scripts/falla.sh", "#!/bin/bash\necho fallo\nexit 3\n"));
        QVERIFY(write(repo + "/scripts/lento.sh", "#!/bin/bash\necho empieza\nsleep 5\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Scripts"}));

        Backend backend(repo);
        QTRY_VERIFY(backend.scripts().contains("scripts/hola.py"));
        QTRY_VERIFY(backend.scripts().contains("scripts/falla.sh"));
        QTRY_VERIFY(backend.scripts().contains("scripts/lento.sh"));
        QSignalSpy spy(&backend, &Backend::scriptFinished);

        backend.runScript("scripts/hola.py");
        QTRY_VERIFY(spy.count() >= 1);
        QCOMPARE(spy.last().at(0).toBool(), true);
        QVERIFY(backend.output().contains("hola desde script"));
        QVERIFY(backend.output().contains("aviso"));
        QVERIFY(!backend.scriptRunning());
        QVERIFY(backend.message().contains("Script finished"));
        backend.clearOutput();
        QCOMPARE(backend.output(), QString());

        spy.clear();
        backend.runScript("scripts/falla.sh");
        QTRY_VERIFY(spy.count() >= 1);
        QCOMPARE(spy.last().at(0).toBool(), false);
        QVERIFY(backend.output().contains("fallo"));
        QVERIFY(backend.message().contains("Script failed"));
        backend.clearOutput();

        spy.clear();
        backend.runScript("scripts/lento.sh");
        QTRY_VERIFY(backend.scriptRunning());
        QTRY_VERIFY(backend.output().contains("empieza"));
        backend.stopScript();
        QTRY_VERIFY(spy.count() >= 1);
        QVERIFY(!backend.scriptRunning());
        QVERIFY(backend.message().contains("Script stopped"));

        backend.runScript("scripts/nope.py");
        QVERIFY(backend.message().contains("Script not found"));
        QVERIFY(!backend.scriptRunning());
    }

    void backendRemembersRecentFilesAndSwitchesRepository() {
        QTemporaryDir dir, otherDir;
        const QString repo = makeRepo(dir.path());
        const QString other = makeRepo(otherDir.path());
        // Renaming one recent file must not touch a different path that happens
        // to contain the old name as a substring.
        QVERIFY(QDir(repo).mkpath("sub/extra"));
        QVERIFY(write(repo + "/sub/extra/code.txt", "otro\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Extra"}));

        Backend backend(repo);
        QTRY_VERIFY(backend.files().contains("sub/extra/code.txt"));
        backend.openFile("README.md");
        backend.openFile("sub/code.txt");
        QCOMPARE(backend.recentFiles(), QStringList({"sub/code.txt", "README.md"}));
        QCOMPARE(backend.defaultFileToOpen(), QString("sub/code.txt"));
        QVERIFY(backend.renameFile("sub/code.txt", "sub/renombrado.txt"));
        QCOMPARE(backend.currentFile(), QString("sub/renombrado.txt"));
        QCOMPARE(backend.recentFiles(), QStringList({"sub/renombrado.txt", "README.md"}));
        QTRY_COMPARE(backend.defaultFileToOpen(), QString("sub/renombrado.txt"));

        QVERIFY(backend.setRepoPath(other));
        QTRY_VERIFY(backend.files().contains("README.md"));
        QCOMPARE(backend.repoPath(), other);
        QCOMPARE(backend.repoName(), QFileInfo(other).fileName());
        QVERIFY(backend.recentFiles().isEmpty());
        QVERIFY(!backend.setRepoPath(dir.path() + "/no-existe"));
        QVERIFY(backend.message().contains("Not a git repository"));
    }

    void backendPersistsRepositoryFontAndUi() {
        QTemporaryDir config, repoDir, otherDir;
        const QString repo = makeRepo(repoDir.path());
        const QString other = makeRepo(otherDir.path());
        EnvGuard configGuard("XDG_CONFIG_HOME");
        EnvGuard repoGuard("TALLER_REPO");
        configGuard.set(config.path().toUtf8());
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, config.path());
        repoGuard.set(repo.toUtf8());

        {
            Backend backend;
            QTRY_VERIFY(backend.files().contains("README.md"));
            QCOMPARE(backend.repoPath(), repo);
            backend.setEditorFontDelta(3);
            backend.setEditorFontDelta(100);
            QCOMPARE(backend.editorFontDelta(), 20);
            backend.setEditorFontDelta(3);
            backend.saveUi({{"windowWidth", 1000}, {"windowHeight", 700},
                            {"windowX", 10}, {"windowY", 20},
                            {"sidebarWidth", 310}, {"changesHeight", 190}});
            QVERIFY(backend.setRepoPath(other));
            QTRY_VERIFY(backend.files().contains("README.md"));
            QVERIFY(backend.recentFiles().isEmpty());
        }
        repoGuard.unset();
        {
            Backend backend;
            QTRY_VERIFY(backend.files().contains("README.md"));
            QCOMPARE(backend.repoPath(), other);
            QCOMPARE(backend.editorFontDelta(), 3);
            const QVariantMap ui = backend.savedUi();
            QCOMPARE(ui.value("windowWidth").toInt(), 1000);
            QCOMPARE(ui.value("windowHeight").toInt(), 700);
            QCOMPARE(ui.value("windowX").toInt(), 10);
            QCOMPARE(ui.value("windowY").toInt(), 20);
            QCOMPARE(ui.value("sidebarWidth").toInt(), 310);
            QCOMPARE(ui.value("changesHeight").toInt(), 190);
        }
    }

    void backendPersistsAppLanguage() {
        QTemporaryDir config;
        EnvGuard configGuard("XDG_CONFIG_HOME");
        EnvGuard repoGuard("TALLER_REPO");
        configGuard.set(config.path().toUtf8());
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, config.path());
        repoGuard.unset();

        {
            Backend backend;
            QCOMPARE(backend.appLanguage(), QString("es"));
            QSignalSpy changes(&backend, &Backend::settingsChanged);
            backend.setAppLanguage("en");
            QCOMPARE(backend.appLanguage(), QString("en"));
            QCOMPARE(changes.count(), 1);
            backend.setAppLanguage("fr");
            QCOMPARE(backend.appLanguage(), QString("es"));
            QCOMPARE(changes.count(), 2);
        }
        {
            Backend backend;
            QCOMPARE(backend.appLanguage(), QString("es"));
            backend.setAppLanguage("en");
        }
        {
            Backend backend;
            QCOMPARE(backend.appLanguage(), QString("en"));
            backend.setAppLanguage("es");
        }
    }

    void backendConnectsToGithubAndListsRepositories() {
        QTemporaryDir config, projects;
        EnvGuard configGuard("XDG_CONFIG_HOME");
        EnvGuard repoGuard("TALLER_REPO");
        EnvGuard apiGuard("TALLER_GITHUB_API");
        configGuard.set(config.path().toUtf8());
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, config.path());
        repoGuard.unset();
        MockGithubServer mock;
        apiGuard.set(mock.baseUrl().toUtf8());

        // A full first page (100 repositories) makes the backend ask for page 2.
        QJsonArray page1;
        for (int i = 0; i < 100; ++i) {
            const QString name = QString("repo-%1").arg(i, 3, 10, QChar('0'));
            page1.append(githubRepoJson(name, "Descripción " + name,
                                        "https://github.com/octocat/" + name + ".git",
                                        i == 0, i == 1, i == 2));
        }
        const QJsonArray page2{githubRepoJson("demo", "Proyecto de ejemplo",
                                              "https://github.com/octocat/demo.git")};
        const QString firstEndpoint = "/users/octocat/repos?sort=updated&per_page=100&page=1";
        const QString secondEndpoint = "/users/octocat/repos?sort=updated&per_page=100&page=2";
        mock.handler = [&](const QString &path, const QByteArray &auth) -> MockReply {
            if (path == firstEndpoint)
                return {200, QJsonDocument(page1).toJson(QJsonDocument::Compact)};
            if (path == secondEndpoint)
                return {200, QJsonDocument(page2).toJson(QJsonDocument::Compact)};
            if (path == "/user") {
                if (auth != "Bearer secret-token")
                    return {401, "{\"message\":\"Bad credentials\"}"};
                return {200, "{\"login\":\"octocat\"}"};
            }
            if (path == "/user/repos?affiliation=owner&sort=updated&per_page=100&page=1") {
                if (auth != "Bearer secret-token")
                    return {401, "{\"message\":\"Bad credentials\"}"};
                return {200, QJsonDocument(QJsonArray{githubRepoJson(
                                    "demo", "Proyecto de ejemplo",
                                    "https://github.com/octocat/demo.git", true)})
                                    .toJson(QJsonDocument::Compact)};
            }
            return {404, "{\"message\":\"Not Found\"}"};
        };
        QVERIFY(QDir(projects.path()).mkpath("repo-000/.git"));

        {
            Backend backend;
            QVERIFY(!backend.repoValid());
            QCOMPARE(backend.repoPath(), QString());
            QCOMPARE(backend.projectsDir(), QDir::homePath() + "/Projects");

            QVERIFY(!backend.saveGithubSettings("not a user!", "", projects.path()));
            QVERIFY(backend.githubError().contains("Invalid GitHub user"));
            QVERIFY(!backend.saveGithubSettings("", "", projects.path()));
            QVERIFY(backend.githubError().contains("Write a GitHub user first."));

            // A profile URL or @handle is reduced to the username.
            QVERIFY(backend.saveGithubSettings("https://github.com/@octocat/", "",
                                               projects.path()));
            QCOMPARE(backend.githubUser(), QString("octocat"));
            QCOMPARE(backend.projectsDir(), projects.path());
            QVERIFY(!backend.githubTokenSaved());

            backend.fetchGithubRepos();
            QTRY_VERIFY(!backend.githubLoading());
            QCOMPARE(backend.githubError(), QString());
            QCOMPARE(backend.githubRepos().size(), 101);
            const QVariantMap first = backend.githubRepos().first().toMap();
            QCOMPARE(first.value("name").toString(), QString("repo-000"));
            QCOMPARE(first.value("fullName").toString(), QString("octocat/repo-000"));
            QCOMPARE(first.value("description").toString(), QString("Descripción repo-000"));
            QCOMPARE(first.value("htmlUrl").toString(), QString("https://github.com/octocat/repo-000"));
            QCOMPARE(first.value("cloneUrl").toString(), QString("https://github.com/octocat/repo-000.git"));
            QCOMPARE(first.value("language").toString(), QString("C++"));
            QCOMPARE(first.value("updatedAt").toString(), QString("2026-12-27"));
            QCOMPARE(first.value("isPrivate").toBool(), true);
            QCOMPARE(first.value("isFork").toBool(), false);
            QCOMPARE(first.value("isArchived").toBool(), false);
            const QVariantMap second = backend.githubRepos().at(1).toMap();
            QCOMPARE(second.value("isFork").toBool(), true);
            QCOMPARE(second.value("isArchived").toBool(), false);
            const QVariantMap third = backend.githubRepos().at(2).toMap();
            QCOMPARE(third.value("isArchived").toBool(), true);
            QCOMPARE(first.value("localPath").toString(), projects.path() + "/repo-000");
            QCOMPARE(first.value("cloned").toBool(), true);
            const QVariantMap last = backend.githubRepos().last().toMap();
            QCOMPARE(last.value("name").toString(), QString("demo"));
            QCOMPARE(last.value("isPrivate").toBool(), false);
            QCOMPARE(last.value("cloned").toBool(), false);

            // With a token the backend first checks who it belongs to, then
            // lists the authenticated user's own repositories (private ones too).
            QVERIFY(backend.saveGithubSettings("octocat", "secret-token", projects.path()));
            QVERIFY(backend.githubTokenSaved());
            mock.requests.clear();
            backend.fetchGithubRepos();
            QTRY_VERIFY(!backend.githubLoading());
            QCOMPARE(backend.githubError(), QString());
            QCOMPARE(backend.githubRepos().size(), 1);
            QCOMPARE(backend.githubRepos().first().toMap().value("isPrivate").toBool(), true);
            bool sawUserCheck = false, sawOwnRepos = false;
            for (const auto &request : mock.requests) {
                if (request.first == "/user" && request.second == "Bearer secret-token")
                    sawUserCheck = true;
                if (request.first == "/user/repos?affiliation=owner&sort=updated&per_page=100&page=1"
                    && request.second == "Bearer secret-token")
                    sawOwnRepos = true;
            }
            QVERIFY(sawUserCheck);
            QVERIFY(sawOwnRepos);

            QVERIFY(QDir(projects.path()).mkpath("demo/.git"));
            backend.refreshGithubLocalState();
            QVERIFY(backend.githubRepos().first().toMap().value("cloned").toBool());
        }
        {
            // Settings survive a restart, including the token (never exposed as text).
            Backend backend;
            QCOMPARE(backend.githubUser(), QString("octocat"));
            QCOMPARE(backend.projectsDir(), projects.path());
            QVERIFY(backend.githubTokenSaved());
            QVERIFY(!backend.repoValid());

            backend.clearGithubToken();
            QVERIFY(!backend.githubTokenSaved());
            mock.handler = [](const QString &, const QByteArray &) -> MockReply {
                return {404, "{\"message\":\"Not Found\"}"};
            };
            backend.fetchGithubRepos();
            QTRY_VERIFY(!backend.githubLoading());
            QVERIFY(backend.githubError().contains("GitHub user not found"));
        }
        {
            Backend backend;
            QVERIFY(!backend.githubTokenSaved());
        }
    }

    void backendClonesGithubRepository() {
        QTemporaryDir config, projects, sourceDir;
        QVERIFY(QDir(sourceDir.path()).mkpath("source-demo"));
        const QString source = makeRepo(sourceDir.path() + "/source-demo");
        const QString sourceUrl = QUrl::fromLocalFile(source).toString();
        EnvGuard configGuard("XDG_CONFIG_HOME");
        EnvGuard repoGuard("TALLER_REPO");
        EnvGuard apiGuard("TALLER_GITHUB_API");
        configGuard.set(config.path().toUtf8());
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, config.path());
        repoGuard.unset();
        MockGithubServer mock;
        apiGuard.set(mock.baseUrl().toUtf8());

        QJsonArray repos;
        repos.append(githubRepoJson("demo", "Proyecto de ejemplo", sourceUrl));
        repos.append(githubRepoJson("occupied", "Carpeta ocupada", sourceUrl));
        mock.handler = [&](const QString &path, const QByteArray &) -> MockReply {
            if (path.contains("/users/octocat/repos"))
                return {200, QJsonDocument(repos).toJson(QJsonDocument::Compact)};
            return {404, "{\"message\":\"Not Found\"}"};
        };

        Backend backend;
        QVERIFY(backend.saveGithubSettings("octocat", "", projects.path()));
        backend.fetchGithubRepos();
        QTRY_VERIFY(!backend.githubLoading());
        QCOMPARE(backend.githubRepos().size(), 2);
        QVERIFY(!backend.githubRepos().first().toMap().value("cloned").toBool());

        // Cloning runs git asynchronously into the projects folder.
        QSignalSpy cloneSpy(&backend, &Backend::cloneFinished);
        backend.cloneRepository("octocat/demo");
        QTRY_VERIFY(!backend.cloning());
        QTRY_COMPARE(cloneSpy.count(), 1);
        QCOMPARE(cloneSpy.first().at(0).toString(), QString("octocat/demo"));
        QCOMPARE(cloneSpy.first().at(1).toString(), projects.path() + "/demo");
        QCOMPARE(cloneSpy.first().at(2).toBool(), true);
        QVERIFY(QFileInfo::exists(projects.path() + "/demo/.git"));
        QCOMPARE(QString::fromUtf8([&] {
                     QFile file(projects.path() + "/demo/README.md");
                     return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
                 }()),
                 QString("# Demo\n"));
        QVERIFY(backend.githubRepos().first().toMap().value("cloned").toBool());
        QVERIFY(backend.message().contains("Cloned octocat/demo"));

        // Cloning something already cloned succeeds without running git again.
        cloneSpy.clear();
        backend.cloneRepository("octocat/demo");
        QTRY_COMPARE(cloneSpy.count(), 1);
        QCOMPARE(cloneSpy.first().at(2).toBool(), true);

        // A folder that is not a git repository is not overwritten.
        QVERIFY(QDir(projects.path()).mkpath("occupied"));
        QVERIFY(write(projects.path() + "/occupied/keep.txt", "keep\n"));
        mock.handler = [&](const QString &path, const QByteArray &) -> MockReply {
            if (path.contains("/users/octocat/repos"))
                return {200, QJsonDocument(QJsonArray{githubRepoJson("occupied", "", sourceUrl)})
                                    .toJson(QJsonDocument::Compact)};
            return {404, "{\"message\":\"Not Found\"}"};
        };
        backend.fetchGithubRepos();
        QTRY_VERIFY(!backend.githubLoading());
        cloneSpy.clear();
        backend.cloneRepository("octocat/occupied");
        QTRY_COMPARE(cloneSpy.count(), 1);
        QCOMPARE(cloneSpy.first().at(2).toBool(), false);
        QVERIFY(cloneSpy.first().at(3).toString().contains("Folder already exists"));
        QVERIFY(QFileInfo::exists(projects.path() + "/occupied/keep.txt"));

        // Unknown names are rejected.
        backend.cloneRepository("octocat/missing");
        QVERIFY(backend.githubError().contains("Repository not found"));
    }

    void backendStagesPerFileAndDiscards() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        Backend backend(repo);
        QTRY_VERIFY(backend.files().contains("README.md"));
        auto changeFor = [&](const QString &path) {
            for (const QVariant &entry : backend.changeList()) {
                const QVariantMap map = entry.toMap();
                if (map.value("path").toString() == path)
                    return map;
            }
            return QVariantMap();
        };

        QVERIFY(write(repo + "/README.md", "# Demo\nCambio uno\n"));
        QVERIFY(write(repo + "/sub/code.txt", "hola\ncambio dos\n"));
        QTRY_VERIFY(backend.changedPaths().contains("README.md"));
        QTRY_VERIFY(backend.changedPaths().contains("sub/code.txt"));
        QVERIFY(!backend.hasStaged());
        QVERIFY(changeFor("README.md").value("unstaged").toBool());

        backend.stageFile("README.md");
        QTRY_VERIFY(backend.hasStaged());
        QVERIFY(changeFor("README.md").value("staged").toBool());
        QVERIFY(!changeFor("README.md").value("unstaged").toBool());
        QVERIFY(changeFor("sub/code.txt").value("unstaged").toBool());

        backend.unstageFile("README.md");
        QTRY_VERIFY(!backend.hasStaged());
        QVERIFY(changeFor("README.md").value("unstaged").toBool());

        backend.stageFile("README.md");
        QTRY_VERIFY(backend.hasStaged());
        backend.commit("Solo README");
        QTRY_VERIFY(!backend.changedPaths().contains("README.md"));
        QVERIFY(backend.changedPaths().contains("sub/code.txt"));
        const QString committed = gitOutput(repo, {"show", "--name-only", "--pretty=format:", "HEAD"});
        QVERIFY(committed.contains("README.md"));
        QVERIFY(!committed.contains("sub/code.txt"));

        // Stage all and unstage all work on the remaining change.
        backend.stageAll();
        QTRY_VERIFY(backend.hasStaged());
        backend.unstageAll();
        QTRY_VERIFY(!backend.hasStaged());
        QVERIFY(backend.changedPaths().contains("sub/code.txt"));

        // A new file can be staged and then discarded away completely.
        QVERIFY(write(repo + "/nuevo.txt", "temporal\n"));
        QTRY_VERIFY(backend.changedPaths().contains("nuevo.txt"));
        backend.stageFile("nuevo.txt");
        QTRY_VERIFY(backend.hasStaged());
        QVERIFY(backend.discardFile("nuevo.txt"));
        QTRY_VERIFY(!backend.changedPaths().contains("nuevo.txt"));
        QVERIFY(!QFileInfo::exists(repo + "/nuevo.txt"));

        // Discarding a tracked file restores the version in HEAD.
        QTRY_VERIFY(backend.changedPaths().contains("sub/code.txt"));
        QVERIFY(backend.discardFile("sub/code.txt"));
        QTRY_VERIFY(!backend.changedPaths().contains("sub/code.txt"));
        QFile restored(repo + "/sub/code.txt");
        QVERIFY(restored.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(restored.readAll()), QString("hola\n"));
    }

    void backendSearchesAndRendersMarkup() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        QVERIFY(write(repo + "/sub/notas.md", "# Titulo\n\nHola Mundo\nOtra linea hola\n"));
        QVERIFY(write(repo + "/index.html", "<h1>Saludo</h1><p>Texto <b>fuerte</b></p>"));
        Backend backend(repo);
        QTRY_VERIFY(backend.files().contains("sub/notas.md"));

        backend.searchRepository("hola", false);
        QTRY_VERIFY(!backend.searchRunning());
        QCOMPARE(backend.searchResults().size(), 3);
        QVariantMap foundLine3, foundLine4;
        for (const QVariant &entry : backend.searchResults()) {
            const QVariantMap map = entry.toMap();
            if (map.value("path").toString() != "sub/notas.md")
                continue;
            if (map.value("line").toInt() == 3)
                foundLine3 = map;
            else if (map.value("line").toInt() == 4)
                foundLine4 = map;
        }
        QVERIFY(!foundLine3.isEmpty());
        QVERIFY(!foundLine4.isEmpty());
        QVERIFY(foundLine3.value("text").toString().contains("Hola"));
        QVERIFY(foundLine4.value("text").toString().contains("hola"));

        backend.searchRepository("Hola", true);
        QTRY_VERIFY(!backend.searchRunning());
        QCOMPARE(backend.searchResults().size(), 1);
        QCOMPARE(backend.searchResults().at(0).toMap().value("path").toString(), QString("sub/notas.md"));
        QCOMPARE(backend.searchResults().at(0).toMap().value("line").toInt(), 3);

        backend.searchRepository("no-existe-en-ningun-archivo", false);
        QTRY_VERIFY(!backend.searchRunning());
        QVERIFY(backend.searchResults().isEmpty());
        QVERIFY(backend.searchError().isEmpty());

        backend.searchRepository("", false);
        QVERIFY(backend.searchResults().isEmpty());

        backend.openFile("sub/notas.md");
        QTRY_COMPARE(backend.markupKind(), QString("markdown"));
        const QString markdown = backend.renderMarkup("# Titulo\n\nTexto **fuerte**", "markdown");
        QVERIFY(markdown.contains("<h1"));
        QVERIFY(markdown.contains("Titulo"));
        QVERIFY(markdown.contains("fuerte"));
        backend.openFile("index.html");
        QTRY_COMPARE(backend.markupKind(), QString("html"));
        const QString html = backend.renderMarkup("<h2>Hola</h2><p><b>mundo</b></p>", "html");
        QVERIFY(html.contains("Hola"));
        QVERIFY(html.contains("mundo"));
        backend.openFile("README.md");
        QTRY_COMPARE(backend.markupKind(), QString("markdown"));
    }

    void backendWatchesDiskChangesAndRecoversDrafts() {
        QTemporaryDir dir, drafts;
        const QString repo = makeRepo(dir.path());
        EnvGuard draftGuard("TALLER_DRAFT_DIR");
        draftGuard.set(drafts.path().toUtf8());
        Backend backend(repo);
        QTRY_VERIFY(backend.files().contains("README.md"));
        backend.openFile("README.md");
        QTRY_COMPARE(backend.fileContent(), QString("# Demo\n"));

        backend.saveDraft("README.md", "# Demo\nBorrador\n");
        QVERIFY(backend.hasDraft("README.md"));
        QCOMPARE(backend.draftFor("README.md"), QString("# Demo\nBorrador\n"));
        backend.saveDraft("/tmp/fuera.txt", "no");
        QVERIFY(!backend.hasDraft("/tmp/fuera.txt"));

        QVERIFY(backend.saveFile("# Demo\nGuardado\n"));
        QVERIFY(!backend.hasDraft("README.md"));
        QCOMPARE(backend.fileContent(), QString("# Demo\nGuardado\n"));

        // Another editor or opencode rewrites the file: the backend notices
        // without reloading over the caller's buffer.
        QVERIFY(write(repo + "/README.md", "# Demo\nCambiado fuera\n"));
        QTRY_VERIFY(backend.diskChanged());
        QVERIFY(!backend.diskMissing());
        QCOMPARE(backend.fileContent(), QString("# Demo\nGuardado\n"));
        backend.reloadCurrent();
        QTRY_COMPARE(backend.fileContent(), QString("# Demo\nCambiado fuera\n"));
        QVERIFY(!backend.diskChanged());

        // A save from Taller itself is not reported as an external change.
        QVERIFY(backend.saveFile("# Demo\nLocal\n"));
        QTest::qWait(400);
        QVERIFY(!backend.diskChanged());

        // Deleting the open file is reported too.
        QVERIFY(QFile::remove(repo + "/README.md"));
        QTRY_VERIFY(backend.diskChanged());
        QTRY_VERIFY(backend.diskMissing());
        backend.dismissDiskChange();
        QVERIFY(!backend.diskChanged());
        QVERIFY(!backend.diskMissing());

        // A draft saved in one backend session is found by the next one.
        QVERIFY(write(repo + "/README.md", "# Demo\n"));
        backend.saveDraft("README.md", "# Demo\nRecuperar\n");
        Backend second(repo);
        QTRY_VERIFY(second.files().contains("README.md"));
        second.openFile("README.md");
        QVERIFY(second.hasDraft("README.md"));
        QCOMPARE(second.draftFor("README.md"), QString("# Demo\nRecuperar\n"));
        second.discardDraft("README.md");
        QVERIFY(!second.hasDraft("README.md"));
    }

    void backendOpensExternalPreviewsAndUsesPdfTools() {
        QTemporaryDir dir, outside;
        const QString repo = makeRepo(dir.path());
        const QString image = outside.path() + "/foto.png";
        const QString pdf = outside.path() + "/documento.pdf";
        const QString text = outside.path() + "/notas.txt";
        QVERIFY(makeSampleImage(image));
        QVERIFY(makeSamplePdf(pdf));
        QVERIFY(write(text, "fuera\n"));
        Backend backend(repo);
        QTRY_VERIFY(backend.files().contains("README.md"));

        QVERIFY(backend.openPath(image));
        QVERIFY(backend.externalFile());
        QCOMPARE(backend.currentFileKind(), QString("image"));
        QVERIFY(backend.currentFileUrl().startsWith("file://"));
        QVERIFY(!backend.saveFile("x"));
        QVERIFY(backend.message().contains("cannot be edited"));

        QVERIFY(!backend.openPath(text));
        QVERIFY(backend.message().contains("Only images and PDFs"));

        QVERIFY(backend.openPath(pdf));
        QVERIFY(backend.externalFile());
        QCOMPARE(backend.currentFileKind(), QString("pdf"));
        QTRY_COMPARE(backend.pdfPageCount(), 2);
        QTRY_VERIFY(!backend.pdfLoading());
        QVERIFY(backend.pdfError().isEmpty());

        backend.rotatePdfPage();
        QCOMPARE(backend.pdfRotation(), 90);
        backend.rotatePdfPage();
        backend.rotatePdfPage();
        backend.rotatePdfPage();
        QCOMPARE(backend.pdfRotation(), 0);

        backend.searchPdf("Segunda");
        QTRY_VERIFY(!backend.pdfSearching());
        QVERIFY(!backend.pdfMatches().isEmpty());
        QCOMPARE(backend.pdfMatches().at(0).toMap().value("page").toInt(), 1);
        QVERIFY(backend.pdfMatches().at(0).toMap().value("snippet").toString().contains("Segunda"));
        QTRY_COMPARE(backend.pdfPage(), 1);
        QTRY_VERIFY(!backend.pdfLoading());

        backend.searchPdf("no-existe");
        QTRY_VERIFY(!backend.pdfSearching());
        QVERIFY(backend.pdfMatches().isEmpty());
        QVERIFY(backend.message().contains("No matches for no-existe."));

        backend.goToPdfPage(0);
        QTRY_COMPARE(backend.pdfPage(), 0);
        QTRY_VERIFY(!backend.pdfLoading());
        backend.copyPdfPageText();
        QTRY_VERIFY(backend.message().contains("Copied the text of page 1."));
        if (QClipboard *clipboard = QGuiApplication::clipboard())
            QVERIFY(clipboard->text().contains("Primera"));

        // A file dragged from inside the repository opens in the editor again.
        QVERIFY(backend.openPath(repo + "/README.md"));
        QVERIFY(!backend.externalFile());
        QCOMPARE(backend.currentFile(), QString("README.md"));
        QVERIFY(backend.openPath("sub/code.txt"));
        QCOMPARE(backend.currentFile(), QString("sub/code.txt"));
    }

    void backendShowsHistoryAndAmendsOrUndoesCommits() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        QVERIFY(write(repo + "/README.md", "# Demo\nSegundo\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Segundo"}));
        Backend backend(repo);
        QTRY_VERIFY(backend.commits().size() >= 2);
        const QString hash = backend.commits().at(0).toMap().value("hash").toString();
        QCOMPARE(backend.commits().at(0).toMap().value("subject").toString(), QString("Segundo"));

        backend.showCommit(hash);
        QTRY_COMPARE(backend.commitDetailHash(), hash);
        QVERIFY(backend.commitDetailText().contains("Segundo"));
        QVERIFY(backend.commitDetailText().contains("README.md"));
        backend.closeCommit();
        QVERIFY(backend.commitDetailHash().isEmpty());
        QVERIFY(backend.commitDetailText().isEmpty());
        backend.showCommit("no-es-un-hash");
        QVERIFY(backend.message().contains("Invalid commit"));

        backend.amendCommit("");
        QVERIFY(backend.message().contains("Write a commit message."));
        backend.amendCommit("Segundo corregido");
        QTRY_COMPARE(gitOutput(repo, {"log", "-1", "--pretty=%s"}), QString("Segundo corregido"));
        QTRY_COMPARE(backend.commits().at(0).toMap().value("subject").toString(),
                     QString("Segundo corregido"));
        QVERIFY(backend.message().contains("Amended the last commit"));

        backend.undoLastCommit();
        QTRY_COMPARE(backend.commits().size(), 1);
        QCOMPARE(gitOutput(repo, {"log", "-1", "--pretty=%s"}), QString("Initial"));
        QVERIFY(backend.changedPaths().contains("README.md"));
        QVERIFY(backend.message().contains("Last commit undone"));

        // A repository with a single commit can also undo it.
        backend.undoLastCommit();
        QTRY_VERIFY(backend.commits().isEmpty());
        QVERIFY(backend.changedPaths().contains("README.md"));
    }

    void backendResolvesMergeConflicts() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        QVERIFY(write(repo + "/extra.txt", "extra base\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Extra base"}));
        QVERIFY(runGit(repo, {"checkout", "-b", "otra"}));
        QVERIFY(write(repo + "/README.md", "# Rama\n"));
        QVERIFY(write(repo + "/sub/code.txt", "codigo rama\n"));
        QVERIFY(write(repo + "/extra.txt", "extra rama\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Cambios de la rama"}));
        QVERIFY(runGit(repo, {"checkout", "main"}));
        QVERIFY(write(repo + "/README.md", "# Principal\n"));
        QVERIFY(write(repo + "/sub/code.txt", "codigo principal\n"));
        QVERIFY(write(repo + "/extra.txt", "extra principal\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Cambios de main"}));
        QVERIFY(!runGit(repo, {"merge", "otra"}));

        Backend backend(repo);
        QTRY_VERIFY(backend.mergeInProgress());
        QTRY_VERIFY(backend.conflictPaths().contains("README.md"));
        QVERIFY(backend.conflictPaths().contains("sub/code.txt"));
        QVERIFY(backend.conflictPaths().contains("extra.txt"));
        QVERIFY(backend.conflictContent("README.md").contains("<<<<<<<"));
        bool sawConflictRow = false;
        for (const QVariant &entry : backend.changeList()) {
            const QVariantMap map = entry.toMap();
            if (map.value("path").toString() == "README.md")
                sawConflictRow = map.value("conflict").toBool();
        }
        QVERIFY(sawConflictRow);

        backend.resolveConflict("README.md", "weird");
        QVERIFY(backend.message().contains("Unknown conflict choice: weird"));
        QVERIFY(backend.conflictPaths().contains("README.md"));

        backend.resolveConflict("README.md", "both");
        QTRY_VERIFY(!backend.conflictPaths().contains("README.md"));
        QFile both(repo + "/README.md");
        QVERIFY(both.open(QIODevice::ReadOnly));
        const QString bothText = QString::fromUtf8(both.readAll());
        QVERIFY(bothText.contains("# Principal"));
        QVERIFY(bothText.contains("# Rama"));
        QVERIFY(!bothText.contains("<<<<<<<"));

        backend.resolveConflict("extra.txt", "ours");
        QTRY_VERIFY(!backend.conflictPaths().contains("extra.txt"));
        QFile ours(repo + "/extra.txt");
        QVERIFY(ours.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(ours.readAll()), QString("extra principal\n"));

        backend.resolveConflict("sub/code.txt", "theirs");
        QTRY_VERIFY(!backend.conflictPaths().contains("sub/code.txt"));
        QFile theirs(repo + "/sub/code.txt");
        QVERIFY(theirs.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(theirs.readAll()), QString("codigo rama\n"));

        QSignalSpy mergeSpy(&backend, &Backend::operationFinished);
        backend.continueMerge();
        QTRY_VERIFY(sawOperation(mergeSpy, "merge", true));
        QTRY_VERIFY(!backend.mergeInProgress());

        // A second conflict can be aborted, keeping the main branch contents.
        QVERIFY(runGit(repo, {"checkout", "-b", "otra2"}));
        QVERIFY(write(repo + "/README.md", "# Otra2\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Rama dos"}));
        QVERIFY(runGit(repo, {"checkout", "main"}));
        QVERIFY(write(repo + "/README.md", "# Main2\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Main dos"}));
        QVERIFY(!runGit(repo, {"merge", "otra2"}));
        backend.refresh();
        QTRY_VERIFY(backend.mergeInProgress());
        QTRY_VERIFY(backend.conflictPaths().contains("README.md"));
        QSignalSpy abortSpy(&backend, &Backend::operationFinished);
        backend.abortMerge();
        QTRY_VERIFY(sawOperation(abortSpy, "merge", true));
        QTRY_VERIFY(!backend.mergeInProgress());
        QTRY_VERIFY(backend.conflictPaths().isEmpty());
        QFile mainFile(repo + "/README.md");
        QVERIFY(mainFile.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(mainFile.readAll()), QString("# Main2\n"));
    }

    void backendKnowsLanguages() {
        QTemporaryDir dir;
        Backend backend(dir.path());
        QCOMPARE(backend.languageFor("index.html"), QString("html"));
        QCOMPARE(backend.languageFor("logo.SVG"), QString("xml"));
        QCOMPARE(backend.languageFor("style.css"), QString("css"));
        QCOMPARE(backend.languageFor("app.mjs"), QString("js"));
        QCOMPARE(backend.languageFor("data.json"), QString("json"));
        QCOMPARE(backend.languageFor("scripts/x.py"), QString("python"));
        QCOMPARE(backend.languageFor("scripts/x.sh"), QString("shell"));
        QCOMPARE(backend.languageFor("README.md"), QString("markdown"));
        QCOMPARE(backend.languageFor("cambio.diff"), QString("diff"));
        QCOMPARE(backend.languageFor("notas.txt"), QString("text"));
    }

    void highlighterColorsCode() {
        QTextDocument document;
        Highlighter highlighter;
        highlighter.setDocument(&document);
        highlighter.setLanguage("python");
        highlighter.setColors({{"keyword", QColor("#112233")},
                               {"comment", QColor("#445566")},
                               {"string", QColor("#778899")}});
        document.setPlainText("def hola():\n    return \"texto\"  # nota\n");
        highlighter.rehighlight();

        // QSyntaxHighlighter applies formats to the block layout, as extra
        // formats on top of the document's own.
        auto colorOf = [](const QTextBlock &block, const QString &fragmentText) {
            const QTextLayout *layout = block.layout();
            if (!layout)
                return QColor();
            const int at = block.text().indexOf(fragmentText);
            if (at < 0)
                return QColor();
            for (const QTextLayout::FormatRange &range : layout->formats()) {
                if (range.start <= at && range.start + range.length >= at + fragmentText.length()
                    && range.format.hasProperty(QTextFormat::ForegroundBrush))
                    return range.format.foreground().color();
            }
            return QColor();
        };
        QCOMPARE(colorOf(document.firstBlock(), "def"), QColor("#112233"));
        const QTextBlock second = document.firstBlock().next();
        QCOMPARE(colorOf(second, "return"), QColor("#112233"));
        QCOMPARE(colorOf(second, "texto"), QColor("#778899"));
        QCOMPARE(colorOf(second, "# nota"), QColor("#445566"));
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
        QCOMPARE(theme.textSize(), 12);
    }

    void themeFollowsTextSize() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/shell.toml", "[font]\nbase-size = 16\n"));
        Theme theme(dir.path());
        QCOMPARE(theme.textSize(), 16);

        QVERIFY(write(dir.path() + "/shell.toml", "[font]\nbase-size = 20\n"));
        QTRY_COMPARE(theme.textSize(), 20);

        // Without the user's override, the theme's shell.toml applies.
        QFile::remove(dir.path() + "/shell.toml");
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/shell.toml", "[font]\nbase-size = 15\n"));
        QTRY_COMPARE(theme.textSize(), 15);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        // The fake Hyprland lives outside the theme directory, whose changes
        // the Theme also follows.
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        // Once on start, and once more when the event socket connects.
        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        // Events arrive in pieces; only a whole configreloaded line counts.
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        // Before the first pick there is no ~/.config/omarchy to watch.
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        // An untranslated counted string falls back to English, with English rules.
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void translatorAppLanguageOverridesTheOmarchyFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "da\n"));
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        QVERIFY(write(dir.path() + "/es.json", R"({"Save": "Guardar"})"));
        QVERIFY(write(dir.path() + "/en.json", R"({"Save": "Save"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("da"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Gem"));
        QSignalSpy changed(&translator, &Translator::changed);
        translator.setLanguage("es");
        QCOMPARE(translator.language(), QString("es"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Guardar"));
        QCOMPARE(changed.count(), 1);
        translator.setLanguage("en");
        QCOMPARE(translator.language(), QString("en"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Save"));
        QCOMPARE(changed.count(), 2);
    }

    void englishCatalogListsEveryString() {
        // en.json is what translators work from: every text the sources
        // translate is in it, as itself or, when counted, as its English
        // plural forms, and nothing else is.
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        // A catalog may lack a string (it shows in English meanwhile), but what
        // it has translates something in en.json, with the same placeholders,
        // and a counted string has every form its language uses.
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            // Some languages reach a form only at a million ("many" in French).
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    // A form other than "other" may say its number in words.
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void terminalSessionsRunCommandsAndShells() {
        QTemporaryDir dir;
        TerminalSession session;
        session.startCommand(dir.path(), "/bin/sh", {"-c", "printf 'hola terminal\\n'"}, 60, 12);
        QTRY_VERIFY_WITH_TIMEOUT(session.text().contains("hola terminal"), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(!session.running(), 5000);
        QVERIFY(session.error().isEmpty());

        session.resize(40, 10);
        QCOMPARE(session.cols(), 40);
        QCOMPARE(session.rows(), 10);
        session.startShell(dir.path(), 60, 12);
        QTRY_VERIFY_WITH_TIMEOUT(session.running(), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(!session.text().isEmpty(), 5000);
        session.sendText("printf 'shell-listo\\n'\n");
        QTRY_VERIFY_WITH_TIMEOUT(session.text().contains("shell-listo"), 8000);
        session.stop();
        QTRY_VERIFY(!session.running());
    }

    void terminalScrollbackAndAlternateScreenWork() {
        QTemporaryDir dir, config, data;
        const QString repo = makeRepo(dir.path());
        EnvGuard configGuard("XDG_CONFIG_HOME");
        EnvGuard dataGuard("XDG_DATA_HOME");
        configGuard.set(config.path().toUtf8());
        dataGuard.set(data.path().toUtf8());
        TerminalSession session;
        session.startCommand(repo, "/bin/sh",
                             {"-c", "i=0; while [ $i -lt 80 ]; do echo line-$i; i=$((i+1)); done; sleep 0.2"},
                             60, 10);
        QTRY_VERIFY_WITH_TIMEOUT(session.historyRows() > 40, 5000);
        QVERIFY(session.text().contains("line-0"));
        QVERIFY(session.text().contains("line-79"));
        QVERIFY(session.rows() == 10);
        // Resizing reflows the screen and keeps the scrollback available.
        session.resize(50, 8);
        QCOMPARE(session.rows(), 8);
        QVERIFY(session.historyRows() > 40);
        session.stop();

        // Full-screen apps on the alternate screen own the viewport and mouse
        // wheel events are forwarded to them.
        session.startCommand(repo, "/bin/sh",
                             {"-c", "printf '\\033[?1049h\\033[?1000hALT-SCREEN'; sleep 0.2"},
                             60, 10);
        QTRY_VERIFY_WITH_TIMEOUT(session.alternateScreen(), 5000);
        QCOMPARE(session.historyRows(), 0);
        QTRY_VERIFY_WITH_TIMEOUT(session.text().contains("ALT-SCREEN"), 5000);
        QTRY_COMPARE_WITH_TIMEOUT(session.mouseMode(), 1, 5000);
        QVERIFY(session.text().contains("ALT-SCREEN"));
        session.sendWheel(1, 2, 3);
        session.sendWheel(-1, 2, 3);
        session.stop();
    }

    void terminalEncodesModifiedKeysAndMouseEvents() {
        QTemporaryDir dir;
        TerminalSession session;
        session.startCommand(dir.path(), "/bin/sh",
                             {"-c", "printf 'READY\\n'; printf '\\033[?1000h\\033[?1006h'; "
                                    "stty raw -echo; cat -v"},
                             80, 12);
        QTRY_VERIFY_WITH_TIMEOUT(session.text().contains("READY"), 5000);
        QTRY_COMPARE_WITH_TIMEOUT(session.mouseMode(), 1, 5000);

        // Modified keys use xterm/kitty encodings so opencode can switch tabs.
        session.sendKey("Down", Qt::AltModifier);
        session.sendKey("Up", Qt::AltModifier);
        session.sendKey("Tab", Qt::ControlModifier);
        session.sendKey("Backtab", Qt::ControlModifier | Qt::ShiftModifier);
        session.sendKey("1", Qt::ControlModifier);
        QTRY_VERIFY_WITH_TIMEOUT(session.text().contains("^[[1;3B"), 5000);
        QVERIFY(session.text().contains("^[[1;3A"));
        QVERIFY(session.text().contains("^[[9;5u"));
        QVERIFY(session.text().contains("^[[9;6u"));
        QVERIFY(session.text().contains("^[[49;5u"));

        // Clicks reach an app that enabled mouse tracking (SGR 1006 reports).
        session.sendMouseButton(1, true, 2, 3, 0);
        session.sendMouseButton(1, false, 2, 3, 0);
        QTRY_VERIFY_WITH_TIMEOUT(session.text().contains("^[[<0;4;3M"), 5000);
        QVERIFY(session.text().contains("^[[<0;4;3m"));
        session.stop();
    }

    void backendHandlesShortcutsTasksTemplatesAndFormatting() {
        QTemporaryDir config, repoDir, binDir, projects;
        const QString repo = makeRepo(repoDir.path());
        QVERIFY(write(repo + "/package.json",
                      "{\n  \"name\": \"demo\",\n  \"scripts\": {\n    \"build\": \"echo build\",\n"
                      "    \"test\": \"echo test\"\n  }\n}\n"));
        QVERIFY(write(repo + "/Makefile", "all:\n\techo all\n\nclean:\n\trm -rf build\n"));
        QVERIFY(write(repo + "/Cargo.toml", "[package]\nname = \"demo\"\n"));
        QVERIFY(write(repo + "/pyproject.toml", "[project]\nname = \"demo\"\n"));
        QVERIFY(write(repo + "/app.js", "const x=1\n"));
        const QString prettier = binDir.path() + "/prettier";
        QVERIFY(write(prettier, "#!/bin/sh\ncat >/dev/null\nprintf 'FORMATTED\\n'\n"));
        QVERIFY(QFile::setPermissions(prettier, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));

        EnvGuard configGuard("XDG_CONFIG_HOME");
        EnvGuard repoGuard("TALLER_REPO");
        EnvGuard pathGuard("PATH");
        configGuard.set(config.path().toUtf8());
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, config.path());
        repoGuard.set(repo.toUtf8());
        pathGuard.set((binDir.path() + ":" + QString::fromLocal8Bit(qgetenv("PATH"))).toUtf8());

        {
            Backend backend;
            QTRY_VERIFY(backend.repoValid());
            QTRY_VERIFY(backend.files().contains("package.json"));

            // Shortcuts have defaults, can be changed and reset.
            QCOMPARE(backend.shortcut("save"), QString("Ctrl+S"));
            QCOMPARE(backend.shortcut("commandPalette"), QString("Ctrl+Shift+P"));
            backend.setShortcut("save", "Ctrl+Alt+S");
            QCOMPARE(backend.shortcut("save"), QString("Ctrl+Alt+S"));
            backend.setShortcut("unknownAction", "Ctrl+U");
            QVERIFY(!backend.shortcuts().contains("unknownAction"));

            // Tasks are detected from package.json, Makefile, Cargo.toml and pyproject.toml.
            QTRY_VERIFY(backend.tasks().size() >= 6);
            QSet<QString> ids;
            for (const QVariant &value : backend.tasks())
                ids.insert(value.toMap().value("id").toString());
            QVERIFY(ids.contains("npm:build"));
            QVERIFY(ids.contains("npm:test"));
            QVERIFY(ids.contains("make:all"));
            QVERIFY(ids.contains("make:clean"));
            QVERIFY(ids.contains("cargo:build"));
            QVERIFY(ids.contains("pytest"));

            // Format on save uses an available formatter and stores the setting.
            QVERIFY(!backend.formatOnSave());
            backend.setFormatOnSave(true);
            QVERIFY(backend.formatOnSave());
            QCOMPARE(backend.formatText("app.js", "const x=1\n"), QString("FORMATTED\n"));
            QCOMPARE(backend.formatText("notes.unknown", "texto"), QString("texto"));
            backend.openFile("app.js");
            QTRY_COMPARE(backend.currentFile(), QString("app.js"));
            QVERIFY(backend.saveFile("const x=1\n"));
            QFile formatted(repo + "/app.js");
            QVERIFY(formatted.open(QIODevice::ReadOnly));
            QCOMPARE(QString::fromUtf8(formatted.readAll()), QString("FORMATTED\n"));

            // The new-project wizard templates create a folder and open it as a repo.
            QVERIFY(backend.projectTemplates().contains("web"));
            QVERIFY(!backend.createProject(projects.path(), "bad name!", "empty"));
            QVERIFY(backend.message().contains("Invalid project name"));
            QVERIFY(backend.createProject(projects.path(), "mi-web", "web"));
            const QString created = projects.path() + "/mi-web";
            QCOMPARE(backend.repoPath(), created);
            QVERIFY(QFileInfo::exists(created + "/.git"));
            QVERIFY(QFileInfo::exists(created + "/index.html"));
            QVERIFY(QFileInfo::exists(created + "/style.css"));
            QVERIFY(QFileInfo::exists(created + "/app.js"));
            QVERIFY(backend.recentProjects().contains(created));
        }
        {
            // Shortcuts, format-on-save and recent projects survive a restart.
            Backend backend;
            QTRY_VERIFY(backend.repoValid());
            QCOMPARE(backend.shortcut("save"), QString("Ctrl+Alt+S"));
            QVERIFY(backend.formatOnSave());
            QVERIFY(backend.recentProjects().contains(projects.path() + "/mi-web"));
            backend.resetShortcuts();
            QCOMPARE(backend.shortcut("save"), QString("Ctrl+S"));
            backend.setFormatOnSave(false);
            QVERIFY(!backend.formatOnSave());
        }
    }

    void backendHandlesDiagnosticsGitExtrasHistoryAndUndo() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        QVERIFY(write(repo + "/historial.txt", "uno\n"));
        QVERIFY(write(repo + "/README.md", "# Demo\nCambio README\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Cambio README"}));
        QVERIFY(runGit(repo, {"checkout", "-b", "experimento"}));
        QVERIFY(write(repo + "/experimento.txt", "rama\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Experimento"}));
        QVERIFY(runGit(repo, {"checkout", "main"}));

        Backend backend(repo);
        QTRY_VERIFY(backend.repoValid());

        // Invalid JSON shows up as a diagnostic and disappears once fixed.
        QVERIFY(write(repo + "/broken.json", "{\n  \"a\": \n}\n"));
        backend.refresh();
        QTRY_VERIFY(backend.files().contains("broken.json"));
        backend.openFile("broken.json");
        QTRY_COMPARE(backend.currentFile(), QString("broken.json"));
        backend.runDiagnostics();
        QVERIFY(!backend.diagnostics().isEmpty());
        const QVariantMap diag = backend.diagnostics().first().toMap();
        QCOMPARE(diag.value("path").toString(), QString("broken.json"));
        QCOMPARE(diag.value("source").toString(), QString("json"));
        QVERIFY(diag.value("line").toInt() >= 1);
        QVERIFY(write(repo + "/broken.json", "{\n  \"a\": 1\n}\n"));
        backend.reloadCurrent();
        QTRY_COMPARE(backend.fileContent(), QString("{\n  \"a\": 1\n}\n"));
        backend.runDiagnostics();
        QVERIFY(backend.diagnostics().isEmpty());

        // Branch comparison lists commits and changed files.
        backend.compareBranches("main", "experimento");
        QTRY_VERIFY(!backend.branchCompare().value("loading").toBool());
        QCOMPARE(backend.branchCompare().value("base").toString(), QString("main"));
        QCOMPARE(backend.branchCompare().value("head").toString(), QString("experimento"));
        QVERIFY(backend.branchCompare().value("commits").toString().contains("Experimento"));
        QVERIFY(backend.branchCompare().value("stat").toString().contains("experimento.txt"));
        backend.compareBranches("bad branch", "main");
        QVERIFY(backend.message().contains("Choose two branches to compare"));

        // Staging and unstaging a hunk works without staging the whole file.
        QVERIFY(write(repo + "/README.md", "# Demo\nCambio hunk\n"));
        backend.stageHunk("README.md", 0);
        QTRY_VERIFY(backend.hasStaged());
        backend.unstageHunk("README.md", 0);
        QTRY_VERIFY(!backend.hasStaged());
        QVERIFY(backend.commitMessageSuggestions().size() >= 2);
        QVERIFY(backend.commitMessageSuggestions().first().startsWith("Update README.md"));

        // Replace across the repository and undo file delete/rename.
        QTRY_VERIFY(backend.changedPaths().contains("README.md"));
        QCOMPARE(backend.replaceInRepository("hola", "chau", true), 1);
        QFile code(repo + "/sub/code.txt");
        QVERIFY(code.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(code.readAll()), QString("chau\n"));
        QCOMPARE(backend.replaceInRepository("no-existe", "x", false), 0);
        QVERIFY(backend.deleteFile("sub/code.txt"));
        QVERIFY(!QFileInfo::exists(repo + "/sub/code.txt"));
        QVERIFY(backend.canUndoFile());
        QVERIFY(backend.fileUndoLabel().contains("sub/code.txt"));
        backend.undoFileOperation();
        QVERIFY(QFileInfo::exists(repo + "/sub/code.txt"));
        QFile restored(repo + "/sub/code.txt");
        QVERIFY(restored.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(restored.readAll()), QString("chau\n"));
        QVERIFY(backend.renameFile("README.md", "GUIA.md"));
        QVERIFY(QFileInfo::exists(repo + "/GUIA.md"));
        QVERIFY(backend.canUndoFile());
        backend.undoFileOperation();
        QVERIFY(QFileInfo::exists(repo + "/README.md"));
        QVERIFY(!QFileInfo::exists(repo + "/GUIA.md"));

        // Per-file history, stashes, remotes and tags.
        backend.showFileHistory("README.md");
        QTRY_VERIFY(backend.fileHistoryPath() == "README.md" && !backend.fileHistory().isEmpty());
        QCOMPARE(backend.fileHistory().first().toMap().value("subject").toString(),
                 QString("Cambio README"));

        backend.stashSave("trabajo wip");
        QTRY_VERIFY(!backend.stashes().isEmpty());
        QVERIFY(backend.stashes().first().contains("trabajo wip"));
        QTRY_VERIFY(backend.changedPaths().isEmpty());
        backend.stashPop(0);
        QTRY_VERIFY(backend.stashes().isEmpty());
        QTRY_VERIFY(backend.changedPaths().contains("README.md"));

        backend.addRemote("upstream", "https://example.invalid/demo.git");
        QTRY_VERIFY(backend.remotes().contains("upstream"));
        backend.removeRemote("upstream");
        QTRY_VERIFY(!backend.remotes().contains("upstream"));
        backend.createTag("v1.0.0");
        QTRY_VERIFY(backend.tags().contains("v1.0.0"));
        backend.deleteTag("v1.0.0");
        QTRY_VERIFY(!backend.tags().contains("v1.0.0"));
    }

    void backendLoadsConflictSidesAndReviewsAgentChanges() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        QVERIFY(runGit(repo, {"config", "merge.conflictStyle", "diff3"}));
        QVERIFY(runGit(repo, {"checkout", "-b", "otra"}));
        QVERIFY(write(repo + "/README.md", "# Rama\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Rama"}));
        QVERIFY(runGit(repo, {"checkout", "main"}));
        QVERIFY(write(repo + "/README.md", "# Principal\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Principal"}));
        QVERIFY(!runGit(repo, {"merge", "otra"}));

        Backend backend(repo);
        QTRY_VERIFY(backend.mergeInProgress());
        backend.loadConflictSides("README.md");
        QCOMPARE(backend.conflictSides().value("path").toString(), QString("README.md"));
        QVERIFY(backend.conflictSides().value("ours").toString().contains("# Principal"));
        QVERIFY(backend.conflictSides().value("base").toString().contains("# Demo"));
        QVERIFY(backend.conflictSides().value("theirs").toString().contains("# Rama"));

        backend.openFile("README.md");
        QTRY_COMPARE(backend.currentFile(), QString("README.md"));
        QTRY_VERIFY(backend.fileContent().contains("<<<<<<<"));
        backend.runDiagnostics();
        QVERIFY(!backend.diagnostics().isEmpty());
        QCOMPARE(backend.diagnostics().first().toMap().value("source").toString(),
                 QString("conflict"));
        backend.abortMerge();
        QTRY_VERIFY(!backend.mergeInProgress());
        QTRY_VERIFY(backend.conflictPaths().isEmpty());

        // A review can discard or keep whatever opencode changed since its snapshot.
        QVERIFY(write(repo + "/README.md", "# base local\n"));
        backend.refresh();
        QTRY_VERIFY(backend.changedPaths().contains("README.md"));
        backend.beginAgentReview();
        QVERIFY(backend.agentReviewActive());
        QVERIFY(write(repo + "/README.md", "# cambio agente\n"));
        QVERIFY(write(repo + "/nuevo.txt", "nuevo\n"));
        backend.refresh();
        QTRY_VERIFY(backend.changedPaths().contains("nuevo.txt"));
        backend.discardAgentChanges();
        QVERIFY(!backend.agentReviewActive());
        QFile reverted(repo + "/README.md");
        QVERIFY(reverted.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(reverted.readAll()), QString("# base local\n"));
        QVERIFY(!QFileInfo::exists(repo + "/nuevo.txt"));
        QTRY_VERIFY(backend.changedPaths().contains("README.md"));
        QTRY_VERIFY(!backend.changedPaths().contains("nuevo.txt"));

        backend.beginAgentReview();
        QVERIFY(write(repo + "/README.md", "# aceptado\n"));
        backend.refresh();
        QTRY_VERIFY(backend.changedPaths().contains("README.md"));
        backend.acceptAgentChanges();
        QVERIFY(!backend.agentReviewActive());
        QFile kept(repo + "/README.md");
        QVERIFY(kept.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(kept.readAll()), QString("# aceptado\n"));
    }

    void backendGithubExtrasActivitySearchPublishAndUpdates() {
        QTemporaryDir config, projects, sourceDir, bareDir;
        const QString repo = makeRepo(bareDir.path());
        const QString bare = bareDir.path() + "/remote.git";
        QVERIFY(runGit(bareDir.path(), {"init", "--bare", bare}));
        const QString source = makeRepo(sourceDir.path());
        QVERIFY(runGit(source, {"checkout", "-b", "feature"}));
        QVERIFY(write(source + "/feature.txt", "rama\n"));
        QVERIFY(runGit(source, {"add", "-A"}));
        QVERIFY(runGit(source, {"commit", "-m", "Rama feature"}));
        QVERIFY(runGit(source, {"checkout", "main"}));
        const QString sourceUrl = QUrl::fromLocalFile(source).toString();
        const QString bareUrl = QUrl::fromLocalFile(bare).toString();

        EnvGuard configGuard("XDG_CONFIG_HOME");
        EnvGuard repoGuard("TALLER_REPO");
        EnvGuard apiGuard("TALLER_GITHUB_API");
        configGuard.set(config.path().toUtf8());
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, config.path());
        repoGuard.set(repo.toUtf8());
        MockGithubServer mock;
        apiGuard.set(mock.baseUrl().toUtf8());
        mock.handler = [&](const QString &path, const QByteArray &auth) -> MockReply {
            if (path == "/user") {
                if (auth != "Bearer secret-token")
                    return {401, "{\"message\":\"Bad credentials\"}"};
                return {200, "{\"login\":\"octocat\"}"};
            }
            if (path.startsWith("/user/repos?") || path.startsWith("/users/octocat/repos")) {
                QJsonArray repos;
                repos.append(githubRepoJson("demo", "Proyecto demo", sourceUrl));
                return {200, QJsonDocument(repos).toJson(QJsonDocument::Compact)};
            }
            if (path == "/user/repos")
                return {201, QJsonDocument(QJsonObject{{"clone_url", bareUrl},
                                                       {"html_url", "https://github.com/octocat/published"}})
                                   .toJson(QJsonDocument::Compact)};
            if (path.startsWith("/search/issues?q=")) {
                QJsonArray items;
                items.append(QJsonObject{{"title", path.contains("type%3Apr") ? "PR de prueba" : "Issue de prueba"},
                                         {"number", 7},
                                         {"html_url", "https://github.com/octocat/demo/issues/7"},
                                         {"repository_url", "https://api.github.com/repos/octocat/demo"},
                                         {"state", "open"},
                                         {"updated_at", "2026-12-27T10:00:00Z"}});
                return {200, QJsonDocument(QJsonObject{{"items", items}}).toJson(QJsonDocument::Compact)};
            }
            if (path == "/notifications?all=false&per_page=30") {
                if (auth != "Bearer secret-token")
                    return {401, "{\"message\":\"Bad credentials\"}"};
                QJsonArray items;
                items.append(QJsonObject{{"type", "Issue"},
                                         {"reason", "mention"},
                                         {"updated_at", "2026-12-27T10:00:00Z"},
                                         {"subject", QJsonObject{{"title", "Notificacion"}}},
                                         {"repository", QJsonObject{{"full_name", "octocat/demo"},
                                                                    {"html_url", "https://github.com/octocat/demo"}}}});
                return {200, QJsonDocument(items).toJson(QJsonDocument::Compact)};
            }
            if (path == "/repos/octocat/demo/actions/runs?per_page=5") {
                QJsonArray runs;
                runs.append(QJsonObject{{"name", "CI"},
                                        {"display_title", "Build"},
                                        {"status", "completed"},
                                        {"conclusion", "success"},
                                        {"head_branch", "main"},
                                        {"html_url", "https://github.com/octocat/demo/actions/runs/1"},
                                        {"updated_at", "2026-12-27T10:00:00Z"}});
                return {200, QJsonDocument(QJsonObject{{"workflow_runs", runs}}).toJson(QJsonDocument::Compact)};
            }
            if (path == "/search/repositories?q=demo&per_page=30") {
                QJsonArray items;
                items.append(githubRepoJson("demo", "Proyecto demo", sourceUrl));
                return {200, QJsonDocument(QJsonObject{{"items", items}}).toJson(QJsonDocument::Compact)};
            }
            if (path == "/repos/Hyppycamboyano/Taller/releases/latest")
                return {200, QJsonDocument(QJsonObject{{"tag_name", "v99.0.0"},
                                                       {"html_url", "https://github.com/Hyppycamboyano/Taller/releases/tag/v99.0.0"}})
                                   .toJson(QJsonDocument::Compact)};
            return {404, "{\"message\":\"Not Found\"}"};
        };

        Backend backend;
        QTRY_VERIFY(backend.repoValid());
        QVERIFY(backend.saveGithubSettings("octocat", "secret-token", projects.path()));
        backend.fetchGithubRepos();
        QTRY_VERIFY(!backend.githubLoading());
        QCOMPARE(backend.githubRepos().size(), 1);

        // Favorites are toggled and reflected in the list.
        QVERIFY(!backend.favoriteRepos().contains("octocat/demo"));
        backend.toggleFavorite("octocat/demo");
        QVERIFY(backend.favoriteRepos().contains("octocat/demo"));
        QVERIFY(backend.githubRepos().first().toMap().value("favorite").toBool());
        backend.toggleFavorite("octocat/demo");
        QVERIFY(!backend.favoriteRepos().contains("octocat/demo"));

        // Activity loads issues, pull requests, notifications and Actions.
        backend.fetchGithubActivity();
        QTRY_VERIFY(!backend.githubActivity().value("loading").toBool());
        const QVariantMap activity = backend.githubActivity();
        QCOMPARE(activity.value("error").toString(), QString());
        QCOMPARE(activity.value("issues").toList().size(), 1);
        QCOMPARE(activity.value("issues").toList().first().toMap().value("title").toString(),
                 QString("Issue de prueba"));
        QCOMPARE(activity.value("pulls").toList().size(), 1);
        QCOMPARE(activity.value("pulls").toList().first().toMap().value("title").toString(),
                 QString("PR de prueba"));
        QCOMPARE(activity.value("notifications").toList().size(), 1);
        QCOMPARE(activity.value("notifications").toList().first().toMap().value("title").toString(),
                 QString("Notificacion"));
        QCOMPARE(activity.value("actions").toList().size(), 1);
        QCOMPARE(activity.value("actions").toList().first().toMap().value("name").toString(),
                 QString("CI"));

        // Cross-repository search.
        backend.searchGithub("demo");
        QTRY_VERIFY(!backend.githubActivity().value("searchLoading").toBool());
        const QVariantList results = backend.githubActivity().value("searchResults").toList();
        QCOMPARE(results.size(), 1);
        QCOMPARE(results.first().toMap().value("fullName").toString(), QString("octocat/demo"));

        // Clone with a branch and shallow history.
        QSignalSpy cloneSpy(&backend, &Backend::cloneFinished);
        backend.cloneRepositoryWithOptions("octocat/demo", "feature", true);
        QTRY_VERIFY(!backend.cloning());
        QTRY_COMPARE(cloneSpy.count(), 1);
        QCOMPARE(cloneSpy.first().at(2).toBool(), true);
        const QString cloned = projects.path() + "/demo";
        QVERIFY(QFileInfo::exists(cloned + "/feature.txt"));
        QVERIFY(QFileInfo::exists(cloned + "/.git/shallow"));
        QFile head(cloned + "/.git/HEAD");
        QVERIFY(head.open(QIODevice::ReadOnly));
        QVERIFY(QString::fromUtf8(head.readAll()).contains("feature"));
        QVERIFY(backend.githubRepos().first().toMap().value("cloned").toBool());
        QVERIFY(backend.localRepoDirty("octocat/demo") == false);
        QVERIFY(write(cloned + "/dirty.txt", "cambio\n"));
        QVERIFY(backend.localRepoDirty("octocat/demo"));

        // Publishing creates the remote, adds origin and pushes HEAD.
        QSignalSpy publishSpy(&backend, &Backend::operationFinished);
        backend.publishRepository("Proyecto publicado", true);
        QTRY_VERIFY(sawOperation(publishSpy, "publish", true));
        QVERIFY(!backend.publishing());
        QVERIFY(backend.publishStatus().contains("https://github.com/octocat/published"));
        QVERIFY(backend.remotes().contains("origin"));
        QVERIFY(!gitOutput(bare, {"for-each-ref", "--format=%(refname)"}).isEmpty());

        // Update check compares the latest GitHub release tag with the app version.
        backend.checkForUpdates(true);
        QTRY_VERIFY(!backend.updateInfo().value("checking").toBool());
        QVERIFY(backend.updateInfo().value("checked").toBool());
        QVERIFY(backend.updateInfo().value("available").toBool());
        QCOMPARE(backend.updateInfo().value("latest").toString(), QString("v99.0.0"));
        QVERIFY(backend.updateInfo().value("url").toString().contains("v99.0.0"));
    }

    void backendDetectsGithubTokenFromEnvironment() {
        QTemporaryDir config;
        EnvGuard configGuard("XDG_CONFIG_HOME");
        EnvGuard repoGuard("TALLER_REPO");
        EnvGuard githubGuard("GITHUB_TOKEN");
        EnvGuard ghGuard("GH_TOKEN");
        configGuard.set(config.path().toUtf8());
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, config.path());
        repoGuard.unset();
        githubGuard.set("env-token");
        ghGuard.unset();

        Backend backend;
        QVERIFY(!backend.githubTokenSaved());
        QVERIFY(backend.detectGithubAuth());
        QVERIFY(backend.githubTokenSaved());
        QCOMPARE(backend.message(), QString("GitHub token detected."));
        QVERIFY(backend.githubError().isEmpty());
    }

    void windowLoadsAndAnswersTheKeyboard() {
        // A temp repository, language and theme, so the test never depends on
        // the desktop's or the user's own files.
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(repo);

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        // The first file opens by itself, README.md when there is one.
        QTRY_COMPARE(backend.currentFile(), QString("README.md"));
        auto *editor = item(window->contentItem(), "editor");
        QVERIFY(editor);
        QTRY_COMPARE(editor->property("text").toString(), QString("# Demo\n"));

        // Typing marks the file dirty; Ctrl+S writes it and git sees the change.
        editor->setProperty("text", "# Demo\n\nEditado\n");
        QTRY_VERIFY(window->property("dirty").toBool());
        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        QTRY_VERIFY(backend.changedPaths().contains("README.md"));
        QVERIFY(!window->property("dirty").toBool());
        QFile saved(repo + "/README.md");
        QVERIFY(saved.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(saved.readAll()), QString("# Demo\n\nEditado\n"));

        // The changes panel follows git.
        auto *changes = item(window->contentItem(), "changesLabel");
        QVERIFY(changes);
        QTRY_COMPARE(changes->property("text").toString(), QString("1 changed file"));

        // F1 opens the shortcuts and Escape closes them.
        auto *help = window->findChild<QObject *>("help");
        QVERIFY(help);
        QTest::keyClick(window, Qt::Key_F1);
        QTRY_VERIFY(help->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        // Leaving a dirty file asks first; Escape cancels and keeps the edit.
        editor->setProperty("text", "# Demo\n\nEditado\nSin guardar\n");
        QTRY_VERIFY(window->property("dirty").toBool());
        auto *discard = window->findChild<QObject *>("discardDialog");
        QVERIFY(discard);
        QVERIFY(QMetaObject::invokeMethod(window, "selectFile", Q_ARG(QVariant, QString("sub/code.txt"))));
        QTRY_VERIFY(discard->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!discard->property("visible").toBool());
        QCOMPARE(backend.currentFile(), QString("README.md"));
        QVERIFY(window->property("dirty").toBool());

        // Discarding opens the other file and drops the edit.
        QVERIFY(QMetaObject::invokeMethod(window, "selectFile", Q_ARG(QVariant, QString("sub/code.txt"))));
        QTRY_VERIFY(discard->property("opened").toBool());
        QObject *discardButton = nullptr;
        for (QObject *child : discard->findChildren<QObject *>()) {
            if (child->property("text").toString() == "Discard" && child->property("flat").isValid()) {
                discardButton = child;
                break;
            }
        }
        QVERIFY(discardButton);
        QVERIFY(QMetaObject::invokeMethod(discardButton, "clicked"));
        QTRY_COMPARE(backend.currentFile(), QString("sub/code.txt"));
        QTRY_COMPARE(editor->property("text").toString(), QString("hola\n"));
        QTRY_VERIFY(!window->property("dirty").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void windowFindsFiltersAndManagesFiles() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(repo);

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        QTRY_COMPARE(backend.currentFile(), QString("README.md"));
        auto *editor = item(window->contentItem(), "editor");
        QVERIFY(editor);
        auto *lineNumbers = item(window->contentItem(), "lineNumbers");
        QVERIFY(lineNumbers);
        QTRY_COMPARE(editor->property("text").toString(), QString("# Demo\n"));
        QTRY_VERIFY(lineNumbers->property("text").toString().startsWith("1\n2"));

        // The tree starts with the folder collapsed; opening it shows its files.
        auto hasRow = [&](const QString &path) {
            const QVariantList rows = window->property("fileRows").toList();
            for (const QVariant &row : rows)
                if (row.toMap().value("path").toString() == path)
                    return true;
            return false;
        };
        QTRY_VERIFY(hasRow("README.md"));
        QVERIFY(hasRow("sub"));
        QVERIFY(!hasRow("sub/code.txt"));
        QVERIFY(QMetaObject::invokeMethod(window, "toggleFolder", Q_ARG(QVariant, QString("sub"))));
        QTRY_VERIFY(hasRow("sub/code.txt"));

        // The search field filters the file list.
        auto *search = item(window->contentItem(), "fileSearchField");
        QVERIFY(search);
        search->setProperty("text", "code");
        QTRY_VERIFY(hasRow("sub/code.txt"));
        QVERIFY(!hasRow("README.md"));
        search->setProperty("text", "");
        QTRY_VERIFY(hasRow("README.md"));

        // Ctrl+F opens the find bar, typing selects the match, Escape closes it.
        QTest::keyClick(window, Qt::Key_F, Qt::ControlModifier);
        QTRY_VERIFY(window->property("findVisible").toBool());
        auto *findField = item(window->contentItem(), "findField");
        QVERIFY(findField);
        findField->setProperty("text", "Demo");
        QTRY_COMPARE(editor->property("selectedText").toString(), QString("Demo"));
        auto *findCount = item(window->contentItem(), "findCount");
        QVERIFY(findCount);
        QTRY_COMPARE(findCount->property("text").toString(), QString("1 / 1"));
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!window->property("findVisible").toBool());

        // The new-file dialog creates the file and opens it.
        QVERIFY(QMetaObject::invokeMethod(window, "openNewFileDialog"));
        auto *fileDialog = window->findChild<QObject *>("fileDialog");
        QVERIFY(fileDialog);
        QTRY_VERIFY(fileDialog->property("opened").toBool());
        auto *pathField = fileDialog->findChild<QObject *>("fileDialogField");
        QVERIFY(pathField);
        pathField->setProperty("text", "nuevo.txt");
        QVERIFY(QMetaObject::invokeMethod(window, "confirmFileDialog"));
        QTRY_VERIFY(QFileInfo::exists(repo + "/nuevo.txt"));
        QTRY_VERIFY(!fileDialog->property("visible").toBool());
        QTRY_COMPARE(backend.currentFile(), QString("nuevo.txt"));

        // Rename it, then delete it, through their confirmation dialogs.
        QVERIFY(QMetaObject::invokeMethod(window, "openRenameDialog", Q_ARG(QVariant, QString("nuevo.txt"))));
        QTRY_VERIFY(fileDialog->property("opened").toBool());
        pathField->setProperty("text", "renombrado.txt");
        QVERIFY(QMetaObject::invokeMethod(window, "confirmFileDialog"));
        QTRY_VERIFY(QFileInfo::exists(repo + "/renombrado.txt"));
        QTRY_COMPARE(backend.currentFile(), QString("renombrado.txt"));
        QVERIFY(QMetaObject::invokeMethod(window, "askDelete", Q_ARG(QVariant, QString("renombrado.txt"))));
        auto *deleteDialog = window->findChild<QObject *>("deleteDialog");
        QVERIFY(deleteDialog);
        QTRY_VERIFY(deleteDialog->property("opened").toBool());
        QVERIFY(QMetaObject::invokeMethod(window, "confirmDelete"));
        QTRY_VERIFY(!QFileInfo::exists(repo + "/renombrado.txt"));
        QTRY_VERIFY(!deleteDialog->property("visible").toBool());

        // Font size shortcuts adjust the editor font.
        const int before = editor->property("font").value<QFont>().pixelSize();
        QTest::keyClick(window, Qt::Key_Equal, Qt::ControlModifier);
        QTRY_COMPARE(editor->property("font").value<QFont>().pixelSize(), before + 1);
        QTest::keyClick(window, Qt::Key_Minus, Qt::ControlModifier);
        QTRY_COMPARE(editor->property("font").value<QFont>().pixelSize(), before);

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void windowHandlesChangesHistoryScriptsAndSettings() {
        QTemporaryDir dir, otherDir;
        const QString repo = makeRepo(dir.path());
        QVERIFY(QDir(repo).mkpath("scripts"));
        QVERIFY(write(repo + "/scripts/build.py", "print('compilado')\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Scripts"}));
        const QString other = makeRepo(otherDir.path());
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(repo);

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        QTRY_COMPARE(backend.currentFile(), QString("README.md"));
        auto *editor = item(window->contentItem(), "editor");
        QVERIFY(editor);
        QTRY_COMPARE(editor->property("text").toString(), QString("# Demo\n"));

        // The editor got its syntax highlighter for the open file's language.
        bool highlighterFound = false;
        for (QObject *object : window->findChildren<QObject *>()) {
            if (QString::fromLatin1(object->metaObject()->className()).contains("Highlighter")
                && object->property("language").toString() == "markdown")
                highlighterFound = true;
        }
        QVERIFY(highlighterFound);

        // Renaming the open file keeps unsaved edits in the editor.
        editor->setProperty("text", "# Demo\nSin guardar\n");
        QTRY_VERIFY(window->property("dirty").toBool());
        QVERIFY(QMetaObject::invokeMethod(window, "openRenameDialog", Q_ARG(QVariant, QString("README.md"))));
        auto *fileDialog = window->findChild<QObject *>("fileDialog");
        QVERIFY(fileDialog);
        QTRY_VERIFY(fileDialog->property("opened").toBool());
        auto *fileField = fileDialog->findChild<QObject *>("fileDialogField");
        QVERIFY(fileField);
        fileField->setProperty("text", "GUIA.md");
        QVERIFY(QMetaObject::invokeMethod(window, "confirmFileDialog"));
        QTRY_COMPARE(backend.currentFile(), QString("GUIA.md"));
        QTRY_VERIFY(!fileDialog->property("visible").toBool());
        QTRY_VERIFY(QFileInfo::exists(repo + "/GUIA.md"));
        QVERIFY(!QFileInfo::exists(repo + "/README.md"));
        QCOMPARE(editor->property("text").toString(), QString("# Demo\nSin guardar\n"));
        QVERIFY(window->property("dirty").toBool());
        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        QTRY_VERIFY(backend.changedPaths().contains("GUIA.md"));
        QTRY_VERIFY(!window->property("dirty").toBool());

        // Rename it back, show its diff in the Changes tab and discard it.
        QVERIFY(QMetaObject::invokeMethod(window, "openRenameDialog", Q_ARG(QVariant, QString("GUIA.md"))));
        QTRY_VERIFY(fileDialog->property("opened").toBool());
        fileField->setProperty("text", "README.md");
        QVERIFY(QMetaObject::invokeMethod(window, "confirmFileDialog"));
        QTRY_COMPARE(backend.currentFile(), QString("README.md"));
        QTRY_VERIFY(!fileDialog->property("visible").toBool());
        QTRY_VERIFY(QFileInfo::exists(repo + "/README.md"));
        QTRY_VERIFY(backend.changedPaths().contains("README.md"));
        QTRY_VERIFY(!backend.changedPaths().contains("GUIA.md"));
        auto *changesLabel = item(window->contentItem(), "changesLabel");
        QVERIFY(changesLabel);
        QTRY_COMPARE(changesLabel->property("text").toString(), QString("1 changed file"));
        backend.showDiff("README.md");
        auto *diffArea = item(window->contentItem(), "diffArea");
        QVERIFY(diffArea);
        QTRY_VERIFY(diffArea->property("text").toString().contains("Sin guardar"));
        QQuickItem *discardRowButton = nullptr;
        QTRY_VERIFY((discardRowButton = item(window->contentItem(), "discardFileButton")) != nullptr);
        QVERIFY(QMetaObject::invokeMethod(discardRowButton, "clicked"));
        auto *confirmDiscard = window->findChild<QObject *>("confirmDiscardDialog");
        QVERIFY(confirmDiscard);
        QTRY_VERIFY(confirmDiscard->property("opened").toBool());
        QCOMPARE(window->property("discardTarget").toString(), QString("README.md"));
        auto *confirmDiscardButton = confirmDiscard->findChild<QObject *>("confirmDiscardButton");
        QVERIFY(confirmDiscardButton);
        QVERIFY(QMetaObject::invokeMethod(confirmDiscardButton, "clicked"));
        QTRY_VERIFY(backend.changedPaths().isEmpty());
        QTRY_COMPARE(editor->property("text").toString(), QString("# Demo\n"));
        QTRY_VERIFY(!window->property("dirty").toBool());
        QTRY_VERIFY(!confirmDiscard->property("visible").toBool());

        // Commit from the Changes tab, then see the commit in History.
        editor->setProperty("text", "# Demo\n\nCambio confirmado\n");
        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        QTRY_VERIFY(backend.changedPaths().contains("README.md"));
        auto *commitField = item(window->contentItem(), "commitField");
        auto *commitButton = item(window->contentItem(), "commitButton");
        QVERIFY(commitField && commitButton);
        commitField->setProperty("text", "Cambio confirmado");
        QTRY_VERIFY(commitButton->property("enabled").toBool());
        QVERIFY(QMetaObject::invokeMethod(commitButton, "clicked"));
        QTRY_VERIFY(backend.changes().isEmpty());
        QTRY_COMPARE(backend.commits().value(0).toMap().value("subject").toString(), QString("Cambio confirmado"));
        QTRY_COMPARE(commitField->property("text").toString(), QString());

        window->setProperty("dockTab", 1);
        auto *historyList = item(window->contentItem(), "historyList");
        auto *fetchButton = item(window->contentItem(), "fetchButton");
        QVERIFY(historyList && fetchButton);
        QTRY_VERIFY(historyList->property("count").toInt() >= 2);

        // Creating a branch from the Branches dialog keeps the open file.
        auto *branchButton = item(window->contentItem(), "branchButton");
        QVERIFY(branchButton);
        QVERIFY(QMetaObject::invokeMethod(branchButton, "clicked"));
        auto *branchDialog = window->findChild<QObject *>("branchDialog");
        QVERIFY(branchDialog);
        QTRY_VERIFY(branchDialog->property("opened").toBool());
        auto *newBranchField = branchDialog->findChild<QObject *>("newBranchField");
        auto *createBranchButton = branchDialog->findChild<QObject *>("createBranchButton");
        QVERIFY(newBranchField && createBranchButton);
        newBranchField->setProperty("text", "experimento");
        QTRY_VERIFY(createBranchButton->property("enabled").toBool());
        QVERIFY(QMetaObject::invokeMethod(createBranchButton, "clicked"));
        QTRY_COMPARE(backend.branch(), QString("experimento"));
        QTRY_VERIFY(!branchDialog->property("visible").toBool());
        QCOMPARE(backend.currentFile(), QString("README.md"));

        // Running a script with unsaved edits asks first; Save and continue
        // saves the file and runs the script, showing its output.
        window->setProperty("dockTab", 2);
        QQuickItem *scriptButton = nullptr;
        QTRY_VERIFY((scriptButton = item(window->contentItem(), "scriptButton")) != nullptr);
        QCOMPARE(scriptButton->property("text").toString(), QString("build.py"));
        editor->setProperty("text", "# Demo\n\nCambio confirmado\nSin guardar\n");
        QTRY_VERIFY(window->property("dirty").toBool());
        QVERIFY(QMetaObject::invokeMethod(scriptButton, "clicked"));
        auto *discard = window->findChild<QObject *>("discardDialog");
        QVERIFY(discard);
        QTRY_VERIFY(discard->property("opened").toBool());
        QCOMPARE(window->property("pendingAction").toString(), QString("script"));
        auto *saveContinue = discard->findChild<QObject *>("discardSaveButton");
        QVERIFY(saveContinue);
        QVERIFY(QMetaObject::invokeMethod(saveContinue, "clicked"));
        QTRY_VERIFY(backend.output().contains("compilado"));
        QTRY_VERIFY(!backend.scriptRunning());
        QTRY_VERIFY(!window->property("dirty").toBool());
        QTRY_VERIFY(!discard->property("visible").toBool());
        auto *outputArea = item(window->contentItem(), "outputArea");
        QVERIFY(outputArea);
        QTRY_VERIFY(outputArea->property("text").toString().contains("compilado"));

        // Settings adjusts the editor font and guards a repository switch
        // while there are unsaved edits.
        auto *settingsButton = item(window->contentItem(), "settingsButton");
        QVERIFY(settingsButton);
        QTest::keyClick(window, Qt::Key_Comma, Qt::ControlModifier);
        auto *settingsDialog = window->findChild<QObject *>("settingsDialog");
        QVERIFY(settingsDialog);
        QTRY_VERIFY(settingsDialog->property("opened").toBool());
        auto *fontBigger = settingsDialog->findChild<QObject *>("fontBiggerButton");
        auto *fontSmaller = settingsDialog->findChild<QObject *>("fontSmallerButton");
        auto *repoField = settingsDialog->findChild<QObject *>("settingsRepoField");
        auto *applyButton = settingsDialog->findChild<QObject *>("settingsApplyButton");
        QVERIFY(fontBigger && fontSmaller && repoField && applyButton);
        QCOMPARE(repoField->property("text").toString(), repo);
        const int fontSize = editor->property("font").value<QFont>().pixelSize();
        QVERIFY(QMetaObject::invokeMethod(fontBigger, "clicked"));
        QTRY_COMPARE(editor->property("font").value<QFont>().pixelSize(), fontSize + 1);
        QCOMPARE(backend.editorFontDelta(), 1);
        QVERIFY(QMetaObject::invokeMethod(fontSmaller, "clicked"));
        QTRY_COMPARE(editor->property("font").value<QFont>().pixelSize(), fontSize);
        QCOMPARE(backend.editorFontDelta(), 0);

        repoField->setProperty("text", dir.path() + "/no-existe");
        QVERIFY(QMetaObject::invokeMethod(applyButton, "clicked"));
        QTRY_VERIFY(window->property("settingsError").toString().contains("Not a git repository"));
        QVERIFY(settingsDialog->property("opened").toBool());
        QVERIFY(QMetaObject::invokeMethod(settingsDialog, "close"));
        QTRY_VERIFY(!settingsDialog->property("visible").toBool());

        editor->setProperty("text", editor->property("text").toString() + "Sin guardar al cambiar\n");
        QTRY_VERIFY(window->property("dirty").toBool());
        QVERIFY(QMetaObject::invokeMethod(settingsButton, "clicked"));
        QTRY_VERIFY(settingsDialog->property("opened").toBool());
        QTRY_COMPARE(repoField->property("text").toString(), repo);
        repoField->setProperty("text", other);
        QVERIFY(QMetaObject::invokeMethod(applyButton, "clicked"));
        QTRY_VERIFY(discard->property("opened").toBool());
        QCOMPARE(window->property("pendingAction").toString(), QString("repo"));
        auto *discardContinue = discard->findChild<QObject *>("discardConfirmButton");
        QVERIFY(discardContinue);
        QVERIFY(QMetaObject::invokeMethod(discardContinue, "clicked"));
        QTRY_COMPARE(backend.repoPath(), other);
        QTRY_VERIFY(backend.files().contains("README.md"));
        QTRY_COMPARE(backend.currentFile(), QString("README.md"));
        QTRY_COMPARE(editor->property("text").toString(), QString("# Demo\n"));
        QTRY_VERIFY(!window->property("dirty").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void windowFindsAllMatchesAndUndoesEdits() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(repo);

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        QTRY_COMPARE(backend.currentFile(), QString("README.md"));
        auto *editor = item(window->contentItem(), "editor");
        QVERIFY(editor);
        QTRY_COMPARE(editor->property("text").toString(), QString("# Demo\n"));

        // Inserting text records undo history; the toolbar buttons undo and redo.
        const int end = editor->property("text").toString().length();
        QVERIFY(QMetaObject::invokeMethod(editor, "insert", Q_ARG(int, end),
                                          Q_ARG(QString, "Demo Demo\n")));
        QTRY_COMPARE(editor->property("text").toString(), QString("# Demo\nDemo Demo\n"));
        QTRY_VERIFY(editor->property("canUndo").toBool());
        auto *undoButton = item(window->contentItem(), "undoButton");
        auto *redoButton = item(window->contentItem(), "redoButton");
        QVERIFY(undoButton && redoButton);
        QTRY_VERIFY(undoButton->property("enabled").toBool());
        QVERIFY(QMetaObject::invokeMethod(undoButton, "clicked"));
        QTRY_COMPARE(editor->property("text").toString(), QString("# Demo\n"));
        QTRY_VERIFY(redoButton->property("enabled").toBool());
        QVERIFY(QMetaObject::invokeMethod(redoButton, "clicked"));
        QTRY_COMPARE(editor->property("text").toString(), QString("# Demo\nDemo Demo\n"));
        auto *lineNumbers = item(window->contentItem(), "lineNumbers");
        QVERIFY(lineNumbers);
        QTRY_VERIFY(lineNumbers->property("text").toString().startsWith("1\n2\n"));

        // Find counts every match, steps through them and honours Match case.
        QTest::keyClick(window, Qt::Key_F, Qt::ControlModifier);
        QTRY_VERIFY(window->property("findVisible").toBool());
        auto *findField = item(window->contentItem(), "findField");
        auto *findCount = item(window->contentItem(), "findCount");
        auto *findNextButton = item(window->contentItem(), "findNextButton");
        auto *findPrevButton = item(window->contentItem(), "findPreviousButton");
        auto *matchCase = item(window->contentItem(), "matchCaseBox");
        QVERIFY(findField && findCount && findNextButton && findPrevButton && matchCase);
        findField->setProperty("text", "Demo");
        QTRY_COMPARE(findCount->property("text").toString(), QString("1 / 3"));
        QCOMPARE(editor->property("selectedText").toString(), QString("Demo"));
        QVERIFY(QMetaObject::invokeMethod(findNextButton, "clicked"));
        QTRY_COMPARE(findCount->property("text").toString(), QString("2 / 3"));
        QCOMPARE(editor->property("selectedText").toString(), QString("Demo"));
        QVERIFY(QMetaObject::invokeMethod(findPrevButton, "clicked"));
        QTRY_COMPARE(findCount->property("text").toString(), QString("1 / 3"));
        matchCase->setProperty("checked", true);
        findField->setProperty("text", "demo");
        QTRY_COMPARE(findCount->property("text").toString(), QString("No matches"));
        QVERIFY(!findNextButton->property("enabled").toBool());
        findField->setProperty("text", "Demo");
        QTRY_COMPARE(findCount->property("text").toString(), QString("3 / 3"));
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!window->property("findVisible").toBool());

        // Tree and flat views rearrange the same file list.
        auto hasRow = [&](const QString &path) {
            const QVariantList rows = window->property("fileRows").toList();
            for (const QVariant &row : rows)
                if (row.toMap().value("path").toString() == path)
                    return true;
            return false;
        };
        QTRY_VERIFY(hasRow("sub") && !hasRow("sub/code.txt"));
        auto *viewButton = item(window->contentItem(), "viewButton");
        QVERIFY(viewButton);
        QVERIFY(QMetaObject::invokeMethod(viewButton, "clicked"));
        QTRY_VERIFY(!window->property("treeMode").toBool());
        QVERIFY(!hasRow("sub"));
        QVERIFY(hasRow("sub/code.txt"));
        QVERIFY(QMetaObject::invokeMethod(viewButton, "clicked"));
        QTRY_VERIFY(window->property("treeMode").toBool());
        QVERIFY(hasRow("sub") && !hasRow("sub/code.txt"));

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void windowPreviewsImagesAndPdfs() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        QVERIFY(makeSampleImage(repo + "/foto.png"));
        QVERIFY(makeSamplePdf(repo + "/documento.pdf"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Imagen y PDF"}));
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(repo);

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        QTRY_COMPARE(backend.currentFile(), QString("README.md"));
        auto *editor = item(window->contentItem(), "editor");
        auto *previewPane = item(window->contentItem(), "previewPane");
        auto *previewImage = item(window->contentItem(), "previewImage");
        auto *previewInfo = item(window->contentItem(), "previewInfo");
        auto *saveButton = item(window->contentItem(), "saveButton");
        auto *zoomIn = item(window->contentItem(), "previewZoomInButton");
        auto *zoomOut = item(window->contentItem(), "previewZoomOutButton");
        auto *fitButton = item(window->contentItem(), "previewFitButton");
        QVERIFY(editor && previewPane && previewImage && previewInfo && saveButton);
        QVERIFY(zoomIn && zoomOut && fitButton);
        QVERIFY(!previewPane->property("visible").toBool());

        // Opening an image shows the preview surface, not the text editor.
        QVERIFY(QMetaObject::invokeMethod(window, "selectFile", Q_ARG(QVariant, QString("foto.png"))));
        QTRY_VERIFY(window->property("isImagePreview").toBool());
        QTRY_VERIFY(previewPane->property("visible").toBool());
        QVERIFY(!editor->isVisible());
        QTRY_COMPARE(previewImage->property("status").toInt(), 1);
        QCOMPARE(previewImage->property("sourceSize").toSizeF().width(), 320.0);
        QCOMPARE(previewImage->property("sourceSize").toSizeF().height(), 180.0);
        QTRY_VERIFY(previewInfo->property("visible").toBool());
        QCOMPARE(previewInfo->property("text").toString(), QString("320 × 180 px"));
        QVERIFY(!saveButton->property("enabled").toBool());
        QVERIFY(zoomIn->property("enabled").toBool());
        const double scaleBefore = window->property("previewScale").toDouble();
        QVERIFY(QMetaObject::invokeMethod(zoomIn, "clicked"));
        QTRY_VERIFY(!window->property("previewFit").toBool());
        QVERIFY(qAbs(window->property("previewZoom").toDouble() - (scaleBefore + 0.25)) < 0.01);
        QVERIFY(fitButton->property("enabled").toBool());
        QVERIFY(QMetaObject::invokeMethod(zoomOut, "clicked"));
        QTRY_VERIFY(qAbs(window->property("previewZoom").toDouble() - scaleBefore) < 0.01);
        QVERIFY(QMetaObject::invokeMethod(fitButton, "clicked"));
        QTRY_VERIFY(window->property("previewFit").toBool());

        // A PDF shows page controls and renders each page through poppler.
        QVERIFY(QMetaObject::invokeMethod(window, "selectFile", Q_ARG(QVariant, QString("documento.pdf"))));
        QTRY_VERIFY(window->property("isPdfPreview").toBool());
        QTRY_COMPARE(backend.pdfPageCount(), 2);
        QTRY_VERIFY(!backend.pdfLoading());
        QTRY_COMPARE(previewImage->property("status").toInt(), 1);
        auto *pageLabel = item(window->contentItem(), "pdfPageLabel");
        auto *previousButton = item(window->contentItem(), "pdfPreviousButton");
        auto *nextButton = item(window->contentItem(), "pdfNextButton");
        QVERIFY(pageLabel && previousButton && nextButton);
        QTRY_COMPARE(pageLabel->property("text").toString(), QString("Page 1 of 2"));
        QVERIFY(!previousButton->property("enabled").toBool());
        QVERIFY(nextButton->property("enabled").toBool());
        QVERIFY(QMetaObject::invokeMethod(nextButton, "clicked"));
        QTRY_COMPARE(backend.pdfPage(), 1);
        QTRY_VERIFY(!backend.pdfLoading());
        QTRY_COMPARE(pageLabel->property("text").toString(), QString("Page 2 of 2"));
        QTRY_VERIFY(!nextButton->property("enabled").toBool());
        QTRY_VERIFY(previousButton->property("enabled").toBool());
        QTRY_COMPARE(previewImage->property("status").toInt(), 1);
        QTest::keyClick(window, Qt::Key_PageUp);
        QTRY_COMPARE(backend.pdfPage(), 0);
        QTRY_VERIFY(!backend.pdfLoading());
        QTRY_COMPARE(pageLabel->property("text").toString(), QString("Page 1 of 2"));

        // Going back to a text file restores the editor.
        QVERIFY(QMetaObject::invokeMethod(window, "selectFile", Q_ARG(QVariant, QString("README.md"))));
        QTRY_VERIFY(window->property("isEditable").toBool());
        QVERIFY(!previewPane->property("visible").toBool());
        QVERIFY(editor->isVisible());
        QTRY_COMPARE(editor->property("text").toString(), QString("# Demo\n"));
        QCOMPARE(backend.pdfPageCount(), 0);

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void windowSplitsViewsQuickOpensSearchesAndPreviewsMarkup() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        QVERIFY(write(repo + "/guia.md", "# Guia\n\nTexto **fuerte**\n"));
        QVERIFY(write(repo + "/sub/aguja.txt", "linea uno\naguja aqui\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Guia y aguja"}));
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(repo);

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        QTRY_COMPARE(backend.currentFile(), QString("README.md"));
        auto *editor = item(window->contentItem(), "editor");
        auto *altPane = item(window->contentItem(), "altPane");
        auto *altEditor = item(window->contentItem(), "altEditor");
        auto *markupPane = item(window->contentItem(), "markupPane");
        auto *markupArea = item(window->contentItem(), "markupArea");
        auto *markupButton = item(window->contentItem(), "markupPreviewButton");
        auto *splitButton = item(window->contentItem(), "splitViewButton");
        QVERIFY(editor && altPane && altEditor && markupPane && markupArea && markupButton && splitButton);
        QVERIFY(!altPane->isVisible());
        QVERIFY(!markupPane->isVisible());

        // Markdown renders inside Taller, and the button switches back to source.
        QTRY_VERIFY(markupButton->isVisible());
        QVERIFY(QMetaObject::invokeMethod(markupButton, "clicked"));
        QTRY_VERIFY(window->property("showMarkupPreview").toBool());
        QTRY_VERIFY(markupPane->isVisible());
        QVERIFY(markupArea->property("text").toString().contains("Demo"));
        QVERIFY(QMetaObject::invokeMethod(markupButton, "clicked"));
        QTRY_VERIFY(!window->property("showMarkupPreview").toBool());
        QTRY_VERIFY(editor->isVisible());

        // Ctrl+P opens the quick open palette; choosing a file opens it.
        QVERIFY(QMetaObject::invokeMethod(window, "openQuickOpen"));
        auto *quickOpen = window->findChild<QObject *>("quickOpenPalette");
        QVERIFY(quickOpen);
        QTRY_VERIFY(quickOpen->property("opened").toBool());
        auto *quickField = quickOpen->findChild<QObject *>("quickOpenField");
        auto *quickList = quickOpen->findChild<QObject *>("quickOpenList");
        QVERIFY(quickField && quickList);
        quickField->setProperty("text", "code.txt");
        QTRY_COMPARE(quickList->property("count").toInt(), 1);
        QVERIFY(QMetaObject::invokeMethod(window, "openQuickOpenSelection"));
        QTRY_COMPARE(backend.currentFile(), QString("sub/code.txt"));
        QTRY_COMPARE(editor->property("text").toString(), QString("hola\n"));

        // Ctrl+Shift+F searches every file and opens the hit at its line.
        QVERIFY(QMetaObject::invokeMethod(window, "openRepoSearch"));
        auto *searchDialog = window->findChild<QObject *>("repoSearchDialog");
        QVERIFY(searchDialog);
        QTRY_VERIFY(searchDialog->property("opened").toBool());
        auto *searchField = searchDialog->findChild<QObject *>("repoSearchField");
        auto *searchList = searchDialog->findChild<QObject *>("repoSearchList");
        QVERIFY(searchField && searchList);
        searchField->setProperty("text", "aguja");
        QTRY_COMPARE(backend.searchResults().size(), 1);
        QTRY_COMPARE(searchList->property("count").toInt(), 1);
        QVERIFY(QMetaObject::invokeMethod(window, "openSearchResult",
                                         Q_ARG(QVariant, QString("sub/aguja.txt")),
                                         Q_ARG(QVariant, 2),
                                         Q_ARG(QVariant, QString("aguja"))));
        QTRY_COMPARE(backend.currentFile(), QString("sub/aguja.txt"));
        QTRY_COMPARE(editor->property("selectedText").toString(), QString("aguja"));

        // Split view opens a second file beside the first; single view is the default.
        QVERIFY(!window->property("splitView").toBool());
        QTRY_VERIFY(!searchDialog->property("visible").toBool());
        QTest::qWait(100);
        QTest::keyClick(window, Qt::Key_Backslash, Qt::ControlModifier);
        QTRY_VERIFY(window->property("splitView").toBool());
        QTest::keyClick(window, Qt::Key_Backslash, Qt::ControlModifier);
        QTRY_VERIFY(!window->property("splitView").toBool());
        // A draft kept for another file is offered when the second pane opens it.
        backend.saveDraft("guia.md", "# Demo\nBorrador del panel derecho\n");
        QVERIFY(QMetaObject::invokeMethod(splitButton, "clicked"));
        QTRY_VERIFY(window->property("splitView").toBool());
        QTRY_VERIFY(altPane->isVisible());
        auto *altBackend = window->property("altBackend").value<QObject *>();
        QVERIFY(altBackend);
        QTRY_VERIFY(!altBackend->property("currentFile").toString().isEmpty());
        QVERIFY(QMetaObject::invokeMethod(window, "selectAltFile",
                                         Q_ARG(QVariant, QString("guia.md"))));
        auto *draftDialog = window->findChild<QObject *>("draftDialog");
        QVERIFY(draftDialog);
        QTRY_VERIFY(draftDialog->property("opened").toBool());
        auto *altRestoreButton = draftDialog->findChild<QObject *>("restoreDraftButton");
        QVERIFY(altRestoreButton);
        QVERIFY(QMetaObject::invokeMethod(altRestoreButton, "clicked"));
        QTRY_COMPARE(altEditor->property("text").toString(),
                     QString("# Demo\nBorrador del panel derecho\n"));
        QTRY_VERIFY(window->property("altDirty").toBool());
        QTRY_VERIFY(!draftDialog->property("opened").toBool());
        altEditor->setProperty("text", "edicion en el panel derecho\n");
        QTRY_VERIFY(window->property("altDirty").toBool());
        QVERIFY(QMetaObject::invokeMethod(window, "toggleSplitView"));
        QTRY_VERIFY(!window->property("splitView").toBool());
        QTRY_VERIFY(!altPane->isVisible());
        QCOMPARE(backend.currentFile(), QString("sub/aguja.txt"));
        // Turning split view on again keeps the edits in the second pane.
        QVERIFY(QMetaObject::invokeMethod(window, "toggleSplitView"));
        QTRY_VERIFY(window->property("splitView").toBool());
        QTRY_VERIFY(window->property("altDirty").toBool());
        QCOMPARE(altEditor->property("text").toString(), QString("edicion en el panel derecho\n"));
        altEditor->setProperty("text", altBackend->property("fileContent").toString());
        QTRY_VERIFY(!window->property("altDirty").toBool());
        QVERIFY(QMetaObject::invokeMethod(window, "toggleSplitView"));
        QTRY_VERIFY(!window->property("splitView").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void windowRecoversDraftsWatchesDiskAndControlsPdfs() {
        QTemporaryDir dir, drafts;
        const QString repo = makeRepo(dir.path());
        QVERIFY(makeSamplePdf(repo + "/documento.pdf"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "PDF"}));
        EnvGuard draftGuard("TALLER_DRAFT_DIR");
        draftGuard.set(drafts.path().toUtf8());
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(repo);
        QTRY_VERIFY(backend.files().contains("README.md"));
        backend.saveDraft("README.md", "# Demo\nBorrador recuperado\n");

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        QTRY_COMPARE(backend.currentFile(), QString("README.md"));
        auto *editor = item(window->contentItem(), "editor");
        QVERIFY(editor);
        auto *draftDialog = window->findChild<QObject *>("draftDialog");
        QVERIFY(draftDialog);
        QTRY_VERIFY(draftDialog->property("opened").toBool());
        auto *restoreButton = draftDialog->findChild<QObject *>("restoreDraftButton");
        QVERIFY(restoreButton);
        QVERIFY(QMetaObject::invokeMethod(restoreButton, "clicked"));
        QTRY_COMPARE(editor->property("text").toString(), QString("# Demo\nBorrador recuperado\n"));
        QTRY_VERIFY(window->property("dirty").toBool());
        QTRY_VERIFY(!draftDialog->property("opened").toBool());
        QTRY_VERIFY(QMetaObject::invokeMethod(window, "saveCurrent"));
        QTRY_VERIFY(!window->property("dirty").toBool());
        QVERIFY(!backend.hasDraft("README.md"));
        QFile saved(repo + "/README.md");
        QVERIFY(saved.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(saved.readAll()), QString("# Demo\nBorrador recuperado\n"));

        // A dirty editor keeps its local text when the file changes on disk.
        editor->setProperty("text", "# Demo\nLocal sin guardar\n");
        QTRY_VERIFY(window->property("dirty").toBool());
        QVERIFY(write(repo + "/README.md", "# Demo\nExterno\n"));
        QTRY_VERIFY(backend.diskChanged());
        auto *banner = item(window->contentItem(), "diskBanner");
        auto *reloadButton = item(window->contentItem(), "diskReloadButton");
        auto *keepButton = item(window->contentItem(), "diskKeepButton");
        QVERIFY(banner && reloadButton && keepButton);
        QTRY_VERIFY(banner->isVisible());
        QTRY_VERIFY(keepButton->isVisible());
        QVERIFY(QMetaObject::invokeMethod(keepButton, "clicked"));
        QTRY_VERIFY(!backend.diskChanged());
        QCOMPARE(editor->property("text").toString(), QString("# Demo\nLocal sin guardar\n"));
        QVERIFY(window->property("dirty").toBool());

        QVERIFY(write(repo + "/README.md", "# Demo\nExterno dos\n"));
        QTRY_VERIFY(backend.diskChanged());
        QTRY_VERIFY(banner->isVisible());
        QVERIFY(QMetaObject::invokeMethod(reloadButton, "clicked"));
        QTRY_VERIFY(!backend.diskChanged());
        QTRY_COMPARE(editor->property("text").toString(), QString("# Demo\nExterno dos\n"));
        QTRY_VERIFY(!window->property("dirty").toBool());

        // PDF search, copy and rotate live in the preview toolbar.
        QVERIFY(QMetaObject::invokeMethod(window, "selectFile", Q_ARG(QVariant, QString("documento.pdf"))));
        QTRY_COMPARE(backend.pdfPageCount(), 2);
        QTRY_VERIFY(!backend.pdfLoading());
        auto *previewImage = item(window->contentItem(), "previewImage");
        auto *rotateButton = item(window->contentItem(), "pdfRotateButton");
        auto *copyButton = item(window->contentItem(), "pdfCopyButton");
        auto *pdfSearch = item(window->contentItem(), "pdfSearchField");
        auto *matchLabel = item(window->contentItem(), "pdfMatchLabel");
        auto *prevMatch = item(window->contentItem(), "pdfPrevMatchButton");
        auto *nextMatch = item(window->contentItem(), "pdfNextMatchButton");
        QVERIFY(previewImage && rotateButton && copyButton && pdfSearch && matchLabel
                && prevMatch && nextMatch);
        QVERIFY(QMetaObject::invokeMethod(rotateButton, "clicked"));
        QTRY_COMPARE(backend.pdfRotation(), 90);
        QTRY_COMPARE(previewImage->property("rotation").toInt(), 90);

        pdfSearch->setProperty("text", "Segunda");
        QTRY_VERIFY(!backend.pdfSearching());
        QTRY_COMPARE(backend.pdfMatches().size(), 1);
        QTRY_COMPARE(backend.pdfPage(), 1);
        QTRY_VERIFY(!backend.pdfLoading());
        QTRY_COMPARE(matchLabel->property("text").toString(), QString("1 / 1"));
        QVERIFY(QMetaObject::invokeMethod(copyButton, "clicked"));
        QTRY_VERIFY(backend.message().contains("Copied the text of page 2."));
        if (QClipboard *clipboard = QGuiApplication::clipboard())
            QVERIFY(clipboard->text().contains("Segunda"));

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void windowStagesDiffsReviewsHistoryAndResolvesConflicts() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        QVERIFY(write(repo + "/historial.txt", "uno\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Segundo commit"}));
        QVERIFY(write(repo + "/README.md", "# Demo\nCambio local\n"));
        QVERIFY(write(repo + "/sub/code.txt", "hola\nCambio local\n"));
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(repo);

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        QTRY_COMPARE(backend.currentFile(), QString("README.md"));
        auto *changesLabel = item(window->contentItem(), "changesLabel");
        QVERIFY(changesLabel);
        QTRY_COMPARE(changesLabel->property("text").toString(), QString("2 changed files"));

        // Per-file stage, unstage, stage all and discard controls exist.
        auto *stageButton = item(window->contentItem(), "stageFileButton");
        auto *discardButton = item(window->contentItem(), "discardFileButton");
        auto *stageAllButton = item(window->contentItem(), "stageAllButton");
        auto *unstageAllButton = item(window->contentItem(), "unstageAllButton");
        QTRY_VERIFY(stageButton && discardButton && stageAllButton && unstageAllButton);
        QVERIFY(QMetaObject::invokeMethod(stageButton, "clicked"));
        QTRY_VERIFY(backend.hasStaged());
        QVERIFY(QMetaObject::invokeMethod(unstageAllButton, "clicked"));
        QTRY_VERIFY(!backend.hasStaged());
        QVERIFY(QMetaObject::invokeMethod(stageAllButton, "clicked"));
        QTRY_VERIFY(backend.hasStaged());
        discardButton = item(window->contentItem(), "discardFileButton");
        QVERIFY(discardButton);
        QVERIFY(QMetaObject::invokeMethod(discardButton, "clicked"));
        auto *confirmDiscard = window->findChild<QObject *>("confirmDiscardDialog");
        QVERIFY(confirmDiscard);
        QTRY_VERIFY(confirmDiscard->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!confirmDiscard->property("visible").toBool());
        QVERIFY(QMetaObject::invokeMethod(unstageAllButton, "clicked"));
        QTRY_VERIFY(!backend.hasStaged());

        // The diff has line numbers and switches to side-by-side rows.
        QVERIFY(QMetaObject::invokeMethod(&backend, "showDiff",
                                          Q_ARG(QString, QString("README.md"))));
        QTRY_VERIFY(!backend.diffLines().isEmpty());
        auto *diffArea = item(window->contentItem(), "diffArea");
        auto *lineNumbers = item(window->contentItem(), "diffLineNumbers");
        auto *diffMode = item(window->contentItem(), "diffModeButton");
        auto *sideList = item(window->contentItem(), "diffSideBySideList");
        QVERIFY(diffArea && lineNumbers && diffMode && sideList);
        QTRY_VERIFY(diffArea->property("text").toString().contains("Cambio local"));
        QVERIFY(!lineNumbers->property("text").toString().trimmed().isEmpty());
        QVERIFY(!sideList->isVisible());
        QVERIFY(QMetaObject::invokeMethod(diffMode, "clicked"));
        QTRY_VERIFY(window->property("diffSideBySide").toBool());
        QTRY_VERIFY(sideList->isVisible());
        QTRY_VERIFY(!backend.diffRows().isEmpty());
        QVERIFY(QMetaObject::invokeMethod(diffMode, "clicked"));
        QTRY_VERIFY(!window->property("diffSideBySide").toBool());
        QTRY_VERIFY(!sideList->isVisible());

        // History: clicking a commit is shown through showCommit, with safe
        // amend and undo actions behind dialogs.
        window->setProperty("dockTab", 1);
        auto *historyList = item(window->contentItem(), "historyList");
        QVERIFY(historyList);
        QTRY_VERIFY(historyList->property("count").toInt() >= 2);
        const QString hash = backend.commits().at(0).toMap().value("hash").toString();
        backend.showCommit(hash);
        auto *detail = item(window->contentItem(), "commitDetailArea");
        QVERIFY(detail);
        QTRY_VERIFY(detail->property("text").toString().contains("Segundo commit"));
        QVERIFY(detail->property("text").toString().contains("historial.txt"));
        auto *closeCommitButton = item(window->contentItem(), "closeCommitButton");
        QVERIFY(closeCommitButton);
        QVERIFY(QMetaObject::invokeMethod(closeCommitButton, "clicked"));
        QTRY_VERIFY(backend.commitDetailHash().isEmpty());

        auto *amendButton = item(window->contentItem(), "amendCommitButton");
        auto *undoButton = item(window->contentItem(), "undoCommitButton");
        QVERIFY(amendButton && undoButton);
        QVERIFY(QMetaObject::invokeMethod(amendButton, "clicked"));
        auto *amendDialog = window->findChild<QObject *>("amendDialog");
        QVERIFY(amendDialog);
        QTRY_VERIFY(amendDialog->property("opened").toBool());
        auto *amendField = amendDialog->findChild<QObject *>("amendField");
        QVERIFY(amendField);
        QCOMPARE(amendField->property("text").toString(), QString("Segundo commit"));
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!amendDialog->property("visible").toBool());

        QVERIFY(QMetaObject::invokeMethod(undoButton, "clicked"));
        auto *confirmUndo = window->findChild<QObject *>("confirmUndoDialog");
        QVERIFY(confirmUndo);
        QTRY_VERIFY(confirmUndo->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!confirmUndo->property("visible").toBool());

        // A real merge conflict is resolved from the Changes tab.
        QVERIFY(runGit(repo, {"checkout", "--", "."}));
        backend.refresh();
        QTRY_VERIFY(backend.changedPaths().isEmpty());
        QVERIFY(runGit(repo, {"checkout", "-b", "conflictiva"}));
        QVERIFY(write(repo + "/README.md", "# Conflicto rama\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Rama conflictiva"}));
        QVERIFY(runGit(repo, {"checkout", "main"}));
        QVERIFY(write(repo + "/README.md", "# Conflicto main\n"));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Main conflictivo"}));
        QVERIFY(!runGit(repo, {"merge", "conflictiva"}));
        backend.refresh();
        QTRY_VERIFY(backend.mergeInProgress());
        QTRY_VERIFY(backend.conflictPaths().contains("README.md"));
        QTRY_COMPARE(window->property("dockTab").toInt(), 0);
        auto *mergeBanner = item(window->contentItem(), "mergeBanner");
        auto *resolveButton = item(window->contentItem(), "resolveConflictButton");
        QVERIFY(mergeBanner && resolveButton);
        QTRY_VERIFY(mergeBanner->isVisible());
        QVERIFY(QMetaObject::invokeMethod(resolveButton, "clicked"));
        auto *conflictDialog = window->findChild<QObject *>("conflictDialog");
        QVERIFY(conflictDialog);
        QTRY_VERIFY(conflictDialog->property("opened").toBool());
        auto *conflictContent = conflictDialog->findChild<QObject *>("conflictContentArea");
        auto *bothButton = conflictDialog->findChild<QObject *>("conflictBothButton");
        QVERIFY(conflictContent && bothButton);
        QVERIFY(conflictContent->property("text").toString().contains("<<<<<<<"));
        QVERIFY(QMetaObject::invokeMethod(bothButton, "clicked"));
        QTRY_VERIFY(backend.conflictPaths().isEmpty());
        auto *continueButton = item(window->contentItem(), "continueMergeButton");
        QVERIFY(continueButton);
        QTRY_VERIFY(continueButton->property("enabled").toBool());
        QVERIFY(QMetaObject::invokeMethod(continueButton, "clicked"));
        QTRY_VERIFY(!backend.mergeInProgress());
        QFile merged(repo + "/README.md");
        QVERIFY(merged.open(QIODevice::ReadOnly));
        const QString mergedText = QString::fromUtf8(merged.readAll());
        QVERIFY(mergedText.contains("# Conflicto main"));
        QVERIFY(mergedText.contains("# Conflicto rama"));
        QVERIFY(!mergedText.contains("<<<<<<<"));

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void windowConnectsGithubAndOpensProjects() {
        QTemporaryDir dir, config, projects, sourceDir;
        QVERIFY(QDir(sourceDir.path()).mkpath("demo"));
        const QString sourceUrl = QUrl::fromLocalFile(makeRepo(sourceDir.path() + "/demo")).toString();
        EnvGuard configGuard("XDG_CONFIG_HOME");
        EnvGuard repoGuard("TALLER_REPO");
        EnvGuard apiGuard("TALLER_GITHUB_API");
        configGuard.set(config.path().toUtf8());
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, config.path());
        repoGuard.unset();
        MockGithubServer mock;
        apiGuard.set(mock.baseUrl().toUtf8());
        const QJsonArray repos{githubRepoJson("demo", "Proyecto de ejemplo", sourceUrl),
                               githubRepoJson("otro", "Otro proyecto", sourceUrl)};
        mock.handler = [&](const QString &path, const QByteArray &) -> MockReply {
            if (path.contains("/users/octocat/repos"))
                return {200, QJsonDocument(repos).toJson(QJsonDocument::Compact)};
            return {404, "{\"message\":\"Not Found\"}"};
        };

        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend;

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        // Without a repository the welcome pane offers both ways in.
        QVERIFY(!backend.repoValid());
        QCOMPARE(window->title(), QString("Taller"));
        auto *welcome = item(window->contentItem(), "welcomePane");
        QVERIFY(welcome);
        QTRY_VERIFY(welcome->isVisible());
        auto *welcomeOpen = item(window->contentItem(), "welcomeOpenButton");
        QVERIFY(welcomeOpen);

        // The GitHub dialog connects a user, lists and filters their projects.
        auto *githubButton = item(window->contentItem(), "githubButton");
        QVERIFY(githubButton);
        QVERIFY(QMetaObject::invokeMethod(githubButton, "clicked"));
        auto *githubDialog = window->findChild<QObject *>("githubDialog");
        QVERIFY(githubDialog);
        QTRY_VERIFY(githubDialog->property("opened").toBool());
        auto *userField = githubDialog->findChild<QObject *>("githubUserField");
        auto *dirField = githubDialog->findChild<QObject *>("githubProjectsDirField");
        auto *connectButton = githubDialog->findChild<QObject *>("githubConnectButton");
        auto *filterField = githubDialog->findChild<QObject *>("githubFilterField");
        QVERIFY(userField && dirField && connectButton && filterField);
        userField->setProperty("text", "octocat");
        dirField->setProperty("text", projects.path());
        QVERIFY(QMetaObject::invokeMethod(connectButton, "clicked"));
        QTRY_COMPARE(backend.githubRepos().size(), 2);
        QTRY_VERIFY(!backend.githubLoading());
        QCOMPARE(backend.projectsDir(), projects.path());
        auto *dialogContent = githubDialog->property("contentItem").value<QQuickItem *>();
        QVERIFY(dialogContent);
        auto *list = item(dialogContent, "githubList");
        QVERIFY(list);
        QTRY_COMPARE(list->property("count").toInt(), 2);
        auto *countLabel = item(dialogContent, "githubCountLabel");
        QVERIFY(countLabel);
        QTRY_COMPARE(countLabel->property("text").toString(), QString("2 projects"));

        filterField->setProperty("text", "otro");
        QTRY_COMPARE(list->property("count").toInt(), 1);
        filterField->setProperty("text", "zzz");
        QTRY_COMPARE(list->property("count").toInt(), 0);
        auto *statusLabel = item(dialogContent, "githubStatusLabel");
        QVERIFY(statusLabel);
        QTRY_VERIFY(statusLabel->isVisible());
        QCOMPARE(statusLabel->property("text").toString(), QString("No repositories found."));
        filterField->setProperty("text", "");
        QTRY_COMPARE(list->property("count").toInt(), 2);

        // Cloning from the list saves the project, opens it and closes the dialog.
        auto *repoButton = item(list, "githubRepoButton");
        QVERIFY(repoButton);
        QTRY_VERIFY(repoButton->property("enabled").toBool());
        QVERIFY(QMetaObject::invokeMethod(repoButton, "clicked"));
        QTRY_VERIFY(!backend.cloning());
        QTRY_VERIFY(backend.repoValid());
        QTRY_COMPARE(backend.repoName(), QString("demo"));
        QTRY_VERIFY(!githubDialog->property("visible").toBool());
        QTRY_VERIFY(!welcome->isVisible());
        QTRY_COMPARE(backend.currentFile(), QString("README.md"));
        auto *editor = item(window->contentItem(), "editor");
        QVERIFY(editor);
        QTRY_COMPARE(editor->property("text").toString(), QString("# Demo\n"));
        QTRY_COMPARE(window->title(), QString("demo — Taller"));
        QVERIFY(QFileInfo::exists(projects.path() + "/demo/.git"));

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void windowExposesNewEditingToolsAndDialogs() {
        QTemporaryDir dir, projects;
        const QString repo = makeRepo(dir.path());
        QVERIFY(write(repo + "/package.json",
                      "{\n  \"name\": \"demo\",\n  \"scripts\": {\n    \"build\": \"echo build\"\n  }\n}\n"));
        QVERIFY(write(repo + "/Makefile", "all:\n\techo all\n"));
        QVERIFY(write(repo + "/broken.json", "{\n  \"a\": \n}\n"));
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(repo);

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        QTRY_COMPARE(backend.currentFile(), QString("README.md"));
        auto *editor = item(window->contentItem(), "editor");
        QVERIFY(editor);

        // Find and replace inside the file.
        editor->setProperty("text", "# Demo\nhola hola\nlinea 3\nlinea 4\n");
        QTRY_VERIFY(window->property("dirty").toBool());
        QVERIFY(QMetaObject::invokeMethod(window, "openReplace"));
        auto *findField = item(window->contentItem(), "findField");
        auto *replaceField = item(window->contentItem(), "replaceField");
        auto *replaceAllButton = item(window->contentItem(), "replaceAllButton");
        QVERIFY(findField && replaceField && replaceAllButton);
        QTRY_VERIFY(findField->isVisible());
        QTRY_VERIFY(replaceField->isVisible());
        findField->setProperty("text", "hola");
        replaceField->setProperty("text", "chau");
        QVERIFY(QMetaObject::invokeMethod(replaceAllButton, "clicked"));
        QTRY_COMPARE(editor->property("text").toString(),
                     QString("# Demo\nchau chau\nlinea 3\nlinea 4\n"));
        QVERIFY(QMetaObject::invokeMethod(window, "closeFind"));
        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        QTRY_VERIFY(!window->property("dirty").toBool());

        // Open tabs keep per-tab buffers and dirty state.
        auto *tabList = item(window->contentItem(), "editorTabList");
        QVERIFY(tabList);
        QTRY_VERIFY(QMetaObject::invokeMethod(window, "selectFile",
                                              Q_ARG(QVariant, QString("sub/code.txt"))));
        QTRY_COMPARE(backend.currentFile(), QString("sub/code.txt"));
        QTRY_COMPARE(tabList->property("count").toInt(), 2);
        QTRY_COMPARE(editor->property("text").toString(), QString("hola\n"));
        editor->setProperty("text", "hola editado\n");
        QTRY_VERIFY(window->property("dirty").toBool());
        QVERIFY(QMetaObject::invokeMethod(window, "switchTab",
                                          Q_ARG(QVariant, QString("README.md"))));
        QTRY_COMPARE(backend.currentFile(), QString("README.md"));
        QTRY_VERIFY(!window->property("dirty").toBool());
        QVERIFY(QMetaObject::invokeMethod(window, "switchTab",
                                          Q_ARG(QVariant, QString("sub/code.txt"))));
        QTRY_COMPARE(backend.currentFile(), QString("sub/code.txt"));
        QTRY_COMPARE(editor->property("text").toString(), QString("hola editado\n"));
        QTRY_VERIFY(window->property("dirty").toBool());
        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        QTRY_VERIFY(!window->property("dirty").toBool());

        // Detected project tasks appear in the Output tab.
        QTRY_VERIFY(backend.tasks().size() >= 2);
        QTRY_VERIFY(item(window->contentItem(), "taskButton") != nullptr);

        // Problems tab lists diagnostics for the open file.
        backend.openFile("broken.json");
        QTRY_COMPARE(backend.currentFile(), QString("broken.json"));
        backend.runDiagnostics();
        QTRY_VERIFY(!backend.diagnostics().isEmpty());
        window->setProperty("dockTab", 5);
        auto *diagnosticsList = item(window->contentItem(), "diagnosticsList");
        QVERIFY(diagnosticsList);
        QTRY_COMPARE(diagnosticsList->property("count").toInt(), backend.diagnostics().size());
        QTRY_VERIFY(diagnosticsList->isVisible());
        QVERIFY(item(window->contentItem(), "runDiagnosticsButton") != nullptr);

        // Terminal and opencode live in bottom dock tabs with their controls.
        // Clicking the bottom tab itself must open, focus and start the session,
        // not just switch the visible page.
        auto *terminalTab = item(window->contentItem(), "dockTabButton3");
        QVERIFY(terminalTab);
        window->grabWindow();
        QTest::qWait(50);
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          terminalTab->mapToScene(QPointF(terminalTab->width() / 2,
                                                         terminalTab->height() / 2)).toPoint());
        QTRY_COMPARE(window->property("dockTab").toInt(), 3);
        auto *terminalInput = item(window->contentItem(), "terminalInput");
        QVERIFY(terminalInput);
        QTRY_VERIFY(terminalInput->isVisible());
        QTRY_COMPARE(window->activeFocusItem(), terminalInput);
        auto *terminalSessionObject = window->findChild<QObject *>("terminalSession");
        auto *terminalPane = item(window->contentItem(), "terminalPane");
        auto *terminalFlick = item(window->contentItem(), "terminalInputFlick");
        QVERIFY(terminalSessionObject && terminalPane && terminalFlick);
        QVERIFY(QMetaObject::invokeMethod(terminalSessionObject, "sendText",
                                          Q_ARG(QString, "seq 1 120\n")));
        QTRY_VERIFY_WITH_TIMEOUT(terminalInput->property("text").toString().contains("120"), 8000);
        QTRY_VERIFY(terminalSessionObject->property("historyRows").toInt() > 20);
        QTRY_VERIFY(terminalFlick->property("contentHeight").toReal()
                    > terminalFlick->height() + 20);
        QVERIFY(terminalPane->property("followOutput").toBool());
        // Scrolling up leaves the bottom; focusing/typing jumps back to it.
        QVERIFY(QMetaObject::invokeMethod(terminalPane, "scrollByLines", Q_ARG(QVariant, -10)));
        QTRY_VERIFY(!terminalPane->property("followOutput").toBool());
        QVERIFY(QMetaObject::invokeMethod(terminalPane, "focusInput"));
        QTRY_VERIFY(terminalPane->property("followOutput").toBool());
        QTRY_VERIFY(terminalFlick->property("contentY").toReal()
                    + terminalFlick->height() >= terminalFlick->property("contentHeight").toReal() - 2);

        auto *agentTab = item(window->contentItem(), "dockTabButton4");
        QVERIFY(agentTab);
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          agentTab->mapToScene(QPointF(agentTab->width() / 2,
                                                       agentTab->height() / 2)).toPoint());
        QTRY_COMPARE(window->property("dockTab").toInt(), 4);
        auto *agentInput = item(window->contentItem(), "agentInput");
        QVERIFY(agentInput);
        QTRY_VERIFY(agentInput->isVisible());
        QTRY_COMPARE(window->activeFocusItem(), agentInput);
        QVERIFY(item(window->contentItem(), "agentExplainButton") != nullptr);
        QVERIFY(item(window->contentItem(), "agentReviewFileButton") != nullptr);
        QVERIFY(item(window->contentItem(), "agentRefactorButton") != nullptr);
        QVERIFY(item(window->contentItem(), "agentFixButton") != nullptr);
        QVERIFY(item(window->contentItem(), "agentPreviousSessionButton") != nullptr);
        QVERIFY(item(window->contentItem(), "agentSessionsButton") != nullptr);
        QVERIFY(item(window->contentItem(), "agentNextSessionButton") != nullptr);
        QVERIFY(item(window->contentItem(), "agentModelField") != nullptr);
        QVERIFY(item(window->contentItem(), "agentInputMouse") != nullptr);
        QVERIFY(window->property("dockPreferred").toReal() >= 340);

        // Command palette, go-to-line, git tools, file history and settings dialogs.
        QVERIFY(QMetaObject::invokeMethod(window, "openPalette"));
        auto *palette = window->findChild<QObject *>("commandPalette");
        QVERIFY(palette);
        QTRY_VERIFY(palette->property("opened").toBool());
        auto *paletteField = palette->findChild<QObject *>("paletteField");
        auto *paletteList = palette->findChild<QObject *>("paletteList");
        QVERIFY(paletteField && paletteList);
        QTRY_VERIFY(paletteList->property("count").toInt() > 10);
        paletteField->setProperty("text", "project");
        QTRY_VERIFY(paletteList->property("count").toInt() >= 1);
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!palette->property("visible").toBool());

        backend.openFile("sub/code.txt");
        QTRY_COMPARE(backend.currentFile(), QString("sub/code.txt"));
        QVERIFY(QMetaObject::invokeMethod(window, "openGoToLine"));
        auto *goToLine = window->findChild<QObject *>("goToLineDialog");
        QVERIFY(goToLine);
        QTRY_VERIFY(goToLine->property("opened").toBool());
        auto *goToLineField = goToLine->findChild<QObject *>("goToLineField");
        auto *goToLineButton = goToLine->findChild<QObject *>("goToLineButton");
        QVERIFY(goToLineField && goToLineButton);
        goToLineField->setProperty("text", "1");
        QVERIFY(QMetaObject::invokeMethod(goToLineButton, "clicked"));
        QTRY_VERIFY(!goToLine->property("visible").toBool());

        QVERIFY(QMetaObject::invokeMethod(window, "openGitExtrasDialog"));
        auto *gitExtras = window->findChild<QObject *>("gitExtrasDialog");
        QVERIFY(gitExtras);
        QTRY_VERIFY(gitExtras->property("opened").toBool());
        QVERIFY(gitExtras->findChild<QObject *>("stashMessageField"));
        QVERIFY(gitExtras->findChild<QObject *>("stashSaveButton"));
        QVERIFY(gitExtras->findChild<QObject *>("remoteNameField"));
        QVERIFY(gitExtras->findChild<QObject *>("remoteUrlField"));
        QVERIFY(gitExtras->findChild<QObject *>("tagNameField"));
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!gitExtras->property("visible").toBool());

        QVERIFY(QMetaObject::invokeMethod(window, "openFileHistory",
                                          Q_ARG(QVariant, QString("README.md"))));
        auto *fileHistory = window->findChild<QObject *>("fileHistoryDialog");
        QVERIFY(fileHistory);
        QTRY_VERIFY(fileHistory->property("opened").toBool());
        QTRY_VERIFY(!backend.fileHistory().isEmpty());
        auto *historyContent = fileHistory->property("contentItem").value<QQuickItem *>();
        QVERIFY(historyContent);
        auto *fileHistoryList = item(historyContent, "fileHistoryList");
        QVERIFY(fileHistoryList);
        QTRY_VERIFY(fileHistoryList->property("count").toInt() >= 1);
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!fileHistory->property("visible").toBool());

        // Settings expose format-on-save, shortcut editing and updates.
        auto *settingsButton = item(window->contentItem(), "settingsButton");
        QVERIFY(settingsButton);
        QVERIFY(QMetaObject::invokeMethod(settingsButton, "clicked"));
        auto *settings = window->findChild<QObject *>("settingsDialog");
        QVERIFY(settings);
        QTRY_VERIFY(settings->property("opened").toBool());
        QVERIFY(settings->findChild<QObject *>("settingsRepoField"));
        QVERIFY(settings->findChild<QObject *>("formatOnSaveCheckBox"));
        QVERIFY(settings->findChild<QObject *>("resetShortcutsButton"));
        QVERIFY(settings->findChild<QObject *>("checkUpdatesButton"));
        QVERIFY(settings->findChild<QObject *>("appVersionLabel"));
        auto *spanishButton = settings->findChild<QObject *>("languageSpanishButton");
        auto *englishButton = settings->findChild<QObject *>("languageEnglishButton");
        QVERIFY(spanishButton && englishButton);
        QCOMPARE(backend.appLanguage(), QString("es"));
        QVERIFY(QMetaObject::invokeMethod(englishButton, "clicked"));
        QTRY_COMPARE(backend.appLanguage(), QString("en"));
        QTRY_VERIFY(englishButton->property("accentText").toBool());
        QVERIFY(QMetaObject::invokeMethod(spanishButton, "clicked"));
        QTRY_COMPARE(backend.appLanguage(), QString("es"));
        QTRY_VERIFY(spanishButton->property("accentText").toBool());
        auto *settingsContent = settings->property("contentItem").value<QQuickItem *>();
        QVERIFY(settingsContent);
        QVERIFY(item(settingsContent, "shortcutField_save") != nullptr);
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!settings->property("visible").toBool());

        // GitHub dialog has repository, activity, publish and search tabs.
        auto *githubButton = item(window->contentItem(), "githubButton");
        QVERIFY(githubButton);
        QVERIFY(QMetaObject::invokeMethod(githubButton, "clicked"));
        auto *githubDialog = window->findChild<QObject *>("githubDialog");
        QVERIFY(githubDialog);
        QTRY_VERIFY(githubDialog->property("opened").toBool());
        QVERIFY(githubDialog->findChild<QObject *>("githubDetectButton"));
        QVERIFY(githubDialog->findChild<QObject *>("githubReposTabButton"));
        QVERIFY(githubDialog->findChild<QObject *>("githubActivityTabButton"));
        QVERIFY(githubDialog->findChild<QObject *>("githubPublishTabButton"));
        QVERIFY(githubDialog->findChild<QObject *>("githubSearchTabButton"));
        QVERIFY(githubDialog->findChild<QObject *>("githubSortButton"));
        QVERIFY(githubDialog->findChild<QObject *>("githubHideForksBox"));
        QVERIFY(githubDialog->findChild<QObject *>("githubHideArchivedBox"));
        QVERIFY(githubDialog->findChild<QObject *>("githubFavoritesOnlyBox"));
        QVERIFY(githubDialog->findChild<QObject *>("cloneBranchField"));
        QVERIFY(githubDialog->findChild<QObject *>("cloneShallowBox"));
        QVERIFY(githubDialog->findChild<QObject *>("publishDescriptionField"));
        QVERIFY(githubDialog->findChild<QObject *>("publishPrivateBox"));
        QVERIFY(githubDialog->findChild<QObject *>("githubSearchField"));
        auto *publishTab = githubDialog->findChild<QObject *>("githubPublishTabButton");
        QVERIFY(QMetaObject::invokeMethod(publishTab, "clicked"));
        QTRY_COMPARE(window->property("githubTab").toInt(), 2);
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!githubDialog->property("visible").toBool());

        // Opencode review banner keeps or discards changes from the Changes tab.
        backend.refresh();
        QTRY_VERIFY(backend.changedPaths().contains("README.md"));
        backend.beginAgentReview();
        QVERIFY(backend.agentReviewActive());
        QVERIFY(write(repo + "/README.md", "# cambio agente\n"));
        QVERIFY(write(repo + "/agente.txt", "temporal\n"));
        backend.refresh();
        QTRY_VERIFY(backend.changedPaths().contains("agente.txt"));
        window->setProperty("dockTab", 0);
        auto *reviewBanner = item(window->contentItem(), "agentReviewBanner");
        auto *discardAgent = item(window->contentItem(), "discardAgentButton");
        QVERIFY(reviewBanner && discardAgent);
        QTRY_VERIFY(reviewBanner->isVisible());
        QVERIFY(QMetaObject::invokeMethod(discardAgent, "clicked"));
        QTRY_VERIFY(!backend.agentReviewActive());
        QTRY_VERIFY(!backend.changedPaths().contains("agente.txt"));
        QFile restoredReadme(repo + "/README.md");
        QVERIFY(restoredReadme.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(restoredReadme.readAll()),
                 QString("# Demo\nchau chau\nlinea 3\nlinea 4\n"));

        // New-project wizard creates a template and opens it.
        QVERIFY(QMetaObject::invokeMethod(window, "openProjectWizard"));
        auto *wizard = window->findChild<QObject *>("projectWizard");
        QVERIFY(wizard);
        QTRY_VERIFY(wizard->property("opened").toBool());
        auto *nameField = wizard->findChild<QObject *>("projectNameField");
        auto *parentField = wizard->findChild<QObject *>("projectParentField");
        auto *createButton = wizard->findChild<QObject *>("projectCreateButton");
        QVERIFY(nameField && parentField && createButton);
        nameField->setProperty("text", "mi-web");
        parentField->setProperty("text", projects.path());
        window->setProperty("projectTemplate", "web");
        QVERIFY(QMetaObject::invokeMethod(createButton, "clicked"));
        QTRY_COMPARE(backend.repoName(), QString("mi-web"));
        QVERIFY(QFileInfo::exists(projects.path() + "/mi-web/index.html"));
        QTRY_VERIFY(!wizard->property("visible").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(TallerTests)
#include "taller_tests.moc"
