#include "backend.h"
#include "dayoneimport.h"
#include "markdownhighlighter.h"
#include "portalfilepicker.h"

#include <QDate>
#include <QDir>
#include <QEventLoopLocker>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QPointer>
#include <QRandomGenerator>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QTextDocument>
#include <QThread>
#include <QTime>

namespace {

bool copyVaultFiles(const QString &srcDir, const QString &dstDir, QString *error) {
    if (!QDir().mkpath(dstDir + "/entries")) {
        if (error)
            *error = QStringLiteral("Could not create folder %1").arg(dstDir);
        return false;
    }
    auto copyAtomic = [error](const QString &from, const QString &to) -> bool {
        QFile in(from);
        if (!in.open(QIODevice::ReadOnly)) {
            if (error)
                *error = in.errorString();
            return false;
        }
        QSaveFile out(to);
        out.setDirectWriteFallback(false);
        if (!out.open(QIODevice::WriteOnly)) {
            if (error)
                *error = out.errorString();
            return false;
        }
        const QByteArray bytes = in.readAll();
        if (out.write(bytes) != bytes.size() || !out.commit()) {
            if (error)
                *error = out.errorString();
            return false;
        }
        return true;
    };

    const QString srcMeta = srcDir + "/vault.json";
    if (QFileInfo::exists(srcMeta) && !copyAtomic(srcMeta, dstDir + "/vault.json"))
        return false;

    const QDir entries(srcDir + "/entries");
    for (const QFileInfo &info : entries.entryInfoList({"*.md", "*.enc"}, QDir::Files)) {
        if (!copyAtomic(info.filePath(), dstDir + "/entries/" + info.fileName()))
            return false;
    }
    return true;
}

} // namespace

Backend::Backend(const QString &vaultPath, const QString &configPath,
                 Keyring *keyring, const Theme *theme, FilePicker *filePicker, QObject *parent)
    : QObject(parent),
      m_ownedKeyring(keyring ? nullptr : std::make_unique<SecretServiceKeyring>()),
      m_keyring(keyring ? keyring : m_ownedKeyring.get()),
      m_ownedFilePicker(filePicker ? nullptr : std::make_unique<PortalFilePicker>()),
      m_filePicker(filePicker ? filePicker : m_ownedFilePicker.get()),
      m_theme(theme),
      m_configPath(configPath.isEmpty() ? defaultConfigPath() : configPath),
      m_vaultOverride(vaultPath),
      m_vault(m_keyring, this) {
    loadConfig();

    connect(m_filePicker, &FilePicker::fileSelected, this, &Backend::importDayOneFile);
    connect(m_filePicker, &FilePicker::folderSelected, this, &Backend::setVaultFolder);
    connect(m_filePicker, &FilePicker::failed, this, [this](const QString &err) {
        m_importError = true;
        m_importStatus = err;
        emit importStateChanged();
        setError(err);
    });

    m_saveDebounce.setSingleShot(true);
    m_saveDebounce.setInterval(400);
    connect(&m_saveDebounce, &QTimer::timeout, this, &Backend::commitCurrentSave);

    m_autoSyncDebounce.setSingleShot(true);
    m_autoSyncDebounce.setInterval(4000);
    connect(&m_autoSyncDebounce, &QTimer::timeout, this, &Backend::syncNow);

    connect(&m_gitSync, &GitSync::ghAuthChecked, this, [this](bool available, const QString &user) {
        if (m_ghAvailable != available || m_ghUser != user) {
            m_ghAvailable = available;
            m_ghUser = user;
            emit ghAuthChanged();
        }
    });

    connect(&m_gitSync, &GitSync::githubConnected, this, [this](bool ok, const QString &remoteUrl, const QString &err) {
        m_connectingGitHub = false;
        if (ok) {
            m_gitRemoteUrl = remoteUrl;
            m_syncError.clear();
            m_syncState = "idle";
            saveConfig();
            emit syncConfigChanged();
            emit syncStateChanged();
            syncNow();
        } else {
            m_syncState = "error";
            m_syncError = err;
            emit syncStateChanged();
        }
    });

    connect(&m_gitSync, &GitSync::finished, this, [this](bool ok, const QString &iso, const QString &err) {
        m_syncing = false;
        if (ok) {
            m_syncState = "synced";
            m_syncError.clear();
            m_lastSyncedIso = iso;
            saveConfig();
        } else {
            m_syncState = "error";
            m_syncError = err;
        }
        emit syncStateChanged();
    });

    connect(&m_vault, &Vault::entriesChanged, this, &Backend::refreshEntries);
    connect(&m_vault, &Vault::lockStateChanged, this, [this] {
        if (m_vault.isLocked()) {
            m_saveDebounce.stop();
            m_dirty = false;
            m_selectedId.clear();
            m_current = Entry{};
            emit selectionChanged();
            emit currentStatsChanged();
        }
        emit vaultStateChanged();
    });

    // Desktop app always requires the passphrase on launch rather than
    // auto-unlocking from the session keyring.
    m_vault.setUseSessionKeyring(false);
    m_promptIndex = static_cast<int>(QDate::currentDate().toJulianDay() % 16);

    const QString effectiveVault = !m_vaultOverride.isEmpty()
        ? m_vaultOverride
        : (!m_customVaultPath.isEmpty() ? m_customVaultPath : Vault::defaultVaultPath());
    QString err;
    if (!m_vault.open(effectiveVault, &err))
        setError(err);

    // Only watch system screen lock & probe gh auth when running in desktop mode.
    if (!keyring) {
        m_vault.enableScreenLockWatcher();
        m_gitSync.checkGhAuth();
    }

    refreshEntries();
}

