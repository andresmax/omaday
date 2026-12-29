#pragma once

#include "vault.h"

#include <QDateTime>
#include <QEventLoopLocker>
#include <QHash>
#include <QNetworkAccessManager>
#include <QNetworkRequest>
#include <QObject>
#include <QString>
#include <QUrl>
#include <memory>

struct S3Config {
    QString endpoint;
    QString bucket;
    QString region = "auto";
    QString prefix = "omaday/";
    bool pathStyle = true;
    QString accessKeyId;
    QString secretAccessKey;

    bool isValid() const {
        return !endpoint.trimmed().isEmpty()
               && !bucket.trimmed().isEmpty()
               && !accessKeyId.trimmed().isEmpty()
               && !secretAccessKey.isEmpty();
    }
};

struct S3SyncStats {
    int uploaded = 0;
    int downloaded = 0;
    int conflicts = 0;
    QString lastSyncedIso;
};

namespace S3Signer {

// Builds the full request URL for a bucket-level (key empty) or object-level operation.
QUrl buildUrl(const S3Config &config, const QString &objectKey,
              const QList<QPair<QString, QString>> &queryItems = {});

// Signs a QNetworkRequest with AWS Signature Version 4 (works with Cloudflare R2,
// Backblaze B2, MinIO, AWS S3, etc.).
void signRequest(QNetworkRequest *request, const QByteArray &method, const QUrl &url,
                 const QByteArray &payload, const S3Config &config,
                 const QDateTime &utcNow = QDateTime::currentDateTimeUtc());

} // namespace S3Signer

// Asynchronous Cloudflare R2 / S3-compatible bidirectional sync engine.
// Runs off the GUI thread via Qt's async QNetworkAccessManager and holds a
// QEventLoopLocker while active so closing the window finishes in-flight uploads.
class S3Sync : public QObject {
    Q_OBJECT

public:
    explicit S3Sync(QObject *parent = nullptr);

    bool isSyncing() const { return m_syncing; }
    void startSync(Vault *vault, const S3Config &config);

signals:
    void finished(bool ok, const S3SyncStats &stats, const QString &error);

private:
    struct ObjectState {
        QString etag;
        QString localSha256;
    };

    struct PendingOp {
        enum Kind { Upload, Download, ResolveConflict };
        Kind kind;
        QString relPath; // e.g. "vault.json" or "entries/<uuid>.enc"
        QString remoteEtag;
    };

    void loadSyncState();
    void saveSyncState(const QString &isoTimestamp) const;
    void fetchRemoteList(const QString &continuationToken = {});
    void planAndExecute();
    void runNextOp();
    void finishSync(bool ok, const QString &error = {});

    QString fullRemoteKey(const QString &relPath) const;
    QString localFilePath(const QString &relPath) const;
    static QString fileSha256(const QString &path);
    static QString stripQuotes(QString etag);

    QNetworkAccessManager m_nam;
    Vault *m_vault = nullptr;
    S3Config m_config;
    bool m_syncing = false;
    std::unique_ptr<QEventLoopLocker> m_locker;

    QHash<QString, ObjectState> m_prevState;
    QHash<QString, ObjectState> m_nextState;
    QHash<QString, QString> m_remoteObjects; // relPath -> etag
    QList<PendingOp> m_ops;
    S3SyncStats m_stats;
    bool m_downloadedAny = false;
};
