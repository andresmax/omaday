#include "entry.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QSet>
#include <QUuid>

namespace {

QString jsonString(const QString &value) {
    // Wrap in a single-element JSON array so QJsonDocument handles every escape.
    const QByteArray encoded = QJsonDocument(QJsonArray{value}).toJson(QJsonDocument::Compact);
    return QString::fromUtf8(encoded.mid(1, encoded.size() - 2));
}

bool parseJsonScalar(const QString &raw, QJsonValue *out) {
    const QByteArray wrapped = "[" + raw.trimmed().toUtf8() + "]";
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(wrapped, &err);
    if (err.error != QJsonParseError::NoError || !doc.isArray() || doc.array().size() != 1)
        return false;
    *out = doc.array().at(0);
    return true;
}

} // namespace

Entry Entry::createNew(const QString &body, const QStringList &tags,
                       const QString &location, const QDateTime &created) {
    Entry entry;
    entry.id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    const QDateTime now = QDateTime::currentDateTime();
    entry.created = created.isValid() ? created : now;
    entry.updated = QDateTime::currentDateTimeUtc();
    entry.location = location.trimmed();
    entry.tags = normalizeTags(tags);
    entry.body = body;
    entry.deleted = false;
    return entry;
}

QStringList Entry::normalizeTags(const QStringList &tags) {
    QStringList result;
    QSet<QString> seen;
    for (QString tag : tags) {
        tag = tag.trimmed();
        while (tag.startsWith('#'))
            tag.remove(0, 1);
        tag = tag.trimmed();
        if (tag.isEmpty())
            continue;
        const QString lower = tag.toLower();
        if (!seen.contains(lower)) {
            seen.insert(lower);
            result.append(tag);
        }
    }
    return result;
}

QString Entry::title() const {
    const QStringList lines = body.split('\n');
    for (QString line : lines) {
        line = line.trimmed();
        if (line.isEmpty())
            continue;
        while (line.startsWith('#'))
            line.remove(0, 1);
        line = line.trimmed();
        if (!line.isEmpty())
            return line.left(120);
    }
    return {};
}

QString Entry::preview() const {
    const QStringList lines = body.split('\n');
    bool skippedFirst = false;
    QStringList parts;
    for (QString line : lines) {
        line = line.trimmed();
        if (line.isEmpty())
            continue;
        if (!skippedFirst) {
            skippedFirst = true;
            continue;
        }
        parts.append(line);
        if (parts.join(' ').size() > 260)
            break;
    }
    QString joined = parts.join(' ');
    if (joined.size() > 260) {
        qsizetype cut = joined.lastIndexOf(' ', 259);
        if (cut < 120)
            cut = 259;
        joined = joined.left(cut).trimmed() + QStringLiteral("…");
    }
    return joined;
}

int Entry::wordCount() const {
    static const QRegularExpression wordRe("\\S+");
    int count = 0;
    for (auto it = wordRe.globalMatch(body); it.hasNext(); it.next())
        ++count;
    return count;
}

QByteArray Entry::toMarkdown() const {
    QJsonArray tagArray;
    for (const QString &t : normalizeTags(tags))
        tagArray.append(t);
    const QString tagsJson = QString::fromUtf8(QJsonDocument(tagArray).toJson(QJsonDocument::Compact));

    QString out;
    out += "---\n";
    out += "id: " + jsonString(id) + "\n";
    out += "created: " + jsonString(created.toString(Qt::ISODate)) + "\n";
    out += "updated: " + jsonString(updated.toUTC().toString(Qt::ISODateWithMs)) + "\n";
    out += "location: " + jsonString(location) + "\n";
    out += "tags: " + tagsJson + "\n";
    out += "deleted: " + QString(deleted ? "true" : "false") + "\n";
    out += "---\n";
    out += body;
    return out.toUtf8();
}

bool Entry::fromMarkdown(const QByteArray &data, Entry *out, QString *error) {
    if (!out)
        return false;
    const QString text = QString::fromUtf8(data);
    if (!text.startsWith("---\n")) {
        if (error)
            *error = "Missing entry frontmatter";
        return false;
    }
    const qsizetype end = text.indexOf("\n---\n", 4);
    qsizetype bodyStart = -1;
    qsizetype headerEnd = end;
    if (end >= 0) {
        bodyStart = end + 5;
    } else if (text.endsWith("\n---")) {
        headerEnd = text.size() - 4;
        bodyStart = text.size();
    } else {
        if (error)
            *error = "Unterminated entry frontmatter";
        return false;
    }

    Entry entry;
    const QString header = text.mid(4, headerEnd - 4);
    for (const QString &line : header.split('\n')) {
        const qsizetype colon = line.indexOf(':');
        if (colon <= 0)
            continue;
        const QString key = line.left(colon).trimmed();
        const QString rawVal = line.mid(colon + 1).trimmed();

        QJsonValue val;
        if (!parseJsonScalar(rawVal, &val)) {
            // Accept unquoted plain values as a fallback for hand-edited .md files.
            val = rawVal;
        }
        if (key == "id") {
            entry.id = val.toString().trimmed();
        } else if (key == "created") {
            entry.created = QDateTime::fromString(val.toString(), Qt::ISODateWithMs);
            if (!entry.created.isValid())
                entry.created = QDateTime::fromString(val.toString(), Qt::ISODate);
        } else if (key == "updated") {
            entry.updated = QDateTime::fromString(val.toString(), Qt::ISODateWithMs);
            if (!entry.updated.isValid())
                entry.updated = QDateTime::fromString(val.toString(), Qt::ISODate);
        } else if (key == "location") {
            entry.location = val.toString();
        } else if (key == "tags") {
            QStringList parsedTags;
            if (val.isArray()) {
                for (const QJsonValue &item : val.toArray())
                    parsedTags.append(item.toString());
            } else if (!val.toString().isEmpty()) {
                parsedTags = val.toString().split(',', Qt::SkipEmptyParts);
            }
            entry.tags = normalizeTags(parsedTags);
        } else if (key == "deleted") {
            entry.deleted = val.isBool() ? val.toBool() : (val.toString().toLower() == "true");
        }
    }

    if (entry.id.isEmpty()) {
        if (error)
            *error = "Entry frontmatter missing id";
        return false;
    }
    if (!entry.created.isValid())
        entry.created = QDateTime::currentDateTime();
    if (!entry.updated.isValid())
        entry.updated = entry.created.toUTC();

    entry.body = text.mid(bodyStart);
    *out = entry;
    return true;
}

QJsonObject Entry::toJson(bool includeBody) const {
    QJsonObject obj;
    obj.insert("id", id);
    obj.insert("created", created.toString(Qt::ISODate));
    obj.insert("updated", updated.toUTC().toString(Qt::ISODateWithMs));
    obj.insert("location", location);
    QJsonArray tagArr;
    for (const QString &t : tags)
        tagArr.append(t);
    obj.insert("tags", tagArr);
    obj.insert("title", title());
    obj.insert("preview", preview());
    obj.insert("wordCount", wordCount());
    obj.insert("deleted", deleted);
    if (includeBody)
        obj.insert("body", body);
    return obj;
}