Backend::~Backend() {
    flushPendingSave();
}

QString Backend::defaultConfigPath() {
    const QString cfg = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    return (cfg.isEmpty() ? QDir::homePath() + "/.config" : cfg) + "/omaday/config.json";
}

QString Backend::configuredVaultPath(const QString &configPath) {
    QFile file(configPath.isEmpty() ? defaultConfigPath() : configPath);
    if (!file.open(QIODevice::ReadOnly))
        return Vault::defaultVaultPath();
    const QString custom = QJsonDocument::fromJson(file.readAll()).object().value("vaultPath").toString().trimmed();
    return custom.isEmpty() ? Vault::defaultVaultPath() : custom;
}

void Backend::loadConfig() {
    QFile file(m_configPath);
    if (file.open(QIODevice::ReadOnly)) {
        const QJsonObject obj = QJsonDocument::fromJson(file.readAll()).object();
        m_sidebarVisible = obj.value("sidebarVisible").toBool(true);
        m_sidebarWide = obj.value("sidebarWide").toBool(false);
        m_customVaultPath = obj.value("vaultPath").toString().trimmed();
        const QJsonObject git = obj.value("gitSync").toObject();
        m_gitRemoteUrl = git.value("remoteUrl").toString().trimmed();
        m_gitAutoSync = git.value("autoSync").toBool(false);
        m_lastSyncedIso = git.value("lastSyncedIso").toString();
    }
}

void Backend::saveConfig() const {
    const QFileInfo info(m_configPath);
    QDir().mkpath(info.absolutePath());

    QJsonObject git;
    git.insert("remoteUrl", m_gitRemoteUrl);
    git.insert("autoSync", m_gitAutoSync);
    if (!m_lastSyncedIso.isEmpty())
        git.insert("lastSyncedIso", m_lastSyncedIso);

    QJsonObject root;
    root.insert("version", 1);
    root.insert("sidebarVisible", m_sidebarVisible);
    root.insert("sidebarWide", m_sidebarWide);
    if (!m_customVaultPath.isEmpty())
        root.insert("vaultPath", m_customVaultPath);
    root.insert("gitSync", git);

    QSaveFile file(m_configPath);
    file.setDirectWriteFallback(false);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
        file.commit();
    }
}

QStringList Backend::allTags() const {
    return m_vault.isLocked() ? QStringList{} : m_vault.allTags();
}

QString Backend::currentDateText() const {
    return m_current.created.isValid() ? m_current.created.toLocalTime().toString("yyyy-MM-dd") : QString();
}

QString Backend::currentTimeText() const {
    return m_current.created.isValid() ? m_current.created.toLocalTime().toString("HH:mm") : QString();
}

QString Backend::syncState() const {
    if (m_syncing || m_connectingGitHub)
        return "syncing";
    if (!gitSyncConfigured() && isCustomVaultPath())
        return "synced";
    return m_syncState;
}

void Backend::setSearchQuery(const QString &query) {
    if (m_searchQuery == query)
        return;
    m_searchQuery = query;
    emit filterChanged();
    rebuildFilteredList();
}

void Backend::setActiveTag(const QString &tag) {
    if (m_activeTag == tag)
        return;
    m_activeTag = tag;
    emit filterChanged();
    rebuildFilteredList();
}

void Backend::setSidebarVisible(bool visible) {
    if (m_sidebarVisible == visible)
        return;
    m_sidebarVisible = visible;
    saveConfig();
    emit uiConfigChanged();
}

void Backend::setSidebarWide(bool wide) {
    if (m_sidebarWide == wide)
        return;
    m_sidebarWide = wide;
    saveConfig();
    emit uiConfigChanged();
}

