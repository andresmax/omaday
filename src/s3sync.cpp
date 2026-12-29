#include "s3sync.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMessageAuthenticationCode>
#include <QNetworkReply>
#include <QSaveFile>
#include <QUrlQuery>
#include <QXmlStreamReader>
#include <algorithm>

namespace S3Signer {

namespace {

QByteArray uriEncode(const QByteArray &input, bool encodeSlash) {
    QByteArray out;
    out.reserve(input.size() * 2);
    for (unsigned char c : input) {
        const bool unreserved = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
                                || (c >= '0' && c <= '9') || c == '_' || c == '-'
                                || c == '~' || c == '.';
        if (unreserved || (!encodeSlash && c == '/')) {
            out.append(static_cast<char>(c));
        } else {
            out.append('%');
            static constexpr char hex[] = "0123456789ABCDEF";
            out.append(hex[(c >> 4) & 0x0F]);
            out.append(hex[c & 0x0F]);
        }
    }
    return out;
}

QByteArray hmacSha256(const QByteArray &key, const QByteArray &data) {
    return QMessageAuthenticationCode::hash(data, key, QCryptographicHash::Sha256);
}

QByteArray sha256Hex(const QByteArray &data) {
    return QCryptographicHash::hash(data, QCryptographicHash::Sha256).toHex();
}

} // namespace

QUrl buildUrl(const S3Config &config, const QString &objectKey,
              const QList<QPair<QString, QString>> &queryItems) {
    QString base = config.endpoint.trimmed();
    while (base.endsWith('/'))
        base.chop(1);
    QUrl url(base);
    QString cleanKey = objectKey;
    while (cleanKey.startsWith('/'))
        cleanKey.remove(0, 1);

    if (config.pathStyle) {
        QString path = "/" + config.bucket.trimmed();
        if (!cleanKey.isEmpty())
            path += "/" + cleanKey;
        url.setPath(path);
    } else {
        url.setHost(config.bucket.trimmed() + "." + url.host());
        url.setPath("/" + cleanKey);
    }

    if (!queryItems.isEmpty()) {
        auto sorted = queryItems;
        std::sort(sorted.begin(), sorted.end(), [](const auto &a, const auto &b) {
            return a.first != b.first ? a.first < b.first : a.second < b.second;
        });
        QStringList encodedPairs;
        for (const auto &pair : sorted) {
            encodedPairs.append(QString::fromLatin1(uriEncode(pair.first.toUtf8(), true))
                                + "="
                                + QString::fromLatin1(uriEncode(pair.second.toUtf8(), true)));
        }
        url.setQuery(encodedPairs.join('&'), QUrl::StrictMode);
    }
    return url;
}

void signRequest(QNetworkRequest *request, const QByteArray &method, const QUrl &url,
                 const QByteArray &payload, const S3Config &config, const QDateTime &utcNow) {
    const QDateTime ts = utcNow.toUTC();
    const QByteArray amzDate = ts.toString("yyyyMMdd'T'HHmmss'Z'").toLatin1();
    const QByteArray dateStamp = ts.toString("yyyyMMdd").toLatin1();
    const QByteArray region = (config.region.trimmed().isEmpty() ? QStringLiteral("auto") : config.region.trimmed()).toUtf8();
    const QByteArray payloadHash = sha256Hex(payload);

    QByteArray hostHeader = url.host().toUtf8();
    if (url.port() != -1) {
        const bool defaultPort = (url.scheme() == "https" && url.port() == 443)
                                 || (url.scheme() == "http" && url.port() == 80);
        if (!defaultPort)
            hostHeader += ":" + QByteArray::number(url.port());
    }

    const QString rawPath = url.path().isEmpty() ? QStringLiteral("/") : url.path();
    const QByteArray canonicalUri = uriEncode(rawPath.toUtf8(), false);

    // Canonical query string: sorted by encoded key then value.
    const QString rawQuery = url.query(QUrl::FullyEncoded);
    QList<QPair<QByteArray, QByteArray>> queryPairs;
    if (!rawQuery.isEmpty()) {
        for (const QString &part : rawQuery.split('&', Qt::SkipEmptyParts)) {
            const qsizetype eq = part.indexOf('=');
            if (eq >= 0)
                queryPairs.append({part.left(eq).toUtf8(), part.mid(eq + 1).toUtf8()});
            else
                queryPairs.append({part.toUtf8(), QByteArray()});
        }
        std::sort(queryPairs.begin(), queryPairs.end());
    }
    QByteArray canonicalQuery;
    for (int i = 0; i < queryPairs.size(); ++i) {
        if (i > 0)
            canonicalQuery.append('&');
        canonicalQuery.append(queryPairs[i].first).append('=').append(queryPairs[i].second);
    }

    const QByteArray canonicalHeaders =
        "host:" + hostHeader + "\n"
        + "x-amz-content-sha256:" + payloadHash + "\n"
        + "x-amz-date:" + amzDate + "\n";
    const QByteArray signedHeaders = "host;x-amz-content-sha256;x-amz-date";

    const QByteArray canonicalRequest =
        method + "\n"
        + canonicalUri + "\n"
        + canonicalQuery + "\n"
        + canonicalHeaders + "\n"
        + signedHeaders + "\n"
        + payloadHash;

    const QByteArray credentialScope = dateStamp + "/" + region + "/s3/aws4_request";
    const QByteArray stringToSign =
        "AWS4-HMAC-SHA256\n"
        + amzDate + "\n"
        + credentialScope + "\n"
        + sha256Hex(canonicalRequest);

    const QByteArray kDate = hmacSha256("AWS4" + config.secretAccessKey.toUtf8(), dateStamp);
    const QByteArray kRegion = hmacSha256(kDate, region);
    const QByteArray kService = hmacSha256(kRegion, "s3");
    const QByteArray kSigning = hmacSha256(kService, "aws4_request");
    const QByteArray signature = hmacSha256(kSigning, stringToSign).toHex();

    const QByteArray authHeader =
        "AWS4-HMAC-SHA256 Credential=" + config.accessKeyId.trimmed().toUtf8() + "/" + credentialScope
        + ", SignedHeaders=" + signedHeaders
        + ", Signature=" + signature;

    request->setUrl(url);
    request->setRawHeader("Host", hostHeader);
    request->setRawHeader("x-amz-content-sha256", payloadHash);
    request->setRawHeader("x-amz-date", amzDate);
    request->setRawHeader("Authorization", authHeader);
}

} // namespace S3Signer

