#pragma once

#include "keyring.h"

#include <QStringList>

namespace Cli {

// Returns true when argv invokes a headless subcommand (--help, --version,
// status, unlock, lock, quick, list, sync) rather than opening the GUI window.
bool isHeadlessCommand(const QStringList &args);

// Runs a headless subcommand and returns the process exit code (0 or 1).
int run(const QStringList &args, Keyring *keyring = nullptr);

} // namespace Cli