void Backend::setHomeOpen(bool open) {
    if (m_homeOpen == open)
        return;
    if (open)
        flushPendingSave();
    m_homeOpen = open;
    emit homeChanged();
}

void Backend::openHome() {
    setHomeOpen(true);
}

QString Backend::homeDateText() const {
    return QLocale().toString(QDate::currentDate(), "dddd, MMMM d");
}

QStringList Backend::promptCatalog() {
    return {
        tr("What stood out about today?"),
        tr("What felt heavier than it needed to lately?"),
        tr("What is something you changed your mind about recently?"),
        tr("What gave you energy today, and what drained it?"),
        tr("What do you want to remember about this week a year from now?"),
        tr("Who crossed your mind today, and why?"),
        tr("What small detail from today is worth keeping?"),
        tr("What are you putting off right now?"),
        tr("What worked surprisingly well today?"),
        tr("What question have you been sitting with lately?"),
        tr("What does a good next week look like?"),
        tr("What felt quietly meaningful today?"),
        tr("Where did your attention go today?"),
        tr("What would you tell yourself a year ago?"),
        tr("What are you grateful for right now?"),
        tr("What is one thing you want to simplify?")
    };
}

QString Backend::currentPrompt() const {
    const QStringList prompts = promptCatalog();
    const int idx = ((m_promptIndex % prompts.size()) + prompts.size()) % prompts.size();
    return prompts.at(idx);
}

void Backend::shufflePrompt() {
    const int count = promptCatalog().size();
    m_promptIndex = (m_promptIndex + 1) % count;
    emit homeChanged();
}

void Backend::startEntryWithPrompt(const QString &prompt) {
    if (m_vault.isLocked())
        return;
    const QString cleaned = prompt.trimmed();
    if (cleaned.isEmpty()) {
        newEntry();
        return;
    }
    flushPendingSave();
    QString err;
    const QString body = "# " + cleaned + "\n\n";
    const Entry created = m_vault.createEntry(body, {}, {}, {}, &err);
    if (created.id.isEmpty()) {
        setError(err);
        return;
    }
    m_selectedId = created.id;
    m_current = created;
    m_dirty = false;
    m_homeOpen = false;
    m_saveState = "saved";
    emit saveStateChanged();
    emit homeChanged();
    emit selectionChanged();
    emit currentStatsChanged();
    emit focusEditorRequested();
}

void Backend::startEntryFromPrompt() {
    startEntryWithPrompt(currentPrompt());
}

void Backend::applyStartupIntent(const StartupIntent &intent) {
    if (intent.kind == StartupIntent::Kind::None)
        return;
    if (m_vault.isLocked()) {
        m_pendingStartup = intent;
        return;
    }
    executeStartupIntent(intent);
}

void Backend::executeStartupIntent(const StartupIntent &intent) {
    const QStringList prompts = promptCatalog();
    switch (intent.kind) {
    case StartupIntent::Kind::None:
        return;
    case StartupIntent::Kind::NewEntry:
        newEntry();
        return;
    case StartupIntent::Kind::Gratitude:
        startEntryWithPrompt(tr("What are you grateful for today?"));
        return;
    case StartupIntent::Kind::PromptIndex: {
        const int idx = ((intent.promptIndex % prompts.size()) + prompts.size()) % prompts.size();
        startEntryWithPrompt(prompts.at(idx));
        return;
    }
    case StartupIntent::Kind::RandomPrompt: {
        // Pick from the homepage prompt list, skipping the gratitude prompt at index 14.
        QList<int> indices;
        indices.reserve(prompts.size());
        for (int i = 0; i < prompts.size(); ++i) {
            if (i != 14)
                indices.append(i);
        }
        const int chosen = indices.at(QRandomGenerator::global()->bounded(indices.size()));
        startEntryWithPrompt(prompts.at(chosen));
        return;
    }
    case StartupIntent::Kind::CustomPrompt:
        startEntryWithPrompt(intent.customPrompt);
        return;
    }
}

void Backend::shuffleArchiveMemory() {
    rebuildHomeData(true);
}

void Backend::reflectOnEntry(const QString &entryId) {
    if (m_vault.isLocked() || entryId.isEmpty() || !m_vault.hasEntry(entryId))
        return;
    flushPendingSave();
    const Entry source = m_vault.entry(entryId);
    const QString dateLabel = QLocale().toString(source.created.toLocalTime().date(), "MMM d, yyyy");
    const QString title = source.title();
    QString quote = "> " + tr("From %1").arg(dateLabel);
    if (!title.isEmpty())
        quote += " — " + title;
    quote += "\n\n";

    QString err;
    const Entry created = m_vault.createEntry(quote, {}, {}, {}, &err);
    if (created.id.isEmpty()) {
        setError(err);
        return;
    }
    m_selectedId = created.id;
    m_current = created;
    m_dirty = false;
    m_homeOpen = false;
    m_saveState = "saved";
    emit saveStateChanged();
    emit homeChanged();
    emit selectionChanged();
    emit currentStatsChanged();
    emit focusEditorRequested();
}

