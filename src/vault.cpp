#include "vault.h"

#include <QDBusConnection>
#include <QDate>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QUuid>
#include <algorithm>

namespace {

bool writeAtomic(const QString &path, const QByteArray &data, QString *error) {
    QSaveFile file(path);
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly)) {
        if (error)
            *error = QStringLiteral("Failed to open %1 for writing: %2").arg(path, file.errorString());
        return false;
    }
    if (file.write(data) != data.size() || !file.commit()) {
        if (error)
            *error = QStringLiteral("Failed to write %1: %2").arg(path, file.errorString());
        return false;
    }
    return true;
}

QByteArray keyWrapAad(const QString &vaultId) {
    return ("omaday:vault-key:" + vaultId).toUtf8();
}

QByteArray entryAad(const QString &entryId) {
    return ("omaday:entry:" + entryId).toUtf8();
}

} // namespace

Vault::Vault(Keyring *keyring, QObject *parent)
    : QObject(parent), m_keyring(keyring) {
    Crypto::init();
    m_reloadDebounce.setSingleShot(true);
    m_reloadDebounce.setInterval(120);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] {
        if (!m_ignoreWatcher)
            m_reloadDebounce.start();
    });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] {
        if (!m_ignoreWatcher)
            m_reloadDebounce.start();
    });
    connect(&m_reloadDebounce, &QTimer::timeout, this, [this] {
        reloadFromDisk();
    });
}

Vault::~Vault() {
    Crypto::wipe(m_masterKey);
}

QString Vault::defaultVaultPath() {
    const QString dataDir = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    return (dataDir.isEmpty() ? QDir::homePath() + "/.local/share" : dataDir) + "/omaday/vault";
}

bool Vault::open(const QString &directory, QString *error) {
    Crypto::wipe(m_masterKey);
    m_entries.clear();
    m_directory = QDir::cleanPath(directory.isEmpty() ? defaultVaultPath() : directory);

    if (!QDir().mkpath(entriesDirectory())) {
        if (error)
            *error = QStringLiteral("Could not create vault directory %1").arg(m_directory);
        return false;
    }

    const QString metaPath = m_directory + "/vault.json";
    if (!QFileInfo::exists(metaPath)) {
        m_vaultId = QUuid::createUuid().toString(QUuid::WithoutBraces);
        m_encrypted = false;
        m_salt.clear();
        m_wrappedKey.clear();
        if (!writeMetadata(error))
            return false;
    } else if (!loadMetadata(error)) {
        return false;
    }

    if (m_encrypted && m_useSessionKeyring && m_keyring) {
        QByteArray cached = m_keyring->loadSessionKey(m_vaultId);
        if (cached.size() == Crypto::kKeyBytes) {
            m_masterKey = cached;
            Crypto::wipe(cached);
        }
    }

    bool ok = true;
    if (!isLocked())
        ok = loadEntries(error);

    rearmWatcher();
    emit lockStateChanged();
    emit entriesChanged();
    return ok;
}

bool Vault::reloadFromDisk(QString *error) {
    if (m_directory.isEmpty())
        return false;
    const bool wasEncrypted = m_encrypted;
    const bool wasLocked = isLocked();

    if (QFileInfo::exists(m_directory + "/vault.json")) {
        if (!loadMetadata(error))
            return false;
    }

    if (!m_encrypted) {
        Crypto::wipe(m_masterKey);
    } else if (m_masterKey.isEmpty() && m_useSessionKeyring && m_keyring) {
        QByteArray cached = m_keyring->loadSessionKey(m_vaultId);
        if (cached.size() == Crypto::kKeyBytes) {
            m_masterKey = cached;
            Crypto::wipe(cached);
        }
    }

    bool ok = true;
    if (isLocked()) {
        m_entries.clear();
    } else {
        ok = loadEntries(error);
    }

    rearmWatcher();
    if (wasEncrypted != m_encrypted || wasLocked != isLocked())
        emit lockStateChanged();
    emit entriesChanged();
    return ok;
}

