using std::string;
using std::string_view;

// P-384 (secp384r1) coverage: ECDH shared secret, keypair round-trip, and the
// curve-selection restore that keeps a P-384 verification from leaking the
// thread-local curve into a later P-256 operation.

@test
public func tls_p384_ecdh_known_answer(env : &mut TestEnv) {
    var a_priv : [48]u8 = [
        0xC4,0xFE,0x71,0x57,0x17,0x2A,0xB7,0xC5,0x2A,0x1A,0x5E,0x4B,0xA7,0x94,0xEB,0x87,
        0x5E,0xA5,0xFA,0x0B,0xF6,0x04,0xBE,0x88,0x06,0x5C,0x55,0xD5,0xB1,0x84,0x67,0xA4,
        0x15,0x19,0xD0,0xC3,0x12,0x84,0x02,0x8F,0x9B,0x46,0x4F,0xF4,0x33,0x99,0x99,0xB8
    ]
    var b_pub : [97]u8 = [
        0x04,0x8E,0x01,0xAD,0xA7,0xD5,0xD5,0x94,0x56,0xE4,0x17,0xDA,0xC2,0xC9,0xF1,0x91,
        0x74,0xE4,0x74,0xA5,0x26,0xDA,0x50,0xEC,0x00,0x84,0x58,0xFA,0x86,0x83,0xBA,0x86,
        0x4C,0x98,0x36,0xA8,0x54,0x97,0x35,0x9F,0x05,0x78,0xC7,0x56,0x6C,0x91,0x2D,0x5D,
        0xD7,0xEE,0x2F,0x07,0x73,0x88,0xA0,0x00,0x30,0x19,0xE4,0xE9,0x1A,0xD5,0x16,0x63,
        0x37,0xC0,0x19,0xF7,0xB1,0xC9,0x0E,0x5E,0xCB,0x24,0xCE,0xE6,0x2A,0x22,0xEC,0xFF,
        0x4E,0xDE,0xC7,0x78,0x1E,0x4E,0x7B,0xF2,0xFF,0xCC,0x2D,0xEC,0x42,0x4A,0xB6,0xA2,
        0xEC
    ]
    var expected : [48]u8 = [
        0x8C,0xE5,0xCE,0xAE,0x21,0x9C,0x42,0x2B,0x80,0xFF,0x32,0x15,0x12,0x7E,0x0F,0x0A,
        0xBA,0x65,0x10,0xA4,0x0F,0xB5,0x6A,0x65,0x30,0x62,0x7F,0x7E,0x80,0x45,0xE9,0x1A,
        0x3C,0xCB,0x8E,0x33,0xC6,0x78,0xDE,0x48,0xA3,0xED,0x7C,0x6A,0x37,0x45,0x42,0x9E
    ]

    var ctx : tls::raw::ECDHContext = unsafe(std::mem.zeroed_unchecked<tls::raw::ECDHContext>())
    unsafe(tls::raw::ecdh_init(unsafe(&raw mut ctx)))
    ctx.curve_id = tls::raw::TLS_GROUP_SECP384R1 as u16
    var ret = unsafe(tls::raw::mpi_read_binary(unsafe(&raw mut ctx.priv_key), &raw a_priv[0], 48))
    if(ret < 0) { env.error("P-384 private key import should succeed"); return }
    ctx.is_init = true

    var shared : [48]u8
    ret = unsafe(tls::raw::ecdh_compute_shared(unsafe(&raw mut ctx), &raw b_pub[0], 97, &raw mut shared[0], 48))
    if(ret < 0) { env.error("P-384 ECDH shared secret should succeed"); return }

    var matches = true
    var i : size_t = 0
    while(i < 48) {
        if(shared[i] != expected[i]) { matches = false }
        i += 1
    }
    if(!matches) { env.error("P-384 shared secret does not match the known answer") }
}

