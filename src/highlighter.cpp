#include "highlighter.h"

#include <QQuickTextDocument>
#include <QTextDocument>

namespace {

QStringList keywordPattern(const QStringList &words) {
    QStringList escaped;
    for (const QString &word : words)
        escaped << QRegularExpression::escape(word);
    return escaped;
}

} // namespace

Highlighter::Highlighter(QObject *parent) : QSyntaxHighlighter(parent) {}

void Highlighter::setTextDocument(QQuickTextDocument *document) {
    if (document == m_document)
        return;
    m_document = document;
    setDocument(document ? document->textDocument() : nullptr);
    if (document)
        rehighlight();
    emit textDocumentChanged();
}

void Highlighter::setLanguage(const QString &language) {
    if (language == m_language)
        return;
    m_language = language;
    rebuild();
    rehighlight();
    emit languageChanged();
}

void Highlighter::setColors(const QVariantMap &colors) {
    if (colors == m_colors)
        return;
    m_colors = colors;
    rehighlight();
    emit colorsChanged();
}

QTextCharFormat Highlighter::formatFor(const QString &key, bool bold, bool italic) const {
    QColor color;
    const QVariant value = m_colors.value(key);
    if (value.canConvert<QColor>())
        color = value.value<QColor>();
    if (!color.isValid())
        color = QColor(value.toString());
    if (!color.isValid()) {
        static const QHash<QString, QColor> fallback{
            {"comment", QColor("#7a7a85")}, {"string", QColor("#98c379")},
            {"keyword", QColor("#c678dd")}, {"number", QColor("#d19a66")},
            {"tag", QColor("#e06c75")},     {"attr", QColor("#56b6c2")},
            {"heading", QColor("#61afef")},
        };
        color = fallback.value(key, QColor("#e6e6e9"));
    }
    QTextCharFormat format;
    format.setForeground(color);
    if (bold)
        format.setFontWeight(QFont::Bold);
    if (italic)
        format.setFontItalic(true);
    return format;
}

void Highlighter::rebuild() {
    m_rules.clear();
    auto add = [this](const QString &pattern, const QString &colorKey, bool bold = false, bool italic = false) {
        Rule rule;
        rule.pattern = QRegularExpression(pattern);
        rule.colorKey = colorKey;
        rule.bold = bold;
        rule.italic = italic;
        m_rules << rule;
    };
    auto keywords = [&](const QStringList &words, const QString &colorKey = "keyword") {
        add(QStringLiteral("\\b(?:%1)\\b").arg(keywordPattern(words).join('|')), colorKey, true);
    };

    const QString quotedString = QStringLiteral("\"(?:\\\\.|[^\"\\\\])*\"|'(?:\\\\.|[^'\\\\])*'");

    if (m_language == "python") {
        keywords({"def", "class", "return", "if", "elif", "else", "for", "while", "in", "import", "from",
                   "as", "with", "try", "except", "finally", "raise", "pass", "break", "continue", "lambda",
                   "yield", "async", "await", "and", "or", "not", "is", "None", "True", "False"});
        add(QStringLiteral("\\b[0-9]+(?:\\.[0-9]+)?\\b"), "number");
        add(QStringLiteral("@[A-Za-z_][\\w.]*"), "attr");
        add(QStringLiteral("\"\"\"[\\s\\S]*?\"\"\""), "string");
        add(QStringLiteral("(?:%1|\\\"\\\"\\\"|''')").arg(quotedString), "string");
        add(QStringLiteral("(?<!\")#.*$"), "comment", false, true);
    } else if (m_language == "shell") {
        keywords({"if", "then", "else", "elif", "fi", "for", "in", "do", "done", "while", "case", "esac",
                   "function", "export", "local", "echo", "cd", "exit", "set", "read", "source"});
        add(QStringLiteral("\\$\\{?[A-Za-z_][A-Za-z0-9_]*\\}?"), "attr");
        add(QStringLiteral("\\b[0-9]+\\b"), "number");
        add(quotedString, "string");
        add(QStringLiteral("(?<!\")#.*$"), "comment", false, true);
    } else if (m_language == "html" || m_language == "xml") {
        add(QStringLiteral("</?[A-Za-z][\\w:.-]*"), "tag", true);
        add(QStringLiteral("[A-Za-z_:][\\w:.-]*(?=\\s*=)"), "attr");
        add(QStringLiteral("<!DOCTYPE[^>]*>|<!--.*?-->"), "comment", false, true);
        add(QStringLiteral("\\b[0-9]+\\b"), "number");
        add(quotedString, "string");
    } else if (m_language == "css") {
        add(QStringLiteral("@[\\w-]+"), "keyword", true);
        add(QStringLiteral("--[\\w-]+"), "attr");
        add(QStringLiteral("[A-Za-z-]+(?=\\s*:)"), "attr");
        add(QStringLiteral("#[0-9A-Fa-f]{3,8}\\b"), "tag");
        add(QStringLiteral("!important\\b"), "keyword", true);
        add(QStringLiteral("\\b[0-9]+(?:\\.[0-9]+)?(?:px|em|rem|%|vh|vw|s|ms|deg|fr)?\\b"), "number");
        add(quotedString, "string");
        add(QStringLiteral("/\\*.*?\\*/"), "comment", false, true);
    } else if (m_language == "js" || m_language == "json") {
        keywords({"function", "const", "let", "var", "return", "if", "else", "for", "while", "new", "class",
                   "extends", "import", "export", "from", "async", "await", "try", "catch", "finally", "throw",
                   "typeof", "instanceof", "this", "null", "true", "false", "undefined", "switch", "case",
                   "break", "continue"});
        if (m_language == "json")
            add(QStringLiteral("\"(?:\\\\.|[^\"\\\\])*(?=\"\\s*:)"), "attr");
        add(QStringLiteral("\\b[0-9]+(?:\\.[0-9]+)?\\b"), "number");
        add(QStringLiteral("(?:%1|`(?:\\\\.|[^`\\\\])*`)").arg(quotedString), "string");
        add(QStringLiteral("//.*$"), "comment", false, true);
        add(QStringLiteral("/\\*.*?\\*/"), "comment", false, true);
    } else if (m_language == "markdown") {
        add(QStringLiteral("^#{1,6}[ \\t].*$"), "heading", true);
        add(QStringLiteral("\\*\\*[^*]+\\*\\*|__[^_]+__"), "heading", true);
        add(QStringLiteral("`[^`]+`"), "string");
        add(QStringLiteral("\\[[^\\]]*\\]\\([^)]*\\)"), "attr");
        add(QStringLiteral("^\\s*[-*+]\\s|^\\s*[0-9]+\\.\\s"), "keyword");
        add(QStringLiteral("^\\s*>.*$"), "comment", false, true);
        add(QStringLiteral("```.*$"), "string");
    } else if (m_language == "diff") {
        add(QStringLiteral("^@@.*$"), "keyword", true);
        add(QStringLiteral("^\\+.*$"), "string");
        add(QStringLiteral("^-.*$"), "tag");
        add(QStringLiteral("^(?:diff |index |--- |\\+\\+\\+ ).*$"), "comment");
    }
}

void Highlighter::highlightBlock(const QString &text) {
    for (const Rule &rule : m_rules) {
        auto it = rule.pattern.globalMatch(text);
        while (it.hasNext()) {
            const auto match = it.next();
            if (match.capturedLength() <= 0)
                continue;
            setFormat(match.capturedStart(), match.capturedLength(), formatFor(rule.colorKey, rule.bold, rule.italic));
        }
    }
}