QVariantMap Backend::formatMemoryItem(const Entry &entry, const QDate &today) const {
    const QDate date = entry.created.toLocalTime().date();
    const QLocale loc;
    QVariantMap item;
    item.insert("id", entry.id);
    item.insert("year", date.year());
    item.insert("yearsAgo", std::max(0, today.year() - date.year()));
    item.insert("dateLabel", loc.toString(date, "MMM d, yyyy"));
    item.insert("title", entry.title());
    item.insert("preview", entry.preview());
    return item;
}

void Backend::rebuildHomeData(bool reseedArchive) {
    const QDate today = QDate::currentDate();
    m_firstEntryYear = 0;
    m_onThisDayEntries.clear();
    m_onThisDayIsWeekFallback = false;

    if (m_vault.isLocked() || m_allEntries.isEmpty()) {
        m_archiveMemoryId.clear();
        m_archiveMemory.clear();
        emit homeChanged();
        return;
    }

    QList<Entry> exactDay;
    struct Nearby {
        int distance;
        Entry entry;
    };
    QList<Nearby> nearbyDay;

    for (const Entry &e : m_allEntries) {
        if (!e.created.isValid())
            continue;
        const QDate d = e.created.toLocalTime().date();
        if (m_firstEntryYear == 0 || d.year() < m_firstEntryYear)
            m_firstEntryYear = d.year();
        if (d.year() >= today.year())
            continue;
        if (d.month() == today.month() && d.day() == today.day()) {
            exactDay.append(e);
        } else {
            // Circular day-of-year distance handles year boundaries (e.g. Dec 29 <-> Jan 1).
            const int diff = std::abs(d.dayOfYear() - today.dayOfYear());
            const int dist = std::min(diff, 365 - diff);
            if (dist <= 3)
                nearbyDay.append({dist, e});
        }
    }

    QSet<QString> shownIds;
    if (!exactDay.isEmpty()) {
        std::sort(exactDay.begin(), exactDay.end(), [](const Entry &a, const Entry &b) {
            return a.created > b.created;
        });
        for (const Entry &e : exactDay) {
            m_onThisDayEntries.append(formatMemoryItem(e, today));
            shownIds.insert(e.id);
        }
    } else if (!nearbyDay.isEmpty()) {
        std::sort(nearbyDay.begin(), nearbyDay.end(), [](const Nearby &a, const Nearby &b) {
            if (a.distance != b.distance)
                return a.distance < b.distance;
            return a.entry.created > b.entry.created;
        });
        m_onThisDayIsWeekFallback = true;
        for (int i = 0; i < std::min<int>(nearbyDay.size(), 4); ++i) {
            m_onThisDayEntries.append(formatMemoryItem(nearbyDay.at(i).entry, today));
            shownIds.insert(nearbyDay.at(i).entry.id);
        }
    }

    // Keep the currently displayed archive memory stable unless shuffling or it vanished.
    if (!reseedArchive && !m_archiveMemoryId.isEmpty() && !shownIds.contains(m_archiveMemoryId)
        && m_vault.hasEntry(m_archiveMemoryId)) {
        m_archiveMemory = formatMemoryItem(m_vault.entry(m_archiveMemoryId), today);
        emit homeChanged();
        return;
    }

    // Prefer entries older than 60 days; fall back to any entry not already in On This Day.
    QList<Entry> oldPool;
    QList<Entry> anyPool;
    const QDate cutoff = today.addDays(-60);
    for (const Entry &e : m_allEntries) {
        if (shownIds.contains(e.id) || e.body.trimmed().isEmpty())
            continue;
        anyPool.append(e);
        if (e.created.isValid() && e.created.toLocalTime().date() <= cutoff)
            oldPool.append(e);
    }

    const QList<Entry> &pool = !oldPool.isEmpty() ? oldPool : anyPool;
    if (pool.isEmpty()) {
        m_archiveMemoryId.clear();
        m_archiveMemory.clear();
    } else {
        int chosen = 0;
        if (reseedArchive && pool.size() > 1) {
            // Avoid picking the same entry twice in a row when shuffling.
            QList<int> indices;
            for (int i = 0; i < pool.size(); ++i) {
                if (pool.at(i).id != m_archiveMemoryId)
                    indices.append(i);
            }
            chosen = indices.at(QRandomGenerator::global()->bounded(indices.size()));
        } else {
            chosen = static_cast<int>(today.toJulianDay() % pool.size());
        }
        m_archiveMemoryId = pool.at(chosen).id;
        m_archiveMemory = formatMemoryItem(pool.at(chosen), today);
    }

    emit homeChanged();
}

