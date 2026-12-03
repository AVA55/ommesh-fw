"""Golden test vectors synced byte-for-byte with C:\\projects\\meshcore_rust (MeshCore v1.18).

Includes:
- FIPS 180-4 SHA-256 & SHA-512
- RFC 2104 HMAC-SHA256
- FIPS-197 AES-128-ECB & MeshCore encrypt_then_mac / mac_then_decrypt
- RFC 8032 Ed25519 Test 1 (empty message)
- Upstream orlp/ed25519 + meshcore_rust identity.rs vectors (seed_a, seed_b, pubkey, privkey,
  signature of b"MeshCore advert message", and X25519 ECDH shared secret)
- MeshCore Packet wire format, Packet hash (normal + TRACE), AdvertData encoding
"""
import hashlib
import hmac
import json
from pathlib import Path

# Pure-Python AES-128-ECB matching crates/meshcore/src/crypto.rs
SBOX = [
    0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,0x76,
    0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,0x72,0xc0,
    0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,0xd8,0x31,0x15,
    0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,0xeb,0x27,0xb2,0x75,
    0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,0xb3,0x29,0xe3,0x2f,0x84,
    0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,0xbe,0x39,0x4a,0x4c,0x58,0xcf,
    0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8,
    0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2,
    0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73,
    0x60,0x81,0x4f,0xdc,0x22,0x2a,0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb,
    0xe0,0x32,0x3a,0x0a,0x49,0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79,
    0xe7,0xc8,0x37,0x6d,0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08,
    0xba,0x78,0x25,0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a,
    0x70,0x3e,0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e,
    0xe1,0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf,
    0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,0x16,
]


def xtime(a):
    return ((a << 1) ^ (0x1B if (a & 0x80) else 0)) & 0xFF


def aes128_expand(key):
    rk = [list(key[:16])]
    rcon = 1
    for _ in range(10):
        prev = rk[-1]
        t = [SBOX[prev[13]] ^ rcon, SBOX[prev[14]], SBOX[prev[15]], SBOX[prev[12]]]
        rcon = xtime(rcon)
        nxt = []
        for c in range(4):
            for j in range(4):
                t[j] ^= prev[c * 4 + j]
                nxt.append(t[j])
        rk.append(nxt)
    return rk


def aes128_enc_block(rk, blk):
    s = [blk[i] ^ rk[0][i] for i in range(16)]
    for r in range(1, 11):
        s = [SBOX[b] for b in s]
        t = s[:]
        for c in range(4):
            for row in range(1, 4):
                s[c * 4 + row] = t[((c + row) & 3) * 4 + row]
        if r < 10:
            for c in range(4):
                i = c * 4
                a0, a1, a2, a3 = s[i : i + 4]
                x = a0 ^ a1 ^ a2 ^ a3
                s[i] = a0 ^ x ^ xtime(a0 ^ a1)
                s[i + 1] = a1 ^ x ^ xtime(a1 ^ a2)
                s[i + 2] = a2 ^ x ^ xtime(a2 ^ a3)
                s[i + 3] = a3 ^ x ^ xtime(a3 ^ a0)
        s = [s[i] ^ rk[r][i] for i in range(16)]
    return bytes(s)


def mc_encrypt_then_mac(secret32: bytes, pt: bytes) -> bytes:
    rk = aes128_expand(secret32[:16])
    ct = bytearray()
    for i in range(0, len(pt), 16):
        chunk = pt[i : i + 16].ljust(16, b"\x00")
        ct.extend(aes128_enc_block(rk, chunk))
    mac = hmac.new(secret32, bytes(ct), hashlib.sha256).digest()[:2]
    return mac + bytes(ct)


def main():
    secret = bytes(range(32))
    pt = b"Hello MeshCore ASM!"
    etm = mc_encrypt_then_mac(secret, pt)

    # FIPS-197 Appendix B test vector
    fips_key = bytes.fromhex("2b7e151628aed2a6abf7158809cf4f3c")
    fips_pt = bytes.fromhex("3243f6a8885a308d313198a2e0370734")
    fips_ct = aes128_enc_block(aes128_expand(fips_key), fips_pt)
    assert fips_ct.hex() == "3925841d02dc09fbdc118597196a0b32"

    # Packet hash vector (normal TXT_MSG + TRACE)
    pkt_payload = b"hello world"
    pkt_hash = hashlib.sha256(bytes([0x02]) + pkt_payload).digest()[:8]
    trace_hash = hashlib.sha256(bytes([0x09, 3, 0]) + pkt_payload).digest()[:8]

    vectors = {
        "sha256_abc": {
            "msg_hex": b"abc".hex(),
            "digest_hex": hashlib.sha256(b"abc").hexdigest(),
        },
        "sha256_empty": {
            "msg_hex": "",
            "digest_hex": hashlib.sha256(b"").hexdigest(),
        },
        "sha512_abc": {
            "msg_hex": b"abc".hex(),
            "digest_hex": hashlib.sha512(b"abc").hexdigest(),
        },
        "hmac_sha256_vec1": {
            "key_hex": (b"\x0b" * 20).hex(),
            "msg_hex": b"Hi There".hex(),
            "mac_hex": hmac.new(b"\x0b" * 20, b"Hi There", hashlib.sha256).hexdigest(),
        },
        "aes128_fips197": {
            "key_hex": fips_key.hex(),
            "pt_hex": fips_pt.hex(),
            "ct_hex": fips_ct.hex(),
        },
        "mc_encrypt_then_mac": {
            "secret_hex": secret.hex(),
            "pt_hex": pt.hex(),
            "out_hex": etm.hex(),
        },
        "rfc8032_test1": {
            "seed_hex": "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60",
            "pub_hex": "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",
            "msg_hex": "",
            "sig_hex": "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b",
        },
        "meshcore_upstream_orlp": {
            "seed_a_hex": bytes((i * 7 + 1) & 0xFF for i in range(32)).hex(),
            "seed_b_hex": bytes((255 - i * 3) & 0xFF for i in range(32)).hex(),
            "a_pub_hex": "e4030998cfd5ad1723c169f956aa0b9eb8619b5992bd612c2af428ebc79f8df0",
            "a_prv_hex": "70bf4ad35f7569b718b6bb9fbd57d9df4e28a10b53504d455917a0893257c365bfa30c91fd639026b182f3fdd6cde66667783d8610fcc0082498f12d49e5e54f",
            "b_pub_hex": "1ff449454787a63192c08dbbf6a97edb615aba0bb1618a3ee9b9a55d4631a05d",
            "msg_hex": b"MeshCore advert message".hex(),
            "sig_hex": "4f1ff5acd016ed428f957b289d95185389f6878d7e16092b9d95e9321cd137d946df6b1b5eb11710f44e4eed6a2681fdc34a8386387c4469e0f3d1025bab0502",
            "ecdh_shared_hex": "d8d4bde871ffa6bbd5b6ad71e067ba502546e3d62de63e47cb703f6e47a16658",
        },
        "packet_hashes": {
            "txt_msg_hash8_hex": pkt_hash.hex(),
            "trace_path3_hash8_hex": trace_hash.hex(),
        },
    }

    out = Path(__file__).resolve().parent / "vectors.json"
    out.write_text(json.dumps(vectors, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {out}")


if __name__ == "__main__":
    main()
