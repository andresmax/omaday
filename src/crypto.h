#pragma once

#include <QByteArray>
#include <QString>
#include <cstdint>

namespace Crypto {

inline constexpr int kKeyBytes = 32;
inline constexpr int kNonceBytes = 24;
inline constexpr int kSaltBytes = 16;

struct KdfParams {
    uint64_t opsLimit = 0;
    size_t memLimit = 0;
    int algorithm = 0;

    static KdfParams standard();
    static KdfParams fastForTests();
};

bool init();
QByteArray randomBytes(int count);

QByteArray deriveKey(const QString &passphrase, const QByteArray &salt,
                     const KdfParams &params = KdfParams::standard());

QByteArray encrypt(const QByteArray &plaintext, const QByteArray &key, const QByteArray &aad = {});
QByteArray decrypt(const QByteArray &blob, const QByteArray &key, const QByteArray &aad, bool *ok);

void wipe(QByteArray &buffer);

} // namespace Crypto