namespace {

bool writeAtomicBytes(const QString &path, const QByteArray &data, QString *error) {
    QDir().mkpath(QFileInfo(path).absolutePath());
    QSaveFile file(path);
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly)) {
        if (error)
            *error = file.errorString();
        return false;
    }
    if (file.write(data) != data.size() || !file.commit()) {
        if (error)
            *error = file.errorString();
        return false;
    }
    return true;
}

bool vaultJsonEncryptedFlag(const QByteArray &data, bool *encryptedOut) {
    const QJsonDocument doc = QJsonDocument::fromJson(data);
    if (!doc.isObject())
        return false;
    *encryptedOut = doc.object().value("encrypted").toBool(false);
    return true;
}

} // namespace

S3Sync::S3Sync(QObject *parent) : QObject(parent) {}

QString S3Sync::stripQuotes(QString etag) {
    etag = etag.trimmed();
    if (etag.startsWith('"') && etag.endsWith('"') && etag.size() >= 2)
        etag = etag.mid(1, etag.size() - 2);
    return etag;
}

QString S3Sync::fileSha256(const QString &path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return {};
    QCryptographicHash hash(QCryptographicHash::Sha256);
    hash.addData(&file);
    return QString::fromLatin1(hash.result().toHex());
}

QString S3Sync::fullRemoteKey(const QString &relPath) const {
    QString p = m_config.prefix.trimmed();
    while (p.startsWith('/'))
        p.remove(0, 1);
    if (!p.isEmpty() && !p.endsWith('/'))
        p += '/';
    return p + relPath;
}

QString S3Sync::localFilePath(const QString &relPath) const {
    return m_vault->directory() + "/" + relPath;
}

void S3Sync::loadSyncState() {
    m_prevState.clear();
    QFile file(m_vault->directory() + "/sync-state.json");
    if (!file.open(QIODevice::ReadOnly))
        return;
    const QJsonObject root = QJsonDocument::fromJson(file.readAll()).object();
    const QJsonObject objects = root.value("objects").toObject();
    for (auto it = objects.begin(); it != objects.end(); ++it) {
        const QJsonObject obj = it.value().toObject();
        m_prevState.insert(it.key(), ObjectState{
            obj.value("etag").toString(),
            obj.value("localSha256").toString(),
        });
    }
}

