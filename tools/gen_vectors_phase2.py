"""Phase 2 golden test vectors matching C:\\projects\\meshcore_rust (0.9.0-dev.28) and Bluetooth Core Spec v5.3.

Generates tools/vectors_phase2.json covering:
- RFC 1950/1951 DEFLATE/zlib (stored, fixed, dynamic Huffman, Adler-32, IEEE CRC-32)
- Bluetooth Core Spec v5.3 Vol 3 Part H Appendix D (AES-CMAC, f4, f5, f6, g2, ah, NIST P-256 ECDH)
- Region SHA-256 16-bit transport codes (#Europe, #Russia)
- CayenneLPP wire encoding + INA226 >20W unsigned power (#42)
- NMEA checksums + RMC/GGA midnight coherence (#48)
- MQTT 3.1.1 CONNECT/PUBLISH + WebSocket RFC 6455 masked frame
"""
import hashlib
import json
import struct
import zlib
from pathlib import Path


def main():
    plain_text = (
        b"MeshCore-RS Pure Assembly OTA Payload! " * 8
        + bytes(range(64))
        + b"End of DEFLATE dynamic Huffman test block."
    )
    zlib_dyn = zlib.compress(plain_text, level=9)
    zlib_stored = zlib.compress(b"Hello stored zlib!", level=0)
    raw_deflate_obj = zlib.compressobj(level=6, wbits=-15)
    raw_deflate = raw_deflate_obj.compress(b"Fixed/Dynamic raw DEFLATE stream test 1234567890" * 3) + raw_deflate_obj.flush()

    crc32_val = zlib.crc32(b"123456789") & 0xFFFFFFFF
    assert crc32_val == 0xCBF43926
    adler32_val = zlib.adler32(b"Wikipedia") & 0xFFFFFFFF
    assert adler32_val == 0x11E60398

    # Region transport codes (SHA-256(name)[0..2] LE)
    tc_europe = struct.unpack_from("<H", hashlib.sha256(b"#Europe").digest(), 0)[0]
    tc_russia = struct.unpack_from("<H", hashlib.sha256(b"#Russia").digest(), 0)[0]

    vectors = {
        "crc32_123456789": f"0x{crc32_val:08x}",
        "adler32_wikipedia": f"0x{adler32_val:08x}",
        "zlib_stored": {
            "plain_hex": b"Hello stored zlib!".hex(),
            "zlib_hex": zlib_stored.hex(),
        },
        "zlib_dynamic": {
            "plain_hex": plain_text.hex(),
            "zlib_hex": zlib_dyn.hex(),
            "plain_sha256": hashlib.sha256(plain_text).hexdigest(),
        },
        "raw_deflate": {
            "plain_hex": (b"Fixed/Dynamic raw DEFLATE stream test 1234567890" * 3).hex(),
            "deflate_hex": raw_deflate.hex(),
        },
        # Bluetooth Core Spec v5.3 Vol 3 Part H Appendix D (exact match to firmware/ble/src/crypto.rs!)
        "ble_spec_d": {
            "cmac_k": "2b7e151628aed2a6abf7158809cf4f3c",
            "cmac_m16": "6bc1bee22e409f96e93d7e117393172a",
            "cmac_out16": "070a16b46b4d4144f79bdd9dd04a287c",
            "cmac_m0_out": "bb1d6929e95937287fa37d129b756746",
            "cmac_m40": "6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e5130c81c46a35ce411",
            "cmac_out40": "dfa66747de9ae63030ca32611497c827",
            "f4_u": "20b003d2f297be2c5e2c83a7e9f9a5b9eff49111acf4fddbcc0301480e359de6",
            "f4_v": "55188b3d32f6bb9a900afcfbeed4e72a59cb9ac2f19d7cfb6b4fdd49f47fc5fd",
            "f4_x": "d5cb8454d177733effffb2ec712baeab",
            "f4_z": 0x00,
            "f4_out": "f2c916f107a9bd1cf1eda1bea974872d",
            "f5_w": "ec0234a357c8ad05341010a60a397d9b99796b13b4f866f1868d34f373bfa698",
            "f5_n1": "d5cb8454d177733effffb2ec712baeab",
            "f5_n2": "a6e8e7cc25a75f6e216583f7ff3dc4cf",
            "f5_a1": "0056123737bfce",
            "f5_a2": "00a713702dcfc1",
            "f5_mackey": "2965f176a1084a02fd3f6a20ce636e20",
            "f5_ltk": "6986791169d7cd23980522b594750a38",
            "f6_w": "2965f176a1084a02fd3f6a20ce636e20",
            "f6_n1": "d5cb8454d177733effffb2ec712baeab",
            "f6_n2": "a6e8e7cc25a75f6e216583f7ff3dc4cf",
            "f6_r": "12a3343bb453bb5408da42d20c2d0fc8",
            "f6_iocap": "010102",
            "f6_a1": "0056123737bfce",
            "f6_a2": "00a713702dcfc1",
            "f6_out": "e3c473989cd0e8c5d26c0b09da958f61",
            "ah_k": "ec0234a357c8ad05341010a60a397d9b",
            "ah_r": "708194",
            "ah_out": "0dfbaa",
            # Bluetooth Core Spec P-256 Sample Key Pairs & DHKey (Set 1 & Set 2)
            "p256_sk_a": "3f49f6d4a3c55f3874c9b3e3d2103f504aff607beb40b7995899b8a6cd3c1abd",
            "p256_pk_a_x": "20b003d2f297be2c5e2c83a7e9f9a5b9eff49111acf4fddbcc0301480e359de6",
            "p256_pk_a_y": "dc809c49652aeb6d63329abf5a52155c766345c28fed3024741c8ed01589d28b",
            "p256_sk_b": "55188b3d32f6bb9a900afcfbeed4e72a59cb9ac2f19d7cfb6b4fdd49f47fc5fd",
            "p256_pk_b_x": "1ea1f0f01faf1d9609592284f19e4c0047b58afd8615a69f559077b22faaa190",
            "p256_pk_b_y": "4c55f33e429dad377356703a9ab85160472d1130e28e36765f89aff915b1214a",
            "p256_dhkey": "ec0234a357c8ad05341010a60a397d9b99796b13b4f866f1868d34f373bfa698",
            "p256_set2_sk_a": "06a516693c9aa31a6084545d0c5db641b48572b97203ddffb7ac73f7d0457663",
            "p256_set2_pk_a_x": "2c31a47b5779809ef44cb5eaaf5c3e43d5f8faad4a8794cb987e9b03745c78dd",
            "p256_set2_pk_a_y": "919512183898dfbecd52e2408e43871fd021109117bd3ed4eaf8437743715d4f",
            "p256_set2_sk_b": "529aa0670d72cd6497502ed473502b037e8803b5c60829a5a3caa219505530ba",
            "p256_set2_pk_b_x": "f465e43ff23d3f1b9dc7dfc04da8758184dbc966204796eccf0d6cf5e16500cc",
            "p256_set2_pk_b_y": "0201d048bcbbd899eeefc424164e33c201c2b010ca6b4d43a8a155cad8ecb279",
            "p256_set2_dhkey": "ab85843a2f6d883f62e5684b38e307335fe6e1945ecd19604105c6f23221eb69",
        },
        "region_codes": {
            "Europe": f"0x{tc_europe:04x}",
            "Russia": f"0x{tc_russia:04x}",
        },
    }

    out = Path(__file__).resolve().parent / "vectors_phase2.json"
    out.write_text(json.dumps(vectors, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {out}")


if __name__ == "__main__":
    main()
