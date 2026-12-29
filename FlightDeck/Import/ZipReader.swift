import Compression
import Foundation

/// Just enough ZIP to open a `.pkpass`: find one named entry and inflate it.
///
/// A Wallet pass is a small ZIP archive with a `pass.json` inside. Foundation
/// has no ZIP reader and the app has no third-party code, so this reads the
/// central directory and hands the bytes to Apple's Compression framework. It
/// treats the file as hostile: every offset is bounds-checked and the inflated
/// size is capped.
enum ZipReader {
    /// `pass.json` is a few kilobytes. Anything near this is not a boarding pass.
    static let maximumEntrySize = 2_000_000

    static func entry(named name: String, in archive: Data) -> Data? {
        let bytes = [UInt8](archive)
        guard let directory = centralDirectory(in: bytes) else { return nil }

        var cursor = directory.offset
        for _ in 0..<directory.count {
            guard number(bytes, cursor, 4) == 0x0201_4b50,
                  let method = number(bytes, cursor + 10, 2),
                  let compressedSize = number(bytes, cursor + 20, 4),
                  let size = number(bytes, cursor + 24, 4),
                  let nameLength = number(bytes, cursor + 28, 2),
                  let extraLength = number(bytes, cursor + 30, 2),
                  let commentLength = number(bytes, cursor + 32, 2),
                  let localOffset = number(bytes, cursor + 42, 4),
                  let entryName = slice(bytes, cursor + 46, nameLength)
            else { return nil }

            if String(decoding: entryName, as: UTF8.self) == name {
                return contents(bytes, localOffset: localOffset, method: method,
                                compressedSize: compressedSize, size: size)
            }
            cursor += 46 + nameLength + extraLength + commentLength
        }
        return nil
    }

    private static func contents(_ bytes: [UInt8], localOffset: Int, method: Int,
                                 compressedSize: Int, size: Int) -> Data? {
        // The local header repeats the name and extra field, and its extra
        // field may be a different length from the directory's.
        guard size <= maximumEntrySize,
              number(bytes, localOffset, 4) == 0x0403_4b50,
              let nameLength = number(bytes, localOffset + 26, 2),
              let extraLength = number(bytes, localOffset + 28, 2),
              let payload = slice(bytes, localOffset + 30 + nameLength + extraLength, compressedSize)
        else { return nil }

        switch method {
        case 0: return payload.count == size ? Data(payload) : nil
        case 8: return inflate(Array(payload), size: size)
        default: return nil
        }
    }

    private static func inflate(_ input: [UInt8], size: Int) -> Data? {
        guard size > 0, !input.isEmpty else { return nil }
        var output = [UInt8](repeating: 0, count: size)
        let written = compression_decode_buffer(&output, size, input, input.count, nil, COMPRESSION_ZLIB)
        return written == size ? Data(output) : nil
    }

    /// The end-of-directory record sits in the last 22 bytes, or earlier if the
    /// archive carries a comment.
    private static func centralDirectory(in bytes: [UInt8]) -> (offset: Int, count: Int)? {
        guard bytes.count >= 22 else { return nil }
        let earliest = max(0, bytes.count - 22 - 65_535)
        for position in stride(from: bytes.count - 22, through: earliest, by: -1)
        where bytes[position] == 0x50 && number(bytes, position, 4) == 0x0605_4b50 {
            guard let count = number(bytes, position + 10, 2),
                  let offset = number(bytes, position + 16, 4) else { return nil }
            return (offset, count)
        }
        return nil
    }

    private static func number(_ bytes: [UInt8], _ offset: Int, _ length: Int) -> Int? {
        guard let slice = slice(bytes, offset, length) else { return nil }
        return slice.reversed().reduce(0) { $0 << 8 | Int($1) }
    }

    private static func slice(_ bytes: [UInt8], _ offset: Int, _ length: Int) -> ArraySlice<UInt8>? {
        guard offset >= 0, length >= 0, offset <= bytes.count, length <= bytes.count - offset else { return nil }
        return bytes[offset..<(offset + length)]
    }
}