void S3Sync::saveSyncState(const QString &isoTimestamp) const {
    QJsonObject objects;
    for (auto it = m_nextState.begin(); it != m_nextState.end(); ++it) {
        QJsonObject obj;
        obj.insert("etag", it.value().etag);
        obj.insert("localSha256", it.value().localSha256);
        objects.insert(it.key(), obj);
    }
    QJsonObject root;
    root.insert("version", 1);
    root.insert("lastSyncedIso", isoTimestamp);
    root.insert("objects", objects);
    writeAtomicBytes(m_vault->directory() + "/sync-state.json",
                     QJsonDocument(root).toJson(QJsonDocument::Indented), nullptr);
}

void S3Sync::startSync(Vault *vault, const S3Config &config) {
    if (m_syncing)
        return;
    if (!vault || !config.isValid()) {
        emit finished(false, {}, QStringLiteral("Invalid S3/R2 configuration."));
        return;
    }

    m_vault = vault;
    m_config = config;
    m_syncing = true;
    m_locker = std::make_unique<QEventLoopLocker>();
    m_remoteObjects.clear();
    m_ops.clear();
    m_stats = S3SyncStats{};
    m_downloadedAny = false;

    loadSyncState();
    m_nextState = m_prevState;
    fetchRemoteList();
}

void S3Sync::fetchRemoteList(const QString &continuationToken) {
    QList<QPair<QString, QString>> query{{"list-type", "2"}};
    QString prefix = m_config.prefix.trimmed();
    while (prefix.startsWith('/'))
        prefix.remove(0, 1);
    if (!prefix.isEmpty() && !prefix.endsWith('/'))
        prefix += '/';
    if (!prefix.isEmpty())
        query.append({"prefix", prefix});
    if (!continuationToken.isEmpty())
        query.append({"continuation-token", continuationToken});

    const QUrl url = S3Signer::buildUrl(m_config, {}, query);
    QNetworkRequest req;
    req.setTransferTimeout(20000);
    S3Signer::signRequest(&req, "GET", url, {}, m_config);

    QNetworkReply *reply = m_nam.get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply, prefix] {
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray body = reply->readAll();
        if (reply->error() != QNetworkReply::NoError || status >= 400) {
            finishSync(false, QStringLiteral("R2 list failed (%1): %2")
                                  .arg(status > 0 ? QString::number(status) : QStringLiteral("network"),
                                       reply->errorString()));
            return;
        }

        bool truncated = false;
        QString nextToken;
        QString curKey;
        QString curEtag;

        QXmlStreamReader xml(body);
        while (!xml.atEnd()) {
            xml.readNext();
            if (xml.isStartElement()) {
                const QStringView name = xml.name();
                if (name == u"IsTruncated") {
                    truncated = (xml.readElementText().trimmed().toLower() == "true");
                } else if (name == u"NextContinuationToken") {
                    nextToken = xml.readElementText().trimmed();
                } else if (name == u"Contents") {
                    curKey.clear();
                    curEtag.clear();
                } else if (name == u"Key") {
                    curKey = xml.readElementText();
                } else if (name == u"ETag") {
                    curEtag = stripQuotes(xml.readElementText());
                }
            } else if (xml.isEndElement() && xml.name() == u"Contents") {
                if (!curKey.isEmpty() && curKey.startsWith(prefix)) {
                    const QString rel = curKey.mid(prefix.size());
                    if (rel == "vault.json" || rel.startsWith("entries/"))
                        m_remoteObjects.insert(rel, curEtag);
                }
            }
        }

        if (xml.hasError()) {
            finishSync(false, QStringLiteral("Invalid R2 XML response: %1").arg(xml.errorString()));
            return;
        }

        if (truncated && !nextToken.isEmpty()) {
            fetchRemoteList(nextToken);
            return;
        }

        planAndExecute();
    });
}

