#pragma once

#include "theme.h"

#include <QRegularExpression>
#include <QSyntaxHighlighter>

// Subtle live Markdown highlighting for the journal editor, following Omarchy's
// Theme palette and skipping very long lines to keep typing instant.
class MarkdownHighlighter : public QSyntaxHighlighter {
    Q_OBJECT

public:
    explicit MarkdownHighlighter(QTextDocument *parent, const Theme *theme);

protected:
    void highlightBlock(const QString &text) override;

private:
    const Theme *m_theme = nullptr;
};
