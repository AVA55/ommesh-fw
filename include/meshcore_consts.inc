/* ============================================================================
 * MeshCore Pure Assembly — Shared Protocol, Crypto, Radio & Struct Constants
 * Compatible with GNU as / LLVM integrated assembler across ARM, RV32, Xtensa.
 * Matches C:\projects\meshcore_rust (MeshCore v1.18 wire format).
 * ============================================================================ */

/* --- MeshCore Core Sizes --- */
.equ MC_MAX_HASH_SIZE,          8
.equ MC_PUB_KEY_SIZE,           32
.equ MC_PRV_KEY_SIZE,           64
.equ MC_SEED_SIZE,              32
.equ MC_SIGNATURE_SIZE,         64
.equ MC_MAX_ADVERT_DATA_SIZE,   32
.equ MC_CIPHER_KEY_SIZE,        16
.equ MC_CIPHER_BLOCK_SIZE,      16
.equ MC_CIPHER_MAC_SIZE,        2
.equ MC_PATH_HASH_SIZE,         1
.equ MC_MAX_PACKET_PAYLOAD,     184
.equ MC_MAX_PATH_SIZE,          64
.equ MC_MAX_TRANS_UNIT,         255

/* --- Packet Header Bitfields --- */
.equ MC_PH_ROUTE_MASK,          0x03
.equ MC_PH_TYPE_SHIFT,          2
.equ MC_PH_TYPE_MASK,           0x0F
.equ MC_PH_VER_SHIFT,           6
.equ MC_PH_VER_MASK,            0x03
.equ MC_PATH_HASH_COUNT_MASK,   0x3F
.equ MC_PAYLOAD_VER_1,          0x00

/* --- Route Types --- */
.equ MC_ROUTE_TRANSPORT_FLOOD,  0x00
.equ MC_ROUTE_FLOOD,            0x01
.equ MC_ROUTE_DIRECT,           0x02
.equ MC_ROUTE_TRANSPORT_DIRECT, 0x03

/* --- Payload Types --- */
.equ MC_PT_REQ,                 0x00
.equ MC_PT_RESPONSE,            0x01
.equ MC_PT_TXT_MSG,             0x02
.equ MC_PT_ACK,                 0x03
.equ MC_PT_ADVERT,              0x04
.equ MC_PT_GRP_TXT,             0x05
.equ MC_PT_GRP_DATA,            0x06
.equ MC_PT_ANON_REQ,            0x07
.equ MC_PT_PATH,                0x08
.equ MC_PT_TRACE,               0x09
.equ MC_PT_MULTIPART,           0x0A
.equ MC_PT_CONTROL,             0x0B
.equ MC_PT_RAW_CUSTOM,          0x0F

/* --- Advert AppData Flags & Types --- */
.equ MC_ADV_TYPE_NONE,          0
.equ MC_ADV_TYPE_CHAT,          1
.equ MC_ADV_TYPE_REPEATER,      2
.equ MC_ADV_TYPE_ROOM,          3
.equ MC_ADV_TYPE_SENSOR,        4
.equ MC_ADV_LATLON_MASK,        0x10
.equ MC_ADV_FEAT1_MASK,         0x20
.equ MC_ADV_FEAT2_MASK,         0x40
.equ MC_ADV_NAME_MASK,          0x80

/* --- Struct Packet Layout (264 bytes, 4-byte aligned) ---
 *   +0   u8   header
 *   +1   u8   path_len
 *   +2   i8   snr          (SNR * 4)
 *   +3   u8   rssi_abs     (-RSSI in dBm)
 *   +4   u16  transport_code0
 *   +6   u16  transport_code1
 *   +8   u16  payload_len
 *   +10  u16  _pad
 *   +12  u8[64]  path
 *   +76  u8[184] payload
 *   +260 u32  _reserved
 * Total: 264 bytes
 */
.equ PKT_OFF_HEADER,            0
.equ PKT_OFF_PATH_LEN,          1
.equ PKT_OFF_SNR,               2
.equ PKT_OFF_RSSI,              3
.equ PKT_OFF_TC0,               4
.equ PKT_OFF_TC1,               6
.equ PKT_OFF_PAYLOAD_LEN,       8
.equ PKT_OFF_PATH,              12
.equ PKT_OFF_PAYLOAD,           76
.equ PKT_STRUCT_SIZE,           264

/* --- Struct RadioParams Layout (16 bytes, 4-byte aligned) ---
 *   +0   u32  freq_hz      (e.g. 869618000)
 *   +4   u32  bw_hz        (e.g. 62500)
 *   +8   u8   sf           (5..12, default 8)
 *   +9   u8   cr           (5..8, default 5)
 *   +10  i8   tx_power     (-9..22 dBm, default 22)
 *   +11  u8   flags        (bit0: rx_boost, bit1: use_tcxo, bit2: rx_patch, bit3: has_fem)
 *   +12  u16  preamble_len (32 if sf<=8 else 16)
 *   +14  u8   sync_word_hi (0x14 for SX1262)
 *   +15  u8   sync_word_lo (0x24 for SX1262)
 */