void S3Sync::planAndExecute() {
    QHash<QString, QString> localObjects; // relPath -> sha256
    const QString metaPath = localFilePath("vault.json");
    if (QFileInfo::exists(metaPath))
        localObjects.insert("vault.json", fileSha256(metaPath));

    const QDir entriesDir(m_vault->entriesDirectory());
    for (const QFileInfo &info : entriesDir.entryInfoList({"*.md", "*.enc"}, QDir::Files)) {
        const QString rel = "entries/" + info.fileName();
        localObjects.insert(rel, fileSha256(info.filePath()));
    }

    // Reconcile vault.json first, then entries/*.
    QStringList allPaths;
    if (localObjects.contains("vault.json") || m_remoteObjects.contains("vault.json"))
        allPaths.append("vault.json");

    QSet<QString> entrySet;
    for (auto it = localObjects.begin(); it != localObjects.end(); ++it)
        if (it.key() != "vault.json")
            entrySet.insert(it.key());
    for (auto it = m_remoteObjects.begin(); it != m_remoteObjects.end(); ++it)
        if (it.key() != "vault.json")
            entrySet.insert(it.key());
    QStringList sortedEntries = entrySet.values();
    sortedEntries.sort();
    allPaths.append(sortedEntries);

    const bool localHasEntries = localObjects.size() > (localObjects.contains("vault.json") ? 1 : 0);

    for (const QString &rel : allPaths) {
        const bool hasLocal = localObjects.contains(rel);
        const bool hasRemote = m_remoteObjects.contains(rel);
        const QString localSha = localObjects.value(rel);
        const QString remoteEtag = m_remoteObjects.value(rel);
        const ObjectState prev = m_prevState.value(rel);

        if (hasLocal && !hasRemote) {
            m_ops.append(PendingOp{PendingOp::Upload, rel, {}});
        } else if (!hasLocal && hasRemote) {
            m_ops.append(PendingOp{PendingOp::Download, rel, remoteEtag});
        } else if (hasLocal && hasRemote) {
            const bool remoteChanged = (remoteEtag != prev.etag);
            const bool localChanged = (localSha != prev.localSha256);

            if (!remoteChanged && !localChanged)
                continue;
            if (localChanged && !remoteChanged) {
                m_ops.append(PendingOp{PendingOp::Upload, rel, remoteEtag});
            } else if (!localChanged && remoteChanged) {
                m_ops.append(PendingOp{PendingOp::Download, rel, remoteEtag});
            } else {
                // First sync on a fresh machine (no local entries yet) should adopt remote vault.json.
                if (rel == "vault.json" && !localHasEntries && prev.etag.isEmpty()) {
                    m_ops.append(PendingOp{PendingOp::Download, rel, remoteEtag});
                } else {
                    m_ops.append(PendingOp{PendingOp::ResolveConflict, rel, remoteEtag});
                }
            }
        }
    }

    runNextOp();
}

