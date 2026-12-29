#include "crypto.h"

#include <sodium.h>

namespace Crypto {

namespace {

constexpr char kMagic[4] = {'O', 'M', 'D', '1'};
constexpr int kHeaderBytes = 4 + kNonceBytes;

} // namespace

KdfParams KdfParams::standard() {
    KdfParams p;
    p.opsLimit = crypto_pwhash_OPSLIMIT_MODERATE;
    p.memLimit = crypto_pwhash_MEMLIMIT_MODERATE;
    p.algorithm = crypto_pwhash_ALG_ARGON2ID13;
    return p;
}

KdfParams KdfParams::fastForTests() {
    KdfParams p;
    p.opsLimit = crypto_pwhash_OPSLIMIT_MIN;
    p.memLimit = crypto_pwhash_MEMLIMIT_MIN;
    p.algorithm = crypto_pwhash_ALG_ARGON2ID13;
    return p;
}

bool init() {
    static const bool ok = (sodium_init() >= 0);
    return ok;
}

QByteArray randomBytes(int count) {
    if (!init() || count <= 0)
        return {};
    QByteArray out(count, '\0');
    randombytes_buf(out.data(), static_cast<size_t>(count));
    return out;
}

QByteArray deriveKey(const QString &passphrase, const QByteArray &salt, const KdfParams &params) {
    if (!init() || salt.size() != kSaltBytes)
        return {};
    QByteArray passUtf8 = passphrase.toUtf8();
    QByteArray key(kKeyBytes, '\0');
    const int rc = crypto_pwhash(
        reinterpret_cast<unsigned char *>(key.data()),
        static_cast<unsigned long long>(key.size()),
        passUtf8.constData(),
        static_cast<unsigned long long>(passUtf8.size()),
        reinterpret_cast<const unsigned char *>(salt.constData()),
        params.opsLimit,
        params.memLimit,
        params.algorithm);
    wipe(passUtf8);
    if (rc != 0) {
        wipe(key);
        return {};
    }
    return key;
}

QByteArray encrypt(const QByteArray &plaintext, const QByteArray &key, const QByteArray &aad) {
    if (!init() || key.size() != kKeyBytes)
        return {};
    const QByteArray nonce = randomBytes(kNonceBytes);
    QByteArray out;
    out.resize(kHeaderBytes + plaintext.size() + crypto_aead_xchacha20poly1305_ietf_ABYTES);
    memcpy(out.data(), kMagic, 4);
    memcpy(out.data() + 4, nonce.constData(), kNonceBytes);

    unsigned long long cipherLen = 0;
    const int rc = crypto_aead_xchacha20poly1305_ietf_encrypt(
        reinterpret_cast<unsigned char *>(out.data() + kHeaderBytes),
        &cipherLen,
        reinterpret_cast<const unsigned char *>(plaintext.constData()),
        static_cast<unsigned long long>(plaintext.size()),
        aad.isEmpty() ? nullptr : reinterpret_cast<const unsigned char *>(aad.constData()),
        static_cast<unsigned long long>(aad.size()),
        nullptr,
        reinterpret_cast<const unsigned char *>(nonce.constData()),
        reinterpret_cast<const unsigned char *>(key.constData()));
    if (rc != 0)
        return {};
    out.resize(kHeaderBytes + static_cast<qsizetype>(cipherLen));
    return out;
}

QByteArray decrypt(const QByteArray &blob, const QByteArray &key, const QByteArray &aad, bool *ok) {
    if (ok)
        *ok = false;
    if (!init() || key.size() != kKeyBytes)
        return {};
    if (blob.size() < kHeaderBytes + crypto_aead_xchacha20poly1305_ietf_ABYTES)
        return {};
    if (memcmp(blob.constData(), kMagic, 4) != 0)
        return {};

    const auto *nonce = reinterpret_cast<const unsigned char *>(blob.constData() + 4);
    const auto *cipher = reinterpret_cast<const unsigned char *>(blob.constData() + kHeaderBytes);
    const auto cipherLen = static_cast<unsigned long long>(blob.size() - kHeaderBytes);

    QByteArray plain(static_cast<qsizetype>(cipherLen - crypto_aead_xchacha20poly1305_ietf_ABYTES), '\0');
    unsigned long long plainLen = 0;
    const int rc = crypto_aead_xchacha20poly1305_ietf_decrypt(
        reinterpret_cast<unsigned char *>(plain.data()),
        &plainLen,
        nullptr,
        cipher,
        cipherLen,
        aad.isEmpty() ? nullptr : reinterpret_cast<const unsigned char *>(aad.constData()),
        static_cast<unsigned long long>(aad.size()),
        nonce,
        reinterpret_cast<const unsigned char *>(key.constData()));
    if (rc != 0) {
        wipe(plain);
        return {};
    }
    plain.resize(static_cast<qsizetype>(plainLen));
    if (ok)
        *ok = true;
    return plain;
}

void wipe(QByteArray &buffer) {
    if (!buffer.isEmpty()) {
        sodium_memzero(buffer.data(), static_cast<size_t>(buffer.size()));
        buffer.clear();
    }
}

} // namespace Crypto
