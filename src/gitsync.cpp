#include "gitsync.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>
#include <QStandardPaths>

namespace {

void ensureGitIgnore(const QString &vaultDir) {
    const QString path = vaultDir + "/.gitignore";
    if (QFileInfo::exists(path))
        return;
    QSaveFile f(path);
    f.setDirectWriteFallback(false);
    if (f.open(QIODevice::WriteOnly)) {
        f.write("sync-state.json\nconflicts/\n*.tmp\n");
        f.commit();
    }
}

QString firstErrorLine(const QString &stderrText, const QString &fallback) {
    for (QString line : stderrText.split('\n', Qt::SkipEmptyParts)) {
        line = line.trimmed();
        if (!line.isEmpty())
            return line;
    }
    return fallback;
}

} // namespace

GitSync::GitSync(QObject *parent) : QObject(parent) {}

GitSync::~GitSync() {
    if (m_activeProcess) {
        m_activeProcess->disconnect();
        if (m_activeProcess->state() != QProcess::NotRunning) {
            m_activeProcess->kill();
            m_activeProcess->waitForFinished(1000);
        }
        m_activeProcess->deleteLater();
        m_activeProcess = nullptr;
    }
}

void GitSync::runProcess(const QString &program, const QStringList &args, const QString &workDir,
                         std::function<void(int, const QString &, const QString &)> callback) {
    auto *proc = new QProcess(this);
    m_activeProcess = proc;
    if (!workDir.isEmpty())
        proc->setWorkingDirectory(workDir);
    // Never hang waiting for an interactive terminal prompt.
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert("GIT_TERMINAL_PROMPT", "0");
    proc->setProcessEnvironment(env);

    connect(proc, &QProcess::errorOccurred, this, [this, proc, callback](QProcess::ProcessError) {
        if (m_activeProcess == proc)
            m_activeProcess = nullptr;
        const QString err = proc->errorString();
        proc->deleteLater();
        callback(-1, {}, err);
    });
    connect(proc, &QProcess::finished, this, [this, proc, callback](int code, QProcess::ExitStatus status) {
        if (m_activeProcess == proc)
            m_activeProcess = nullptr;
        const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        proc->deleteLater();
        callback(status == QProcess::NormalExit ? code : -1, out, err);
    });
    proc->start(program, args);
}

void GitSync::checkGhAuth() {
    const QString gh = QStandardPaths::findExecutable("gh");
    if (gh.isEmpty()) {
        emit ghAuthChecked(false, {});
        return;
    }
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError) {
        proc->deleteLater();
        emit ghAuthChecked(false, {});
    });
    connect(proc, &QProcess::finished, this, [this, proc](int code, QProcess::ExitStatus status) {
        const QString login = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
        proc->deleteLater();
        emit ghAuthChecked(code == 0 && status == QProcess::NormalExit && !login.isEmpty(), login);
    });
    proc->start(gh, {"api", "user", "--jq", ".login"});
}

void GitSync::connectGitHub(Vault *vault, const QString &repoName) {
    if (m_busy || !vault)
        return;
    const QString gh = QStandardPaths::findExecutable("gh");
    const QString git = QStandardPaths::findExecutable("git");
    if (gh.isEmpty() || git.isEmpty()) {
        emit githubConnected(false, {}, QStringLiteral("Git and GitHub CLI (gh) are required."));
        return;
    }

    m_busy = true;
    m_vault = vault;
    m_locker = std::make_unique<QEventLoopLocker>();

    runProcess(gh, {"api", "user", "--jq", ".login"}, vault->directory(),
               [this, gh, vault, repoName](int code, const QString &login, const QString &) {
                   if (code != 0 || login.isEmpty()) {
                       m_busy = false;
                       m_locker.reset();
                       emit githubConnected(false, {}, QStringLiteral("Sign in first with 'gh auth login' in a terminal."));
                       return;
                   }
                   const QString fullRepo = login + "/" + repoName;
                   // Check if the private repo already exists; create it if not.
                   runProcess(gh, {"repo", "view", fullRepo, "--json", "url", "--jq", ".url"}, vault->directory(),
                              [this, gh, vault, fullRepo](int viewCode, const QString &existingUrl, const QString &) {
                                  auto setupRemote = [this, vault](const QString &url) {
                                      const QString gitUrl = url.endsWith(".git") ? url : (url + ".git");
                                      ensureGitRepoAndRemote(vault, gitUrl, [this, gitUrl](bool ok, const QString &err) {
                                          m_busy = false;
                                          m_locker.reset();
                                          emit githubConnected(ok, ok ? gitUrl : QString(), err);
                                      });
                                  };
                                  if (viewCode == 0 && !existingUrl.isEmpty()) {
                                      setupRemote(existingUrl);
                                      return;
                                  }
                                  runProcess(gh, {"repo", "create", fullRepo, "--private",
                                                  "--description", "Omaday journal vault"},
                                             vault->directory(),
                                             [this, fullRepo, setupRemote](int createCode, const QString &out, const QString &err) {
                                                 if (createCode != 0) {
                                                     m_busy = false;
                                                     m_locker.reset();
                                                     emit githubConnected(false, {}, firstErrorLine(err, QStringLiteral("Could not create private GitHub repo.")));
                                                     return;
                                                 }
                                                 const QString url = out.startsWith("http")
                                                     ? out
                                                     : ("https://github.com/" + fullRepo);
                                                 setupRemote(url);
                                             });
                              });
               });
}

