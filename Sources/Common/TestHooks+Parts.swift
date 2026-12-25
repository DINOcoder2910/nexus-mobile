import Foundation

/// The UI check's page of one shared part (UITests/PartsGalleryTests): `-NexusTestParts Chip` opens the app on that part alone
/// (PartPage), `-NexusTestParts` on the first; the names are the laptop's (Part.all). `-NexusTestDark` shows it dark.
extension TestHooks {
    nonisolated static let parts: String? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-NexusTestParts") else { return nil }
        let next = i + 1 < args.count ? args[i + 1] : ""
        return next.hasPrefix("-") ? "" : next
    }()
}