bool Vault::loadMetadata(QString *error) {
    QFile file(m_directory + "/vault.json");
    if (!file.open(QIODevice::ReadOnly)) {
        if (error)
            *error = QStringLiteral("Failed to read vault.json: %1").arg(file.errorString());
        return false;
    }
    QJsonParseError parseError;
    const QJsonDocument doc = QJsonDocument::fromJson(file.readAll(), &parseError);
    if (parseError.error != QJsonParseError::NoError || !doc.isObject()) {
        if (error)
            *error = QStringLiteral("Invalid vault.json: %1").arg(parseError.errorString());
        return false;
    }
    const QJsonObject obj = doc.object();
    m_vaultId = obj.value("vaultId").toString();
    if (m_vaultId.isEmpty())
        m_vaultId = QUuid::createUuid().toString(QUuid::WithoutBraces);
    m_encrypted = obj.value("encrypted").toBool(false);
    if (m_encrypted) {
        m_salt = QByteArray::fromBase64(obj.value("salt").toString().toUtf8());
        m_wrappedKey = QByteArray::fromBase64(obj.value("wrappedKey").toString().toUtf8());
        const QJsonObject kdf = obj.value("kdf").toObject();
        m_storedKdfParams.algorithm = kdf.value("alg").toInt(Crypto::KdfParams::standard().algorithm);
        m_storedKdfParams.opsLimit = static_cast<uint64_t>(
            kdf.value("opsLimit").toDouble(static_cast<double>(Crypto::KdfParams::standard().opsLimit)));
        m_storedKdfParams.memLimit = static_cast<size_t>(
            kdf.value("memLimit").toDouble(static_cast<double>(Crypto::KdfParams::standard().memLimit)));
    } else {
        m_salt.clear();
        m_wrappedKey.clear();
    }
    return true;
}

bool Vault::writeMetadata(QString *error) const {
    QJsonObject obj;
    obj.insert("version", 1);
    obj.insert("vaultId", m_vaultId);
    obj.insert("encrypted", m_encrypted);
    if (m_encrypted) {
        obj.insert("salt", QString::fromUtf8(m_salt.toBase64()));
        obj.insert("wrappedKey", QString::fromUtf8(m_wrappedKey.toBase64()));
        QJsonObject kdf;
        kdf.insert("alg", m_storedKdfParams.algorithm);
        kdf.insert("opsLimit", static_cast<double>(m_storedKdfParams.opsLimit));
        kdf.insert("memLimit", static_cast<double>(m_storedKdfParams.memLimit));
        obj.insert("kdf", kdf);
    }
    return writeAtomic(m_directory + "/vault.json", QJsonDocument(obj).toJson(QJsonDocument::Indented), error);
}

QByteArray Vault::unwrapKey(const QString &passphrase, QString *error) const {
    if (!m_encrypted)
        return {};
    QByteArray kek = Crypto::deriveKey(passphrase, m_salt, m_storedKdfParams);
    if (kek.size() != Crypto::kKeyBytes) {
        if (error)
            *error = QStringLiteral("Key derivation failed");
        return {};
    }
    bool ok = false;
    QByteArray master = Crypto::decrypt(m_wrappedKey, kek, keyWrapAad(m_vaultId), &ok);
    Crypto::wipe(kek);
    if (!ok || master.size() != Crypto::kKeyBytes) {
        Crypto::wipe(master);
        if (error)
            *error = QStringLiteral("Incorrect passphrase");
        return {};
    }
    return master;
}

bool Vault::unlock(const QString &passphrase, bool rememberInSession, QString *error) {
    if (!m_encrypted)
        return true;
    QByteArray key = unwrapKey(passphrase, error);
    if (key.isEmpty())
        return false;

    Crypto::wipe(m_masterKey);
    m_masterKey = key;
    Crypto::wipe(key);

    if (rememberInSession && m_keyring)
        m_keyring->storeSessionKey(m_vaultId, m_masterKey);

    const bool loaded = loadEntries(error);
    emit lockStateChanged();
    emit entriesChanged();
    return loaded;
}

void Vault::lock() {
    if (m_keyring && !m_vaultId.isEmpty())
        m_keyring->clearSessionKey(m_vaultId);
    if (!m_encrypted)
        return;
    Crypto::wipe(m_masterKey);
    m_entries.clear();
    emit lockStateChanged();
    emit entriesChanged();
}

