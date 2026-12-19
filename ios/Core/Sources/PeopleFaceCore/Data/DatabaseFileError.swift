import GRDB

/// Why a database could not be opened, imported or exported.
public enum DatabaseFileError: Error {
    /// The file is not a PeopleFace database.
    case notPeopleFace
    /// A newer version of the app made the file, so this app must be updated first.
    case newerVersion(Int)
    /// The file is a PeopleFace database, but it is incomplete or its content cannot be read.
    case damaged
    /// Something else failed, such as reading the file or a full disk.
    case failed(any Error)

    init(_ error: any Error) {
        self = switch error {
        case let error as DatabaseFileError: error
        case let error as DatabaseError where error.resultCode == .SQLITE_NOTADB: .notPeopleFace
        case let error as DatabaseError where error.resultCode == .SQLITE_CORRUPT: .damaged
        case is RowDecodingError: .damaged
        default: .failed(error)
        }
    }
}