.equ RCFG_OFF_FREQ_HZ,          0
.equ RCFG_OFF_BW_HZ,            4
.equ RCFG_OFF_SF,               8
.equ RCFG_OFF_CR,               9
.equ RCFG_OFF_TX_POWER,         10
.equ RCFG_OFF_FLAGS,            11
.equ RCFG_OFF_PREAMBLE,         12
.equ RCFG_OFF_SW_HI,            14
.equ RCFG_OFF_SW_LO,            15
.equ RCFG_STRUCT_SIZE,          16

/* --- Struct SeenTable Layout (1032 bytes) ---
 *   +0   u32  head         (ring index 0..127)
 *   +4   u32  count        (0..128)
 *   +8   u8[128 * 8] entries (1024 bytes)
 */
.equ SEEN_CAPACITY,             128
.equ SEEN_OFF_HEAD,             0
.equ SEEN_OFF_COUNT,            4
.equ SEEN_OFF_ENTRIES,          8
.equ SEEN_STRUCT_SIZE,          1032

/* --- Struct NodeState Layout (2048 bytes) ---
 *   +0    u8[64]  prv_key       (orlp expanded 64-byte private key)
 *   +64   u8[32]  pub_key       (Ed25519 public key)
 *   +96   u8[32]  node_name     (NUL-terminated UTF-8, max 31 chars)
 *   +128  u8[16]  admin_pass    (NUL-terminated, default "password")
 *   +144  u8[16]  guest_pass    (NUL-terminated)
 *   +160  RadioParams (16 bytes)
 *   +176  i32     lat_udeg      (latitude * 1e6)
 *   +180  i32     lon_udeg      (longitude * 1e6)
 *   +184  u32     rtc_sec       (current epoch seconds)
 *   +188  u32     uptime_ms
 *   +192  u32     rx_count
 *   +196  u32     tx_count
 *   +200  u32     fwd_count
 *   +204  u32     dup_drop_count
 *   +208  u32     err_count
 *   +212  u8      role          (MC_ADV_TYPE_REPEATER=2, MC_ADV_TYPE_CHAT=1, MC_ADV_TYPE_ROOM=3)
 *   +213  u8      max_hops      (default 64)
 *   +214  u8      tx_delay_factor (default 10 -> 1.0x)
 *   +215  u8      board_id
 *   +216  u16     batt_mv       (battery millivolts)
 *   +218  u16     flags         (bit0: repeat_enabled, bit1: powersaving, bit2: room_enabled)
 *   +220  u32     last_admin_ts
 *   +224  u32     neighbor_count
 *   +228  u8[16*48] neighbors   (16 neighbors x 48 bytes: 32B pubkey, 4B last_seen, 1B snr, 1B rssi, 1B hops, 1B flags, 8B reserved)
 *   +996  u8[20]  _pad
 *   +1016 SeenTable (1032 bytes)
 * Total: 2048 bytes
 */
.equ NODE_OFF_PRV_KEY,          0
.equ NODE_OFF_PUB_KEY,          64
.equ NODE_OFF_NAME,             96
.equ NODE_OFF_ADMIN_PASS,       128
.equ NODE_OFF_GUEST_PASS,       144
.equ NODE_OFF_RADIO,            160
.equ NODE_OFF_LAT,              176
.equ NODE_OFF_LON,              180
.equ NODE_OFF_RTC_SEC,          184
.equ NODE_OFF_UPTIME_MS,        188
.equ NODE_OFF_RX_COUNT,         192
.equ NODE_OFF_TX_COUNT,         196
.equ NODE_OFF_FWD_COUNT,        200
.equ NODE_OFF_DUP_COUNT,        204
.equ NODE_OFF_ERR_COUNT,        208
.equ NODE_OFF_ROLE,             212
.equ NODE_OFF_MAX_HOPS,         213
.equ NODE_OFF_TX_DELAY,         214
.equ NODE_OFF_BOARD_ID,         215
.equ NODE_OFF_BATT_MV,          216
.equ NODE_OFF_FLAGS,            218
.equ NODE_OFF_LAST_ADMIN_TS,    220
.equ NODE_OFF_NEIGHBOR_COUNT,   224
.equ NODE_OFF_NEIGHBORS,        228
.equ NODE_OFF_SEEN,             1016
.equ NODE_STRUCT_SIZE,          2048

.equ NEIGHBOR_STRIDE,           48
.equ NEIGHBOR_MAX,              16

/* --- Companion App Binary Protocol (v14) --- */
.equ COMP_FRAME_IN,             0x3C   /* '<' host -> radio */
.equ COMP_FRAME_OUT,            0x3E   /* '>' radio -> host */

