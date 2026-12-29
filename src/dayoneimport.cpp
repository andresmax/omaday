#include "dayoneimport.h"

#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTimeZone>
#include <QUuid>

namespace DayOneImport {

namespace {

// Normalize a Day One 32-hex UUID (e.g. "A1B2...") into lowercase dashed UUIDv4 shape
// so re-importing the same archive cleanly deduplicates entries.
QString normalizeDayOneId(const QString &raw, const QString &fallbackSeed) {
    QString clean = raw.trimmed().toLower();
    if (const QUuid parsed = QUuid::fromString(clean); !parsed.isNull())
        return parsed.toString(QUuid::WithoutBraces);

    static const QRegularExpression hex32("^[0-9a-f]{32}$");
    if (hex32.match(clean).hasMatch()) {
        const QString dashed = clean.mid(0, 8) + "-" + clean.mid(8, 4) + "-"
                               + clean.mid(12, 4) + "-" + clean.mid(16, 4) + "-" + clean.mid(20, 12);
        if (const QUuid parsed = QUuid::fromString(dashed); !parsed.isNull())
            return parsed.toString(QUuid::WithoutBraces);
    }

    static const QUuid ns = QUuid::fromString(QStringLiteral("{6ba7b810-9dad-11d1-80b4-00c04fd430c8}"));
    return QUuid::createUuidV5(ns, fallbackSeed).toString(QUuid::WithoutBraces);
}

// Day One escapes many punctuation characters in its JSON Markdown text
// (e.g. "\.", "\-", "\!", "\(", "\)") and inserts "dayone-moment://" image stubs.
QString cleanDayOneText(QString text) {
    text.replace("\r\n", "\n");
    text.replace('\r', '\n');

    // Remove unresolvable Day One moment media placeholders cleanly.
    static const QRegularExpression momentRe(R"(\n?!\[\]\(dayone-moment://[^)]+\)\n?)");
    text.replace(momentRe, "\n");

    // Unescape Day One's backslash-escaped punctuation.
    static const QRegularExpression escapedPunct(R"(\\([.\-!()\[\]+=_{}`~>]))");
    text.replace(escapedPunct, "\\1");

    return text.trimmed();
}

QDateTime parseDayOneDate(const QString &iso, const QString &tzName) {
    if (iso.isEmpty())
        return {};
    QDateTime dt = QDateTime::fromString(iso, Qt::ISODateWithMs);
    if (!dt.isValid())
        dt = QDateTime::fromString(iso, Qt::ISODate);
    if (!dt.isValid())
        return {};
    if (!tzName.isEmpty()) {
        const QTimeZone tz(tzName.toUtf8());
        if (tz.isValid())
            return dt.toTimeZone(tz);
    }
    return dt.toLocalTime();
}

QString extractLocation(const QJsonObject &locObj) {
    if (locObj.isEmpty())
        return {};
    QStringList parts;
    const QString place = locObj.value("placeName").toString().trimmed();
    const QString city = locObj.value("localityName").toString().trimmed();
    const QString country = locObj.value("country").toString().trimmed();
    if (!place.isEmpty())
        parts.append(place);
    if (!city.isEmpty() && city.compare(place, Qt::CaseInsensitive) != 0)
        parts.append(city);
    if (parts.isEmpty() && !country.isEmpty())
        parts.append(country);
    return parts.join(", ");
}

bool readZipJsonPayloads(const QString &zipPath, QList<QByteArray> *payloadsOut, QString *error) {
    const QString bsdtar = QStandardPaths::findExecutable("bsdtar");
    if (bsdtar.isEmpty()) {
        if (error)
            *error = QStringLiteral("bsdtar is required to read Day One ZIP exports.");
        return false;
    }

    QProcess listProc;
    listProc.start(bsdtar, {"-tf", zipPath});
    if (!listProc.waitForFinished(15000) || listProc.exitCode() != 0) {
        if (error)
            *error = QStringLiteral("Could not inspect ZIP archive.");
        return false;
    }

    const QStringList archiveFiles = QString::fromUtf8(listProc.readAllStandardOutput())
                                         .split('\n', Qt::SkipEmptyParts);
    QStringList jsonEntries;
    for (QString name : archiveFiles) {
        name = name.trimmed();
        if (name.startsWith("__MACOSX/") || name.contains("/._"))
            continue;
        if (name.endsWith(".json", Qt::CaseInsensitive))
            jsonEntries.append(name);
    }
    if (jsonEntries.isEmpty()) {
        if (error)
            *error = QStringLiteral("No Day One JSON file found inside ZIP archive.");
        return false;
    }

    for (const QString &entryName : jsonEntries) {
        QProcess extractProc;
        extractProc.start(bsdtar, {"-xOf", zipPath, entryName});
        if (!extractProc.waitForFinished(30000) || extractProc.exitCode() != 0)
            continue;
        const QByteArray bytes = extractProc.readAllStandardOutput();
        if (!bytes.isEmpty())
            payloadsOut->append(bytes);
    }
    if (payloadsOut->isEmpty()) {
        if (error)
            *error = QStringLiteral("Failed to extract JSON from ZIP archive.");
        return false;
    }
    return true;
}

} // namespace

bool parseJson(const QByteArray &jsonData, QList<Entry> *entriesOut, QString *error) {
    if (!entriesOut)
        return false;
    QJsonParseError parseErr;
    const QJsonDocument doc = QJsonDocument::fromJson(jsonData, &parseErr);
    if (parseErr.error != QJsonParseError::NoError || !doc.isObject()) {
        if (error)
            *error = QStringLiteral("Not a valid Day One JSON file: %1").arg(parseErr.errorString());
        return false;
    }

    const QJsonObject root = doc.object();
    if (!root.contains("entries") || !root.value("entries").isArray()) {
        if (error)
            *error = QStringLiteral("File does not look like a Day One export (missing 'entries' array).");
        return false;
    }

    const QJsonArray arr = root.value("entries").toArray();
    for (const QJsonValue &val : arr) {
        if (!val.isObject())
            continue;
        const QJsonObject obj = val.toObject();
        const QString rawText = obj.value("text").toString();
        const QString cleanedText = cleanDayOneText(rawText);
        const QString tz = obj.value("timeZone").toString();
        const QString creationStr = obj.value("creationDate").toString();
        const QString modifiedStr = obj.value("modifiedDate").toString();

        Entry entry;
        entry.id = normalizeDayOneId(obj.value("uuid").toString(), creationStr + "|" + rawText.left(120));
        entry.created = parseDayOneDate(creationStr, tz);
        if (!entry.created.isValid())
            entry.created = QDateTime::currentDateTime();
        entry.updated = parseDayOneDate(modifiedStr, {});
        if (!entry.updated.isValid())
            entry.updated = entry.created.toUTC();
        else
            entry.updated = entry.updated.toUTC();

        entry.body = cleanedText;
        entry.location = extractLocation(obj.value("location").toObject());

        QStringList tags;
        for (const QJsonValue &t : obj.value("tags").toArray())
            tags.append(t.toString());
        if (obj.value("starred").toBool(false))
            tags.append("starred");
        entry.tags = Entry::normalizeTags(tags);
        entry.deleted = false;

        entriesOut->append(entry);
    }
    return true;
}

bool loadFile(const QString &filePath, QList<Entry> *entriesOut, QString *error) {
    if (!entriesOut)
        return false;
    if (filePath.isEmpty() || !QFileInfo::exists(filePath)) {
        if (error)
            *error = QStringLiteral("Import file does not exist.");
        return false;
    }

    QList<QByteArray> payloads;
    if (filePath.endsWith(".zip", Qt::CaseInsensitive)) {
        if (!readZipJsonPayloads(filePath, &payloads, error))
            return false;
    } else {
        QFile file(filePath);
        if (!file.open(QIODevice::ReadOnly)) {
            if (error)
                *error = QStringLiteral("Could not open file: %1").arg(file.errorString());
            return false;
        }
        payloads.append(file.readAll());
    }

    QString lastErr;
    for (const QByteArray &data : payloads) {
        QList<Entry> batch;
        QString err;
        if (parseJson(data, &batch, &err))
            entriesOut->append(batch);
        else
            lastErr = err;
    }
    if (entriesOut->isEmpty() && !lastErr.isEmpty()) {
        if (error)
            *error = lastErr;
        return false;
    }
    return true;
}

DayOneImportResult importFile(Vault *vault, const QString &filePath) {
    DayOneImportResult result;
    if (!vault || vault->isLocked()) {
        result.error = QStringLiteral("Unlock your vault before importing.");
        return result;
    }

    QList<Entry> parsed;
    if (!loadFile(filePath, &parsed, &result.error))
        return result;

    for (const Entry &entry : parsed) {
        if (vault->hasEntry(entry.id)) {
            ++result.skipped;
            continue;
        }
        QString saveErr;
        if (!vault->saveEntry(entry, &saveErr)) {
            result.error = saveErr;
            return result;
        }
        ++result.imported;
    }

    result.ok = true;
    return result;
}

} // namespace DayOneImport
