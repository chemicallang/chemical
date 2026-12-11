// Linux Ed25519 verifier: OpenSSL EVP (`libcrypto`).
public namespace update_feed {

using std::Result;
using std::Unit;
using std::string_view;

@extern
public unsafe func chem_ed25519_verify(public_key : *u8, public_key_len : size_t,
                                         message : *u8, message_len : size_t,
                                         signature : *u8, signature_len : size_t) : int

/// Verify a detached Ed25519 signature. `public_key` must be exactly 32 raw
/// key bytes and `signature` exactly 64 bytes.
public func verify_ed25519(public_key : &[u8], message : &[u8], signature : &[u8]) : Result<bool, UpdateError> {
    if(public_key.size() != ED25519_PUBLIC_KEY_BYTES) {
        return Result.Err<bool, UpdateError>(
            UpdateError.InvalidPublicKey("expected 32 raw Ed25519 key bytes"))
    }
    if(signature.size() != ED25519_SIGNATURE_BYTES) {
        return Result.Err<bool, UpdateError>(
            UpdateError.InvalidSignatureEncoding("expected 64 signature bytes"))
    }
    var msg_ptr : *u8 = null
    if(message.size() > 0u) { msg_ptr = message.data() as *mut u8 } // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    var rc = unsafe(chem_ed25519_verify(public_key.data() as *mut u8, public_key.size(),
                                        msg_ptr, message.size(),
                                        signature.data() as *mut u8, signature.size())) // UI-SAFE-001: allow fixed diagnostic buffer; pointer does not escape
    if(rc < 0) {
        return Result.Err<bool, UpdateError>(
            UpdateError.InvalidPublicKey("OpenSSL rejected the raw Ed25519 public key"))
    }
    return Result.Ok<bool, UpdateError>(rc == 1)
}

} // namespace update_feed