bool Vault::enableEncryption(const QString &passphrase, bool rememberInSession, QString *error) {
    if (passphrase.isEmpty()) {
        if (error)
            *error = QStringLiteral("Passphrase cannot be empty");
        return false;
    }
    if (m_encrypted) {
        if (error)
            *error = QStringLiteral("Vault is already encrypted");
        return false;
    }

    QByteArray master = Crypto::randomBytes(Crypto::kKeyBytes);
    const QByteArray salt = Crypto::randomBytes(Crypto::kSaltBytes);
    QByteArray kek = Crypto::deriveKey(passphrase, salt, m_kdfParams);
    if (kek.size() != Crypto::kKeyBytes) {
        Crypto::wipe(master);
        if (error)
            *error = QStringLiteral("Key derivation failed");
        return false;
    }
    const QByteArray wrapped = Crypto::encrypt(master, kek, keyWrapAad(m_vaultId));
    Crypto::wipe(kek);
    if (wrapped.isEmpty()) {
        Crypto::wipe(master);
        if (error)
            *error = QStringLiteral("Failed to wrap vault key");
        return false;
    }

    m_ignoreWatcher = true;
    // Write every encrypted entry before switching metadata or deleting plaintext.
    QStringList plainToRemove;
    for (const Entry &entry : m_entries) {
        const QByteArray cipher = Crypto::encrypt(entry.toMarkdown(), master, entryAad(entry.id));
        if (cipher.isEmpty() || !writeAtomic(entriesDirectory() + "/" + entry.id + ".enc", cipher, error)) {
            Crypto::wipe(master);
            m_ignoreWatcher = false;
            return false;
        }
        plainToRemove.append(entriesDirectory() + "/" + entry.id + ".md");
    }

    m_encrypted = true;
    m_salt = salt;
    m_storedKdfParams = m_kdfParams;
    m_wrappedKey = wrapped;
    m_masterKey = master;
    Crypto::wipe(master);

    if (!writeMetadata(error)) {
        m_ignoreWatcher = false;
        return false;
    }

    for (const QString &plainPath : plainToRemove)
        QFile::remove(plainPath);

    if (rememberInSession && m_keyring)
        m_keyring->storeSessionKey(m_vaultId, m_masterKey);

    m_ignoreWatcher = false;
    rearmWatcher();
    emit lockStateChanged();
    emit entriesChanged();
    return true;
}

bool Vault::disableEncryption(const QString &currentPassphrase, QString *error) {
    if (!m_encrypted)
        return true;
    QByteArray verified = unwrapKey(currentPassphrase, error);
    if (verified.isEmpty())
        return false;

    if (m_masterKey.isEmpty()) {
        m_masterKey = verified;
        loadEntries(nullptr);
    }
    Crypto::wipe(verified);

    m_ignoreWatcher = true;
    QStringList encToRemove;
    for (const Entry &entry : m_entries) {
        if (!writeAtomic(entriesDirectory() + "/" + entry.id + ".md", entry.toMarkdown(), error)) {
            m_ignoreWatcher = false;
            return false;
        }
        encToRemove.append(entriesDirectory() + "/" + entry.id + ".enc");
    }

    m_encrypted = false;
    m_salt.clear();
    m_wrappedKey.clear();
    Crypto::wipe(m_masterKey);
    if (m_keyring)
        m_keyring->clearSessionKey(m_vaultId);

    if (!writeMetadata(error)) {
        m_ignoreWatcher = false;
        return false;
    }

    for (const QString &encPath : encToRemove)
        QFile::remove(encPath);

    m_ignoreWatcher = false;
    rearmWatcher();
    emit lockStateChanged();
    emit entriesChanged();
    return true;
}

bool Vault::changePassphrase(const QString &currentPassphrase, const QString &newPassphrase, QString *error) {
    if (!m_encrypted) {
        if (error)
            *error = QStringLiteral("Vault is not encrypted");
        return false;
    }
    if (newPassphrase.isEmpty()) {
        if (error)
            *error = QStringLiteral("New passphrase cannot be empty");
        return false;
    }
    QByteArray master = unwrapKey(currentPassphrase, error);
    if (master.isEmpty())
        return false;

    const QByteArray newSalt = Crypto::randomBytes(Crypto::kSaltBytes);
    QByteArray newKek = Crypto::deriveKey(newPassphrase, newSalt, m_kdfParams);
    if (newKek.size() != Crypto::kKeyBytes) {
        Crypto::wipe(master);
        if (error)
            *error = QStringLiteral("Key derivation failed");
        return false;
    }
    const QByteArray newWrapped = Crypto::encrypt(master, newKek, keyWrapAad(m_vaultId));
    Crypto::wipe(newKek);
    Crypto::wipe(master);
    if (newWrapped.isEmpty()) {
        if (error)
            *error = QStringLiteral("Failed to re-wrap vault key");
        return false;
    }

    m_salt = newSalt;
    m_storedKdfParams = m_kdfParams;
    m_wrappedKey = newWrapped;
    m_ignoreWatcher = true;
    const bool ok = writeMetadata(error);
    m_ignoreWatcher = false;
    return ok;
}