void GitSync::connectRemote(Vault *vault, const QString &remoteUrl) {
    if (m_busy || !vault)
        return;
    const QString cleaned = remoteUrl.trimmed();
    if (cleaned.isEmpty()) {
        emit githubConnected(false, {}, QStringLiteral("Enter a Git repository URL."));
        return;
    }
    m_busy = true;
    m_vault = vault;
    m_locker = std::make_unique<QEventLoopLocker>();
    ensureGitRepoAndRemote(vault, cleaned, [this, cleaned](bool ok, const QString &err) {
        m_busy = false;
        m_locker.reset();
        emit githubConnected(ok, ok ? cleaned : QString(), err);
    });
}

void GitSync::disconnectRemote(Vault *vault) {
    if (!vault || !QFileInfo::exists(vault->directory() + "/.git"))
        return;
    const QString git = QStandardPaths::findExecutable("git");
    if (git.isEmpty())
        return;
    auto *proc = new QProcess(this);
    proc->setWorkingDirectory(vault->directory());
    connect(proc, &QProcess::finished, proc, &QObject::deleteLater);
    proc->start(git, {"remote", "remove", "origin"});
}

void GitSync::ensureGitRepoAndRemote(Vault *vault, const QString &remoteUrl,
                                     std::function<void(bool, const QString &)> done) {
    const QString git = QStandardPaths::findExecutable("git");
    if (git.isEmpty()) {
        done(false, QStringLiteral("git is not installed."));
        return;
    }
    const QString dir = vault->directory();
    ensureGitIgnore(dir);

    auto configureRemote = [this, git, dir, remoteUrl, done] {
        // Ensure a local git identity exists so commits never fail on fresh machines.
        runProcess(git, {"config", "user.name"}, dir, [this, git, dir, remoteUrl, done](int nameCode, const QString &nameOut, const QString &) {
            auto setRemote = [this, git, dir, remoteUrl, done] {
                runProcess(git, {"remote", "get-url", "origin"}, dir,
                           [this, git, dir, remoteUrl, done](int hasCode, const QString &, const QString &) {
                               const QStringList remoteArgs = (hasCode == 0)
                                   ? QStringList{"remote", "set-url", "origin", remoteUrl}
                                   : QStringList{"remote", "add", "origin", remoteUrl};
                               runProcess(git, remoteArgs, dir, [done](int rc, const QString &, const QString &err) {
                                   if (rc != 0)
                                       done(false, firstErrorLine(err, QStringLiteral("Could not set git remote.")));
                                   else
                                       done(true, {});
                               });
                           });
            };
            if (nameCode != 0 || nameOut.isEmpty()) {
                runProcess(git, {"config", "user.name", "Omaday"}, dir, [this, git, dir, setRemote](int, const QString &, const QString &) {
                    runProcess(git, {"config", "user.email", "omaday@local"}, dir, [setRemote](int, const QString &, const QString &) {
                        setRemote();
                    });
                });
            } else {
                setRemote();
            }
        });
    };

    if (QFileInfo::exists(dir + "/.git")) {
        configureRemote();
    } else {
        runProcess(git, {"init", "-b", "main"}, dir, [configureRemote, done](int rc, const QString &, const QString &err) {
            if (rc != 0)
                done(false, firstErrorLine(err, QStringLiteral("Could not initialize git repository.")));
            else
                configureRemote();
        });
    }
}