.equ CMD_APP_START,             1
.equ CMD_SEND_TXT_MSG,          2
.equ CMD_SEND_CHANNEL_TXT_MSG,  3
.equ CMD_GET_CONTACTS,          4
.equ CMD_GET_DEVICE_TIME,       5
.equ CMD_SET_DEVICE_TIME,       6
.equ CMD_SEND_SELF_ADVERT,      7
.equ CMD_SET_ADVERT_NAME,       8
.equ CMD_ADD_UPDATE_CONTACT,    9
.equ CMD_SYNC_NEXT_MESSAGE,     10
.equ CMD_SET_RADIO_PARAMS,      11
.equ CMD_SET_RADIO_TX_POWER,    12
.equ CMD_RESET_PATH,            13
.equ CMD_SET_ADVERT_LATLON,     14
.equ CMD_REMOVE_CONTACT,        15
.equ CMD_SHARE_CONTACT,         16
.equ CMD_EXPORT_CONTACT,        17
.equ CMD_IMPORT_CONTACT,        18
.equ CMD_REBOOT,                19
.equ CMD_GET_BATT_AND_STORAGE,  20
.equ CMD_SET_TUNING_PARAMS,     21
.equ CMD_DEVICE_QUERY,          22
.equ CMD_EXPORT_PRIVATE_KEY,    23
.equ CMD_IMPORT_PRIVATE_KEY,    24
.equ CMD_GET_CHANNEL,           31
.equ CMD_SET_CHANNEL,           32

.equ RESP_CODE_OK,              0
.equ RESP_CODE_ERR,             1
.equ RESP_CODE_CONTACTS_START,  2
.equ RESP_CODE_CONTACT,         3
.equ RESP_CODE_END_OF_CONTACTS, 4
.equ RESP_CODE_SELF_INFO,       5
.equ RESP_CODE_SENT,            6
.equ RESP_CODE_CONTACT_MSG_RX,  7
.equ RESP_CODE_CHANNEL_MSG_RX,  8
.equ RESP_CODE_CURR_TIME,       9
.equ RESP_CODE_NO_MORE_MSGS,    10
.equ RESP_CODE_EXPORT_CONTACT,  11
.equ RESP_CODE_BATT_STORAGE,    12
.equ RESP_CODE_DEVICE_INFO,     13
.equ RESP_CODE_PRIVATE_KEY,     14
.equ RESP_CODE_CHANNEL_INFO,    18

.equ PUSH_CODE_ADVERT,          0x80
.equ PUSH_CODE_PATH_UPDATED,    0x81
.equ PUSH_CODE_SEND_CONFIRMED,  0x82
.equ PUSH_CODE_MSG_WAITING,     0x83

/* --- SX1262 Opcodes & Registers --- */
.equ SX1262_CMD_SET_SLEEP,              0x84
.equ SX1262_CMD_SET_STANDBY,            0x80
.equ SX1262_CMD_SET_TX,                 0x83
.equ SX1262_CMD_SET_RX,                 0x82
.equ SX1262_CMD_SET_REGULATOR_MODE,     0x96
.equ SX1262_CMD_CALIBRATE,              0x89
.equ SX1262_CMD_CALIBRATE_IMAGE,        0x98
.equ SX1262_CMD_SET_PA_CONFIG,          0x95
.equ SX1262_CMD_WRITE_REGISTER,         0x0D
.equ SX1262_CMD_READ_REGISTER,          0x1D
.equ SX1262_CMD_WRITE_BUFFER,           0x0E
.equ SX1262_CMD_READ_BUFFER,            0x1E
.equ SX1262_CMD_SET_DIO_IRQ_PARAMS,     0x08
.equ SX1262_CMD_GET_IRQ_STATUS,         0x12
.equ SX1262_CMD_CLEAR_IRQ_STATUS,       0x02
.equ SX1262_CMD_SET_DIO2_RF_SWITCH,     0x9D
.equ SX1262_CMD_SET_DIO3_TCXO,          0x97
.equ SX1262_CMD_SET_RF_FREQUENCY,       0x86
.equ SX1262_CMD_SET_PACKET_TYPE,        0x8A
.equ SX1262_CMD_SET_TX_PARAMS,          0x8E
.equ SX1262_CMD_SET_MODULATION_PARAMS,  0x8B
.equ SX1262_CMD_SET_PACKET_PARAMS,      0x8C
.equ SX1262_CMD_SET_BUFFER_BASE,        0x8F
.equ SX1262_CMD_GET_RX_BUFFER_STATUS,   0x13
.equ SX1262_CMD_GET_PACKET_STATUS,      0x14
.equ SX1262_CMD_GET_RSSI_INST,          0x15
.equ SX1262_CMD_GET_DEVICE_ERRORS,      0x17
.equ SX1262_CMD_CLEAR_DEVICE_ERRORS,    0x07
.equ SX1262_CMD_SET_CAD_PARAMS,         0x88
.equ SX1262_CMD_SET_CAD,                0xC5