bool Vault::loadEntries(QString *error) {
    QHash<QString, Entry> loaded;
    const QDir dir(entriesDirectory());
    const QString ext = m_encrypted ? QStringLiteral("*.enc") : QStringLiteral("*.md");
    const QFileInfoList files = dir.entryInfoList({ext}, QDir::Files);
    for (const QFileInfo &info : files) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        QByteArray raw = file.readAll();
        QByteArray plain;
        if (m_encrypted) {
            bool ok = false;
            plain = Crypto::decrypt(raw, m_masterKey, entryAad(info.completeBaseName()), &ok);
            if (!ok) {
                if (error)
                    *error = QStringLiteral("Failed to decrypt entry %1").arg(info.fileName());
                continue;
            }
        } else {
            plain = raw;
        }
        Entry entry;
        if (Entry::fromMarkdown(plain, &entry))
            loaded.insert(entry.id, entry);
        Crypto::wipe(plain);
    }
    m_entries = std::move(loaded);
    return true;
}

bool Vault::writeEntryFile(const Entry &entry, QString *error) {
    if (isLocked()) {
        if (error)
            *error = QStringLiteral("Vault is locked");
        return false;
    }
    QByteArray payload = entry.toMarkdown();
    QByteArray toDisk = payload;
    if (m_encrypted) {
        toDisk = Crypto::encrypt(payload, m_masterKey, entryAad(entry.id));
        Crypto::wipe(payload);
        if (toDisk.isEmpty()) {
            if (error)
                *error = QStringLiteral("Failed to encrypt entry");
            return false;
        }
    }
    m_ignoreWatcher = true;
    const bool ok = writeAtomic(entryFilePath(entry.id), toDisk, error);
    m_ignoreWatcher = false;
    return ok;
}

QString Vault::entryFilePath(const QString &id) const {
    return entriesDirectory() + "/" + id + (m_encrypted ? ".enc" : ".md");
}

