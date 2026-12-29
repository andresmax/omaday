#include "keyring.h"
#include "crypto.h"

// Avoid Qt's signals macro colliding with GLib's struct fields in libsecret.
#undef signals
#include <libsecret/secret.h>

namespace {

const SecretSchema *omadaySchema() {
    static const SecretSchema schema = {
        "org.omarchy.omaday",
        SECRET_SCHEMA_NONE,
        {
            {"kind", SECRET_SCHEMA_ATTRIBUTE_STRING},
            {"account", SECRET_SCHEMA_ATTRIBUTE_STRING},
            {nullptr, static_cast<SecretSchemaAttributeType>(0)},
        },
        0,
        nullptr,
        nullptr,
        nullptr,
        nullptr,
        nullptr,
        nullptr,
        nullptr,
    };
    return &schema;
}

} // namespace

bool SecretServiceKeyring::storeSessionKey(const QString &vaultId, const QByteArray &key) {
    if (vaultId.isEmpty() || key.isEmpty())
        return false;
    QByteArray b64 = key.toBase64();
    const QByteArray acct = vaultId.toUtf8();
    GError *err = nullptr;
    const gboolean ok = secret_password_store_sync(
        omadaySchema(),
        SECRET_COLLECTION_SESSION,
        "Omaday vault session key",
        b64.constData(),
        nullptr,
        &err,
        "kind", "vault-session-key",
        "account", acct.constData(),
        nullptr);
    Crypto::wipe(b64);
    if (err)
        g_error_free(err);
    return ok == TRUE;
}

QByteArray SecretServiceKeyring::loadSessionKey(const QString &vaultId) {
    if (vaultId.isEmpty())
        return {};
    const QByteArray acct = vaultId.toUtf8();
    GError *err = nullptr;
    gchar *pw = secret_password_lookup_sync(
        omadaySchema(),
        nullptr,
        &err,
        "kind", "vault-session-key",
        "account", acct.constData(),
        nullptr);
    if (err)
        g_error_free(err);
    if (!pw)
        return {};
    QByteArray decoded = QByteArray::fromBase64(QByteArray(pw));
    secret_password_free(pw);
    return decoded;
}

void SecretServiceKeyring::clearSessionKey(const QString &vaultId) {
    if (vaultId.isEmpty())
        return;
    const QByteArray acct = vaultId.toUtf8();
    GError *err = nullptr;
    secret_password_clear_sync(
        omadaySchema(),
        nullptr,
        &err,
        "kind", "vault-session-key",
        "account", acct.constData(),
        nullptr);
    if (err)
        g_error_free(err);
}

bool SecretServiceKeyring::storeSecret(const QString &account, const QString &secret) {
    if (account.isEmpty())
        return false;
    const QByteArray acct = account.toUtf8();
    QByteArray value = secret.toUtf8();
    GError *err = nullptr;
    const gboolean ok = secret_password_store_sync(
        omadaySchema(),
        SECRET_COLLECTION_DEFAULT,
        "Omaday sync credential",
        value.constData(),
        nullptr,
        &err,
        "kind", "sync-secret",
        "account", acct.constData(),
        nullptr);
    Crypto::wipe(value);
    if (err)
        g_error_free(err);
    return ok == TRUE;
}

QString SecretServiceKeyring::loadSecret(const QString &account) {
    if (account.isEmpty())
        return {};
    const QByteArray acct = account.toUtf8();
    GError *err = nullptr;
    gchar *pw = secret_password_lookup_sync(
        omadaySchema(),
        nullptr,
        &err,
        "kind", "sync-secret",
        "account", acct.constData(),
        nullptr);
    if (err)
        g_error_free(err);
    if (!pw)
        return {};
    const QString result = QString::fromUtf8(pw);
    secret_password_free(pw);
    return result;
}

void SecretServiceKeyring::clearSecret(const QString &account) {
    if (account.isEmpty())
        return;
    const QByteArray acct = account.toUtf8();
    GError *err = nullptr;
    secret_password_clear_sync(
        omadaySchema(),
        nullptr,
        &err,
        "kind", "sync-secret",
        "account", acct.constData(),
        nullptr);
    if (err)
        g_error_free(err);
}

MemoryKeyring::~MemoryKeyring() {
    for (auto it = m_sessionKeys.begin(); it != m_sessionKeys.end(); ++it)
        Crypto::wipe(it.value());
}

bool MemoryKeyring::storeSessionKey(const QString &vaultId, const QByteArray &key) {
    m_sessionKeys.insert(vaultId, key);
    return true;
}

QByteArray MemoryKeyring::loadSessionKey(const QString &vaultId) {
    return m_sessionKeys.value(vaultId);
}

void MemoryKeyring::clearSessionKey(const QString &vaultId) {
    if (auto it = m_sessionKeys.find(vaultId); it != m_sessionKeys.end()) {
        Crypto::wipe(it.value());
        m_sessionKeys.erase(it);
    }
}

bool MemoryKeyring::storeSecret(const QString &account, const QString &secret) {
    m_secrets.insert(account, secret);
    return true;
}

QString MemoryKeyring::loadSecret(const QString &account) {
    return m_secrets.value(account);
}

void MemoryKeyring::clearSecret(const QString &account) {
    m_secrets.remove(account);
}
