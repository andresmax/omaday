#include "gitsync.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>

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

bool isNotFoundError(const QString &stderrText) {
    return stderrText.contains(QStringLiteral("Could not resolve to a Repository"), Qt::CaseInsensitive)
        || stderrText.contains(QStringLiteral("HTTP 404"), Qt::CaseInsensitive)
        || stderrText.contains(QStringLiteral("not found"), Qt::CaseInsensitive);
}

bool isValidGitHubSegment(const QString &segment) {
    static const QRegularExpression re(QStringLiteral("^[A-Za-z0-9._-]+$"));
    return !segment.isEmpty() && segment != QStringLiteral(".") && segment != QStringLiteral("..")
        && re.match(segment).hasMatch();
}

} // namespace

QString GitSync::parseGitHubRepoSlug(const QString &remoteUrl) {
    const QString trimmed = remoteUrl.trimmed();
    if (trimmed.isEmpty())
        return {};

    QString path;
    // SCP-like SSH syntax: git@github.com:owner/repo(.git)
    static const QRegularExpression scpRe(
        QStringLiteral("^(?:[^@\\s]+@)?(?:www\\.)?github\\.com:(.+)$"),
        QRegularExpression::CaseInsensitiveOption);
    if (const auto m = scpRe.match(trimmed); m.hasMatch()) {
        path = m.captured(1);
    } else {
        const QUrl url(trimmed);
        const QString scheme = url.scheme().toLower();
        const QString host = url.host().toLower();
        if ((scheme == QStringLiteral("https") || scheme == QStringLiteral("http")
             || scheme == QStringLiteral("ssh") || scheme == QStringLiteral("git"))
            && (host == QStringLiteral("github.com") || host == QStringLiteral("www.github.com"))) {
            path = url.path();
        } else {
            return {};
        }
    }

    while (path.startsWith('/'))
        path.remove(0, 1);
    while (path.endsWith('/'))
        path.chop(1);

    const QStringList parts = path.split('/', Qt::SkipEmptyParts);
    if (parts.size() != 2)
        return {};

    const QString owner = parts.at(0);
    QString repo = parts.at(1);
    if (repo.endsWith(QStringLiteral(".git"), Qt::CaseInsensitive))
        repo.chop(4);

    if (!isValidGitHubSegment(owner) || !isValidGitHubSegment(repo))
        return {};
    return owner + QLatin1Char('/') + repo;
}

QString GitSync::findGhExecutable() const {
    if (!m_ghOverride.isEmpty())
        return m_ghOverride;
    return QStandardPaths::findExecutable("gh");
}

