#pragma once

#include <QByteArray>
#include <QHash>
#include <QString>

// Stores unlocked vault master keys in the login-session keyring and sync
// credentials in the default OS keyring. Abstract so tests use an in-memory
// implementation without touching the desktop's keyring.
class Keyring {
public:
    virtual ~Keyring() = default;

    virtual bool storeSessionKey(const QString &vaultId, const QByteArray &key) = 0;
    virtual QByteArray loadSessionKey(const QString &vaultId) = 0;
    virtual void clearSessionKey(const QString &vaultId) = 0;

    virtual bool storeSecret(const QString &account, const QString &secret) = 0;
    virtual QString loadSecret(const QString &account) = 0;
    virtual void clearSecret(const QString &account) = 0;
};

class SecretServiceKeyring : public Keyring {
public:
    bool storeSessionKey(const QString &vaultId, const QByteArray &key) override;
    QByteArray loadSessionKey(const QString &vaultId) override;
    void clearSessionKey(const QString &vaultId) override;

    bool storeSecret(const QString &account, const QString &secret) override;
    QString loadSecret(const QString &account) override;
    void clearSecret(const QString &account) override;
};

class MemoryKeyring : public Keyring {
public:
    ~MemoryKeyring() override;

    bool storeSessionKey(const QString &vaultId, const QByteArray &key) override;
    QByteArray loadSessionKey(const QString &vaultId) override;
    void clearSessionKey(const QString &vaultId) override;

    bool storeSecret(const QString &account, const QString &secret) override;
    QString loadSecret(const QString &account) override;
    void clearSecret(const QString &account) override;

private:
    QHash<QString, QByteArray> m_sessionKeys;
    QHash<QString, QString> m_secrets;
};