@test
public func tls_p384_ecdh_keypair_roundtrip(env : &mut TestEnv) {
    var ctx1 : tls::raw::ECDHContext = unsafe(std::mem.zeroed_unchecked<tls::raw::ECDHContext>())
    unsafe(tls::raw::ecdh_init(unsafe(&raw mut ctx1)))
    ctx1.curve_id = tls::raw::TLS_GROUP_SECP384R1 as u16
    var priv1 : [48]u8
    var pub1 : [97]u8
    var ret = unsafe(tls::raw::ecdh_generate_keypair(unsafe(&raw mut ctx1), &raw mut priv1[0], 48, &raw mut pub1[0], 97))
    if(ret < 0) { env.error("P-384 generate keypair #1 should succeed"); return }
    if(pub1[0] != 0x04) { env.error("P-384 public key should start with 0x04"); return }

    var ctx2 : tls::raw::ECDHContext = unsafe(std::mem.zeroed_unchecked<tls::raw::ECDHContext>())
    unsafe(tls::raw::ecdh_init(unsafe(&raw mut ctx2)))
    ctx2.curve_id = tls::raw::TLS_GROUP_SECP384R1 as u16
    var priv2 : [48]u8
    var pub2 : [97]u8
    ret = unsafe(tls::raw::ecdh_generate_keypair(unsafe(&raw mut ctx2), &raw mut priv2[0], 48, &raw mut pub2[0], 97))
    if(ret < 0) { env.error("P-384 generate keypair #2 should succeed"); return }

    var shared1 : [48]u8
    ret = unsafe(tls::raw::ecdh_compute_shared(unsafe(&raw mut ctx1), &raw pub2[0], 97, &raw mut shared1[0], 48))
    if(ret < 0) { env.error("P-384 shared secret #1 should succeed"); return }
    var shared2 : [48]u8
    ret = unsafe(tls::raw::ecdh_compute_shared(unsafe(&raw mut ctx2), &raw pub1[0], 97, &raw mut shared2[0], 48))
    if(ret < 0) { env.error("P-384 shared secret #2 should succeed"); return }

    var matches = true
    var i : size_t = 0
    while(i < 48) {
        if(shared1[i] != shared2[i]) { matches = false }
        i += 1
    }
    if(!matches) { env.error("P-384 keypair round-trip shared secrets should match") }
}

@test
public func tls_p384_ecdsa_verify_restores_curve(env : &mut TestEnv) {
    // ecdsa_verify selects P-384 for the verification; the thread-local curve
    // must be restored afterwards so a later P-256 operation is not corrupted.
    var ctx : tls::raw::ECDSAContext = unsafe(std::mem.zeroed_unchecked<tls::raw::ECDSAContext>())
    unsafe(tls::raw::ecdsa_init(unsafe(&raw mut ctx)))
    ctx.curve_id = tls::raw::TLS_GROUP_SECP384R1 as u16
    ctx.is_init = true
    // Not a real signature: verification returns an error, which is fine here.
    var sig : [8]u8 = [0x30,0x06,0x02,0x01,0x01,0x02,0x01,0x01]
    var hash : [48]u8
    unsafe(tls::raw::ecp_select_curve(0))
    var ret = unsafe(tls::raw::ecdsa_verify(unsafe(&raw mut ctx), &raw hash[0], 48, &raw sig[0], 8))
    if(ret == 0) { env.error("the dummy signature should not verify") }
    if(unsafe(tls::raw::ecp_curve_id()) != 0) {
        env.error("ecdsa_verify must restore the previous curve selection")
    }
}


