import Foundation

/// Reads comma-separated text (RFC 4180): quoted fields may hold commas,
/// line breaks and doubled quotes. Works on the UTF-8 bytes, so a catalog
/// file of tens of thousands of lines reads quickly.
nonisolated enum CSVReader {
  /// Every row's fields. Blank lines are skipped.
  static func rows(_ data: Data) -> [[String]] {
    var rows: [[String]] = []
    var row: [String] = []
    var field: [UInt8] = []
    var inQuotes = false
    // A byte order mark would stick to the first column's name.
    var index = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.startIndex + 3 : data.startIndex
    let comma: UInt8 = 0x2C, quote: UInt8 = 0x22, newline: UInt8 = 0x0A, carriageReturn: UInt8 = 0x0D

    func endField() {
      row.append(String(decoding: field, as: UTF8.self))
      field.removeAll(keepingCapacity: true)
    }
    func endRow() {
      endField()
      if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
      row.removeAll(keepingCapacity: true)
    }

    while index < data.endIndex {
      let byte = data[index]
      index = data.index(after: index)
      if inQuotes {
        if byte == quote {
          if index < data.endIndex, data[index] == quote {
            field.append(quote)
            index = data.index(after: index)
          } else {
            inQuotes = false
          }
        } else {
          field.append(byte)
        }
        continue
      }
      switch byte {
      case quote: inQuotes = true
      case comma: endField()
      case newline: endRow()
      case carriageReturn: break
      default: field.append(byte)
      }
    }
    if !field.isEmpty || !row.isEmpty { endRow() }
    return rows
  }

  /// Rows as dictionaries keyed by the first row's column names.
  static func records(_ data: Data) -> [[String: String]] {
    let all = rows(data)
    guard let header = all.first else { return [] }
    return all.dropFirst().map { fields in
      var record: [String: String] = [:]
      for (name, value) in zip(header, fields) { record[name] = value }
      return record
    }
  }
}
