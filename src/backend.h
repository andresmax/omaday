#pragma once

#include "entry.h"
#include "filepicker.h"
#include "keyring.h"
#include "s3sync.h"
#include "theme.h"
#include "vault.h"

#include <QDateTime>
#include <QObject>
#include <QQuickTextDocument>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <memory>

class Backend : public QObject {
    Q_OBJECT

    Q_PROPERTY(QVariantList entries READ entries NOTIFY entriesChanged)
    Q_PROPERTY(QStringList allTags READ allTags NOTIFY entriesChanged)
    Q_PROPERTY(int totalEntryCount READ totalEntryCount NOTIFY entriesChanged)
    Q_PROPERTY(int filteredEntryCount READ filteredEntryCount NOTIFY entriesChanged)

    Q_PROPERTY(QString selectedEntryId READ selectedEntryId NOTIFY selectionChanged)
    Q_PROPERTY(bool hasSelectedEntry READ hasSelectedEntry NOTIFY selectionChanged)
    Q_PROPERTY(QString currentBody READ currentBody NOTIFY selectionChanged)
    Q_PROPERTY(QString currentLocation READ currentLocation NOTIFY selectionChanged)
    Q_PROPERTY(QStringList currentTags READ currentTags NOTIFY selectionChanged)
    Q_PROPERTY(QString currentDateText READ currentDateText NOTIFY selectionChanged)
    Q_PROPERTY(QString currentTimeText READ currentTimeText NOTIFY selectionChanged)
    Q_PROPERTY(QDateTime currentCreated READ currentCreated NOTIFY selectionChanged)
    Q_PROPERTY(int currentWordCount READ currentWordCount NOTIFY currentStatsChanged)

    Q_PROPERTY(QString searchQuery READ searchQuery WRITE setSearchQuery NOTIFY filterChanged)
    Q_PROPERTY(QString activeTag READ activeTag WRITE setActiveTag NOTIFY filterChanged)
    Q_PROPERTY(bool sidebarVisible READ sidebarVisible WRITE setSidebarVisible NOTIFY uiConfigChanged)

    Q_PROPERTY(bool encrypted READ encrypted NOTIFY vaultStateChanged)
    Q_PROPERTY(bool locked READ locked NOTIFY vaultStateChanged)
    Q_PROPERTY(bool writtenToday READ writtenToday NOTIFY entriesChanged)
    Q_PROPERTY(int streak READ streak NOTIFY entriesChanged)
    Q_PROPERTY(QString vaultPath READ vaultPath NOTIFY vaultStateChanged)

    Q_PROPERTY(QString saveState READ saveState NOTIFY saveStateChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY errorChanged)

    // Cloudflare R2 / S3-compatible sync configuration & status.
    Q_PROPERTY(bool syncConfigured READ syncConfigured NOTIFY syncConfigChanged)
    Q_PROPERTY(bool syncing READ syncing NOTIFY syncStateChanged)
    Q_PROPERTY(QString syncState READ syncState NOTIFY syncStateChanged)
    Q_PROPERTY(QString syncError READ syncError NOTIFY syncStateChanged)
    Q_PROPERTY(QString lastSyncedIso READ lastSyncedIso NOTIFY syncStateChanged)
    Q_PROPERTY(QString r2Endpoint READ r2Endpoint NOTIFY syncConfigChanged)
    Q_PROPERTY(QString r2Bucket READ r2Bucket NOTIFY syncConfigChanged)
    Q_PROPERTY(QString r2Region READ r2Region NOTIFY syncConfigChanged)
    Q_PROPERTY(QString r2Prefix READ r2Prefix NOTIFY syncConfigChanged)
    Q_PROPERTY(bool r2PathStyle READ r2PathStyle NOTIFY syncConfigChanged)
    Q_PROPERTY(bool r2AutoSync READ r2AutoSync NOTIFY syncConfigChanged)
    Q_PROPERTY(QString r2AccessKeyId READ r2AccessKeyId NOTIFY syncConfigChanged)
    Q_PROPERTY(bool r2HasSecretKey READ r2HasSecretKey NOTIFY syncConfigChanged)

    // Importers (Day One JSON / ZIP).
    Q_PROPERTY(bool importing READ importing NOTIFY importStateChanged)
    Q_PROPERTY(QString importStatus READ importStatus NOTIFY importStateChanged)
    Q_PROPERTY(bool importError READ importError NOTIFY importStateChanged)

public:
    explicit Backend(const QString &vaultPath = {}, const QString &configPath = {},
                     Keyring *keyring = nullptr, const Theme *theme = nullptr,
                     FilePicker *filePicker = nullptr, QObject *parent = nullptr);
    ~Backend() override;

    Vault *vault() { return &m_vault; }
    Keyring *keyring() { return m_keyring; }

    QVariantList entries() const { return m_filteredEntries; }
    QStringList allTags() const;
    int totalEntryCount() const { return m_allEntries.size(); }
    int filteredEntryCount() const { return m_filteredEntries.size(); }

    QString selectedEntryId() const { return m_selectedId; }
    bool hasSelectedEntry() const { return !m_selectedId.isEmpty() && !m_vault.isLocked(); }
    QString currentBody() const { return m_current.body; }
    QString currentLocation() const { return m_current.location; }
    QStringList currentTags() const { return m_current.tags; }
    QString currentDateText() const;
    QString currentTimeText() const;
    QDateTime currentCreated() const { return m_current.created; }
    int currentWordCount() const { return m_current.wordCount(); }

