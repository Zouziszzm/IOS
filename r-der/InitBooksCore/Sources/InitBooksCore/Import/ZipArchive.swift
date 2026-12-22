import Compression
import Foundation

/// Minimal pure-Swift ZIP reader supporting stored (0) and deflated (8) entries.
public struct ZipArchive: Sendable {
    public struct Entry: Sendable {
        public let path: String
        public let compressionMethod: UInt16
        public let compressedSize: Int
        public let uncompressedSize: Int
        public let localHeaderOffset: Int
    }

    private let data: Data
    public let entries: [String: Entry]

    public init(data: Data) throws {
        self.data = data
        guard let eocdOffset = Self.findEOCD(in: data) else {
            throw BookParserError.invalidArchive
        }
        let cdSize = Int(data.readUInt32LE(at: eocdOffset + 12))
        let cdOffset = Int(data.readUInt32LE(at: eocdOffset + 16))
        guard cdOffset + cdSize <= data.count else {
            throw BookParserError.invalidArchive
        }

        var parsed: [String: Entry] = [:]
        var cursor = cdOffset
        let cdEnd = cdOffset + cdSize
        while cursor + 46 <= cdEnd {
            guard data.readUInt32LE(at: cursor) == 0x02014B50 else { break }
            let method = data.readUInt16LE(at: cursor + 10)
            let compSize = Int(data.readUInt32LE(at: cursor + 20))
            let uncompSize = Int(data.readUInt32LE(at: cursor + 24))
            let nameLen = Int(data.readUInt16LE(at: cursor + 28))
            let extraLen = Int(data.readUInt16LE(at: cursor + 30))
            let commentLen = Int(data.readUInt16LE(at: cursor + 32))
            let localOffset = Int(data.readUInt32LE(at: cursor + 42))

            let nameStart = cursor + 46
            guard nameStart + nameLen <= cdEnd else { break }
            let nameData = data.subdata(in: nameStart..<(nameStart + nameLen))
            if let path = String(data: nameData, encoding: .utf8) {
                parsed[path] = Entry(
                    path: path,
                    compressionMethod: method,
                    compressedSize: compSize,
                    uncompressedSize: uncompSize,
                    localHeaderOffset: localOffset
                )
            }
            cursor = nameStart + nameLen + extraLen + commentLen
        }
        self.entries = parsed
    }

    public func readEntry(at path: String) throws -> Data {
        guard let entry = entries[path] else {
            throw BookParserError.invalidArchive
        }
        let local = entry.localHeaderOffset
        guard local + 30 <= data.count, data.readUInt32LE(at: local) == 0x04034B50 else {
            throw BookParserError.invalidArchive
        }
        let nameLen = Int(data.readUInt16LE(at: local + 26))
        let extraLen = Int(data.readUInt16LE(at: local + 28))
        let payloadStart = local + 30 + nameLen + extraLen
        let payloadEnd = payloadStart + entry.compressedSize
        guard payloadEnd <= data.count else {
            throw BookParserError.invalidArchive
        }
        let compressed = data.subdata(in: payloadStart..<payloadEnd)

        switch entry.compressionMethod {
        case 0:
            return compressed
        case 8:
            let destCapacity = max(entry.uncompressedSize, 1)
            return try compressed.withUnsafeBytes { rawBuffer in
                guard let srcPtr = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    throw BookParserError.invalidArchive
                }
                var destination = Data(count: destCapacity)
                let decodedSize = destination.withUnsafeMutableBytes { destBuffer in
                    guard let dstPtr = destBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                        return 0
                    }
                    return compression_decode_buffer(
                        dstPtr,
                        destCapacity,
                        srcPtr,
                        compressed.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
                guard decodedSize > 0 || entry.uncompressedSize == 0 else {
                    throw BookParserError.invalidArchive
                }
                destination.count = decodedSize
                return destination
            }
        default:
            throw BookParserError.invalidArchive
        }
    }

    private static func findEOCD(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        let minOffset = max(0, data.count - 65_557)
        for offset in stride(from: data.count - 22, through: minOffset, by: -1) {
            if data.readUInt32LE(at: offset) == 0x06054B50 {
                return offset
            }
        }
        return nil
    }
}

private extension Data {
    func readUInt16LE(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }
}
