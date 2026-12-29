#include "markdownhighlighter.h"

#include <QTextCharFormat>

MarkdownHighlighter::MarkdownHighlighter(QTextDocument *parent, const Theme *theme)
    : QSyntaxHighlighter(parent), m_theme(theme) {
    if (m_theme)
        connect(m_theme, &Theme::changed, this, &QSyntaxHighlighter::rehighlight);
}

void MarkdownHighlighter::highlightBlock(const QString &text) {
    // Qt lays out inline formats quadratically on very long lines; skip coloring
    // past 4000 characters so typing stays responsive.
    if (text.size() > 4000 || text.isEmpty())
        return;

    const QColor fg = m_theme ? m_theme->foreground() : QColor("#e6e6e9");
    const QColor accent = m_theme ? m_theme->accent() : QColor("#FFD60A");
    const QColor muted = m_theme
        ? (m_theme->light() ? fg.lighter(165) : fg.darker(165))
        : QColor("#6c6c78");
    const QColor codeColor = m_theme ? m_theme->colors().value("cyan", accent).value<QColor>() : QColor("#7dcfff");

    QTextCharFormat markerFmt;
    markerFmt.setForeground(muted);

    // Headings (# .. ######)
    static const QRegularExpression headingRe(R"(^(#{1,6})\s+(.+)$)");
    if (const auto m = headingRe.match(text); m.hasMatch()) {
        const int level = m.captured(1).size();
        QTextCharFormat headingFmt;
        headingFmt.setFontWeight(level <= 2 ? QFont::Bold : QFont::DemiBold);
        headingFmt.setForeground(fg);
        if (level == 1)
            headingFmt.setProperty(QTextFormat::FontSizeAdjustment, 3);
        else if (level == 2)
            headingFmt.setProperty(QTextFormat::FontSizeAdjustment, 2);
        else if (level == 3)
            headingFmt.setProperty(QTextFormat::FontSizeAdjustment, 1);
        setFormat(0, text.size(), headingFmt);

        QTextCharFormat hashFmt = headingFmt;
        hashFmt.setForeground(muted);
        hashFmt.setFontWeight(QFont::Normal);
        setFormat(0, m.captured(1).size(), hashFmt);
        return;
    }

    // Horizontal rules (---, ***, ___)
    static const QRegularExpression hrRe(R"(^\s*([-*_])\s*\1\s*\1[\s\1]*$)");
    if (hrRe.match(text).hasMatch()) {
        setFormat(0, text.size(), markerFmt);
        return;
    }

    // Blockquotes (> ...)
    static const QRegularExpression quoteRe(R"(^\s*(>)\s?(.*)$)");
    if (const auto m = quoteRe.match(text); m.hasMatch()) {
        QTextCharFormat quoteFmt;
        quoteFmt.setForeground(muted);
        quoteFmt.setFontItalic(true);
        setFormat(0, text.size(), quoteFmt);
        QTextCharFormat barFmt;
        barFmt.setForeground(accent);
        setFormat(m.capturedStart(1), 1, barFmt);
        return;
    }

    // Task list items (- [ ] / - [x])
    static const QRegularExpression taskRe(R"(^\s*[-*+]\s+(\[([ xX])\])\s+(.*)$)");
    if (const auto m = taskRe.match(text); m.hasMatch()) {
        QTextCharFormat boxFmt;
        boxFmt.setForeground(accent);
        boxFmt.setFontWeight(QFont::DemiBold);
        setFormat(0, m.capturedEnd(1), boxFmt);
        const bool checked = m.captured(2).compare("x", Qt::CaseInsensitive) == 0;
        if (checked) {
            QTextCharFormat doneFmt;
            doneFmt.setForeground(muted);
            doneFmt.setFontStrikeOut(true);
            setFormat(m.capturedStart(3), m.capturedLength(3), doneFmt);
            return;
        }
    } else {
        // List markers (-, *, +, 1.)
        static const QRegularExpression listRe(R"(^\s*([-*+]|\d+\.)\s+)");
        if (const auto m = listRe.match(text); m.hasMatch()) {
            QTextCharFormat bulletFmt;
            bulletFmt.setForeground(accent);
            bulletFmt.setFontWeight(QFont::DemiBold);
            setFormat(m.capturedStart(1), m.capturedLength(1), bulletFmt);
        }
    }

    // Bold (**text** or __text__)
    static const QRegularExpression boldRe(R"((\*\*|__)(?=\S)(.+?)(?<=\S)\1)");
    for (auto it = boldRe.globalMatch(text); it.hasNext();) {
        const auto m = it.next();
        QTextCharFormat boldFmt;
        boldFmt.setFontWeight(QFont::Bold);
        setFormat(m.capturedStart(2), m.capturedLength(2), boldFmt);
        setFormat(m.capturedStart(1), m.capturedLength(1), markerFmt);
        setFormat(m.capturedEnd(2), m.capturedLength(1), markerFmt);
    }

    // Italic (*text* or _text_)
    static const QRegularExpression italicRe(R"((?<!\*)\*(?!\*)(\S(?:.*?\S)?)\*(?!\*)|(?<!\w)_(?!_)(\S(?:.*?\S)?)_(?!\w))");
    for (auto it = italicRe.globalMatch(text); it.hasNext();) {
        const auto m = it.next();
        const int group = m.capturedLength(1) > 0 ? 1 : 2;
        QTextCharFormat italicFmt;
        italicFmt.setFontItalic(true);
        setFormat(m.capturedStart(group), m.capturedLength(group), italicFmt);
        setFormat(m.capturedStart(0), 1, markerFmt);
        setFormat(m.capturedEnd(0) - 1, 1, markerFmt);
    }

    // Strikethrough (~~text~~)
    static const QRegularExpression strikeRe(R"((~~)(?=\S)(.+?)(?<=\S)\1)");
    for (auto it = strikeRe.globalMatch(text); it.hasNext();) {
        const auto m = it.next();
        QTextCharFormat strikeFmt;
        strikeFmt.setForeground(muted);
        strikeFmt.setFontStrikeOut(true);
        setFormat(m.capturedStart(2), m.capturedLength(2), strikeFmt);
        setFormat(m.capturedStart(1), 2, markerFmt);
        setFormat(m.capturedEnd(2), 2, markerFmt);
    }

    // Links ([label](url))
    static const QRegularExpression linkRe(R"(\[([^\]]+)\]\(([^)]+)\))");
    for (auto it = linkRe.globalMatch(text); it.hasNext();) {
        const auto m = it.next();
        QTextCharFormat labelFmt;
        labelFmt.setForeground(accent);
        labelFmt.setFontUnderline(true);
        setFormat(m.capturedStart(0), m.capturedLength(0), markerFmt);
        setFormat(m.capturedStart(1), m.capturedLength(1), labelFmt);
    }

    // Inline code (`code`)
    static const QRegularExpression codeRe(R"(`([^`]+)`)");
    for (auto it = codeRe.globalMatch(text); it.hasNext();) {
        const auto m = it.next();
        QTextCharFormat codeFmt;
        codeFmt.setForeground(codeColor);
        QColor chipBg = fg;
        chipBg.setAlphaF(0.08);
        codeFmt.setBackground(chipBg);
        setFormat(m.capturedStart(1), m.capturedLength(1), codeFmt);
        setFormat(m.capturedStart(0), 1, markerFmt);
        setFormat(m.capturedEnd(0) - 1, 1, markerFmt);
    }
}
