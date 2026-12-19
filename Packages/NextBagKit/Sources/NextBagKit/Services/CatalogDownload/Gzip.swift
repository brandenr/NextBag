import Foundation

/// Unpacks a gzip file (RFC 1952), such as the catalog's `.csv.gz`
/// downloads: skips the header, inflates the DEFLATE body with Foundation's
/// zlib (which reads raw DEFLATE) and checks the stored length.
nonisolated enum Gzip {
  enum Failure: Error, Equatable {
    case notGzip
    case truncated
    case lengthMismatch
  }

  /// The data unpacked if it's gzip, or as it came if it isn't (a server
  /// that sent it with `Content-Encoding: gzip` has it unpacked already).
  static func decompressIfNeeded(_ data: Data) throws -> Data {
    data.starts(with: [0x1F, 0x8B]) ? try decompress(data) : data
  }

  static func decompress(_ data: Data) throws -> Data {
    let bytes = [UInt8](data)
    guard bytes.count >= 18, bytes[0] == 0x1F, bytes[1] == 0x8B, bytes[2] == 8 else { throw Failure.notGzip }
    let flags = bytes[3]
    var offset = 10
    if flags & 0x04 != 0 {
      guard offset + 2 <= bytes.count else { throw Failure.truncated }
      offset += 2 + Int(bytes[offset]) + Int(bytes[offset + 1]) << 8
    }
    // The file name, then the comment, each ended by a zero byte.
    for flag: UInt8 in [0x08, 0x10] where flags & flag != 0 {
      guard let end = bytes[min(offset, bytes.count)...].firstIndex(of: 0) else { throw Failure.truncated }
      offset = end + 1
    }
    if flags & 0x02 != 0 { offset += 2 }
    guard offset <= bytes.count - 8 else { throw Failure.truncated }

    let body = Data(bytes[offset..<(bytes.count - 8)])
    let inflated = try (body as NSData).decompressed(using: .zlib) as Data
    // The last four bytes hold the unpacked length, modulo 2^32.
    let tail = bytes.suffix(4).map(UInt32.init)
    let storedLength = tail[0] | tail[1] << 8 | tail[2] << 16 | tail[3] << 24
    guard UInt32(truncatingIfNeeded: inflated.count) == storedLength else { throw Failure.lengthMismatch }
    return inflated
  }
}