void GitSync::verifyGitHubRepoPrivate(
    const QString &gh, const QString &fullRepo, const QString &workDir,
    std::function<void(RepoVisibilityStatus, const QString &, const QString &)> callback) {
    runProcess(gh, {"repo", "view", fullRepo, "--json", "url,isPrivate,visibility"}, workDir,
               [fullRepo, callback](int code, const QString &out, const QString &err) {
                   if (code != 0) {
                       if (isNotFoundError(err)) {
                           callback(RepoVisibilityStatus::NotFound, {},
                                    QStringLiteral("GitHub repository '%1' was not found.").arg(fullRepo));
                       } else {
                           callback(RepoVisibilityStatus::Unconfirmed, {},
                                    QStringLiteral("Could not confirm private visibility for GitHub repository '%1': %2")
                                        .arg(fullRepo, firstErrorLine(err, QStringLiteral("gh repo view failed."))));
                       }
                       return;
                   }

                   QJsonParseError parseErr;
                   const QJsonDocument doc = QJsonDocument::fromJson(out.toUtf8(), &parseErr);
                   if (parseErr.error != QJsonParseError::NoError || !doc.isObject()) {
                       callback(RepoVisibilityStatus::Unconfirmed, {},
                                QStringLiteral("Could not confirm private visibility for GitHub repository '%1' (invalid metadata).")
                                    .arg(fullRepo));
                       return;
                   }

                   const QJsonObject obj = doc.object();
                   const QJsonValue urlVal = obj.value(QStringLiteral("url"));
                   const QJsonValue privVal = obj.value(QStringLiteral("isPrivate"));
                   const QJsonValue visVal = obj.value(QStringLiteral("visibility"));
                   const QString url = urlVal.isString() ? urlVal.toString().trimmed() : QString();
                   const QString visibility = visVal.isString() ? visVal.toString().trimmed() : QString();
                   if (url.isEmpty() || !privVal.isBool() || visibility.isEmpty()) {
                       callback(RepoVisibilityStatus::Unconfirmed, {},
                                QStringLiteral("Could not confirm private visibility for GitHub repository '%1' (missing visibility fields).")
                                    .arg(fullRepo));
                       return;
                   }

                   if (!privVal.toBool() || visibility.compare(QStringLiteral("PRIVATE"), Qt::CaseInsensitive) != 0) {
                       callback(RepoVisibilityStatus::NotPrivate, url,
                                QStringLiteral("Refusing to use non-private GitHub repository '%1' (visibility: %2). Make it private or choose another repository before syncing.")
                                    .arg(fullRepo, visibility));
                       return;
                   }

                   callback(RepoVisibilityStatus::PrivateConfirmed, url, {});
               });
}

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
    const QString gh = findGhExecutable();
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
    const QString gh = findGhExecutable();
    const QString git = QStandardPaths::findExecutable("git");
    if (gh.isEmpty() || git.isEmpty()) {
        emit githubConnected(false, {}, QStringLiteral("Git and GitHub CLI (gh) are required."));
        return;
    }

    m_busy = true;
    m_vault = vault;
    m_locker = std::make_unique<QEventLoopLocker>();

    auto failConnect = [this](const QString &err) {
        m_busy = false;
        m_locker.reset();
        emit githubConnected(false, {}, err);
    };

    runProcess(gh, {"api", "user", "--jq", ".login"}, vault->directory(),
               [this, gh, vault, repoName, failConnect](int code, const QString &login, const QString &) {
                   if (code != 0 || login.isEmpty()) {
                       failConnect(QStringLiteral("Sign in first with 'gh auth login' in a terminal."));
                       return;
                   }
                   const QString fullRepo = login + "/" + repoName;
                   auto setupRemote = [this, vault](const QString &url) {
                       const QString gitUrl = url.endsWith(".git") ? url : (url + ".git");
                       ensureGitRepoAndRemote(vault, gitUrl, [this, gitUrl](bool ok, const QString &err) {
                           m_busy = false;
                           m_locker.reset();
                           emit githubConnected(ok, ok ? gitUrl : QString(), err);
                       });
                   };

                   // Require confirmed private visibility before reusing an existing repo;
                   // create a new private repo only when GitHub explicitly reports it absent.
                   verifyGitHubRepoPrivate(
                       gh, fullRepo, vault->directory(),
                       [this, gh, vault, fullRepo, setupRemote, failConnect](
                           RepoVisibilityStatus status, const QString &existingUrl, const QString &err) {
                           if (status == RepoVisibilityStatus::PrivateConfirmed) {
                               setupRemote(existingUrl);
                               return;
                           }
                           if (status != RepoVisibilityStatus::NotFound) {
                               failConnect(err);
                               return;
                           }

                           runProcess(gh, {"repo", "create", fullRepo, "--private",
                                           "--description", "Omaday journal vault"},
                                      vault->directory(),
                                      [this, gh, vault, fullRepo, setupRemote, failConnect](
                                          int createCode, const QString &, const QString &createErr) {
                                          if (createCode != 0) {
                                              failConnect(firstErrorLine(createErr, QStringLiteral("Could not create private GitHub repo.")));
                                              return;
                                          }
                                          // Confirm private visibility on the newly created repo before configuring origin.
                                          verifyGitHubRepoPrivate(
                                              gh, fullRepo, vault->directory(),
                                              [setupRemote, failConnect](
                                                  RepoVisibilityStatus createdStatus, const QString &createdUrl,
                                                  const QString &verifyErr) {
                                                  if (createdStatus != RepoVisibilityStatus::PrivateConfirmed) {
                                                      failConnect(verifyErr);
                                                      return;
                                                  }
                                                  setupRemote(createdUrl);
                                              });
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

    auto configure = [this, vault, cleaned] {
        ensureGitRepoAndRemote(vault, cleaned, [this, cleaned](bool ok, const QString &err) {
            m_busy = false;
            m_locker.reset();
            emit githubConnected(ok, ok ? cleaned : QString(), err);
        });
    };

    const QString ghSlug = parseGitHubRepoSlug(cleaned);
    if (ghSlug.isEmpty()) {
        configure();
        return;
    }

    const QString gh = findGhExecutable();
    if (gh.isEmpty()) {
        m_busy = false;
        m_locker.reset();
        emit githubConnected(false, {},
                             QStringLiteral("GitHub CLI (gh) is required to confirm private visibility for '%1'.").arg(ghSlug));
        return;
    }

    verifyGitHubRepoPrivate(gh, ghSlug, vault->directory(),
                            [this, configure](RepoVisibilityStatus status, const QString &, const QString &err) {
                                if (status != RepoVisibilityStatus::PrivateConfirmed) {
                                    m_busy = false;
                                    m_locker.reset();
                                    emit githubConnected(false, {}, err);
                                    return;
                                }
                                configure();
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
    const QString cleanedRemote = remoteUrl.trimmed();

    auto runSyncFlow = [this, vault, git, dir, cleanedRemote] {
    ensureGitRepoAndRemote(vault, cleanedRemote, [this, git, dir](bool repoOk, const QString &repoErr) {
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
    };

    // Never push a journal vault to a GitHub repository unless private visibility is confirmed.
    const QString ghSlug = parseGitHubRepoSlug(cleanedRemote);
    if (ghSlug.isEmpty()) {
        runSyncFlow();
        return;
    }

    const QString gh = findGhExecutable();
    if (gh.isEmpty()) {
        finishSync(false, QStringLiteral("GitHub CLI (gh) is required to confirm private visibility for '%1' before pushing.").arg(ghSlug));
        return;
    }

    verifyGitHubRepoPrivate(gh, ghSlug, dir,
                            [this, runSyncFlow](RepoVisibilityStatus status, const QString &, const QString &err) {
                                if (status != RepoVisibilityStatus::PrivateConfirmed) {
                                    finishSync(false, err);
                                    return;
                                }
                                runSyncFlow();
                            });
}

void GitSync::finishSync(bool ok, const QString &error) {
    m_busy = false;
    m_locker.reset();
    const QString iso = ok ? QDateTime::currentDateTimeUtc().toString(Qt::ISODate) : QString();
    emit finished(ok, iso, error);
}
