import Foundation

/// Every independently-authorised area of the app.
///
/// A category is the unit of consent: scanning one category never authorises
/// cleaning another, and `CleanupService` refuses requests that mix categories.
public enum ScanCategory: String, Codable, CaseIterable, Sendable, Hashable {
    case systemJunk
    case appCache
    case largeFiles
    case duplicates
    case browserCache
    case uninstaller
    case leftovers
    case malware

    public var title: String {
        switch self {
        case .systemJunk: "System Junk"
        case .appCache: "Application Cache"
        case .largeFiles: "Large Files"
        case .duplicates: "Duplicate Files"
        case .browserCache: "Browser Cache"
        case .uninstaller: "Application Uninstaller"
        case .leftovers: "Leftover Files"
        case .malware: "Malware Scan"
        }
    }
}

/// How confident we are that removing an item is harmless.
public enum SafetyLevel: Int, Codable, Sendable, Comparable, CaseIterable {
    /// Regenerable by contract (e.g. caches, old logs). The only level that may be pre-selected.
    case safe = 0
    /// Probably unneeded, but worth a look (e.g. old temp files, build products).
    case review = 1
    /// May contain the user's data or be important. Never pre-selected.
    case caution = 2
    /// Shown for information only; cannot be selected.
    case protected = 3

    public static func < (lhs: SafetyLevel, rhs: SafetyLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    public var title: String {
        switch self {
        case .safe: "Safe to remove"
        case .review: "Review"
        case .caution: "Use caution"
        case .protected: "Protected"
        }
    }
}

/// How sure the app is that a file belongs to the application it names.
public enum OwnershipConfidence: Int, Codable, Sendable, Comparable {
    case low = 0, medium = 1, high = 2

    public static func < (lhs: OwnershipConfidence, rhs: OwnershipConfidence) -> Bool { lhs.rawValue < rhs.rawValue }

    public var title: String {
        switch self {
        case .low: "Low confidence"
        case .medium: "Medium confidence"
        case .high: "High confidence"
        }
    }
}