QByteArray Vault::readRawEntryFile(const QString &id) const {
    QFile file(entryFilePath(id));
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

QList<Entry> Vault::entries() const {
    QList<Entry> list;
    for (const Entry &entry : m_entries) {
        if (!entry.deleted)
            list.append(entry);
    }
    std::sort(list.begin(), list.end(), [](const Entry &a, const Entry &b) {
        if (a.created != b.created)
            return a.created > b.created;
        return a.updated > b.updated;
    });
    return list;
}

QList<Entry> Vault::allEntriesIncludingDeleted() const {
    return m_entries.values();
}

bool Vault::hasEntry(const QString &id) const {
    return m_entries.contains(id) && !m_entries.value(id).deleted;
}

Entry Vault::entry(const QString &id) const {
    return m_entries.value(id);
}

Entry Vault::createEntry(const QString &body, const QStringList &tags,
                         const QString &location, const QDateTime &created, QString *error) {
    if (isLocked()) {
        if (error)
            *error = QStringLiteral("Vault is locked");
        return {};
    }
    Entry entry = Entry::createNew(body, tags, location, created);
    if (!writeEntryFile(entry, error))
        return {};
    m_entries.insert(entry.id, entry);
    emit entriesChanged();
    return entry;
}

bool Vault::saveEntry(const Entry &input, QString *error) {
    if (isLocked()) {
        if (error)
            *error = QStringLiteral("Vault is locked");
        return false;
    }
    Entry entry = input;
    if (entry.id.isEmpty())
        entry.id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    if (!entry.created.isValid())
        entry.created = QDateTime::currentDateTime();
    entry.updated = QDateTime::currentDateTimeUtc();
    entry.tags = Entry::normalizeTags(entry.tags);
    entry.location = entry.location.trimmed();

    if (!writeEntryFile(entry, error))
        return false;
    m_entries.insert(entry.id, entry);
    emit entriesChanged();
    return true;
}

bool Vault::deleteEntry(const QString &id, QString *error) {
    if (isLocked()) {
        if (error)
            *error = QStringLiteral("Vault is locked");
        return false;
    }
    if (!m_entries.contains(id))
        return true;
    Entry entry = m_entries.value(id);
    entry.deleted = true;
    entry.updated = QDateTime::currentDateTimeUtc();
    if (!writeEntryFile(entry, error))
        return false;
    m_entries.insert(entry.id, entry);
    emit entriesChanged();
    return true;
}

Entry Vault::appendOrCreateToday(const QString &text, const QStringList &tags,
                                 const QString &location, bool forceNew, QString *error) {
    if (isLocked()) {
        if (error)
            *error = QStringLiteral("Vault is locked");
        return {};
    }
    if (!forceNew) {
        const QDate today = QDate::currentDate();
        for (const Entry &existing : entries()) {
            if (existing.created.toLocalTime().date() == today) {
                Entry updated = existing;
                if (!updated.body.isEmpty() && !text.isEmpty()) {
                    if (!updated.body.endsWith('\n'))
                        updated.body += '\n';
                    updated.body += '\n';
                }
                updated.body += text;
                QStringList mergedTags = updated.tags;
                mergedTags.append(tags);
                updated.tags = Entry::normalizeTags(mergedTags);
                if (updated.location.isEmpty() && !location.trimmed().isEmpty())
                    updated.location = location.trimmed();
                if (saveEntry(updated, error))
                    return updated;
                return {};
            }
        }
    }
    return createEntry(text, tags, location, {}, error);
}

bool Vault::writtenToday() const {
    const QDate today = QDate::currentDate();
    for (const Entry &entry : m_entries) {
        if (!entry.deleted && entry.created.toLocalTime().date() == today)
            return true;
    }
    return false;
}

int Vault::currentStreak() const {
    QSet<QDate> dates;
    for (const Entry &entry : m_entries) {
        if (!entry.deleted && entry.created.isValid())
            dates.insert(entry.created.toLocalTime().date());
    }
    if (dates.isEmpty())
        return 0;

    QDate cursor = QDate::currentDate();
    if (!dates.contains(cursor)) {
        cursor = cursor.addDays(-1);
        if (!dates.contains(cursor))
            return 0;
    }
    int streak = 0;
    while (dates.contains(cursor)) {
        ++streak;
        cursor = cursor.addDays(-1);
    }
    return streak;
}

QStringList Vault::allTags() const {
    QHash<QString, QString> canonical;
    for (const Entry &entry : m_entries) {
        if (entry.deleted)
            continue;
        for (const QString &tag : entry.tags) {
            const QString lower = tag.toLower();
            if (!canonical.contains(lower))
                canonical.insert(lower, tag);
        }
    }
    QStringList list = canonical.values();
    std::sort(list.begin(), list.end(), [](const QString &a, const QString &b) {
        return a.compare(b, Qt::CaseInsensitive) < 0;
    });
    return list;
}

void Vault::rearmWatcher() {
    const QStringList watched = m_watcher.files() + m_watcher.directories();
    if (!watched.isEmpty())
        m_watcher.removePaths(watched);
    if (!m_watchDirectory || m_directory.isEmpty())
        return;
    if (QFileInfo::exists(m_directory))
        m_watcher.addPath(m_directory);
    if (QFileInfo::exists(entriesDirectory()))
        m_watcher.addPath(entriesDirectory());
    const QString meta = m_directory + "/vault.json";
    if (QFileInfo::exists(meta))
        m_watcher.addPath(meta);
}

void Vault::enableScreenLockWatcher() {
    // Clear the session key automatically when the machine sleeps or the
    // logind session locks.
    QDBusConnection systemBus = QDBusConnection::systemBus();
    systemBus.connect(
        "org.freedesktop.login1",
        "/org/freedesktop/login1",
        "org.freedesktop.login1.Manager",
        "PrepareForSleep",
        this,
        SLOT(lock()));
    systemBus.connect(
        "org.freedesktop.login1",
        QString(),
        "org.freedesktop.login1.Session",
        "Lock",
        this,
        SLOT(lock()));
}
