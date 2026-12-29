#pragma once

#include <QDateTime>
#include <QJsonObject>
#include <QString>
#include <QStringList>

struct Entry {
    QString id;
    QDateTime created;
    QDateTime updated;
    QString location;
    QStringList tags;
    QString body;
    bool deleted = false;

    static Entry createNew(const QString &body = {}, const QStringList &tags = {},
                           const QString &location = {}, const QDateTime &created = {});

    // Canonical clean tags: trimmed, leading '#' stripped, deduplicated preserving order.
    static QStringList normalizeTags(const QStringList &tags);

    QString title() const;
    QString preview() const;
    int wordCount() const;

    QByteArray toMarkdown() const;
    static bool fromMarkdown(const QByteArray &data, Entry *out, QString *error = nullptr);

    QJsonObject toJson(bool includeBody = true) const;
};
