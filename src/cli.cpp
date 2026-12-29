#include "cli.h"
#include "backend.h"
#include "dayoneimport.h"
#include "s3sync.h"
#include "vault.h"

#include <QCoreApplication>
#include <QEventLoop>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSet>
#include <QTextStream>
#include <iostream>

namespace Cli {

namespace {

const QSet<QString> &headlessCommands() {
    static const QSet<QString> cmds{
        "status", "unlock", "lock", "quick", "list", "sync", "import",
        "--help", "-h", "help", "--version", "-v", "version",
    };
    return cmds;
}

void printJson(const QJsonObject &obj) {
    const QByteArray bytes = QJsonDocument(obj).toJson(QJsonDocument::Compact);
    std::cout << bytes.constData() << '\n';
}

void printError(const QString &msg, bool json) {
    if (json) {
        QJsonObject obj;
        obj.insert("ok", false);
        obj.insert("error", msg);
        const QByteArray bytes = QJsonDocument(obj).toJson(QJsonDocument::Compact);
        std::cerr << bytes.constData() << '\n';
    } else {
        std::cerr << msg.toStdString() << '\n';
    }
}

void printHelp() {
    std::cout << "omaday — native journal for Omarchy\n\n"
              << "Usage:\n"
              << "  omaday [open] [--vault PATH]            Launch the desktop app\n"
              << "  omaday status [--vault PATH] [--json]   Show vault status and streak\n"
              << "  omaday unlock [--vault PATH] [--json]   Unlock encrypted vault (reads passphrase from stdin)\n"
              << "  omaday lock [--vault PATH] [--json]     Lock vault and clear session key\n"
              << "  omaday quick [--text TEXT] [--tags A,B] [--location LOC] [--new] [--vault PATH] [--json]\n"
              << "  omaday list [--tag TAG] [--query Q] [--limit N] [--vault PATH] [--json]\n"
              << "  omaday import dayone FILE [--vault PATH] [--json]   Import Day One JSON/ZIP export\n"
              << "  omaday sync [--vault PATH] [--json]     Sync vault with configured Cloudflare R2 / S3 bucket\n";
}

QString firstCommand(const QStringList &args) {
    for (int i = 1; i < args.size(); ++i) {
        const QString &a = args.at(i);
        if (a == "--vault") {
            ++i;
            continue;
        }
        if (a.startsWith("--vault="))
            continue;
        return a;
    }
    return {};
}

} // namespace

bool isHeadlessCommand(const QStringList &args) {
    const QString cmd = firstCommand(args);
    return !cmd.isEmpty() && headlessCommands().contains(cmd);
}

int run(const QStringList &args, Keyring *injectedKeyring) {
    QString vaultPath;
    bool json = false;
    QString command;
    QString text;
    bool hasText = false;
    QStringList tags;
    QString location;
    bool forceNew = false;
    QString filterTag;
    QString filterQuery;
    int limit = 50;
    QStringList positionals;

    for (int i = 1; i < args.size(); ++i) {
        const QString &a = args.at(i);
        if (a == "--json") {
            json = true;
        } else if (a == "--new") {
            forceNew = true;
        } else if (a == "--vault" && i + 1 < args.size()) {
            vaultPath = args.at(++i);
        } else if (a.startsWith("--vault=")) {
            vaultPath = a.mid(8);
        } else if (a == "--text" && i + 1 < args.size()) {
            text = args.at(++i);
            hasText = true;
        } else if (a.startsWith("--text=")) {
            text = a.mid(7);
            hasText = true;
        } else if (a == "--tags" && i + 1 < args.size()) {
            tags = args.at(++i).split(',', Qt::SkipEmptyParts);
        } else if (a.startsWith("--tags=")) {
            tags = a.mid(7).split(',', Qt::SkipEmptyParts);
        } else if (a == "--location" && i + 1 < args.size()) {
            location = args.at(++i);
        } else if (a.startsWith("--location=")) {
            location = a.mid(11);
        } else if (a == "--tag" && i + 1 < args.size()) {
            filterTag = args.at(++i);
        } else if (a == "--query" && i + 1 < args.size()) {
            filterQuery = args.at(++i);
        } else if (a == "--limit" && i + 1 < args.size()) {
            limit = std::max(1, args.at(++i).toInt());
        } else if (command.isEmpty()) {
            command = a;
        } else {
            positionals.append(a);
        }
    }

    if (command == "--help" || command == "-h" || command == "help") {
        printHelp();
        return 0;
    }
    if (command == "--version" || command == "-v" || command == "version") {
        std::cout << "omaday " << QCoreApplication::applicationVersion().toStdString() << '\n';
        return 0;
    }

    SecretServiceKeyring defaultKeyring;
    Keyring *keyring = injectedKeyring ? injectedKeyring : &defaultKeyring;

    Vault vault(keyring);
    vault.setWatchDirectory(false);
    QString err;
    if (!vault.open(vaultPath, &err)) {
        printError(err, json);
        return 1;
    }

    if (command == "status") {
        QJsonObject obj;
        obj.insert("ok", true);
        obj.insert("vaultPath", vault.directory());
        obj.insert("vaultId", vault.vaultId());
        obj.insert("encrypted", vault.isEncrypted());
        obj.insert("locked", vault.isLocked());
        obj.insert("entryCount", vault.entries().size());
        obj.insert("writtenToday", vault.isLocked() ? false : vault.writtenToday());
        obj.insert("streak", vault.isLocked() ? 0 : vault.currentStreak());
        if (json) {
            printJson(obj);
        } else {
            std::cout << "Vault: " << vault.directory().toStdString() << '\n'
                      << "Encrypted: " << (vault.isEncrypted() ? "yes" : "no") << '\n'
                      << "Locked: " << (vault.isLocked() ? "yes" : "no") << '\n';
            if (!vault.isLocked()) {
                std::cout << "Entries: " << vault.entries().size() << '\n'
                          << "Written today: " << (vault.writtenToday() ? "yes" : "no") << '\n'
                          << "Streak: " << vault.currentStreak() << " days\n";
            }
        }
        return 0;
    }

    if (command == "lock") {
        vault.lock();
        if (json) {
            QJsonObject obj;
            obj.insert("ok", true);
            obj.insert("locked", vault.isLocked());
            printJson(obj);
        } else {
            std::cout << "Vault locked.\n";
        }
        return 0;
    }

    if (command == "unlock") {
        if (!vault.isEncrypted()) {
            if (json) {
                QJsonObject obj;
                obj.insert("ok", true);
                obj.insert("locked", false);
                printJson(obj);
            }
            return 0;
        }
        QTextStream in(stdin);
        QString passphrase = in.readLine();
        if (passphrase.endsWith('\r'))
            passphrase.chop(1);
        if (!vault.unlock(passphrase, true, &err)) {
            printError(err, json);
            return 1;
        }
        if (json) {
            QJsonObject obj;
            obj.insert("ok", true);
            obj.insert("locked", false);
            obj.insert("entryCount", vault.entries().size());
            obj.insert("writtenToday", vault.writtenToday());
            obj.insert("streak", vault.currentStreak());
            printJson(obj);
        } else {
            std::cout << "Vault unlocked.\n";
        }
        return 0;
    }

    if (command == "quick") {
        if (vault.isLocked()) {
            printError("Vault is locked. Run `omaday unlock` first.", json);
            return 1;
        }
        if (!hasText) {
            QTextStream in(stdin);
            text = in.readAll().trimmed();
        }
        if (text.trimmed().isEmpty()) {
            printError("Entry text cannot be empty.", json);
            return 1;
        }
        const Entry entry = vault.appendOrCreateToday(text, tags, location, forceNew, &err);
        if (entry.id.isEmpty()) {
            printError(err, json);
            return 1;
        }
        if (json) {
            QJsonObject obj;
            obj.insert("ok", true);
            obj.insert("entry", entry.toJson(false));
            obj.insert("writtenToday", vault.writtenToday());
            obj.insert("streak", vault.currentStreak());
            printJson(obj);
        } else {
            std::cout << "Saved entry " << entry.id.toStdString() << '\n';
        }
        return 0;
    }

    if (command == "list") {
        if (vault.isLocked()) {
            printError("Vault is locked. Run `omaday unlock` first.", json);
            return 1;
        }
        QJsonArray arr;
        int shown = 0;
        for (const Entry &entry : vault.entries()) {
            if (!filterTag.isEmpty()) {
                bool hasTag = false;
                for (const QString &t : entry.tags) {
                    if (t.compare(filterTag, Qt::CaseInsensitive) == 0) {
                        hasTag = true;
                        break;
                    }
                }
                if (!hasTag)
                    continue;
            }
            if (!filterQuery.isEmpty()) {
                const bool match = entry.body.contains(filterQuery, Qt::CaseInsensitive)
                                   || entry.location.contains(filterQuery, Qt::CaseInsensitive)
                                   || entry.tags.join(' ').contains(filterQuery, Qt::CaseInsensitive);
                if (!match)
                    continue;
            }
            if (json) {
                arr.append(entry.toJson(false));
            } else {
                std::cout << entry.created.toLocalTime().toString("yyyy-MM-dd HH:mm").toStdString()
                          << "  " << entry.id.left(8).toStdString()
                          << "  " << entry.title().toStdString() << '\n';
            }
            if (++shown >= limit)
                break;
        }
        if (json) {
            QJsonObject obj;
            obj.insert("ok", true);
            obj.insert("entries", arr);
            printJson(obj);
        }
        return 0;
    }

    if (command == "import") {
        if (positionals.size() < 2 || positionals.at(0).toLower() != "dayone") {
            printError("Usage: omaday import dayone <file.json|file.zip>", json);
            return 1;
        }
        const DayOneImportResult res = DayOneImport::importFile(&vault, positionals.at(1));
        if (!res.ok) {
            printError(res.error, json);
            return 1;
        }
        if (json) {
            QJsonObject obj;
            obj.insert("ok", true);
            obj.insert("imported", res.imported);
            obj.insert("skipped", res.skipped);
            printJson(obj);
        } else {
            std::cout << "Imported " << res.imported << " entries (" << res.skipped << " skipped).\n";
        }
        return 0;
    }

    if (command == "sync") {
        QFile cfgFile(Backend::defaultConfigPath());
        S3Config cfg;
        if (cfgFile.open(QIODevice::ReadOnly)) {
            const QJsonObject r2 = QJsonDocument::fromJson(cfgFile.readAll()).object().value("r2").toObject();
            cfg.endpoint = r2.value("endpoint").toString();
            cfg.bucket = r2.value("bucket").toString();
            cfg.region = r2.value("region").toString("auto");
            cfg.prefix = r2.value("prefix").toString("omaday/");
            cfg.pathStyle = r2.value("pathStyle").toBool(true);
        }
        cfg.accessKeyId = keyring->loadSecret("r2-access-key-id");
        cfg.secretAccessKey = keyring->loadSecret("r2-secret-access-key");
        if (!cfg.isValid()) {
            printError("Cloudflare R2 sync is not configured. Configure it in Settings first.", json);
            return 1;
        }

        S3Sync syncer;
        QEventLoop loop;
        bool syncOk = false;
        S3SyncStats stats;
        QString syncErr;
        QObject::connect(&syncer, &S3Sync::finished, &loop, [&](bool ok, const S3SyncStats &s, const QString &e) {
            syncOk = ok;
            stats = s;
            syncErr = e;
            loop.quit();
        });
        syncer.startSync(&vault, cfg);
        loop.exec();

        if (!syncOk) {
            printError(syncErr, json);
            return 1;
        }
        if (json) {
            QJsonObject obj;
            obj.insert("ok", true);
            obj.insert("uploaded", stats.uploaded);
            obj.insert("downloaded", stats.downloaded);
            obj.insert("conflicts", stats.conflicts);
            obj.insert("lastSyncedIso", stats.lastSyncedIso);
            printJson(obj);
        } else {
            std::cout << "Synced: " << stats.uploaded << " uploaded, "
                      << stats.downloaded << " downloaded, "
                      << stats.conflicts << " conflicts.\n";
        }
        return 0;
    }

    printError(QStringLiteral("Unknown command: %1").arg(command), json);
    return 1;
}

} // namespace Cli
