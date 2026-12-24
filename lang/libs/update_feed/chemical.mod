library update_feed

source "src"

// Ed25519 verification: real OpenSSL EVP on Linux; pure-Chemical RFC 8032
// verifier on Windows; typed Unsupported elsewhere.
source "posix/verify.ch" if linux
source "windows/verify.ch" if windows
source "unsupported/verify.ch" if !linux && !windows

import cstd
import std
import crypto
import encoding
import json
import fs
import path

link c "native/ed25519_openssl.c" if linux
link "crypto" if linux
