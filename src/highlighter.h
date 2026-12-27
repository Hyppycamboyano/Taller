#pragma once

#include <QColor>
#include <QList>
#include <QQuickTextDocument>
#include <QRegularExpression>
#include <QSyntaxHighlighter>
#include <QTextCharFormat>
#include <QVariantMap>

class QQuickTextDocument;

// Highlights code in a QML TextEdit/TextArea with the current theme colors.
// Each language is a short list of regular expressions; comments and strings
// are applied last so they win over the words inside them.
class Highlighter : public QSyntaxHighlighter {
    Q_OBJECT
    Q_PROPERTY(QQuickTextDocument *textDocument READ textDocument WRITE setTextDocument NOTIFY textDocumentChanged)
    Q_PROPERTY(QString language READ language WRITE setLanguage NOTIFY languageChanged)
    Q_PROPERTY(QVariantMap colors READ colors WRITE setColors NOTIFY colorsChanged)

public:
    explicit Highlighter(QObject *parent = nullptr);

    QQuickTextDocument *textDocument() const { return m_document; }
    void setTextDocument(QQuickTextDocument *document);

    QString language() const { return m_language; }
    void setLanguage(const QString &language);

    QVariantMap colors() const { return m_colors; }
    void setColors(const QVariantMap &colors);

signals:
    void textDocumentChanged();
    void languageChanged();
    void colorsChanged();

protected:
    void highlightBlock(const QString &text) override;

private:
    struct Rule {
        QRegularExpression pattern;
        QString colorKey;
        bool bold = false;
        bool italic = false;
    };

    void rebuild();
    QTextCharFormat formatFor(const QString &key, bool bold, bool italic) const;

    QQuickTextDocument *m_document = nullptr;
    QString m_language;
    QVariantMap m_colors;
    QList<Rule> m_rules;
};