void GitSync::startSync(Vault *vault, const QString &remoteUrl) {
    if (m_busy)
        return;
    if (!vault || remoteUrl.trimmed().isEmpty()) {
        emit finished(false, {}, QStringLiteral("Sync is not configured."));
        return;
    }

    const QString git = QStandardPaths::findExecutable("git");
    if (git.isEmpty()) {
        emit finished(false, {}, QStringLiteral("git is not installed."));
        return;
    }

    m_busy = true;
    m_vault = vault;
    m_locker = std::make_unique<QEventLoopLocker>();
    const QString dir = vault->directory();

    ensureGitRepoAndRemote(vault, remoteUrl.trimmed(), [this, git, dir](bool repoOk, const QString &repoErr) {
        if (!repoOk) {
            finishSync(false, repoErr);
            return;
        }

        // 1. Stage vault metadata, .gitignore, and entries directory.
        QStringList addArgs{"add", "--", ".gitignore", "vault.json"};
        if (QFileInfo::exists(dir + "/entries"))
            addArgs.append("entries");

        runProcess(git, addArgs, dir, [this, git, dir](int addRc, const QString &, const QString &addErr) {
            if (addRc != 0) {
                finishSync(false, firstErrorLine(addErr, QStringLiteral("Failed to stage journal entries.")));
                return;
            }

            // 2. Check if there are staged changes to commit.
            runProcess(git, {"status", "--porcelain"}, dir, [this, git, dir](int, const QString &statusOut, const QString &) {
                auto fetchAndMerge = [this, git, dir] {
                    // 3. Fetch remote main (if it already exists).
                    runProcess(git, {"fetch", "origin"}, dir, [this, git, dir](int fetchRc, const QString &, const QString &fetchErr) {
                        if (fetchRc != 0) {
                            finishSync(false, firstErrorLine(fetchErr, QStringLiteral("Could not reach remote repository.")));
                            return;
                        }

                        // Check whether origin/main exists yet.
                        runProcess(git, {"rev-parse", "--verify", "origin/main"}, dir,
                                   [this, git, dir](int refRc, const QString &, const QString &) {
                                       auto pushStep = [this, git, dir](bool pulledRemote) {
                                           // 5. Push local main to origin/main.
                                           runProcess(git, {"push", "-u", "origin", "main"}, dir,
                                                      [this, pulledRemote](int pushRc, const QString &, const QString &pushErr) {
                                                          if (pushRc != 0) {
                                                              finishSync(false, firstErrorLine(pushErr, QStringLiteral("Push to remote failed.")));
                                                              return;
                                                          }
                                                          if (pulledRemote && m_vault)
                                                              m_vault->reloadFromDisk();
                                                          finishSync(true);
                                                      });
                                       };

                                       if (refRc != 0) {
                                           // Brand new empty remote repo — just push our branch.
                                           pushStep(false);
                                           return;
                                       }

                                       // Check if local vault has no entries yet (fresh machine adopting remote).
                                       const bool localEmpty = m_vault && m_vault->allEntriesIncludingDeleted().isEmpty();
                                       const QStringList mergeArgs = localEmpty
                                           ? QStringList{"reset", "--hard", "origin/main"}
                                           : QStringList{"merge", "--no-edit", "--allow-unrelated-histories", "-X", "ours", "origin/main"};

                                       runProcess(git, mergeArgs, dir,
                                                  [this, pushStep](int mergeRc, const QString &, const QString &mergeErr) {
                                                      if (mergeRc != 0) {
                                                          finishSync(false, firstErrorLine(mergeErr, QStringLiteral("Could not merge remote journal changes.")));
                                                          return;
                                                      }
                                                      pushStep(true);
                                                  });
                                   });
                    });
                };

                if (statusOut.isEmpty()) {
                    fetchAndMerge();
                    return;
                }

                const QString msg = "Sync " + QDateTime::currentDateTimeUtc().toString("yyyy-MM-dd HH:mm");
                runProcess(git, {"commit", "-m", msg}, dir, [this, fetchAndMerge](int commitRc, const QString &, const QString &commitErr) {
                    if (commitRc != 0) {
                        finishSync(false, firstErrorLine(commitErr, QStringLiteral("Failed to commit local entries.")));
                        return;
                    }
                    fetchAndMerge();
                });
            });
        });
    });
}

void GitSync::finishSync(bool ok, const QString &error) {
    m_busy = false;
    m_locker.reset();
    const QString iso = ok ? QDateTime::currentDateTimeUtc().toString(Qt::ISODate) : QString();
    emit finished(ok, iso, error);
}
