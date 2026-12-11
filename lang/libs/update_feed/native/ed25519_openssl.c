/*
 * P8.2b update-feed Ed25519 verifier.
 *
 * This is a deliberately tiny C surface: OpenSSL owns all key parsing,
 * signature handling, and constant-time behaviour. Chemical never sees a
 * private key and never implements Ed25519 arithmetic itself.
 *
 * Returns:
 *   1  signature is valid
 *   0  signature is invalid
 *  -1  the public key is not a valid raw Ed25519 key or the provider failed
 *
 * The caller treats -1 as a typed "invalid key / verifier failure" error.
 */
#include <stddef.h>
#include <openssl/evp.h>

int chem_ed25519_verify(const unsigned char *public_key, size_t public_key_len,
                        const unsigned char *message, size_t message_len,
                        const unsigned char *signature, size_t signature_len)
{
    if (public_key == NULL || signature == NULL) {
        return -1;
    }
    if (public_key_len != 32 || signature_len != 64) {
        return -1;
    }
    if (message == NULL && message_len != 0) {
        return -1;
    }

    EVP_PKEY *pkey = EVP_PKEY_new_raw_public_key(EVP_PKEY_ED25519, NULL,
                                                 public_key, public_key_len);
    if (pkey == NULL) {
        return -1;
    }

    EVP_MD_CTX *ctx = EVP_MD_CTX_new();
    if (ctx == NULL) {
        EVP_PKEY_free(pkey);
        return -1;
    }

    int result = -1;
    if (EVP_DigestVerifyInit(ctx, NULL, NULL, NULL, pkey) == 1) {
        int rc = EVP_DigestVerify(ctx, signature, signature_len,
                                  message, message_len);
        if (rc == 1) {
            result = 1;
        } else if (rc == 0) {
            result = 0;
        }
    }

    EVP_MD_CTX_free(ctx);
    EVP_PKEY_free(pkey);
    return result;
}