    QString searchQuery() const { return m_searchQuery; }
    void setSearchQuery(const QString &query);

    QString activeTag() const { return m_activeTag; }
    void setActiveTag(const QString &tag);

    bool sidebarVisible() const { return m_sidebarVisible; }
    void setSidebarVisible(bool visible);

    bool encrypted() const { return m_vault.isEncrypted(); }
    bool locked() const { return m_vault.isLocked(); }
    bool writtenToday() const { return !m_vault.isLocked() && m_vault.writtenToday(); }
    int streak() const { return m_vault.isLocked() ? 0 : m_vault.currentStreak(); }
    QString vaultPath() const { return m_vault.directory(); }

    QString saveState() const { return m_saveState; }
    QString errorMessage() const { return m_errorMessage; }

    bool syncConfigured() const;
    bool syncing() const { return m_syncing; }
    QString syncState() const { return m_syncState; }
    QString syncError() const { return m_syncError; }
    QString lastSyncedIso() const { return m_lastSyncedIso; }
    QString r2Endpoint() const { return m_r2Endpoint; }
    QString r2Bucket() const { return m_r2Bucket; }
    QString r2Region() const { return m_r2Region; }
    QString r2Prefix() const { return m_r2Prefix; }
    bool r2PathStyle() const { return m_r2PathStyle; }
    bool r2AutoSync() const { return m_r2AutoSync; }
    QString r2AccessKeyId() const { return m_r2AccessKeyId; }
    bool r2HasSecretKey() const { return m_r2HasSecretKey; }

    bool importing() const { return m_importing; }
    QString importStatus() const { return m_importStatus; }
    bool importError() const { return m_importError; }

    Q_INVOKABLE void newEntry();
    Q_INVOKABLE void selectEntry(const QString &id);
    Q_INVOKABLE void selectRelative(int delta);
    Q_INVOKABLE void updateCurrentBody(const QString &rawText);
    Q_INVOKABLE void updateCurrentLocation(const QString &location);
    Q_INVOKABLE bool updateCurrentDate(int year, int month, int day);
    Q_INVOKABLE bool updateCurrentDateTime(const QString &dateStr, const QString &timeStr);
    Q_INVOKABLE void addTagToCurrent(const QString &tag);
    Q_INVOKABLE void removeTagFromCurrent(const QString &tag);
    Q_INVOKABLE void deleteEntry(const QString &id);
    Q_INVOKABLE void deleteCurrentEntry();
    Q_INVOKABLE void flushPendingSave();

    Q_INVOKABLE bool unlockVault(const QString &passphrase);
    Q_INVOKABLE void lockVault();
    Q_INVOKABLE bool enableEncryption(const QString &passphrase);
    Q_INVOKABLE bool disableEncryption(const QString &currentPassphrase);
    Q_INVOKABLE bool changePassphrase(const QString &currentPassphrase, const QString &newPassphrase);

    Q_INVOKABLE void saveR2Settings(const QString &endpoint, const QString &bucket,
                                    const QString &region, const QString &prefix,
                                    bool pathStyle, bool autoSync,
                                    const QString &accessKeyId, const QString &secretAccessKey);
    Q_INVOKABLE void clearR2Credentials();
    Q_INVOKABLE void syncNow();
    Q_INVOKABLE void pickDayOneImport();
    Q_INVOKABLE void importDayOneFile(const QString &filePath);

    Q_INVOKABLE void attachHighlighter(QQuickTextDocument *doc);
    Q_INVOKABLE QString extractRawText(QQuickTextDocument *doc) const;
    Q_INVOKABLE void clearError();
    void refreshLocaleFormatting();

    static QString defaultConfigPath();

signals:
    void entriesChanged();
    void selectionChanged();
    void currentStatsChanged();
    void filterChanged();
    void uiConfigChanged();
    void vaultStateChanged();
    void saveStateChanged();
    void errorChanged();
    void syncConfigChanged();
    void syncStateChanged();
    void importStateChanged();
    void focusEditorRequested();

private:
    void loadConfig();
    void saveConfig() const;
    void refreshEntries();
    void rebuildFilteredList();
    void setError(const QString &message);
    void scheduleSave();
    void commitCurrentSave();

    std::unique_ptr<Keyring> m_ownedKeyring;
    Keyring *m_keyring = nullptr;
    std::unique_ptr<FilePicker> m_ownedFilePicker;
    FilePicker *m_filePicker = nullptr;
    const Theme *m_theme = nullptr;
    QString m_configPath;
    Vault m_vault;

    QList<Entry> m_allEntries;
    QVariantList m_filteredEntries;
    QString m_selectedId;
    Entry m_current;
    bool m_dirty = false;
    QTimer m_saveDebounce;

    QString m_searchQuery;
    QString m_activeTag;
    bool m_sidebarVisible = true;
    QString m_saveState = "idle";
    QString m_errorMessage;

    // R2 / S3 settings.
    QString m_r2Endpoint;
    QString m_r2Bucket;
    QString m_r2Region = "auto";
    QString m_r2Prefix = "omaday/";
    bool m_r2PathStyle = true;
    bool m_r2AutoSync = false;
    QString m_r2AccessKeyId;
    bool m_r2HasSecretKey = false;

    bool m_syncing = false;
    QString m_syncState = "idle";
    QString m_syncError;
    QString m_lastSyncedIso;
    S3Sync m_s3Sync;
    QTimer m_autoSyncDebounce;

    bool m_importing = false;
    QString m_importStatus;
    bool m_importError = false;
};
