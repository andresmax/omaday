#pragma once

#include "crypto.h"
#include "entry.h"
#include "keyring.h"

#include <QFileSystemWatcher>
#include <QList>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>

class Vault : public QObject {
    Q_OBJECT

public:
    explicit Vault(Keyring *keyring, QObject *parent = nullptr);
    ~Vault() override;

    static QString defaultVaultPath();

    void setKdfParams(const Crypto::KdfParams &params) { m_kdfParams = params; }
    void setWatchDirectory(bool watch) { m_watchDirectory = watch; }
    void setUseSessionKeyring(bool use) { m_useSessionKeyring = use; }

    bool open(const QString &directory, QString *error = nullptr);
    bool reloadFromDisk(QString *error = nullptr);

    QString directory() const { return m_directory; }
    QString entriesDirectory() const { return m_directory + "/entries"; }
    QString vaultId() const { return m_vaultId; }
    bool isEncrypted() const { return m_encrypted; }
    bool isLocked() const { return m_encrypted && m_masterKey.isEmpty(); }

    bool unlock(const QString &passphrase, bool rememberInSession = true, QString *error = nullptr);

public slots:
    void lock();

public:
    bool enableEncryption(const QString &passphrase, bool rememberInSession = true, QString *error = nullptr);
    bool disableEncryption(const QString &currentPassphrase, QString *error = nullptr);
    bool changePassphrase(const QString &currentPassphrase, const QString &newPassphrase, QString *error = nullptr);

    // Active (non-deleted) entries sorted newest created-date first.
    QList<Entry> entries() const;
    // Includes deleted tombstones, needed by sync.
    QList<Entry> allEntriesIncludingDeleted() const;
    bool hasEntry(const QString &id) const;
    Entry entry(const QString &id) const;

    Entry createEntry(const QString &body = {}, const QStringList &tags = {},
                      const QString &location = {}, const QDateTime &created = {}, QString *error = nullptr);
    bool saveEntry(const Entry &entry, QString *error = nullptr);
    bool deleteEntry(const QString &id, QString *error = nullptr);

    // Appends to the newest entry created today, or creates a new entry if none exists today.
    Entry appendOrCreateToday(const QString &text, const QStringList &tags = {},
                              const QString &location = {}, bool forceNew = false, QString *error = nullptr);

    bool writtenToday() const;
    int currentStreak() const;
    QStringList allTags() const;

    QString entryFilePath(const QString &id) const;
    QByteArray readRawEntryFile(const QString &id) const;

    // Watch system lock/sleep signals to lock encrypted vaults automatically.
    void enableScreenLockWatcher();

signals:
    void entriesChanged();
    void lockStateChanged();

private:
    bool loadMetadata(QString *error);
    bool writeMetadata(QString *error) const;
    bool loadEntries(QString *error);
    bool writeEntryFile(const Entry &entry, QString *error);
    QByteArray unwrapKey(const QString &passphrase, QString *error) const;
    void rearmWatcher();

    Keyring *m_keyring = nullptr;
    QString m_directory;
    QString m_vaultId;
    bool m_encrypted = false;
    QByteArray m_salt;
    QByteArray m_wrappedKey;
    Crypto::KdfParams m_kdfParams = Crypto::KdfParams::standard();
    Crypto::KdfParams m_storedKdfParams = Crypto::KdfParams::standard();
    QByteArray m_masterKey;

    QHash<QString, Entry> m_entries;
    QFileSystemWatcher m_watcher;
    QTimer m_reloadDebounce;
    bool m_watchDirectory = true;
    bool m_useSessionKeyring = true;
    bool m_ignoreWatcher = false;
};
