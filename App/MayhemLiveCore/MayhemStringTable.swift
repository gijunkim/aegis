import Foundation

/// CommunityDragon's JSON names known strings and writes other RST keys as
/// ten hex digits in braces. Patch 15.2+ uses the low 38 bits of seedless
/// XXH3-64 over the lowercased UTF-8 key. See CDTB's cdtb/rstfile.py.
struct MayhemStringTable {
    let entries: [String: String]

    subscript(key: String) -> String? {
        let normalized = key.lowercased()
        if let named = entries[normalized] { return named }
        guard let hashed = Self.hashedKey(normalized) else { return nil }
        return entries[hashed]
    }

    /// Only short localization identifiers are hashed. Unknown or oversized
    /// identifiers remain unresolved. Literal keys can still be read at any size.
    static func hashedKey(_ lowercaseKey: String) -> String? {
        let bytes = Array(lowercaseKey.utf8.prefix(129))
        guard (1...128).contains(bytes.count) else { return nil }
        let hash = shortHash(bytes) & 0x3f_ffff_ffff
        return String(format: "{%010llx}", hash)
    }

    // Swift adaptation of the seed-zero short-input cases of xxHash v0.8.3.
    // Copyright (c) 2012–2021 Yann Collet. BSD-2-Clause. Full license in
    // App/RiftOverlay/Resources/xxHash-LICENSE.txt.
    // https://github.com/Cyan4973/xxHash/blob/v0.8.3/xxhash.h
    private static let secret: [UInt64] = [
        0xbe4ba423396cfeb8, 0x1cad21f72c81017c, 0xdb979083e96dd4de, 0x1f67b3b7a4a44072,
        0x78e5c0cc4ee679cb, 0x2172ffcc7dd05a82, 0x8e2443f7744608b8, 0x4c263a81e69035e0,
        0xcb00c391bb52283c, 0xa32e531b8b65d088, 0x4ef90da297486471, 0xd8acdea946ef1938,
        0x3f349ce33f76faa8, 0x1d4f0bc7c7bbdcf9, 0x3159b4cd4be0518a, 0x647378d9c97e9fc8
    ]

    private static func shortHash(_ bytes: [UInt8]) -> UInt64 {
        let count = bytes.count
        let length = UInt64(count)
        func readLE(_ offset: Int, _ width: Int) -> UInt64 {
            var word: UInt64 = 0
            for index in 0..<width { word |= UInt64(bytes[offset + index]) << (8 * index) }
            return word
        }
        func foldProduct(_ first: UInt64, _ second: UInt64) -> UInt64 {
            let product = first.multipliedFullWidth(by: second)
            return product.high ^ product.low
        }
        func avalanche(_ value: UInt64) -> UInt64 {
            let mixed = (value ^ (value >> 37)) &* 0x165667919e3779f9
            return mixed ^ (mixed >> 32)
        }
        switch count {
        case 1...3:
            let combined = UInt64(bytes[0]) << 16 | UInt64(bytes[count / 2]) << 24
                | UInt64(bytes[count - 1]) | length << 8
            var hash = combined ^ (secret[0] & 0xffffffff) ^ (secret[0] >> 32)
            hash = (hash ^ (hash >> 33)) &* 0xc2b2ae3d27d4eb4f
            hash = (hash ^ (hash >> 29)) &* 0x165667b19e3779f9
            return hash ^ (hash >> 32)
        case 4...8:
            let keyed = (readLE(0, 4) << 32 | readLE(count - 4, 4)) ^ secret[1] ^ secret[2]
            let rotate49 = keyed << 49 | keyed >> 15
            let rotate24 = keyed << 24 | keyed >> 40
            var hash = (keyed ^ rotate49 ^ rotate24) &* 0x9fb21c651e98df25
            hash = (hash ^ ((hash >> 35) &+ length)) &* 0x9fb21c651e98df25
            return hash ^ (hash >> 28)
        case 9...16:
            let first = readLE(0, 8) ^ secret[3] ^ secret[4]
            let last = readLE(count - 8, 8) ^ secret[5] ^ secret[6]
            return avalanche(length &+ first.byteSwapped &+ last &+ foldProduct(first, last))
        default:
            func mix16(_ offset: Int, _ secretWord: Int) -> UInt64 {
                foldProduct(readLE(offset, 8) ^ secret[secretWord], readLE(offset + 8, 8) ^ secret[secretWord + 1])
            }
            var accumulator = length &* 0x9e3779b185ebca87
            for index in 0...((count - 1) / 32) {
                accumulator &+= mix16(16 * index, 4 * index)
                accumulator &+= mix16(count - 16 * (index + 1), 4 * index + 2)
            }
            return avalanche(accumulator)
        }
    }
}
