library update_feed

source "src"

// Ed25519 verification: real OpenSSL EVP on Linux; typed Unsupported elsewhere.
source "posix/verify.ch" if linux
source "unsupported/verify.ch" if !linux

import cstd
import std
import crypto
import encoding
import json
import fs
import path

link c "native/ed25519_openssl.c" if linux
link "crypto" if linux