.equ SX1262_REG_SYNC_WORD,              0x0740
.equ SX1262_REG_IQ_POLARITY,            0x0736
.equ SX1262_REG_RANDOM,                 0x0819
.equ SX1262_REG_RX_GAIN,                0x08AC
.equ SX1262_REG_TX_CLAMP,               0x08D8
.equ SX1262_REG_OCP,                    0x08E7
.equ SX1262_REG_HELTEC_V4_PATCH,        0x08B5

.equ SX1262_IRQ_TX_DONE,                0x0001
.equ SX1262_IRQ_RX_DONE,                0x0002
.equ SX1262_IRQ_PREAMBLE_DETECTED,      0x0004
.equ SX1262_IRQ_HEADER_VALID,           0x0010
.equ SX1262_IRQ_HEADER_ERR,             0x0020
.equ SX1262_IRQ_CRC_ERR,                0x0040
.equ SX1262_IRQ_CAD_DONE,               0x0080
.equ SX1262_IRQ_CAD_DETECTED,           0x0100
.equ SX1262_IRQ_TIMEOUT,                0x0200
.equ SX1262_IRQ_ALL,                    0x43FF

/* --- Semtech LR2021 16-bit Opcodes --- */
.equ LR2021_CMD_NOP,                    0x0000
.equ LR2021_CMD_READ_RX_FIFO,           0x0001
.equ LR2021_CMD_WRITE_TX_FIFO,          0x0002
.equ LR2021_CMD_GET_VERSION,            0x0101
.equ LR2021_CMD_WRITE_REG_MEM_MASK32,   0x0105
.equ LR2021_CMD_GET_ERRORS,             0x0110
.equ LR2021_CMD_CLEAR_ERRORS,           0x0111
.equ LR2021_CMD_SET_DIO_FUNCTION,       0x0112
.equ LR2021_CMD_SET_DIO_IRQ_CONFIG,     0x0115
.equ LR2021_CMD_CLEAR_IRQ,              0x0116
.equ LR2021_CMD_CLEAR_RX_FIFO,          0x011E
.equ LR2021_CMD_SET_TCXO_MODE,          0x0120
.equ LR2021_CMD_CALIBRATE,              0x0122
.equ LR2021_CMD_CALIB_FRONT_END,        0x0123
.equ LR2021_CMD_GET_RANDOM,             0x0126
.equ LR2021_CMD_SET_SLEEP,              0x0127
.equ LR2021_CMD_SET_STANDBY,            0x0128
.equ LR2021_CMD_SET_RF_FREQUENCY,       0x0200
.equ LR2021_CMD_SET_RX_PATH,            0x0201
.equ LR2021_CMD_SET_PA_CONFIG,          0x0202
.equ LR2021_CMD_SET_TX_PARAMS,          0x0203
.equ LR2021_CMD_SET_FALLBACK_MODE,      0x0206
.equ LR2021_CMD_SET_PACKET_TYPE,        0x0207
.equ LR2021_CMD_GET_RSSI_INST,          0x020B
.equ LR2021_CMD_SET_RX,                 0x020C
.equ LR2021_CMD_SET_TX,                 0x020D
.equ LR2021_CMD_GET_RX_PKT_LENGTH,      0x0212
.equ LR2021_CMD_SET_LORA_MOD_PARAMS,    0x0220
.equ LR2021_CMD_SET_LORA_PKT_PARAMS,    0x0221
.equ LR2021_CMD_SET_LORA_SYNCWORD,      0x0223
.equ LR2021_CMD_SET_LORA_CAD_PARAMS,    0x0227
.equ LR2021_CMD_SET_LORA_CAD,           0x0228
.equ LR2021_CMD_GET_LORA_PKT_STATUS,    0x022A

/* --- Board IDs (matching all 10 boards from meshcore_rust) --- */
.equ BOARD_PROMICRO,            1
.equ BOARD_TECHO,               2
.equ BOARD_T114,                3
.equ BOARD_T096,                4
.equ BOARD_MESHPOCKET,          5
.equ BOARD_XIAO_C6,             6
.equ BOARD_HELTEC_V4,           7
.equ BOARD_HELTEC_V3,           8
.equ BOARD_HELTEC_PAPER,        9
.equ BOARD_T3S3,                10

/* --- Forward/Routing Action Return Codes --- */
.equ ROUTE_DROP,                0
.equ ROUTE_LOCAL,               1
.equ ROUTE_FORWARD_FLOOD,       2
.equ ROUTE_FORWARD_DIRECT,      3
.equ ROUTE_FORWARD_TRACE,       4
