#pragma once
// Base64 decoding and CRC-32 for the graph upload path (UPLOAD/DATA/COMMIT).
#include <cstddef>
#include <cstdint>

namespace btp
{

// Standard base64 (RFC 4648, with or without '=' padding). Returns bytes
// written, or -1 on an invalid character / length. `out` needs 3*len/4 bytes.
int Base64Decode(const char* in, size_t len, uint8_t* out, size_t out_cap);
// Returns chars written (excluding NUL), -1 if out_cap is too small.
int Base64Encode(const uint8_t* in, size_t len, char* out, size_t out_cap);

// CRC-32/ISO-HDLC (zlib's crc32, polynomial 0xEDB88320), what the phone
// gets from Foundation/zlib. Incremental: start with 0.
uint32_t Crc32(uint32_t crc, const uint8_t* data, size_t len);

} // namespace btp
