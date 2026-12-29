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
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QUrlQuery>
#include <QtTest>

#include "backend.h"
#include "cli.h"
#include "crypto.h"
#include "dayoneimport.h"
#include "entry.h"
#include "filepicker.h"
#include "keyring.h"
#include "s3sync.h"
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

    void s3SignerProducesDeterministicSigV4Headers() {
        S3Config cfg;
        cfg.endpoint = "https://acct123.r2.cloudflarestorage.com";
        cfg.bucket = "journal";
        cfg.region = "auto";
        cfg.prefix = "omaday/";
        cfg.pathStyle = true;
        cfg.accessKeyId = "AKIAEXAMPLE";
        cfg.secretAccessKey = "SECRETEXAMPLE";

        const QUrl url = S3Signer::buildUrl(cfg, "omaday/vault.json");
        QCOMPARE(url.toString(), QString("https://acct123.r2.cloudflarestorage.com/journal/omaday/vault.json"));

        QNetworkRequest req;
        const QDateTime fixedTime = QDateTime::fromString("2026-12-29T12:00:00Z", Qt::ISODate);
        S3Signer::signRequest(&req, "PUT", url, "hello", cfg, fixedTime);

        QCOMPARE(req.rawHeader("x-amz-date"), QByteArray("20261229T120000Z"));
        QCOMPARE(req.rawHeader("x-amz-content-sha256"),
                 QCryptographicHash::hash("hello", QCryptographicHash::Sha256).toHex());
        const QByteArray auth = req.rawHeader("Authorization");
        QVERIFY(auth.startsWith("AWS4-HMAC-SHA256 Credential=AKIAEXAMPLE/20261229/auto/s3/aws4_request, "
                                "SignedHeaders=host;x-amz-content-sha256;x-amz-date, Signature="));
        QCOMPARE(auth.mid(auth.lastIndexOf('=') + 1).size(), 64);
    }

    void s3SyncRoundTripsEncryptedVaultAcrossDevicesAndPreservesConflicts() {
        // Minimal in-memory S3/R2 HTTP mock server supporting ListObjectsV2, PUT, GET.
        QHash<QString, QByteArray> bucketStore; // key -> bytes
        QHash<QString, QString> bucketEtags;
        int etagCounter = 0;

        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost, 0));
        connect(&server, &QTcpServer::newConnection, this, [&] {
            while (auto *sock = server.nextPendingConnection()) {
                auto *buf = new QByteArray();
                connect(sock, &QTcpSocket::readyRead, sock, [sock, buf, &bucketStore, &bucketEtags, &etagCounter] {
                    buf->append(sock->readAll());
                    const qsizetype hdrEnd = buf->indexOf("\r\n\r\n");
                    if (hdrEnd < 0)
                        return;
                    const QByteArray headerBlock = buf->left(hdrEnd);
                    const QList<QByteArray> lines = headerBlock.split('\n');
                    int contentLen = 0;
                    for (int i = 1; i < lines.size(); ++i) {
                        const QByteArray line = lines[i].trimmed();
                        if (line.toLower().startsWith("content-length:"))
                            contentLen = line.mid(15).trimmed().toInt();
                    }
                    if (buf->size() < hdrEnd + 4 + contentLen)
                        return;

                    const QByteArray reqBody = buf->mid(hdrEnd + 4, contentLen);
                    const QList<QByteArray> parts = lines.first().trimmed().split(' ');
                    const QByteArray method = parts.value(0);
                    const QUrl reqUrl("http://localhost" + QString::fromLatin1(parts.value(1)));
                    const QString path = reqUrl.path();
                    const QString bucketPrefix = "/mybucket";
                    const QString key = path.startsWith(bucketPrefix + "/") ? path.mid(bucketPrefix.size() + 1) : QString();

                    QByteArray resp;
                    if (method == "GET" && key.isEmpty()) {
                        const QUrlQuery q(reqUrl);
                        const QString prefix = q.queryItemValue("prefix", QUrl::FullyDecoded);
                        QByteArray xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><ListBucketResult><IsTruncated>false</IsTruncated>";
                        for (auto it = bucketStore.begin(); it != bucketStore.end(); ++it) {
                            if (it.key().startsWith(prefix)) {
                                xml += "<Contents><Key>" + it.key().toUtf8() + "</Key><ETag>\""
                                       + bucketEtags.value(it.key()).toUtf8() + "\"</ETag></Contents>";
                            }
                        }
                        xml += "</ListBucketResult>";
                        resp = "HTTP/1.1 200 OK\r\nContent-Type: application/xml\r\nContent-Length: "
                               + QByteArray::number(xml.size()) + "\r\nConnection: close\r\n\r\n" + xml;
                    } else if (method == "PUT" && !key.isEmpty()) {
                        bucketStore.insert(key, reqBody);
                        const QString etag = QString("etag-%1").arg(++etagCounter);
                        bucketEtags.insert(key, etag);
                        resp = "HTTP/1.1 200 OK\r\nETag: \"" + etag.toUtf8()
                               + "\"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                    } else if (method == "GET" && !key.isEmpty() && bucketStore.contains(key)) {
                        const QByteArray body = bucketStore.value(key);
                        const QString etag = bucketEtags.value(key);
                        resp = "HTTP/1.1 200 OK\r\nETag: \"" + etag.toUtf8()
                               + "\"\r\nContent-Length: " + QByteArray::number(body.size())
                               + "\r\nConnection: close\r\n\r\n" + body;
                    } else {
                        resp = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                    }

                    buf->clear();
                    sock->write(resp);
                    sock->flush();
                    sock->disconnectFromHost();
                });
                connect(sock, &QTcpSocket::disconnected, sock, [sock, buf] {
                    delete buf;
                    sock->deleteLater();
                });
            }
        });

        S3Config cfg;
        cfg.endpoint = QString("http://127.0.0.1:%1").arg(server.serverPort());
        cfg.bucket = "mybucket";
        cfg.region = "auto";
        cfg.prefix = "omaday/";
        cfg.pathStyle = true;
        cfg.accessKeyId = "test-key";
        cfg.secretAccessKey = "test-secret";

        auto runSync = [&](Vault &v, S3SyncStats *outStats = nullptr, QString *outErr = nullptr) {
            S3Sync syncer;
            QEventLoop loop;
            bool ok = false;
            connect(&syncer, &S3Sync::finished, &loop, [&](bool sOk, const S3SyncStats &s, const QString &e) {
                ok = sOk;
                if (outStats)
                    *outStats = s;
                if (outErr)
                    *outErr = e;
                loop.quit();
            });
            syncer.startSync(&v, cfg);
            loop.exec();
            return ok;
        };

        // Device A: create encrypted vault + entry and sync up to mock R2.
        QTemporaryDir dirA, dirB;
        MemoryKeyring krA, krB;
        Vault vaultA(&krA);
        vaultA.setKdfParams(Crypto::KdfParams::fastForTests());
        vaultA.setWatchDirectory(false);
        QVERIFY(vaultA.open(dirA.path()));
        const Entry eA = vaultA.createEntry("Encrypted cloud journal", {"cloud"}, "Bogota");
        QVERIFY(!eA.id.isEmpty());
        QVERIFY(vaultA.enableEncryption("r2-pass", true));

        S3SyncStats statsA;
        QString syncErr;
        QVERIFY2(runSync(vaultA, &statsA, &syncErr), qPrintable(syncErr));
        QCOMPARE(statsA.uploaded, 2); // vault.json + 1 .enc entry
        QVERIFY(bucketStore.contains("omaday/vault.json"));
        QVERIFY(bucketStore.contains("omaday/entries/" + eA.id + ".enc"));
        // Verify server never received plaintext.
        QVERIFY(!bucketStore.value("omaday/entries/" + eA.id + ".enc").contains("Encrypted cloud journal"));

        // Device B (fresh machine): sync down, unlock with same passphrase, read entry.
        Vault vaultB(&krB);
        vaultB.setKdfParams(Crypto::KdfParams::fastForTests());
        vaultB.setWatchDirectory(false);
        QVERIFY(vaultB.open(dirB.path()));
        S3SyncStats statsB;
        QVERIFY2(runSync(vaultB, &statsB, &syncErr), qPrintable(syncErr));
        QCOMPARE(statsB.downloaded, 2);
        QVERIFY(vaultB.isEncrypted());
        QVERIFY(vaultB.isLocked());
        QVERIFY(vaultB.unlock("r2-pass", true));
        QCOMPARE(vaultB.entries().size(), 1);
        QCOMPARE(vaultB.entries().first().body, QString("Encrypted cloud journal"));
        QCOMPARE(vaultB.entries().first().location, QString("Bogota"));

        // Device B adds a second entry and syncs back; Device A pulls it cleanly.
        const Entry eB = vaultB.createEntry("From device B", {"sync"}, "Medellin");
        QVERIFY(!eB.id.isEmpty());
        QVERIFY2(runSync(vaultB, &statsB, &syncErr), qPrintable(syncErr));
        QCOMPARE(statsB.uploaded, 1);
        QVERIFY2(runSync(vaultA, &statsA, &syncErr), qPrintable(syncErr));
        QCOMPARE(statsA.downloaded, 1);
        QCOMPARE(vaultA.entries().size(), 2);

        // Plaintext conflict test: edit same entry on both sides independently.
        bucketStore.clear();
        bucketEtags.clear();
        QTemporaryDir dirC, dirD;
        Vault vaultC(&krA), vaultD(&krB);
        vaultC.setWatchDirectory(false);
        vaultD.setWatchDirectory(false);
        QVERIFY(vaultC.open(dirC.path()));
        QVERIFY(vaultD.open(dirD.path()));
        Entry shared = vaultC.createEntry("Initial text", {}, {});
        QVERIFY(runSync(vaultC));
        QVERIFY(runSync(vaultD));
        QCOMPARE(vaultD.entries().size(), 1);

        Entry modC = vaultC.entry(shared.id);
        modC.body = "Edited on C";
        QVERIFY(vaultC.saveEntry(modC));
        QVERIFY(runSync(vaultC));

        Entry modD = vaultD.entry(shared.id);
        modD.body = "Edited on D";
        QVERIFY(vaultD.saveEntry(modD));
        S3SyncStats conflictStats;
        QVERIFY2(runSync(vaultD, &conflictStats, &syncErr), qPrintable(syncErr));
        QCOMPARE(conflictStats.conflicts, 1);
        // Both versions survive in vaultD (original + conflict copy tagged #conflict).
        QCOMPARE(vaultD.entries().size(), 2);
        QVERIFY(vaultD.allTags().contains("conflict"));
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

        // Create a new entry with Ctrl+N and verify editor + word count update.
        QTest::keyClick(window, Qt::Key_N, Qt::ControlModifier);
        QTRY_COMPARE(backend.totalEntryCount(), 1);
        QVERIFY(backend.hasSelectedEntry());

        auto *editor = item(window->contentItem(), "editor");
        QVERIFY(editor);
        editor->setProperty("text", QString("# First day\n\nHello journal world."));
        backend.flushPendingSave();
        auto *wordCount = item(window->contentItem(), "wordCountLabel");
        QVERIFY(wordCount);
        QTRY_COMPARE(wordCount->property("text").toString(), QString("6 Words"));

        // Toggle sidebar with Ctrl+\.
        QVERIFY(backend.sidebarVisible());
        QTest::keyClick(window, Qt::Key_Backslash, Qt::ControlModifier);
        QTRY_VERIFY(!backend.sidebarVisible());
        QTest::keyClick(window, Qt::Key_Backslash, Qt::ControlModifier);
        QTRY_VERIFY(backend.sidebarVisible());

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
};

QTEST_MAIN(OmadayTests)
#include "omaday_tests.moc"