@test
@test.timeout(180000)
public func tls_p384_verified_tls13_e2e(env : &mut TestEnv) {
    write_tls_python_utils()
    test_kill_port(20140u)
    test_server_wait()
    test_py_run_foreground(string_view("cert /tmp/tls_p384_20140_cert.pem /tmp/tls_p384_20140_key.pem localhost ec384"))
    test_py_run_background(string_view("p384srv /tmp/tls_p384_20140_cert.pem /tmp/tls_p384_20140_key.pem 20140"))
    test_server_wait()

    var cert = unsafe(tls::raw::x509_crt_load_pem_file("/tmp/tls_p384_20140_cert.pem"))
    if(cert == null) { env.error("P-384 E2E: could not load cert"); test_kill_port(20140u); return }

    var ctx : tls::raw::SSLContext = unsafe(std::mem.zeroed_unchecked<tls::raw::SSLContext>())
    unsafe(tls::raw::ssl_init(unsafe(&raw mut ctx)))
    var cfg = tls::raw::ssl_config_init(tls::raw::SSL_IS_CLIENT)
    cfg.ca_chain = cert
    cfg.max_tls_version = tls::raw::SSL_VERSION_TLS1_3
    cfg.ciphersuite_list[0] = tls::raw::TLS1_3_AES_256_GCM_SHA384 as u16
    cfg.ciphersuite_count = 1
    unsafe(tls::raw::ssl_set_config(unsafe(&raw mut ctx), &raw mut cfg))

    var ret = unsafe(tls::raw::tls_connect(unsafe(&raw mut ctx), "localhost", 20140u))
    if(ret < 0) {
        env.error("P-384 E2E: verified TLS 1.3 handshake failed")
        unsafe(tls::raw::ssl_free(unsafe(&raw mut ctx)))
        unsafe(tls::raw::cert_free(cert))
        test_kill_port(20140u)
        return
    }
    if(unsafe(ctx.negotiated_ciphersuite) != tls::raw::TLS1_3_AES_256_GCM_SHA384 as u16) {
        env.error("P-384 E2E: expected AES-256-GCM-SHA384")
    }

    var req = "GET / HTTP/1.0\r\n\r\n"
    unsafe(tls::raw::ssl_write(unsafe(&raw mut ctx), req as *u8, 18))
    var buf : [64]u8
    var n = unsafe(tls::raw::ssl_read(unsafe(&raw mut ctx), &raw mut buf[0], 64))
    if(n != 2 || buf[0] != 79 || buf[1] != 75) {
        env.error("P-384 E2E: app-data response mismatch")
    }
    unsafe(tls::raw::ssl_close_notify(unsafe(&raw mut ctx)))
    unsafe(tls::raw::ssl_free(unsafe(&raw mut ctx)))
    unsafe(tls::raw::cert_free(cert))
    test_kill_port(20140u)
}

// build_client_hello must never write past its declared capacity. Check an
// exact fit, one byte short, and a tiny buffer with a canary region after the
// advertised capacity; the P-384 key share is included so the largest
// extension append is exercised.
@test
public func tls_build_client_hello_enforces_buffer_capacity(env : &mut TestEnv) {
    unsafe {
        var ssl : tls::raw::SSLContext = std::mem.zeroed_unchecked<tls::raw::SSLContext>()
        tls::raw::ssl_init(&raw mut ssl)
        var cfg = tls::raw::ssl_config_init(tls::raw::SSL_IS_CLIENT)
        cfg.max_tls_version = tls::raw::SSL_VERSION_TLS1_3
        tls::raw::ssl_set_config(&raw mut ssl, &raw mut cfg)

        var hs : tls::raw::HandshakeParams = std::mem.zeroed_unchecked<tls::raw::HandshakeParams>()
        tls::raw::handshake_params_init(&raw mut hs)
        var x25519_pub : [32]u8
        var p384_pub : [97]u8
        var j : size_t = 0
        while(j < 32) { x25519_pub[j] = (j as u8) + 1; j += 1 }
        j = 0
        while(j < 97) { p384_pub[j] = (j as u8) ^ 0x5A; j += 1 }
        p384_pub[0] = 0x04
        hs.x25519_public = &raw mut x25519_pub[0]
        hs.x25519_public_len = 32
        hs.p384_public = &raw mut p384_pub[0]
        hs.p384_public_len = 97
        ssl.handshake = &raw mut hs

        var large : [1024]u8
        var need = tls::raw::build_client_hello(&raw mut ssl, &raw mut large[0], 1024)
        if(need <= 0 || (need as size_t) > 1024) {
            env.error("build_client_hello should succeed with a 1024-byte buffer")
            ssl.handshake = null
            tls::raw::ssl_free(&raw mut ssl)
            return
        }
        if(large[0] != 0x03 || large[1] != 0x03) {
            env.error("ClientHello should start with the TLS 1.2 legacy version")
        }

        // Exact capacity fits.
        var exact : [1024]u8
        var exact_len = tls::raw::build_client_hello(&raw mut ssl, &raw mut exact[0], need as size_t)
        if(exact_len != need) {
            env.error("build_client_hello should succeed at exact capacity")
        }

        // One byte short must be rejected without touching the canary.
        var short_buf : [1024]u8
        var q : size_t = 0
        while(q < 1024) { short_buf[q] = 0xA5; q += 1 }
        var cap = (need as size_t) - 1
        var short_ret = tls::raw::build_client_hello(&raw mut ssl, &raw mut short_buf[0], cap)
        if(short_ret != tls::raw::ERR_SSL_BUFFER_TOO_SMALL) {
            env.error("build_client_hello should fail with ERR_SSL_BUFFER_TOO_SMALL when one byte short")
        }
        q = cap
        while(q < 1024) {
            if(short_buf[q] != 0xA5) {
                env.error("build_client_hello wrote past its buffer capacity")
                q = 1024
            } else {
                q += 1
            }
        }

        // A tiny buffer is rejected too and nothing after it is written.
        var tiny : [16]u8
        q = 0
        while(q < 16) { tiny[q] = 0x5A; q += 1 }
        var tiny_ret = tls::raw::build_client_hello(&raw mut ssl, &raw mut tiny[0], 4)
        if(tiny_ret != tls::raw::ERR_SSL_BUFFER_TOO_SMALL) {
            env.error("build_client_hello should reject a 4-byte buffer")
        }
        q = 4
        while(q < 16) {
            if(tiny[q] != 0x5A) {
                env.error("build_client_hello wrote past a tiny buffer capacity")
                q = 16
            } else {
                q += 1
            }
        }

        ssl.handshake = null
        tls::raw::ssl_free(&raw mut ssl)
    }
}

