#include <QDir>
#include <QFile>
#include <QImage>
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
#include <QtTest>

#include "backend.h"
#include "highlighter.h"
#include "qmltypes.h"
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

    void backendEditsAvisos() {
        QTemporaryDir dir;
        const QString repo = makeRepo(dir.path());
        QVERIFY(QDir(repo).mkpath("avisos"));
        const QString oldText = "### [01/01/2026 09:00] Viejo\n\nHola\n";
        QVERIFY(write(repo + "/avisos/avisos.txt", oldText.toUtf8()));

        Backend backend(repo);
        QTRY_VERIFY(backend.files().contains("avisos/avisos.txt"));
        QCOMPARE(backend.readAvisos(), oldText);
        backend.openFile("avisos/avisos.txt");
        QCOMPARE(backend.fileContent(), oldText);

        const QString newText = "### [27/12/2026 10:00] Nuevo\n\nCuerpo\n";
        QVERIFY(backend.saveAvisos(newText));
        QCOMPARE(backend.readAvisos(), newText);
        QTRY_COMPARE(backend.fileContent(), newText);
        QTRY_VERIFY(backend.changedPaths().contains("avisos/avisos.txt"));
        QVERIFY(backend.message().contains("Saved avisos/avisos.txt"));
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

    void windowHandlesChangesHistoryScriptsAvisosAndSettings() {
        QTemporaryDir dir, otherDir;
        const QString repo = makeRepo(dir.path());
        QVERIFY(QDir(repo).mkpath("scripts"));
        QVERIFY(write(repo + "/scripts/generar-entregas.py", "print('sitio actualizado')\n"));
        QVERIFY(QDir(repo).mkpath("avisos"));
        const QString oldAvisos = "### [01/01/2026 09:00] Viejo\n\nHola\n";
        QVERIFY(write(repo + "/avisos/avisos.txt", oldAvisos.toUtf8()));
        QVERIFY(runGit(repo, {"add", "-A"}));
        QVERIFY(runGit(repo, {"commit", "-m", "Scripts y avisos"}));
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
        QCOMPARE(scriptButton->property("text").toString(), QString("generar-entregas.py"));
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
        QTRY_VERIFY(backend.output().contains("sitio actualizado"));
        QTRY_VERIFY(!backend.scriptRunning());
        QTRY_VERIFY(!window->property("dirty").toBool());
        QTRY_VERIFY(!discard->property("visible").toBool());
        auto *outputArea = item(window->contentItem(), "outputArea");
        QVERIFY(outputArea);
        QTRY_VERIFY(outputArea->property("text").toString().contains("sitio actualizado"));

        // The Avisos dialog edits avisos.txt, inserts a dated header and can
        // regenerate the site with the repository's script.
        auto *avisosButton = item(window->contentItem(), "avisosButton");
        QVERIFY(avisosButton);
        QTRY_VERIFY(avisosButton->property("visible").toBool());
        QVERIFY(QMetaObject::invokeMethod(avisosButton, "clicked"));
        auto *avisosDialog = window->findChild<QObject *>("avisosDialog");
        QVERIFY(avisosDialog);
        QTRY_VERIFY(avisosDialog->property("opened").toBool());
        auto *avisosArea = avisosDialog->findChild<QObject *>("avisosArea");
        auto *insertHeader = avisosDialog->findChild<QObject *>("insertAvisoHeaderButton");
        QVERIFY(avisosArea && insertHeader);
        QCOMPARE(avisosArea->property("text").toString(), oldAvisos);
        QVERIFY(QMetaObject::invokeMethod(insertHeader, "clicked"));
        QVERIFY(avisosArea->property("text").toString().startsWith("### ["));
        QVERIFY(avisosArea->property("text").toString().contains(oldAvisos));
        const QString newAvisos = "### [27/12/2026 10:00] Nuevo\n\nCuerpo\n";
        avisosArea->setProperty("text", newAvisos);
        auto *saveGenerate = avisosDialog->findChild<QObject *>("saveAndGenerateAvisosButton");
        QVERIFY(saveGenerate);
        QTRY_VERIFY(saveGenerate->property("visible").toBool());
        QVERIFY(QMetaObject::invokeMethod(saveGenerate, "clicked"));
        QTRY_VERIFY(!avisosDialog->property("visible").toBool());
        QTRY_COMPARE(backend.readAvisos(), newAvisos);
        QTRY_VERIFY(backend.output().contains("sitio actualizado"));
        QTRY_VERIFY(!backend.scriptRunning());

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
        QTRY_VERIFY(!avisosButton->property("visible").toBool());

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
};

QTEST_MAIN(TallerTests)
#include "taller_tests.moc"
