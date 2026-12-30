// A stand-in for Apple's VisionKit, from its documentation: the live text scanner Travel's camera uses (Sources/Travel/TravelCamera.swift).
import Foundation
import UIKit

public enum RecognizedItem: Identifiable, Sendable {
    public struct Bounds: Sendable {
        public var topLeft: CGPoint
        public var topRight: CGPoint
        public var bottomRight: CGPoint
        public var bottomLeft: CGPoint
    }
    public struct Text: Identifiable, Sendable {
        public var id: UUID { fatalError() }
        public var bounds: RecognizedItem.Bounds { fatalError() }
        public var transcript: String { fatalError() }
    }
    case text(RecognizedItem.Text)
    public var id: UUID { fatalError() }
}

@MainActor open class DataScannerViewController: UIViewController {
    public enum QualityLevel: Sendable { case balanced, fast, accurate }
    public enum ScanningUnavailable: Error { case cameraRestricted, unsupported }
    public struct TextContentType: Sendable {}
    public struct RecognizedDataType: Hashable, Sendable {
        public static func text(languages: [String] = [], textContentType: DataScannerViewController.TextContentType? = nil) -> DataScannerViewController.RecognizedDataType { fatalError() }
    }
    public class var isSupported: Bool { fatalError() }
    public class var isAvailable: Bool { fatalError() }
    public class var supportedTextRecognitionLanguages: [String] { fatalError() }
    public init(recognizedDataTypes: Set<DataScannerViewController.RecognizedDataType>, qualityLevel: DataScannerViewController.QualityLevel = .balanced,
                recognizesMultipleItems: Bool = false, isHighFrameRateTrackingEnabled: Bool = true, isPinchToZoomEnabled: Bool = true,
                isGuidanceEnabled: Bool = true, isHighlightingEnabled: Bool = false) { fatalError() }
    public required init?(coder: NSCoder) { fatalError() }
    public weak var delegate: (any DataScannerViewControllerDelegate)?
    public var isScanning: Bool { fatalError() }
    public var overlayContainerView: UIView { fatalError() }
    public func startScanning() throws { fatalError() }
    public func stopScanning() { fatalError() }
    public func capturePhoto() async throws -> UIImage { fatalError() }
}

@MainActor public protocol DataScannerViewControllerDelegate: AnyObject {
    func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem])
    func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem])
    func dataScanner(_ dataScanner: DataScannerViewController, didRemove removedItems: [RecognizedItem], allItems: [RecognizedItem])
    func dataScanner(_ dataScanner: DataScannerViewController, didTapOn item: RecognizedItem)
    func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable)
}