void Backend::setGitAutoSync(bool enabled) {
    if (m_gitAutoSync == enabled)
        return;
    m_gitAutoSync = enabled;
    saveConfig();
    emit syncConfigChanged();
}

void Backend::refreshEntries() {
    m_allEntries = m_vault.isLocked() ? QList<Entry>{} : m_vault.entries();

    if (m_vault.isLocked()) {
        m_selectedId.clear();
        m_current = Entry{};
    } else if (!m_selectedId.isEmpty() && m_vault.hasEntry(m_selectedId)) {
        if (!m_dirty && !m_savingCurrent) {
            const Entry disk = m_vault.entry(m_selectedId);
            if (disk.updated != m_current.updated || disk.body != m_current.body
                || disk.location != m_current.location || disk.tags != m_current.tags) {
                m_current = disk;
                emit selectionChanged();
                emit currentStatsChanged();
            }
        }
    } else if (!m_allEntries.isEmpty()) {
        m_selectedId = m_allEntries.first().id;
        m_current = m_allEntries.first();
        emit selectionChanged();
        emit currentStatsChanged();
    } else {
        m_selectedId.clear();
        m_current = Entry{};
        emit selectionChanged();
        emit currentStatsChanged();
    }

    rebuildFilteredList();
    rebuildHomeData(false);
}

void Backend::rebuildFilteredList() {
    QVariantList result;
    const QDate today = QDate::currentDate();
    const QString query = m_searchQuery.trimmed();

    for (const Entry &entry : m_allEntries) {
        if (!m_activeTag.isEmpty()) {
            bool tagMatch = false;
            for (const QString &t : entry.tags) {
                if (t.compare(m_activeTag, Qt::CaseInsensitive) == 0) {
                    tagMatch = true;
                    break;
                }
            }
            if (!tagMatch)
                continue;
        }
        if (!query.isEmpty()) {
            const bool match = entry.body.contains(query, Qt::CaseInsensitive)
                               || entry.location.contains(query, Qt::CaseInsensitive)
                               || entry.tags.join(' ').contains(query, Qt::CaseInsensitive)
                               || entry.created.toLocalTime().toString("yyyy-MM-dd").contains(query);
            if (!match)
                continue;
        }

        const QDateTime local = entry.created.toLocalTime();
        const QLocale loc;
        QVariantMap item;
        item.insert("id", entry.id);
        item.insert("title", entry.title());
        item.insert("preview", entry.preview());
        item.insert("dayNumber", local.toString("dd"));
        item.insert("weekday", loc.toString(local.date(), "ddd"));
        item.insert("timeText", local.toString("HH:mm"));
        item.insert("monthKey", local.toString("yyyy-MM"));
        item.insert("monthLabel", loc.toString(local.date(), "MMMM yyyy"));
        item.insert("location", entry.location);
        item.insert("tags", entry.tags);
        item.insert("wordCount", entry.wordCount());
        item.insert("isToday", local.date() == today);
        result.append(item);
    }

    m_filteredEntries = result;
    emit entriesChanged();
}

void Backend::newEntry() {
    if (m_vault.isLocked())
        return;
    flushPendingSave();
    QString err;
    const QStringList initialTags = m_activeTag.isEmpty() ? QStringList{} : QStringList{m_activeTag};
    const Entry created = m_vault.createEntry({}, initialTags, {}, {}, &err);
    if (created.id.isEmpty()) {
        setError(err);
        return;
    }
    m_selectedId = created.id;
    m_current = created;
    m_dirty = false;
    m_homeOpen = false;
    m_saveState = "saved";
    emit saveStateChanged();
    emit homeChanged();
    emit selectionChanged();
    emit currentStatsChanged();
    emit focusEditorRequested();
}

void Backend::selectEntry(const QString &id) {
    if (m_vault.isLocked() || id.isEmpty() || (id == m_selectedId && !m_homeOpen))
        return;
    flushPendingSave();
    if (!m_vault.hasEntry(id))
        return;
    m_selectedId = id;
    m_current = m_vault.entry(id);
    m_dirty = false;
    const bool leavingHome = m_homeOpen;
    m_homeOpen = false;
    m_saveState = "saved";
    emit saveStateChanged();
    if (leavingHome)
        emit homeChanged();
    emit selectionChanged();
    emit currentStatsChanged();
}

