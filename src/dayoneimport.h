#pragma once

#include "entry.h"
#include "vault.h"

#include <QByteArray>
#include <QList>
#include <QString>

struct DayOneImportResult {
    bool ok = false;
    int imported = 0;
    int skipped = 0;
    QString error;
};

namespace DayOneImport {

// Parses a Day One JSON export payload into Omaday Entry objects.
bool parseJson(const QByteArray &jsonData, QList<Entry> *entriesOut, QString *error = nullptr);

// Reads and parses a Day One .json or .zip export (safe to run on a worker thread).
bool loadFile(const QString &filePath, QList<Entry> *entriesOut, QString *error = nullptr);

// Imports a Day One .json or .zip export into an unlocked Vault, skipping
// entries whose UUID is already present.
DayOneImportResult importFile(Vault *vault, const QString &filePath);

} // namespace DayOneImport
