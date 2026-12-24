// Non-Linux, non-Windows targets have no in-tree Ed25519 verifier. The feed must
// report a typed Unsupported instead of accepting an unsigned manifest or
// pretending a symmetric MAC is a public-key signature.
public namespace update_feed {

using std::Result;

public func verify_ed25519(public_key : &[u8], message : &[u8], signature : &[u8]) : Result<bool, UpdateError> {
    return Result.Err<bool, UpdateError>(UpdateError.CryptoUnsupported())
}

} // namespace update_feed