void Backend::selectRelative(int delta) {
    if (m_filteredEntries.isEmpty() || delta == 0)
        return;
    int currentIdx = -1;
    for (int i = 0; i < m_filteredEntries.size(); ++i) {
        if (m_filteredEntries.at(i).toMap().value("id").toString() == m_selectedId) {
            currentIdx = i;
            break;
        }
    }
    int nextIdx = currentIdx < 0 ? 0 : std::clamp(currentIdx + delta, 0, static_cast<int>(m_filteredEntries.size()) - 1);
    selectEntry(m_filteredEntries.at(nextIdx).toMap().value("id").toString());
}

void Backend::updateCurrentBody(const QString &rawText) {
    if (m_vault.isLocked())
        return;
    if (m_selectedId.isEmpty()) {
        if (rawText.isEmpty())
            return;
        QString err;
        const QStringList initialTags = m_activeTag.isEmpty() ? QStringList{} : QStringList{m_activeTag};
        const Entry created = m_vault.createEntry(rawText, initialTags, {}, {}, &err);
        if (created.id.isEmpty()) {
            setError(err);
            return;
        }
        m_selectedId = created.id;
        m_current = created;
        m_dirty = false;
        m_saveState = "saved";
        emit saveStateChanged();
        emit currentStatsChanged();
        return;
    }
    if (m_current.body == rawText)
        return;
    m_current.body = rawText;
    emit currentStatsChanged();
    scheduleSave();
}

void Backend::updateCurrentLocation(const QString &location) {
    if (m_vault.isLocked() || m_selectedId.isEmpty())
        return;
    const QString cleaned = location.trimmed();
    if (m_current.location == cleaned)
        return;
    m_current.location = cleaned;
    scheduleSave();
}

bool Backend::updateCurrentDate(int year, int month, int day) {
    if (m_vault.isLocked() || m_selectedId.isEmpty())
        return false;
    const QDate date(year, month, day);
    if (!date.isValid())
        return false;
    const QTime keepTime = m_current.created.isValid()
        ? m_current.created.toLocalTime().time()
        : QTime::currentTime();
    m_current.created = QDateTime(date, keepTime);
    m_dirty = true;
    commitCurrentSave();
    emit selectionChanged();
    return true;
}

bool Backend::updateCurrentDateTime(const QString &dateStr, const QString &timeStr) {
    if (m_vault.isLocked() || m_selectedId.isEmpty())
        return false;
    const QDate date = QDate::fromString(dateStr.trimmed(), "yyyy-MM-dd");
    const QTime time = QTime::fromString(timeStr.trimmed(), "HH:mm");
    if (!date.isValid() || !time.isValid()) {
        setError(tr("Invalid date or time format. Use YYYY-MM-DD and HH:MM."));
        return false;
    }
    m_current.created = QDateTime(date, time);
    m_dirty = true;
    commitCurrentSave();
    emit selectionChanged();
    return true;
}

void Backend::addTagToCurrent(const QString &tag) {
    if (m_vault.isLocked() || m_selectedId.isEmpty())
        return;
    QStringList tags = m_current.tags;
    for (const QString &part : tag.split(',', Qt::SkipEmptyParts))
        tags.append(part);
    const QStringList normalized = Entry::normalizeTags(tags);
    if (normalized == m_current.tags)
        return;
    m_current.tags = normalized;
    m_dirty = true;
    commitCurrentSave();
    emit selectionChanged();
}

void Backend::removeTagFromCurrent(const QString &tag) {
    if (m_vault.isLocked() || m_selectedId.isEmpty())
        return;
    QStringList updated;
    for (const QString &t : m_current.tags) {
        if (t.compare(tag, Qt::CaseInsensitive) != 0)
            updated.append(t);
    }
    if (updated == m_current.tags)
        return;
    m_current.tags = updated;
    m_dirty = true;
    commitCurrentSave();
    emit selectionChanged();
}

void Backend::deleteEntry(const QString &id) {
    if (m_vault.isLocked() || id.isEmpty())
        return;
    if (id == m_selectedId) {
        deleteCurrentEntry();
        return;
    }
    QString err;
    if (!m_vault.deleteEntry(id, &err)) {
        setError(err);
        return;
    }
    refreshEntries();
    if (m_gitAutoSync && gitSyncConfigured())
        m_autoSyncDebounce.start();
}

