#include <QCryptographicHash>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QProcess>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"
#include "cli.h"
#include "crypto.h"
#include "dayoneimport.h"
#include "entry.h"
#include "filepicker.h"
#include "gitsync.h"
#include "keyring.h"
#include "theme.h"
#include "translator.h"
#include "vault.h"

namespace {

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

// The window's item with this objectName. What a Repeater, ListView or Loader
// makes isn't a QObject child of the window, so findChild never finds it; walk
// the items instead. Popups aren't items: find those with findChild.
QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

// A hyprctl that answers with response.json beside it and counts its calls.
QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, "#!/bin/bash\necho >> '" + directory.toUtf8() + "/calls'\ncat '" + directory.toUtf8()
                       + "/response.json'\n");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

// The placeholders in a text, sorted: %1 to %99, and the count (%n, %Ln).
QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

// Every text the sources hand to qsTr() or tr(), and whether a call passes it
// a count. It walks the code a token at a time, so a string never hides a
// comment or the other way round, C++'s adjacent literals join, and QML's
// single quotes count. A text that isn't a literal can't be in a catalog.
QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    for (const QFileInfo &info : QDir(folder).entryInfoList({"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                // The arguments after the text, to the call's closing parenthesis.
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

} // namespace

class OmadayTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QQuickStyle::setStyle("Material"); }

    void backendCreatesSearchesAndEditsEntries() {
        QTemporaryDir dir;
        MemoryKeyring keyring;
        Backend backend(dir.path() + "/vault", dir.path() + "/config.json", &keyring);
        backend.vault()->setKdfParams(Crypto::KdfParams::fastForTests());
        QCOMPARE(backend.totalEntryCount(), 0);

        backend.newEntry();
        QCOMPARE(backend.totalEntryCount(), 1);
        QVERIFY(backend.hasSelectedEntry());
        backend.updateCurrentBody("# Evening walk\n\nQuiet streets after the rain.");
        backend.updateCurrentLocation("Medellin");
        backend.addTagToCurrent("walk, #ideas, daily");
        backend.flushPendingSave();

        QCOMPARE(backend.currentWordCount(), 8);
        QCOMPARE(backend.currentLocation(), QString("Medellin"));
        QCOMPARE(backend.currentTags(), QStringList({"walk", "ideas", "daily"}));

        // Changing the date via calendar preserves the entry's time-of-day.
        const QTime originalTime = backend.currentCreated().toLocalTime().time();
        QVERIFY(backend.updateCurrentDate(2026, 12, 15));
        QCOMPARE(backend.currentCreated().toLocalTime().date(), QDate(2026, 12, 15));
        QCOMPARE(backend.currentCreated().toLocalTime().time().hour(), originalTime.hour());
        QCOMPARE(backend.currentCreated().toLocalTime().time().minute(), originalTime.minute());

        backend.setSearchQuery("rain");
        QCOMPARE(backend.filteredEntryCount(), 1);
        backend.setSearchQuery("nonexistent");
        QCOMPARE(backend.filteredEntryCount(), 0);
        backend.setSearchQuery("");
        backend.setActiveTag("walk");
        QCOMPARE(backend.filteredEntryCount(), 1);

        QVERIFY(backend.enableEncryption("test-pass"));
        QVERIFY(backend.encrypted());
        backend.lockVault();
        QVERIFY(backend.locked());
        QVERIFY(!backend.unlockVault("bad-pass"));
        QVERIFY(backend.unlockVault("test-pass"));
        QVERIFY(!backend.locked());
        QCOMPARE(backend.totalEntryCount(), 1);

        // Reopening the desktop Backend on an encrypted vault must start locked.
        Backend reopened(dir.path() + "/vault", dir.path() + "/config.json", &keyring);
        QVERIFY(reopened.encrypted());
        QVERIFY(reopened.locked());
        QCOMPARE(reopened.totalEntryCount(), 0);
        QVERIFY(reopened.unlockVault("test-pass"));
        QVERIFY(!reopened.locked());
        QCOMPARE(reopened.totalEntryCount(), 1);
    }

    void homeSurfacesOnThisDayArchiveAndPrompts() {
        QTemporaryDir dir;
        MemoryKeyring keyring;
        Backend backend(dir.path() + "/vault", dir.path() + "/config.json", &keyring);
        QVERIFY(backend.homeOpen());

        const QDate today = QDate::currentDate();
        const QDateTime nowDt(today, QTime(10, 0));

        // Seed entries across past years: exact On This Day (2024 & 2021) + older archive entries.
        const Entry e2024 = backend.vault()->createEntry("# Winter cabin\n\nSnow fell all afternoon.", {"winter"}, {}, nowDt.addYears(-2));
        const Entry e2021 = backend.vault()->createEntry("# Late train\n\nRead three chapters on the way home.", {}, {}, nowDt.addYears(-5));
        const Entry eArch1 = backend.vault()->createEntry("# Summer hike\n\nCloudless sky over the ridge.", {}, {}, nowDt.addMonths(-8));
        const Entry eArch2 = backend.vault()->createEntry("# Coffee notes\n\nDialed in the new roast.", {}, {}, nowDt.addMonths(-14));
        QVERIFY(!e2024.id.isEmpty() && !e2021.id.isEmpty() && !eArch1.id.isEmpty() && !eArch2.id.isEmpty());

        QCOMPARE(backend.firstEntryYear(), today.year() - 5);
        QVERIFY(!backend.onThisDayIsWeekFallback());
        QCOMPARE(backend.onThisDayEntries().size(), 2);
        QCOMPARE(backend.onThisDayEntries().at(0).toMap().value("year").toInt(), today.year() - 2);
        QCOMPARE(backend.onThisDayEntries().at(1).toMap().value("year").toInt(), today.year() - 5);

        // Archive memory picks from the non-On-This-Day pool and shuffles to a different entry.
        QVERIFY(backend.hasArchiveMemory());
        const QString firstArchId = backend.archiveMemory().value("id").toString();
        QVERIFY(firstArchId == eArch1.id || firstArchId == eArch2.id);
        backend.shuffleArchiveMemory();
        QVERIFY(backend.archiveMemory().value("id").toString() != firstArchId);

        // Shuffling prompt changes it; starting from prompt creates an entry and leaves Home.
        const QString p1 = backend.currentPrompt();
        backend.shufflePrompt();
        QVERIFY(backend.currentPrompt() != p1);
        const QString p2 = backend.currentPrompt();
        backend.startEntryFromPrompt();
        QVERIFY(!backend.homeOpen());
        QVERIFY(backend.currentBody().startsWith("# " + p2));

        // Returning to Home and reflecting on a memory creates a quoted entry and leaves Home.
        backend.openHome();
        QVERIFY(backend.homeOpen());
        backend.reflectOnEntry(e2024.id);
        QVERIFY(!backend.homeOpen());
        QVERIFY(backend.currentBody().contains("Winter cabin"));
        QVERIFY(backend.currentBody().startsWith("> From "));

        // Selecting the already-selected entry from Home still leaves Home.
        const QString selId = backend.selectedEntryId();
        backend.openHome();
        QVERIFY(backend.homeOpen());
        backend.selectEntry(selId);
        QVERIFY(!backend.homeOpen());

        // Week fallback when no exact-day prior-year entry exists.
        QTemporaryDir dir2;
        Backend weekBackend(dir2.path() + "/vault", dir2.path() + "/config.json", &keyring);
        weekBackend.vault()->createEntry("# Two days earlier last year\n\nQuiet morning.", {}, {}, nowDt.addYears(-1).addDays(-2));
        QVERIFY(weekBackend.onThisDayIsWeekFallback());
        QCOMPARE(weekBackend.onThisDayEntries().size(), 1);
    }

    void entryRoundTripsMarkdownFrontmatter() {
        Entry e = Entry::createNew("# Morning coffee\n\nWatched the clouds roll over the valley.",
                                   {"#Morning", "medellin", "MORNING", "  ideas  "},
                                   "Medellin, \"El Poblado\"");
        QCOMPARE(e.tags, QStringList({"Morning", "medellin", "ideas"}));
        QCOMPARE(e.title(), QString("Morning coffee"));
        QCOMPARE(e.preview(), QString("Watched the clouds roll over the valley."));
        QCOMPARE(e.wordCount(), 10);

        const QByteArray raw = e.toMarkdown();
        Entry parsed;
        QString err;
        QVERIFY2(Entry::fromMarkdown(raw, &parsed, &err), qPrintable(err));
        QCOMPARE(parsed.id, e.id);
        QCOMPARE(parsed.location, e.location);
        QCOMPARE(parsed.tags, e.tags);
        QCOMPARE(parsed.body, e.body);
        QCOMPARE(parsed.deleted, false);
    }

    void cryptoRoundTripsAndRejectsTampering() {
        QVERIFY(Crypto::init());
        const QByteArray salt = Crypto::randomBytes(Crypto::kSaltBytes);
        const QByteArray key = Crypto::deriveKey("correct horse battery staple", salt, Crypto::KdfParams::fastForTests());
        QCOMPARE(key.size(), Crypto::kKeyBytes);

        const QByteArray plain = "Secret journal entry with unicode: café 🌿";
        const QByteArray aad = "entry:123";
        const QByteArray cipher = Crypto::encrypt(plain, key, aad);
        QVERIFY(!cipher.isEmpty());
        QVERIFY(!cipher.contains("Secret"));

        bool ok = false;
        const QByteArray decrypted = Crypto::decrypt(cipher, key, aad, &ok);
        QVERIFY(ok);
        QCOMPARE(decrypted, plain);

        // Wrong AAD must fail authentication.
        Crypto::decrypt(cipher, key, "entry:999", &ok);
        QVERIFY(!ok);

        // Tampered ciphertext must fail authentication.
        QByteArray tampered = cipher;
        tampered[tampered.size() - 1] = tampered[tampered.size() - 1] ^ 0x01;
        Crypto::decrypt(tampered, key, aad, &ok);
        QVERIFY(!ok);
    }

    void vaultPlainEncryptedAndStreak() {
        QTemporaryDir dir;
        MemoryKeyring keyring;
        Vault vault(&keyring);
        vault.setKdfParams(Crypto::KdfParams::fastForTests());
        vault.setWatchDirectory(false);

        QString err;
        QVERIFY2(vault.open(dir.path(), &err), qPrintable(err));
        QVERIFY(!vault.isEncrypted());
        QVERIFY(!vault.isLocked());
        QVERIFY(!vault.writtenToday());
        QCOMPARE(vault.currentStreak(), 0);

        const QDateTime now = QDateTime::currentDateTime();
        const Entry e1 = vault.createEntry("Yesterday reflection", {"daily"}, "Home", now.addDays(-1), &err);
        QVERIFY(!e1.id.isEmpty());
        QCOMPARE(vault.currentStreak(), 1);
        QVERIFY(!vault.writtenToday());

        const Entry e2 = vault.appendOrCreateToday("Today first note", {"focus"}, "Cafe", false, &err);
        QVERIFY(!e2.id.isEmpty());
        QVERIFY(vault.writtenToday());
        QCOMPARE(vault.currentStreak(), 2);

        // Appending today merges into today's entry rather than creating a second one.
        const Entry e2b = vault.appendOrCreateToday("Afternoon update", {"walk"}, {}, false, &err);
        QCOMPARE(e2b.id, e2.id);
        QVERIFY(e2b.body.contains("Today first note"));
        QVERIFY(e2b.body.contains("Afternoon update"));
        QCOMPARE(e2b.tags, QStringList({"focus", "walk"}));
        QCOMPARE(vault.entries().size(), 2);

        // Enable password encryption: plaintext .md files disappear, .enc appear.
        QVERIFY2(vault.enableEncryption("super-secret", true, &err), qPrintable(err));
        QVERIFY(vault.isEncrypted());
        QVERIFY(!vault.isLocked());
        QVERIFY(!QFileInfo::exists(dir.path() + "/entries/" + e1.id + ".md"));
        QVERIFY(QFileInfo::exists(dir.path() + "/entries/" + e1.id + ".enc"));

        // Re-opening with the same session keyring auto-unlocks.
        Vault vault2(&keyring);
        vault2.setWatchDirectory(false);
        QVERIFY2(vault2.open(dir.path(), &err), qPrintable(err));
        QVERIFY(!vault2.isLocked());
        QCOMPARE(vault2.entries().size(), 2);

        // Locking wipes session key so reopening requires passphrase.
        vault2.lock();
        QVERIFY(vault2.isLocked());
        QCOMPARE(vault2.entries().size(), 0);

        Vault vault3(&keyring);
        vault3.setWatchDirectory(false);
        QVERIFY2(vault3.open(dir.path(), &err), qPrintable(err));
        QVERIFY(vault3.isLocked());
        QVERIFY(!vault3.unlock("wrong-pass", true, &err));
        QVERIFY(vault3.isLocked());
        QVERIFY2(vault3.unlock("super-secret", true, &err), qPrintable(err));
        QVERIFY(!vault3.isLocked());
        QCOMPARE(vault3.entries().size(), 2);

        // Change passphrase re-wraps key cleanly.
        QVERIFY2(vault3.changePassphrase("super-secret", "new-secret", &err), qPrintable(err));
        vault3.lock();
        QVERIFY(!vault3.unlock("super-secret", true, &err));
        QVERIFY2(vault3.unlock("new-secret", true, &err), qPrintable(err));

        // Soft delete creates tombstone and hides from entries().
        QVERIFY2(vault3.deleteEntry(e1.id, &err), qPrintable(err));
        QCOMPARE(vault3.entries().size(), 1);
        QCOMPARE(vault3.allEntriesIncludingDeleted().size(), 2);

        // Disable encryption restores plaintext .md files.
        QVERIFY2(vault3.disableEncryption("new-secret", &err), qPrintable(err));
        QVERIFY(!vault3.isEncrypted());
        QVERIFY(QFileInfo::exists(dir.path() + "/entries/" + e2.id + ".md"));
        QVERIFY(!QFileInfo::exists(dir.path() + "/entries/" + e2.id + ".enc"));
    }

    void cliStatusAndQuickWorkHeadless() {
        QTemporaryDir dir;
        MemoryKeyring keyring;
        QCOMPARE(Cli::run({"omaday", "quick", "--vault", dir.path(), "--text", "Quick thought",
                           "--tags", "idea,omarchy", "--location", "Desk", "--json"}, &keyring), 0);
        QCOMPARE(Cli::run({"omaday", "status", "--vault", dir.path(), "--json"}, &keyring), 0);
        QCOMPARE(Cli::run({"omaday", "list", "--vault", dir.path(), "--tag", "idea", "--json"}, &keyring), 0);

        Vault check(&keyring);
        check.setWatchDirectory(false);
        QVERIFY(check.open(dir.path()));
        QCOMPARE(check.entries().size(), 1);
        QCOMPARE(check.entries().first().body, QString("Quick thought"));
        QCOMPARE(check.entries().first().location, QString("Desk"));
        QCOMPARE(check.entries().first().tags, QStringList({"idea", "omarchy"}));
    }

    void dayOneImportParsesJsonZipAndDeduplicates() {
        const QByteArray sampleJson =
            "{"
            "  \"metadata\": { \"version\": \"1.0\" },"
            "  \"entries\": ["
            "    {"
            "      \"uuid\": \"A1B2C3D4E5F647899012ABCDEF123456\","
            "      \"creationDate\": \"2024-03-15T14:22:00Z\","
            "      \"modifiedDate\": \"2024-03-15T15:00:00Z\","
            "      \"timeZone\": \"UTC\","
            "      \"text\": \"# Morning coffee\\\\!\\n\\n![](dayone-moment://1234567890)\\nWatched the rain\\\\.\","
            "      \"tags\": [\"coffee\", \"travel\"],"
            "      \"starred\": true,"
            "      \"location\": { \"placeName\": \"Harbor Cafe\", \"localityName\": \"Copenhagen\" }"
            "    },"
            "    {"
            "      \"uuid\": \"11111111-2222-3333-4444-555555555555\","
            "      \"creationDate\": \"2024-03-16T08:00:00Z\","
            "      \"text\": \"Second entry \\\\- plain\\\\.\""
            "    }"
            "  ]"
            "}";

        QTemporaryDir dir;
        const QString jsonPath = dir.filePath("Journal.json");
        QVERIFY(write(jsonPath, sampleJson));

        // Pack into a real .zip archive using bsdtar.
        const QString zipPath = dir.filePath("dayone-export.zip");
        QProcess tar;
        tar.setWorkingDirectory(dir.path());
        tar.start("bsdtar", {"-a", "-cf", zipPath, "Journal.json"});
        QVERIFY(tar.waitForFinished(10000));
        QCOMPARE(tar.exitCode(), 0);

        struct FakePicker : FilePicker {
            QString nextPath;
            void openFile(const QString &, const QString &, const QStringList &) override {
                emit fileSelected(nextPath);
            }
            void openFolder(const QString &) override {}
        };

        MemoryKeyring keyring;
        FakePicker picker;
        picker.nextPath = zipPath;
        Backend backend(dir.path() + "/vault", dir.path() + "/config.json", &keyring, nullptr, &picker);

        backend.pickDayOneImport();
        QTRY_VERIFY(!backend.importing());
        QVERIFY2(!backend.importError(), qPrintable(backend.importStatus()));
        QCOMPARE(backend.totalEntryCount(), 2);
        QCOMPARE(backend.importStatus(), QString("Imported 2 entries."));

        // Verify unescaping, moment-placeholder removal, tags, and location.
        const Entry first = backend.vault()->entry("a1b2c3d4-e5f6-4789-9012-abcdef123456");
        QCOMPARE(first.body, QString("# Morning coffee!\n\nWatched the rain."));
        QCOMPARE(first.tags, QStringList({"coffee", "travel", "starred"}));
        QCOMPARE(first.location, QString("Harbor Cafe, Copenhagen"));

        // Re-importing the raw JSON skips both already-present entries.
        backend.importDayOneFile(jsonPath);
        QTRY_VERIFY(!backend.importing());
        QVERIFY(!backend.importError());
        QCOMPARE(backend.totalEntryCount(), 2);
        QCOMPARE(backend.importStatus(), QString("Imported 0, skipped 2 already in vault."));
    }

    void gitSyncRoundTripsEncryptedVaultAndFolderSwitchCopiesEntries() {
        QTemporaryDir dir;
        const QString remoteDir = dir.filePath("remote.git");
        QProcess initBare;
        initBare.start("git", {"init", "--bare", "-b", "main", remoteDir});
        QVERIFY(initBare.waitForFinished(10000));
        QCOMPARE(initBare.exitCode(), 0);

        auto runSync = [](Vault &v, const QString &remote, QString *outErr = nullptr) {
            GitSync syncer;
            QEventLoop loop;
            bool ok = false;
            connect(&syncer, &GitSync::finished, &loop, [&](bool sOk, const QString &, const QString &e) {
                ok = sOk;
                if (outErr)
                    *outErr = e;
                loop.quit();
            });
            syncer.startSync(&v, remote);
            loop.exec();
            return ok;
        };

        // Device A: create encrypted vault + entry and push to bare git remote.
        MemoryKeyring krA, krB;
        Vault vaultA(&krA);
        vaultA.setKdfParams(Crypto::KdfParams::fastForTests());
        vaultA.setWatchDirectory(false);
        QVERIFY(vaultA.open(dir.filePath("vaultA")));
        const Entry eA = vaultA.createEntry("Encrypted git journal", {"git"}, "Bogota");
        QVERIFY(!eA.id.isEmpty());
        QVERIFY(vaultA.enableEncryption("git-pass", true));

        QString syncErr;
        QVERIFY2(runSync(vaultA, remoteDir, &syncErr), qPrintable(syncErr));

        // Device B (fresh machine): sync from remote, unlock with same passphrase, read entry.
        Vault vaultB(&krB);
        vaultB.setKdfParams(Crypto::KdfParams::fastForTests());
        vaultB.setWatchDirectory(false);
        QVERIFY(vaultB.open(dir.filePath("vaultB")));
        QVERIFY2(runSync(vaultB, remoteDir, &syncErr), qPrintable(syncErr));
        QVERIFY(vaultB.isEncrypted());
        QVERIFY(vaultB.isLocked());
        QVERIFY(vaultB.unlock("git-pass", true));
        QCOMPARE(vaultB.entries().size(), 1);
        QCOMPARE(vaultB.entries().first().body, QString("Encrypted git journal"));

        // Device B adds a second entry and syncs; Device A pulls it cleanly.
        const Entry eB = vaultB.createEntry("From device B", {"sync"}, "Medellin");
        QVERIFY(!eB.id.isEmpty());
        QVERIFY2(runSync(vaultB, remoteDir, &syncErr), qPrintable(syncErr));
        QVERIFY2(runSync(vaultA, remoteDir, &syncErr), qPrintable(syncErr));
        QCOMPARE(vaultA.entries().size(), 2);

        // Synced folder switch: setVaultFolder copies entries to an empty folder,
        // and adopts an existing vault folder without overwriting it.
        Backend backend(dir.filePath("localVault"), dir.filePath("cfg.json"), &krA);
        backend.newEntry();
        backend.updateCurrentBody("# Moved note\n\nInto Dropbox folder.");
        backend.flushPendingSave();
        QCOMPARE(backend.totalEntryCount(), 1);

        const QString syncedDir = dir.filePath("Dropbox/Omaday");
        QVERIFY(backend.setVaultFolder(syncedDir));
        QCOMPARE(backend.vaultPath(), syncedDir);
        QVERIFY(backend.isCustomVaultPath());
        QVERIFY(backend.syncConfigured());
        QCOMPARE(backend.totalEntryCount(), 1);
        QCOMPARE(Backend::configuredVaultPath(dir.filePath("cfg.json")), syncedDir);

        // Adopting another existing vault switches to its entries cleanly.
        QVERIFY(backend.setVaultFolder(dir.filePath("vaultA")));
        QVERIFY(backend.encrypted());
        QVERIFY(backend.locked());
        QVERIFY(backend.unlockVault("git-pass"));
        QCOMPARE(backend.totalEntryCount(), 2);
    }

    void gitHubSyncRequiresConfirmedPrivateVisibility() {
        QCOMPARE(GitSync::parseGitHubRepoSlug("https://github.com/alice/omaday-vault.git"),
                 QString("alice/omaday-vault"));
        QCOMPARE(GitSync::parseGitHubRepoSlug("https://github.com/alice/omaday-vault/"),
                 QString("alice/omaday-vault"));
        QCOMPARE(GitSync::parseGitHubRepoSlug("git@github.com:alice/omaday-vault.git"),
                 QString("alice/omaday-vault"));
        QCOMPARE(GitSync::parseGitHubRepoSlug("ssh://git@github.com/alice/omaday-vault.git"),
                 QString("alice/omaday-vault"));
        QCOMPARE(GitSync::parseGitHubRepoSlug("https://gitlab.com/alice/omaday-vault.git"),
                 QString());
        QCOMPARE(GitSync::parseGitHubRepoSlug("/tmp/local-bare-remote.git"),
                 QString());

        QTemporaryDir dir;
        auto makeFakeGh = [&](const QString &name, const QByteArray &scriptBody) -> QString {
            const QString path = dir.filePath(name);
            if (!write(path, "#!/bin/bash\nset -euo pipefail\n" + scriptBody))
                return {};
            if (!QFile::setPermissions(path, QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner))
                return {};
            return path;
        };

        auto runConnectGitHub = [](Vault &v, const QString &ghPath, QString *outUrl, QString *outErr) {
            GitSync syncer;
            syncer.setGhExecutableForTest(ghPath);
            QEventLoop loop;
            bool ok = false;
            connect(&syncer, &GitSync::githubConnected, &loop, [&](bool cOk, const QString &url, const QString &err) {
                ok = cOk;
                if (outUrl) *outUrl = url;
                if (outErr) *outErr = err;
                loop.quit();
            });
            syncer.connectGitHub(&v, "omaday-vault");
            loop.exec();
            return ok;
        };

        auto runConnectRemote = [](Vault &v, const QString &ghPath, const QString &remote, QString *outErr) {
            GitSync syncer;
            syncer.setGhExecutableForTest(ghPath);
            QEventLoop loop;
            bool ok = false;
            connect(&syncer, &GitSync::githubConnected, &loop, [&](bool cOk, const QString &, const QString &err) {
                ok = cOk;
                if (outErr) *outErr = err;
                loop.quit();
            });
            syncer.connectRemote(&v, remote);
            loop.exec();
            return ok;
        };

        auto runStartSync = [](Vault &v, const QString &ghPath, const QString &remote, QString *outErr) {
            GitSync syncer;
            syncer.setGhExecutableForTest(ghPath);
            QEventLoop loop;
            bool ok = false;
            connect(&syncer, &GitSync::finished, &loop, [&](bool sOk, const QString &, const QString &err) {
                ok = sOk;
                if (outErr) *outErr = err;
                loop.quit();
            });
            syncer.startSync(&v, remote);
            loop.exec();
            return ok;
        };

        // 1. Existing PUBLIC repo must be rejected without creating .git or configuring origin.
        const QString ghPublic = makeFakeGh(
            "gh-public",
            "if [ \"$1\" = \"api\" ]; then echo \"alice\"; exit 0; fi\n"
            "if [ \"$1\" = \"repo\" ] && [ \"$2\" = \"view\" ]; then\n"
            "  printf '%s\\n' '{\"url\":\"https://github.com/alice/omaday-vault\",\"isPrivate\":false,\"visibility\":\"PUBLIC\"}'\n"
            "  exit 0\n"
            "fi\n"
            "exit 99\n");
        QVERIFY(!ghPublic.isEmpty());
        MemoryKeyring kr;
        Vault vaultPub(&kr);
        vaultPub.setWatchDirectory(false);
        QVERIFY(vaultPub.open(dir.filePath("vault-pub")));
        QString url, err;
        QVERIFY(!runConnectGitHub(vaultPub, ghPublic, &url, &err));
        QVERIFY2(err.contains("non-private", Qt::CaseInsensitive), qPrintable(err));
        QVERIFY(!QFileInfo::exists(vaultPub.directory() + "/.git"));

        // Direct remote connect and startSync must also refuse a public GitHub repo before pushing.
        QVERIFY(!runConnectRemote(vaultPub, ghPublic, "https://github.com/alice/omaday-vault.git", &err));
        QVERIFY2(err.contains("non-private", Qt::CaseInsensitive), qPrintable(err));
        QVERIFY(!runStartSync(vaultPub, ghPublic, "https://github.com/alice/omaday-vault.git", &err));
        QVERIFY2(err.contains("non-private", Qt::CaseInsensitive), qPrintable(err));
        QVERIFY(!QFileInfo::exists(vaultPub.directory() + "/.git"));

        // 2. Missing/unparseable visibility metadata must fail closed.
        const QString ghUnconfirmed = makeFakeGh(
            "gh-unconfirmed",
            "if [ \"$1\" = \"api\" ]; then echo \"alice\"; exit 0; fi\n"
            "if [ \"$1\" = \"repo\" ] && [ \"$2\" = \"view\" ]; then\n"
            "  printf '%s\\n' '{\"url\":\"https://github.com/alice/omaday-vault\"}'\n"
            "  exit 0\n"
            "fi\n"
            "exit 99\n");
        QVERIFY(!ghUnconfirmed.isEmpty());
        QVERIFY(!runConnectGitHub(vaultPub, ghUnconfirmed, &url, &err));
        QVERIFY2(err.contains("Could not confirm private visibility", Qt::CaseInsensitive), qPrintable(err));
        QVERIFY(!QFileInfo::exists(vaultPub.directory() + "/.git"));

        // 3. Non-404 gh repo view failure must stop rather than falling through to gh repo create.
        const QString createMarker = dir.filePath("unexpected-create");
        const QString ghNetErr = makeFakeGh(
            "gh-neterr",
            "if [ \"$1\" = \"api\" ]; then echo \"alice\"; exit 0; fi\n"
            "if [ \"$1\" = \"repo\" ] && [ \"$2\" = \"view\" ]; then\n"
            "  echo \"error connecting to api.github.com\" >&2\n"
            "  exit 1\n"
            "fi\n"
            "if [ \"$1\" = \"repo\" ] && [ \"$2\" = \"create\" ]; then\n"
            "  touch \"" + createMarker.toUtf8() + "\"\n"
            "  exit 0\n"
            "fi\n"
            "exit 99\n");
        QVERIFY(!ghNetErr.isEmpty());
        QVERIFY(!runConnectGitHub(vaultPub, ghNetErr, &url, &err));
        QVERIFY2(err.contains("Could not confirm private visibility", Qt::CaseInsensitive), qPrintable(err));
        QVERIFY(!QFileInfo::exists(createMarker));

        // 4. Existing PRIVATE repo is accepted and configures origin.
        const QString ghPrivate = makeFakeGh(
            "gh-private",
            "if [ \"$1\" = \"api\" ]; then echo \"alice\"; exit 0; fi\n"
            "if [ \"$1\" = \"repo\" ] && [ \"$2\" = \"view\" ]; then\n"
            "  printf '%s\\n' '{\"url\":\"https://github.com/alice/omaday-vault\",\"isPrivate\":true,\"visibility\":\"PRIVATE\"}'\n"
            "  exit 0\n"
            "fi\n"
            "exit 99\n");
        QVERIFY(!ghPrivate.isEmpty());
        Vault vaultPriv(&kr);
        vaultPriv.setWatchDirectory(false);
        QVERIFY(vaultPriv.open(dir.filePath("vault-priv")));
        QVERIFY2(runConnectGitHub(vaultPriv, ghPrivate, &url, &err), qPrintable(err));
        QCOMPARE(url, QString("https://github.com/alice/omaday-vault.git"));
        QVERIFY(QFileInfo::exists(vaultPriv.directory() + "/.git"));

        // 5. Explicit 404 creates a private repo and confirms private visibility before configuring origin.
        const QString createdState = dir.filePath("created-state");
        const QString ghCreate = makeFakeGh(
            "gh-create",
            "STATE=\"" + createdState.toUtf8() + "\"\n"
            "if [ \"$1\" = \"api\" ]; then echo \"alice\"; exit 0; fi\n"
            "if [ \"$1\" = \"repo\" ] && [ \"$2\" = \"view\" ]; then\n"
            "  if [ -f \"$STATE\" ]; then\n"
            "    printf '%s\\n' '{\"url\":\"https://github.com/alice/omaday-vault\",\"isPrivate\":true,\"visibility\":\"PRIVATE\"}'\n"
            "    exit 0\n"
            "  fi\n"
            "  echo \"GraphQL: Could not resolve to a Repository with the name 'alice/omaday-vault'.\" >&2\n"
            "  exit 1\n"
            "fi\n"
            "if [ \"$1\" = \"repo\" ] && [ \"$2\" = \"create\" ]; then\n"
            "  case \"$*\" in *--private*) ;; *) exit 2 ;; esac\n"
            "  touch \"$STATE\"\n"
            "  echo \"https://github.com/alice/omaday-vault\"\n"
            "  exit 0\n"
            "fi\n"
            "exit 99\n");
        QVERIFY(!ghCreate.isEmpty());
        Vault vaultNew(&kr);
        vaultNew.setWatchDirectory(false);
        QVERIFY(vaultNew.open(dir.filePath("vault-new")));
        QVERIFY2(runConnectGitHub(vaultNew, ghCreate, &url, &err), qPrintable(err));
        QCOMPARE(url, QString("https://github.com/alice/omaday-vault.git"));
        QVERIFY(QFileInfo::exists(createdState));
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        // The fake Hyprland lives outside the theme directory, whose changes
        // the Theme also follows.
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        // Once on start, and once more when the event socket connects.
        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        // Events arrive in pieces; only a whole configreloaded line counts.
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        // Before the first pick there is no ~/.config/omarchy to watch.
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        // An untranslated counted string falls back to English, with English rules.
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void englishCatalogListsEveryString() {
        // en.json is what translators work from: every text the sources
        // translate is in it, as itself or, when counted, as its English
        // plural forms, and nothing else is.
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        // A catalog may lack a string (it shows in English meanwhile), but what
        // it has translates something in en.json, with the same placeholders,
        // and a counted string has every form its language uses.
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            // Some languages reach a form only at a million ("many" in French).
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    // A form other than "other" may say its number in words.
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void windowLoadsAndAnswersTheKeyboard() {
        // A temp language, theme, vault, and memory keyring so the test never
        // touches the desktop's data.
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        MemoryKeyring keyring;
        Backend backend(dir.path() + "/vault", dir.path() + "/config.json", &keyring, &theme);

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        // Starts on Home, Ctrl+N opens editor, Ctrl+H returns to Home.
        QVERIFY(backend.homeOpen());
        QTest::keyClick(window, Qt::Key_N, Qt::ControlModifier);
        QTRY_COMPARE(backend.totalEntryCount(), 1);
        QVERIFY(backend.hasSelectedEntry());
        QVERIFY(!backend.homeOpen());

        auto *editor = item(window->contentItem(), "editor");
        QVERIFY(editor);
        editor->setProperty("text", QString("# First day\n\nHello journal world."));
        backend.flushPendingSave();
        auto *wordCount = item(window->contentItem(), "wordCountLabel");
        QVERIFY(wordCount);
        QTRY_COMPARE(wordCount->property("text").toString(), QString("6 Words"));

        QTest::keyClick(window, Qt::Key_H, Qt::ControlModifier);
        QTRY_VERIFY(backend.homeOpen());

        // Toggle sidebar with Ctrl+\.
        QVERIFY(backend.sidebarVisible());
        QTest::keyClick(window, Qt::Key_Backslash, Qt::ControlModifier);
        QTRY_VERIFY(!backend.sidebarVisible());
        QTest::keyClick(window, Qt::Key_Backslash, Qt::ControlModifier);
        QTRY_VERIFY(backend.sidebarVisible());

        // Sidebar 2-step resize: default 236px <-> +25% (295px), persisted in config.
        auto *sidebarItem = item(window->contentItem(), "sidebar");
        QVERIFY(sidebarItem);
        QVERIFY(!backend.sidebarWide());
        QCOMPARE(qRound(sidebarItem->width()), 236);
        backend.setSidebarWide(true);
        QTRY_COMPARE(qRound(sidebarItem->width()), 295);
        {
            Backend reloaded(dir.path() + "/vault", dir.path() + "/config.json", &keyring, &theme);
            QVERIFY(reloaded.sidebarWide());
        }
        backend.setSidebarWide(false);
        QTRY_COMPARE(qRound(sidebarItem->width()), 236);

        // Open and close shortcuts overlay with F1 / Escape.
        auto *help = window->findChild<QObject *>("help");
        QVERIFY(help);
        QTest::keyClick(window, Qt::Key_F1);
        QTRY_VERIFY(help->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        // Open and close full-page Settings view with Ctrl+, / Escape.
        QVERIFY(!window->property("settingsOpen").toBool());
        QTest::keyClick(window, Qt::Key_Comma, Qt::ControlModifier);
        QTRY_VERIFY(window->property("settingsOpen").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!window->property("settingsOpen").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void longPostEditorKeepsCursorVisibleAndPinsScrollBarToEdge() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        MemoryKeyring keyring;
        Backend backend(dir.path() + "/vault", dir.path() + "/config.json", &keyring, &theme);

        // Seed a second entry so we can verify switching resets scroll position.
        const Entry other = backend.vault()->createEntry("# Other entry\n\nShort note.");
        QVERIFY(!other.id.isEmpty());

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        window->resize(1280, 620);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        // Start a new entry via Ctrl+N and verify editor gets focus.
        QTest::keyClick(window, Qt::Key_N, Qt::ControlModifier);
        QTRY_VERIFY(!backend.homeOpen());

        auto *editorPane = item(window->contentItem(), "editorPane");
        auto *editorFlick = item(window->contentItem(), "editorFlick");
        auto *editorScrollBar = item(window->contentItem(), "editorScrollBar");
        auto *editor = item(window->contentItem(), "editor");
        QVERIFY(editorPane && editorFlick && editorScrollBar && editor);
        QTRY_VERIFY(editor->hasActiveFocus());

        // Short post: scrollbar stays hidden and Flickable spans the full editor pane.
        QTRY_COMPARE(qRound(editorFlick->width()), qRound(editorPane->width()));
        QVERIFY(!editorScrollBar->isVisible());

        // Fill the entry with enough lines to overflow the viewport, then type more lines.
        QStringList seedLines;
        seedLines << "# Long journal entry";
        for (int i = 1; i <= 40; ++i)
            seedLines << QString("Line %1 of a long entry that keeps flowing past the bottom edge.").arg(i);
        editor->setProperty("text", seedLines.join('\n'));
        editor->setProperty("cursorPosition", editor->property("length").toInt());

        auto typeText = [&](const QByteArray &chars) {
            for (const char ch : chars)
                QTest::keyClick(window, ch);
        };

        for (int i = 0; i < 6; ++i) {
            QTest::keyClick(window, Qt::Key_Return);
            typeText(QString("Typed line %1").arg(i + 1).toLatin1());
        }

        // Viewport must scroll down automatically and keep the cursor comfortably above the bottom.
        QTRY_VERIFY(editorFlick->property("contentHeight").toReal() > editorFlick->height());
        QTRY_VERIFY(editorFlick->property("contentY").toReal() > 100.0);

        auto assertCursorVisible = [&]() {
            const qreal contentY = editorFlick->property("contentY").toReal();
            const qreal viewH = editorFlick->height();
            const QRectF cur = editor->property("cursorRectangle").toRectF();
            QVERIFY2(cur.top() >= contentY, qPrintable(QString("cursor top %1 < contentY %2").arg(cur.top()).arg(contentY)));
            QVERIFY2(cur.bottom() <= contentY + viewH - 20.0,
                     qPrintable(QString("cursor bottom %1 too close to viewport bottom %2").arg(cur.bottom()).arg(contentY + viewH)));
        };
        assertCursorVisible();

        // Scrollbar must sit at the outer right edge of the editor pane, not next to the 680px text column.
        QVERIFY(editorScrollBar->isVisible());
        const qreal barRight = editorScrollBar->x() + editorScrollBar->width();
        QVERIFY2(barRight >= editorFlick->width() - 2.0,
                 qPrintable(QString("scrollbar right %1 not at pane edge %2").arg(barRight).arg(editorFlick->width())));
        const qreal textRight = editor->property("leftPadding").toReal() + 680.0;
        QVERIFY2(editorScrollBar->x() > textRight + 20.0,
                 qPrintable(QString("scrollbar x %1 overlaps text column right %2").arg(editorScrollBar->x()).arg(textRight)));

        // Wait past the 400ms autosave debounce: cursor and scroll position must stay put.
        const qreal savedContentY = editorFlick->property("contentY").toReal();
        const int savedCursorPos = editor->property("cursorPosition").toInt();
        QTest::qWait(550);
        QCOMPARE(backend.saveState(), QString("saved"));
        QCOMPARE(editor->property("cursorPosition").toInt(), savedCursorPos);
        QVERIFY(qAbs(editorFlick->property("contentY").toReal() - savedContentY) < 1.0);

        // Manual scroll to top stays put until typing resumes, then typing brings cursor back in view.
        editorFlick->setProperty("contentY", 0.0);
        QTest::qWait(50);
        QCOMPARE(editorFlick->property("contentY").toReal(), 0.0);
        typeText(" still typing");
        QTRY_VERIFY(editorFlick->property("contentY").toReal() > 100.0);
        assertCursorVisible();

        // PageUp scrolls up predictably.
        const qreal beforePageUp = editorFlick->property("contentY").toReal();
        QTest::keyClick(window, Qt::Key_PageUp);
        QTRY_VERIFY(editorFlick->property("contentY").toReal() < beforePageUp - 50.0);

        // Dragging the right-edge scrollbar down from top moves contentY directly and smoothly.
        editorFlick->setProperty("contentY", 0.0);
        QTest::qWait(30);
        const QPointF barTopScene = editorScrollBar->mapToScene(QPointF(editorScrollBar->width() / 2.0, 24.0));
        const QPointF barBottomScene = editorScrollBar->mapToScene(
            QPointF(editorScrollBar->width() / 2.0, editorScrollBar->height() - 24.0));
        QTest::mousePress(window, Qt::LeftButton, Qt::NoModifier, barTopScene.toPoint());
        QTest::mouseMove(window, barBottomScene.toPoint());
        QTest::mouseRelease(window, Qt::LeftButton, Qt::NoModifier, barBottomScene.toPoint());
        QTRY_VERIFY(editorFlick->property("contentY").toReal() > 100.0);

        // Switching to another entry resets scroll back to top.
        backend.selectEntry(other.id);
        QTRY_COMPARE(editorFlick->property("contentY").toReal(), 0.0);

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void lockedWindowFocusesPassphraseFieldOnLaunch() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        MemoryKeyring keyring;

        // Seed an encrypted vault first.
        {
            Backend setup(dir.path() + "/vault", dir.path() + "/config.json", &keyring, &theme);
            setup.vault()->setKdfParams(Crypto::KdfParams::fastForTests());
            setup.newEntry();
            setup.updateCurrentBody("# Secret\n\nLocked on disk.");
            setup.flushPendingSave();
            QVERIFY(setup.enableEncryption("unlock-me"));
        }

        // Open a fresh window on the encrypted vault: passphrase field must be focused immediately.
        Backend backend(dir.path() + "/vault", dir.path() + "/config.json", &keyring, &theme);
        QVERIFY(backend.locked());

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        auto *passField = item(window->contentItem(), "unlockPassphraseField");
        auto *passBox = item(window->contentItem(), "unlockPassphraseBox");
        QVERIFY(passField);
        QVERIFY(passBox);
        QTRY_VERIFY(passField->hasActiveFocus());

        // Wrong passphrase triggers red border and selects text for instant retry.
        for (const char ch : QByteArray("wrong"))
            QTest::keyClick(window, ch);
        QTest::keyClick(window, Qt::Key_Return);
        QVERIFY(backend.locked());
        QTRY_COMPARE(passBox->property("border").value<QObject *>()->property("color").value<QColor>(),
                     theme.colors().value("red").value<QColor>());

        // Typing the right passphrase directly replaces the selection, unlocks, and lands on Home.
        for (const char ch : QByteArray("unlock-me"))
            QTest::keyClick(window, ch);
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_VERIFY(!backend.locked());
        QVERIFY(backend.homeOpen());
        QCOMPARE(backend.totalEntryCount(), 1);

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void startupIntentStartsBlankGratitudeOrPromptEntries() {
        QTemporaryDir dir;
        MemoryKeyring keyring;

        // 1. Blank new entry intent on unlocked vault.
        {
            Backend backend(dir.path() + "/v1", dir.path() + "/c1.json", &keyring);
            backend.applyStartupIntent({Backend::StartupIntent::Kind::NewEntry, -1, {}});
            QVERIFY(!backend.homeOpen());
            QCOMPARE(backend.totalEntryCount(), 1);
            QCOMPARE(backend.currentBody(), QString(""));
        }

        // 2. Gratitude intent on unlocked vault.
        {
            Backend backend(dir.path() + "/v2", dir.path() + "/c2.json", &keyring);
            backend.applyStartupIntent({Backend::StartupIntent::Kind::Gratitude, -1, {}});
            QVERIFY(!backend.homeOpen());
            QCOMPARE(backend.totalEntryCount(), 1);
            QCOMPARE(backend.currentBody(), QString("# What are you grateful for today?\n\n"));
        }

        // 3. Specific homepage prompt index intent.
        {
            Backend backend(dir.path() + "/v3", dir.path() + "/c3.json", &keyring);
            backend.applyStartupIntent({Backend::StartupIntent::Kind::PromptIndex, 6, {}});
            QVERIFY(!backend.homeOpen());
            QCOMPARE(backend.totalEntryCount(), 1);
            QCOMPARE(backend.currentBody(), "# " + Backend::promptCatalog().at(6) + "\n\n");
        }

        // 4. Random prompt intent picks from the homepage catalog (excluding gratitude index 14).
        {
            Backend backend(dir.path() + "/v4", dir.path() + "/c4.json", &keyring);
            backend.applyStartupIntent({Backend::StartupIntent::Kind::RandomPrompt, -1, {}});
            QVERIFY(!backend.homeOpen());
            QCOMPARE(backend.totalEntryCount(), 1);
            QVERIFY(backend.currentBody().startsWith("# "));
            QVERIFY(backend.currentBody().endsWith("\n\n"));
            const QString heading = backend.currentBody().mid(2, backend.currentBody().size() - 4);
            QVERIFY(Backend::promptCatalog().contains(heading));
            QVERIFY(heading != Backend::promptCatalog().at(14));
        }

        // 5. Encrypted vault defers startup intent until passphrase unlock, then opens the entry.
        {
            Backend setup(dir.path() + "/v5", dir.path() + "/c5.json", &keyring);
            setup.vault()->setKdfParams(Crypto::KdfParams::fastForTests());
            QVERIFY(setup.enableEncryption("open-journal"));
        }
        {
            Backend backend(dir.path() + "/v5", dir.path() + "/c5.json", &keyring);
            QVERIFY(backend.locked());
            backend.applyStartupIntent({Backend::StartupIntent::Kind::Gratitude, -1, {}});
            QCOMPARE(backend.totalEntryCount(), 0);
            QVERIFY(backend.unlockVault("open-journal"));
            QVERIFY(!backend.locked());
            QVERIFY(!backend.homeOpen());
            QCOMPARE(backend.totalEntryCount(), 1);
            QCOMPARE(backend.currentBody(), QString("# What are you grateful for today?\n\n"));
        }
    }
};

QTEST_MAIN(OmadayTests)
#include "omaday_tests.moc"
