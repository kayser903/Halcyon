import Foundation

/// Broad file families used by Large Files, Disk Analyzer and filters.
public enum FileKind: String, Codable, CaseIterable, Sendable {
    case video, image, audio, archive, document, installer, diskImage, virtualMachine, developer, application, other

    public var title: String {
        switch self {
        case .video: "Videos"
        case .image: "Images"
        case .audio: "Audio"
        case .archive: "Archives"
        case .document: "Documents"
        case .installer: "Installers"
        case .diskImage: "Disk Images"
        case .virtualMachine: "Virtual Machines"
        case .developer: "Developer"
        case .application: "Applications"
        case .other: "Other"
        }
    }

    private static let table: [FileKind: Set<String>] = [
        .video: ["mov", "mp4", "m4v", "mkv", "avi", "wmv", "flv", "webm", "mpg", "mpeg", "3gp", "mts", "m2ts", "braw", "r3d", "prores"],
        .image: ["jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "bmp", "raw", "cr2", "cr3", "nef", "arw", "dng", "raf", "orf", "psd", "psb", "webp", "svg", "exr", "avif"],
        .audio: ["mp3", "m4a", "aac", "wav", "aif", "aiff", "flac", "alac", "ogg", "opus", "caf", "m4b", "wma"],
        .archive: ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "zst", "lz", "cpio", "xip", "jar", "war"],
        .document: ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "txt", "rtf", "md", "csv", "epub", "odt", "ods", "odp", "tex"],
        .installer: ["pkg", "mpkg", "msi", "exe", "apk", "ipa", "deb", "rpm", "appimage"],
        .diskImage: ["dmg", "iso", "img", "sparseimage", "sparsebundle", "toast", "cdr"],
        .virtualMachine: ["vmdk", "vdi", "vhd", "vhdx", "qcow2", "pvm", "vmwarevm", "utm", "ova", "ovf", "vbox"],
        .developer: ["xcarchive", "ipsw", "o", "a", "dylib", "so", "pt", "pth", "ckpt", "safetensors", "onnx", "h5", "hdf5", "npy", "npz", "pkl", "parquet", "sqlite", "db", "log"],
        .application: ["app"],
    ]

    private static let lookup: [String: FileKind] = {
        var map: [String: FileKind] = [:]
        for (kind, extensions) in table {
            for ext in extensions { map[ext] = kind }
        }
        return map
    }()

    public static func classify(path: String) -> FileKind {
        lookup[PathUtilities.pathExtension(path)] ?? .other
    }
}

/// Formatting helpers shared by the UI and reports.
public enum ByteFormatter {
    public static func string(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