void Backend::deleteCurrentEntry() {
    if (m_vault.isLocked() || m_selectedId.isEmpty())
        return;
    m_saveDebounce.stop();
    m_dirty = false;
    const QString toDelete = m_selectedId;

    QString nextId;
    for (int i = 0; i < m_filteredEntries.size(); ++i) {
        if (m_filteredEntries.at(i).toMap().value("id").toString() == toDelete) {
            if (i + 1 < m_filteredEntries.size())
                nextId = m_filteredEntries.at(i + 1).toMap().value("id").toString();
            else if (i > 0)
                nextId = m_filteredEntries.at(i - 1).toMap().value("id").toString();
            break;
        }
    }

    QString err;
    if (!m_vault.deleteEntry(toDelete, &err)) {
        setError(err);
        return;
    }
    m_selectedId = nextId;
    if (!m_selectedId.isEmpty() && m_vault.hasEntry(m_selectedId)) {
        m_current = m_vault.entry(m_selectedId);
    } else {
        m_selectedId.clear();
        m_current = Entry{};
    }
    emit selectionChanged();
    emit currentStatsChanged();
    refreshEntries();
    if (m_gitAutoSync && gitSyncConfigured())
        m_autoSyncDebounce.start();
}

void Backend::scheduleSave() {
    m_dirty = true;
    if (m_saveState != "saving") {
        m_saveState = "saving";
        emit saveStateChanged();
    }
    m_saveDebounce.start();
}

void Backend::commitCurrentSave() {
    if (!m_dirty || m_vault.isLocked() || m_selectedId.isEmpty())
        return;
    m_saveDebounce.stop();
    m_dirty = false;
    m_savingCurrent = true;
    QString err;
    const bool ok = m_vault.saveEntry(m_current, &err);
    m_savingCurrent = false;
    if (!ok) {
        setError(err);
        m_saveState = "error";
        emit saveStateChanged();
        return;
    }
    m_current = m_vault.entry(m_selectedId);
    m_saveState = "saved";
    emit saveStateChanged();
    if (m_gitAutoSync && gitSyncConfigured())
        m_autoSyncDebounce.start();
}

void Backend::flushPendingSave() {
    if (m_dirty)
        commitCurrentSave();
}

bool Backend::unlockVault(const QString &passphrase) {
    QString err;
    if (!m_vault.unlock(passphrase, false, &err)) {
        setError(tr("Incorrect passphrase."));
        return false;
    }
    clearError();
    m_homeOpen = true;
    refreshEntries();
    if (m_pendingStartup.kind != StartupIntent::Kind::None) {
        const StartupIntent pending = m_pendingStartup;
        m_pendingStartup = {};
        executeStartupIntent(pending);
    } else {
        emit homeChanged();
    }
    return true;
}

void Backend::lockVault() {
    flushPendingSave();
    m_vault.lock();
}

bool Backend::enableEncryption(const QString &passphrase) {
    flushPendingSave();
    QString err;
    if (!m_vault.enableEncryption(passphrase, false, &err)) {
        setError(err);
        return false;
    }
    if (m_keyring && !m_vault.vaultId().isEmpty())
        m_keyring->clearSessionKey(m_vault.vaultId());
    clearError();
    return true;
}

bool Backend::disableEncryption(const QString &currentPassphrase) {
    flushPendingSave();
    QString err;
    if (!m_vault.disableEncryption(currentPassphrase, &err)) {
        setError(tr("Incorrect passphrase."));
        return false;
    }
    clearError();
    return true;
}

bool Backend::changePassphrase(const QString &currentPassphrase, const QString &newPassphrase) {
    QString err;
    if (!m_vault.changePassphrase(currentPassphrase, newPassphrase, &err)) {
        setError(tr("Could not change passphrase. Check your current passphrase."));
        return false;
    }
    clearError();
    return true;
}

void Backend::pickVaultFolder() {
    m_filePicker->openFolder(tr("Choose vault folder"));
}

bool Backend::setVaultFolder(const QString &folderPath) {
    const QString target = QDir::cleanPath(folderPath.trimmed());
    if (target.isEmpty() || target == m_vault.directory())
        return false;
    flushPendingSave();

    // If the chosen folder does not already contain a vault, copy current entries into it
    // so switching to Dropbox / Syncthing / Nextcloud preserves everything cleanly.
    const bool adoptingExisting = QFileInfo::exists(target + "/vault.json");
    if (!adoptingExisting) {
        QString copyErr;
        if (!copyVaultFiles(m_vault.directory(), target, &copyErr)) {
            setError(copyErr);
            return false;
        }
    }

    QString openErr;
    if (!m_vault.open(target, &openErr)) {
        setError(openErr);
        return false;
    }

    m_vaultOverride.clear();
    m_customVaultPath = (target == QDir::cleanPath(Vault::defaultVaultPath())) ? QString() : target;
    saveConfig();
    m_selectedId.clear();
    m_current = Entry{};
    refreshEntries();
    emit vaultStateChanged();
    emit syncConfigChanged();
    emit syncStateChanged();
    return true;
}

bool Backend::resetVaultFolder() {
    return setVaultFolder(Vault::defaultVaultPath());
}

