#pragma once

#include "vault.h"

#include <QEventLoopLocker>
#include <QObject>
#include <QProcess>
#include <QString>
#include <QStringList>
#include <functional>
#include <memory>

// Asynchronous Git / GitHub private-repo sync engine for Omaday vaults.
// All git/gh commands run via async QProcess (never blocking the GUI thread)
// and hold a QEventLoopLocker while syncing so closing the window finishes
// cleanly.
class GitSync : public QObject {
    Q_OBJECT

public:
    explicit GitSync(QObject *parent = nullptr);
    ~GitSync() override;

    bool isBusy() const { return m_busy; }

    // Probes whether `gh` is installed and authenticated, returning the GitHub username.
    void checkGhAuth();

    // 1-click GitHub setup: creates or reuses a private `<user>/<repoName>` repo
    // via `gh`, initializes git in the vault, and emits githubConnected(remoteUrl).
    void connectGitHub(Vault *vault, const QString &repoName = QStringLiteral("omaday-vault"));

    // Connects the vault to any existing Git remote URL (GitHub, GitLab, SSH, etc.).
    void connectRemote(Vault *vault, const QString &remoteUrl);

    // Removes the configured git remote from the vault (leaves local entries untouched).
    void disconnectRemote(Vault *vault);

    // Bidirectional sync: commit local changes, pull/rebase remote, push, reload vault.
    void startSync(Vault *vault, const QString &remoteUrl);

    // Extracts "owner/repo" when remoteUrl points at github.com; empty otherwise.
    static QString parseGitHubRepoSlug(const QString &remoteUrl);

    // Overrides `gh` lookup for unit tests (empty uses PATH).
    void setGhExecutableForTest(const QString &path) { m_ghOverride = path; }

signals:
    void ghAuthChecked(bool available, const QString &username);
    void githubConnected(bool ok, const QString &remoteUrl, const QString &error);
    void finished(bool ok, const QString &lastSyncedIso, const QString &error);

private:
    enum class RepoVisibilityStatus {
        PrivateConfirmed,
        NotPrivate,
        NotFound,
        Unconfirmed,
    };

    struct Step {
        QString program;
        QStringList args;
        QString workDir;
        bool allowFailure = false;
        std::function<void(int exitCode, const QString &stdoutText, const QString &stderrText)> onDone;
    };

    QString findGhExecutable() const;
    void verifyGitHubRepoPrivate(const QString &gh, const QString &fullRepo, const QString &workDir,
                                 std::function<void(RepoVisibilityStatus, const QString &, const QString &)> callback);
    void runProcess(const QString &program, const QStringList &args, const QString &workDir,
                    std::function<void(int, const QString &, const QString &)> callback);
    void ensureGitRepoAndRemote(Vault *vault, const QString &remoteUrl,
                                std::function<void(bool, const QString &)> done);
    void finishSync(bool ok, const QString &error = {});

    bool m_busy = false;
    Vault *m_vault = nullptr;
    std::unique_ptr<QEventLoopLocker> m_locker;
    QProcess *m_activeProcess = nullptr;
    QString m_ghOverride;
};
