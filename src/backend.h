#pragma once

#include "entry.h"
#include "filepicker.h"
#include "gitsync.h"
#include "keyring.h"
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
    Q_PROPERTY(bool sidebarWide READ sidebarWide WRITE setSidebarWide NOTIFY uiConfigChanged)

    // Home screen: daily prompt, On This Day memories, and random archive resurfacing.
    Q_PROPERTY(bool homeOpen READ homeOpen WRITE setHomeOpen NOTIFY homeChanged)
    Q_PROPERTY(QString homeDateText READ homeDateText NOTIFY homeChanged)
    Q_PROPERTY(int firstEntryYear READ firstEntryYear NOTIFY entriesChanged)
    Q_PROPERTY(QString currentPrompt READ currentPrompt NOTIFY homeChanged)
    Q_PROPERTY(QVariantList onThisDayEntries READ onThisDayEntries NOTIFY homeChanged)
    Q_PROPERTY(bool onThisDayIsWeekFallback READ onThisDayIsWeekFallback NOTIFY homeChanged)
    Q_PROPERTY(QVariantMap archiveMemory READ archiveMemory NOTIFY homeChanged)
    Q_PROPERTY(bool hasArchiveMemory READ hasArchiveMemory NOTIFY homeChanged)

    Q_PROPERTY(bool encrypted READ encrypted NOTIFY vaultStateChanged)
    Q_PROPERTY(bool locked READ locked NOTIFY vaultStateChanged)
    Q_PROPERTY(bool writtenToday READ writtenToday NOTIFY entriesChanged)
    Q_PROPERTY(int streak READ streak NOTIFY entriesChanged)
    Q_PROPERTY(QString vaultPath READ vaultPath NOTIFY vaultStateChanged)
    Q_PROPERTY(bool isCustomVaultPath READ isCustomVaultPath NOTIFY vaultStateChanged)

    Q_PROPERTY(QString saveState READ saveState NOTIFY saveStateChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY errorChanged)

    // Sync: Synced folder (Dropbox/Syncthing/Nextcloud) & GitHub / Git private repo.
    Q_PROPERTY(bool syncConfigured READ syncConfigured NOTIFY syncConfigChanged)
    Q_PROPERTY(bool gitSyncConfigured READ gitSyncConfigured NOTIFY syncConfigChanged)
    Q_PROPERTY(bool syncing READ syncing NOTIFY syncStateChanged)
    Q_PROPERTY(bool connectingGitHub READ connectingGitHub NOTIFY syncStateChanged)
    Q_PROPERTY(QString syncState READ syncState NOTIFY syncStateChanged)
    Q_PROPERTY(QString syncError READ syncError NOTIFY syncStateChanged)
    Q_PROPERTY(QString lastSyncedIso READ lastSyncedIso NOTIFY syncStateChanged)
    Q_PROPERTY(QString gitRemoteUrl READ gitRemoteUrl NOTIFY syncConfigChanged)
    Q_PROPERTY(bool gitAutoSync READ gitAutoSync WRITE setGitAutoSync NOTIFY syncConfigChanged)
    Q_PROPERTY(bool ghAvailable READ ghAvailable NOTIFY ghAuthChanged)
    Q_PROPERTY(QString ghUser READ ghUser NOTIFY ghAuthChanged)

    // Importers (Day One JSON / ZIP).
    Q_PROPERTY(bool importing READ importing NOTIFY importStateChanged)
    Q_PROPERTY(QString importStatus READ importStatus NOTIFY importStateChanged)
    Q_PROPERTY(bool importError READ importError NOTIFY importStateChanged)