void Backend::connectGitHub() {
    if (m_connectingGitHub || m_syncing)
        return;
    flushPendingSave();
    m_connectingGitHub = true;
    m_syncError.clear();
    emit syncStateChanged();
    m_gitSync.connectGitHub(&m_vault);
}

void Backend::connectGitRemote(const QString &remoteUrl) {
    if (m_connectingGitHub || m_syncing)
        return;
    flushPendingSave();
    m_connectingGitHub = true;
    m_syncError.clear();
    emit syncStateChanged();
    m_gitSync.connectRemote(&m_vault, remoteUrl);
}

void Backend::disconnectGitRemote() {
    m_autoSyncDebounce.stop();
    m_gitSync.disconnectRemote(&m_vault);
    m_gitRemoteUrl.clear();
    m_gitAutoSync = false;
    m_syncError.clear();
    m_syncState = "idle";
    saveConfig();
    emit syncConfigChanged();
    emit syncStateChanged();
}

void Backend::syncNow() {
    if (m_syncing || m_connectingGitHub)
        return;
    if (!gitSyncConfigured()) {
        if (isCustomVaultPath()) {
            m_vault.reloadFromDisk();
            emit syncStateChanged();
            return;
        }
        m_syncState = "error";
        m_syncError = tr("Connect GitHub or pick a synced folder in Settings first.");
        emit syncStateChanged();
        return;
    }
    flushPendingSave();
    m_syncing = true;
    m_syncState = "syncing";
    m_syncError.clear();
    emit syncStateChanged();
    m_gitSync.startSync(&m_vault, m_gitRemoteUrl);
}

void Backend::refreshLocaleFormatting() {
    rebuildFilteredList();
    rebuildHomeData(false);
}

void Backend::pickDayOneImport() {
    if (m_importing || m_vault.isLocked())
        return;
    m_importStatus.clear();
    m_importError = false;
    emit importStateChanged();
    m_filePicker->openFile(tr("Import Day One export"), tr("Day One exports"), {"*.json", "*.zip"});
}

void Backend::importDayOneFile(const QString &filePath) {
    if (m_importing || m_vault.isLocked() || filePath.isEmpty())
        return;
    flushPendingSave();
    m_importing = true;
    m_importError = false;
    m_importStatus.clear();
    emit importStateChanged();

    QPointer<Backend> self(this);
    auto *locker = new QEventLoopLocker();
    QThread *worker = QThread::create([self, filePath, locker] {
        QList<Entry> parsed;
        QString err;
        const bool ok = DayOneImport::loadFile(filePath, &parsed, &err);
        if (!self) {
            delete locker;
            return;
        }
        QMetaObject::invokeMethod(self, [self, ok, parsed = std::move(parsed), err, locker]() mutable {
            delete locker;
            if (!self)
                return;
            self->m_importing = false;
            if (!ok) {
                self->m_importError = true;
                self->m_importStatus = err;
                emit self->importStateChanged();
                return;
            }
            int imported = 0;
            int skipped = 0;
            for (const Entry &entry : parsed) {
                if (self->m_vault.hasEntry(entry.id)) {
                    ++skipped;
                    continue;
                }
                QString saveErr;
                if (!self->m_vault.saveEntry(entry, &saveErr)) {
                    self->m_importError = true;
                    self->m_importStatus = saveErr;
                    emit self->importStateChanged();
                    return;
                }
                ++imported;
            }
            self->m_importError = false;
            if (skipped > 0) {
                self->m_importStatus = tr("Imported %1, skipped %2 already in vault.")
                                           .arg(imported)
                                           .arg(skipped);
            } else {
                self->m_importStatus = tr("Imported %Ln entries.", "", imported);
            }
            emit self->importStateChanged();
            self->refreshEntries();
            if (imported > 0 && self->m_gitAutoSync && self->gitSyncConfigured())
                self->m_autoSyncDebounce.start();
        }, Qt::QueuedConnection);
    });
    connect(worker, &QThread::finished, worker, &QObject::deleteLater);
    worker->start();
}

void Backend::attachHighlighter(QQuickTextDocument *doc) {
    if (!doc || !doc->textDocument())
        return;
    new MarkdownHighlighter(doc->textDocument(), m_theme);
}

QString Backend::extractRawText(QQuickTextDocument *doc) const {
    if (!doc || !doc->textDocument())
        return {};
    QString raw = doc->textDocument()->toRawText();
    raw.replace(QChar::ParagraphSeparator, QChar('\n'));
    return raw;
}

void Backend::setError(const QString &message) {
    if (m_errorMessage == message)
        return;
    m_errorMessage = message;
    emit errorChanged();
}

void Backend::clearError() {
    setError({});
}