// Shamir's trick (R = k1*P1 + k2*P2) must agree with two scalar
// multiplications and an addition. Checked on both curves so a change to
// ecp_mul_sum_c cannot silently alter ECDSA verification.
@test
public func tls_ecp_mul_sum_matches_two_scalars(env : &mut TestEnv) {
    unsafe {
        var curve : int = 0
        while(curve <= 1) {
            var G : tls::raw::ECPPoint; tls::raw::ecp_point_init(&raw mut G)
            tls::raw::ecp_curve_gx_c(curve, &raw mut G.X)
            tls::raw::ecp_curve_gy_c(curve, &raw mut G.Y)
            tls::raw::mpi_lset(&raw mut G.Z, 1)

            var k11 : tls::raw::Mpi; tls::raw::mpi_init(&raw mut k11)
            tls::raw::mpi_lset(&raw mut k11, 11)
            var Q : tls::raw::ECPPoint; tls::raw::ecp_point_init(&raw mut Q)
            var r = tls::raw::ecp_mul_c(curve, &raw mut Q, &raw mut k11, &raw mut G)
            if(r < 0) { env.error("11*G failed"); return }
            r = tls::raw::ecp_normalize_jac_c(curve, &raw mut Q)
            if(r < 0) { env.error("normalizing 11*G failed"); return }

            var k5 : tls::raw::Mpi; tls::raw::mpi_init(&raw mut k5)
            tls::raw::mpi_lset(&raw mut k5, 5)
            var k7 : tls::raw::Mpi; tls::raw::mpi_init(&raw mut k7)
            tls::raw::mpi_lset(&raw mut k7, 7)

            var R : tls::raw::ECPPoint; tls::raw::ecp_point_init(&raw mut R)
            r = tls::raw::ecp_mul_sum_c(curve, &raw mut R, &raw mut k5, &raw mut G, &raw mut k7, &raw mut Q)
            if(r < 0) { env.error("ecp_mul_sum_c failed"); return }
            r = tls::raw::ecp_normalize_jac_c(curve, &raw mut R)
            if(r < 0) { env.error("normalizing the sum failed"); return }

            // 5*G + 7*(11*G) = 82*G
            var k82 : tls::raw::Mpi; tls::raw::mpi_init(&raw mut k82)
            tls::raw::mpi_lset(&raw mut k82, 82)
            var E : tls::raw::ECPPoint; tls::raw::ecp_point_init(&raw mut E)
            r = tls::raw::ecp_mul_c(curve, &raw mut E, &raw mut k82, &raw mut G)
            if(r < 0) { env.error("82*G failed"); return }
            r = tls::raw::ecp_normalize_jac_c(curve, &raw mut E)
            if(r < 0) { env.error("normalizing 82*G failed"); return }

            if(tls::raw::mpi_cmp(&raw mut R.X, &raw mut E.X) != 0 ||
               tls::raw::mpi_cmp(&raw mut R.Y, &raw mut E.Y) != 0) {
                env.error("ecp_mul_sum_c must equal 5*G + 7*(11*G) = 82*G")
            }
            curve += 1
        }
    }
}