public:
    struct StartupIntent {
        enum class Kind { None, NewEntry, Gratitude, PromptIndex, RandomPrompt, CustomPrompt };
        Kind kind = Kind::None;
        int promptIndex = -1;
        QString customPrompt;
    };

    explicit Backend(const QString &vaultPath = {}, const QString &configPath = {},
                     Keyring *keyring = nullptr, const Theme *theme = nullptr,
                     FilePicker *filePicker = nullptr, QObject *parent = nullptr);
    ~Backend() override;

    void applyStartupIntent(const StartupIntent &intent);
    static QStringList promptCatalog();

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

    bool sidebarWide() const { return m_sidebarWide; }
    void setSidebarWide(bool wide);

    bool homeOpen() const { return m_homeOpen; }
    void setHomeOpen(bool open);
    QString homeDateText() const;
    int firstEntryYear() const { return m_firstEntryYear; }
    QString currentPrompt() const;
    QVariantList onThisDayEntries() const { return m_onThisDayEntries; }
    bool onThisDayIsWeekFallback() const { return m_onThisDayIsWeekFallback; }
    QVariantMap archiveMemory() const { return m_archiveMemory; }
    bool hasArchiveMemory() const { return !m_archiveMemory.isEmpty(); }

    bool encrypted() const { return m_vault.isEncrypted(); }
    bool locked() const { return m_vault.isLocked(); }
    bool writtenToday() const { return !m_vault.isLocked() && m_vault.writtenToday(); }
    int streak() const { return m_vault.isLocked() ? 0 : m_vault.currentStreak(); }
    QString vaultPath() const { return m_vault.directory(); }
    bool isCustomVaultPath() const { return !m_customVaultPath.isEmpty(); }

    QString saveState() const { return m_saveState; }
    QString errorMessage() const { return m_errorMessage; }

    bool syncConfigured() const { return gitSyncConfigured() || isCustomVaultPath(); }
    bool gitSyncConfigured() const { return !m_gitRemoteUrl.trimmed().isEmpty(); }
    bool syncing() const { return m_syncing; }
    bool connectingGitHub() const { return m_connectingGitHub; }
    QString syncState() const;
    QString syncError() const { return m_syncError; }
    QString lastSyncedIso() const { return m_lastSyncedIso; }
    QString gitRemoteUrl() const { return m_gitRemoteUrl; }
    bool gitAutoSync() const { return m_gitAutoSync; }
    void setGitAutoSync(bool enabled);
    bool ghAvailable() const { return m_ghAvailable; }
    QString ghUser() const { return m_ghUser; }

    bool importing() const { return m_importing; }
    QString importStatus() const { return m_importStatus; }
    bool importError() const { return m_importError; }

    Q_INVOKABLE void newEntry();
    Q_INVOKABLE void openHome();
    Q_INVOKABLE void shufflePrompt();
    Q_INVOKABLE void startEntryFromPrompt();
    Q_INVOKABLE void shuffleArchiveMemory();
    Q_INVOKABLE void reflectOnEntry(const QString &entryId);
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

    // Synced folder & GitHub/Git sync actions.
    Q_INVOKABLE void pickVaultFolder();
    Q_INVOKABLE bool setVaultFolder(const QString &folderPath);
    Q_INVOKABLE bool resetVaultFolder();
    Q_INVOKABLE void connectGitHub();
    Q_INVOKABLE void connectGitRemote(const QString &remoteUrl);
    Q_INVOKABLE void disconnectGitRemote();
    Q_INVOKABLE void syncNow();

    // Importers.
    Q_INVOKABLE void pickDayOneImport();
    Q_INVOKABLE void importDayOneFile(const QString &filePath);

    Q_INVOKABLE void attachHighlighter(QQuickTextDocument *doc);
    Q_INVOKABLE QString extractRawText(QQuickTextDocument *doc) const;
    Q_INVOKABLE void clearError();
    void refreshLocaleFormatting();

    static QString defaultConfigPath();
    static QString configuredVaultPath(const QString &configPath = {});

signals:
    void entriesChanged();
    void selectionChanged();
    void currentStatsChanged();
    void filterChanged();
    void uiConfigChanged();
    void homeChanged();
    void vaultStateChanged();
    void saveStateChanged();
    void errorChanged();
    void syncConfigChanged();
    void syncStateChanged();
    void ghAuthChanged();
    void importStateChanged();
    void focusEditorRequested();

private:
    void executeStartupIntent(const StartupIntent &intent);
    void startEntryWithPrompt(const QString &prompt);
    void loadConfig();
    void saveConfig() const;
    void refreshEntries();
    void rebuildFilteredList();
    void rebuildHomeData(bool reseedArchive = false);
    QVariantMap formatMemoryItem(const Entry &entry, const QDate &today) const;
    void setError(const QString &message);
    void scheduleSave();
    void commitCurrentSave();

    std::unique_ptr<Keyring> m_ownedKeyring;
    Keyring *m_keyring = nullptr;
    std::unique_ptr<FilePicker> m_ownedFilePicker;
    FilePicker *m_filePicker = nullptr;
    const Theme *m_theme = nullptr;
    QString m_configPath;
    QString m_vaultOverride;
    QString m_customVaultPath;
    Vault m_vault;

    QList<Entry> m_allEntries;
    QVariantList m_filteredEntries;
    QString m_selectedId;
    Entry m_current;
    bool m_dirty = false;
    bool m_savingCurrent = false;
    QTimer m_saveDebounce;

    QString m_searchQuery;
    QString m_activeTag;
    bool m_sidebarVisible = true;
    bool m_sidebarWide = false;
    bool m_homeOpen = true;
    int m_firstEntryYear = 0;
    int m_promptIndex = 0;
    QVariantList m_onThisDayEntries;
    bool m_onThisDayIsWeekFallback = false;
    QString m_archiveMemoryId;
    QVariantMap m_archiveMemory;
    QString m_saveState = "idle";
    QString m_errorMessage;
    StartupIntent m_pendingStartup;

    // Git / GitHub sync state.
    QString m_gitRemoteUrl;
    bool m_gitAutoSync = false;
    bool m_ghAvailable = false;
    QString m_ghUser;
    bool m_connectingGitHub = false;
    bool m_syncing = false;
    QString m_syncState = "idle";
    QString m_syncError;
    QString m_lastSyncedIso;
    GitSync m_gitSync;
    QTimer m_autoSyncDebounce;

    bool m_importing = false;
    QString m_importStatus;
    bool m_importError = false;
};