void S3Sync::runNextOp() {
    if (m_ops.isEmpty()) {
        const QString nowIso = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
        m_stats.lastSyncedIso = nowIso;
        saveSyncState(nowIso);
        if (m_downloadedAny)
            m_vault->reloadFromDisk();
        finishSync(true);
        return;
    }

    const PendingOp op = m_ops.takeFirst();
    const QUrl url = S3Signer::buildUrl(m_config, fullRemoteKey(op.relPath));

    if (op.kind == PendingOp::Upload) {
        QFile file(localFilePath(op.relPath));
        if (!file.open(QIODevice::ReadOnly)) {
            finishSync(false, QStringLiteral("Cannot read %1 for upload").arg(op.relPath));
            return;
        }
        const QByteArray payload = file.readAll();
        const QString sha = QString::fromLatin1(QCryptographicHash::hash(payload, QCryptographicHash::Sha256).toHex());

        QNetworkRequest req;
        req.setTransferTimeout(30000);
        req.setHeader(QNetworkRequest::ContentTypeHeader,
                      op.relPath.endsWith(".json") ? "application/json"
                      : op.relPath.endsWith(".md") ? "text/markdown; charset=utf-8"
                                                   : "application/octet-stream");
        S3Signer::signRequest(&req, "PUT", url, payload, m_config);

        QNetworkReply *reply = m_nam.put(req, payload);
        connect(reply, &QNetworkReply::finished, this, [this, reply, op, sha] {
            reply->deleteLater();
            const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if (reply->error() != QNetworkReply::NoError || status >= 400) {
                finishSync(false, QStringLiteral("Upload failed for %1 (%2): %3")
                                      .arg(op.relPath, QString::number(status), reply->errorString()));
                return;
            }
            const QString etag = stripQuotes(QString::fromLatin1(reply->rawHeader("ETag")));
            m_nextState.insert(op.relPath, ObjectState{etag, sha});
            ++m_stats.uploaded;
            runNextOp();
        });
        return;
    }

    // Download or ResolveConflict both start with GET.
    QNetworkRequest req;
    req.setTransferTimeout(30000);
    S3Signer::signRequest(&req, "GET", url, {}, m_config);

    QNetworkReply *reply = m_nam.get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply, op] {
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray remoteBytes = reply->readAll();
        if (reply->error() != QNetworkReply::NoError || status >= 400) {
            finishSync(false, QStringLiteral("Download failed for %1 (%2): %3")
                                  .arg(op.relPath, QString::number(status), reply->errorString()));
            return;
        }
        const QString etag = stripQuotes(QString::fromLatin1(reply->rawHeader("ETag")));
        const QString effectiveEtag = etag.isEmpty() ? op.remoteEtag : etag;
        const QString remoteSha = QString::fromLatin1(
            QCryptographicHash::hash(remoteBytes, QCryptographicHash::Sha256).toHex());

        if (op.kind == PendingOp::Download) {
            // Guard against mixing encrypted and unencrypted vaults unexpectedly.
            if (op.relPath == "vault.json" && QFileInfo::exists(localFilePath("vault.json"))
                && !m_vault->allEntriesIncludingDeleted().isEmpty()) {
                QFile localMeta(localFilePath("vault.json"));
                bool localEnc = false, remoteEnc = false;
                if (localMeta.open(QIODevice::ReadOnly)
                    && vaultJsonEncryptedFlag(localMeta.readAll(), &localEnc)
                    && vaultJsonEncryptedFlag(remoteBytes, &remoteEnc)
                    && localEnc != remoteEnc) {
                    finishSync(false, QStringLiteral("Remote vault encryption mode differs from local vault."));
                    return;
                }
            }

            QString writeErr;
            if (!writeAtomicBytes(localFilePath(op.relPath), remoteBytes, &writeErr)) {
                finishSync(false, QStringLiteral("Failed to write %1: %2").arg(op.relPath, writeErr));
                return;
            }
            m_nextState.insert(op.relPath, ObjectState{effectiveEtag, remoteSha});
            ++m_stats.downloaded;
            m_downloadedAny = true;
            runNextOp();
            return;
        }

        // ResolveConflict: check if identical bytes first.
        const QString localPath = localFilePath(op.relPath);
        const QString localSha = fileSha256(localPath);
        if (localSha == remoteSha) {
            m_nextState.insert(op.relPath, ObjectState{effectiveEtag, localSha});
            runNextOp();
            return;
        }

        if (op.relPath == "vault.json") {
            bool localEnc = false, remoteEnc = false;
            QFile localMeta(localPath);
            if (localMeta.open(QIODevice::ReadOnly)
                && vaultJsonEncryptedFlag(localMeta.readAll(), &localEnc)
                && vaultJsonEncryptedFlag(remoteBytes, &remoteEnc)
                && localEnc != remoteEnc) {
                finishSync(false, QStringLiteral("Remote vault encryption mode differs from local vault."));
                return;
            }
            // Prefer uploading local vault.json when both sides have same encryption mode.
            m_ops.prepend(PendingOp{PendingOp::Upload, op.relPath, effectiveEtag});
            runNextOp();
            return;
        }

        // Preserve both versions for entry conflicts:
        // If unencrypted .md, parse remote and save as a new conflict entry;
        // if encrypted or unreadable, preserve raw remote copy in conflicts/ and upload local.
        if (op.relPath.endsWith(".md")) {
            Entry remoteEntry;
            if (Entry::fromMarkdown(remoteBytes, &remoteEntry)) {
                QStringList tags = remoteEntry.tags;
                tags.append("conflict");
                const Entry copy = m_vault->createEntry(
                    remoteEntry.body, tags, remoteEntry.location, remoteEntry.created);
                if (!copy.id.isEmpty())
                    m_ops.append(PendingOp{PendingOp::Upload, "entries/" + copy.id + ".md", {}});
            }
        } else {
            const QString stamp = QDateTime::currentDateTimeUtc().toString("yyyyMMdd-HHmmss");
            const QString conflictPath = m_vault->directory() + "/conflicts/"
                                         + QFileInfo(op.relPath).fileName() + "." + stamp;
            writeAtomicBytes(conflictPath, remoteBytes, nullptr);
        }
        ++m_stats.conflicts;
        // Now upload our local version so remote converges cleanly.
        m_ops.prepend(PendingOp{PendingOp::Upload, op.relPath, effectiveEtag});
        runNextOp();
    });
}

void S3Sync::finishSync(bool ok, const QString &error) {
    m_syncing = false;
    m_locker.reset();
    emit finished(ok, m_stats, error);
}
