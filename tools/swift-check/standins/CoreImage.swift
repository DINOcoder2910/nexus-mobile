@_exported import CoreGraphics
@_exported import Foundation
open class CIImage: NSObject { open var extent: CGRect { .zero } }
open class CIFilter: NSObject { public init?(name: String) {}; open var outputImage: CIImage? { nil } }
open class CIContext: NSObject { public override init() {}; open func createCGImage(_ image: CIImage, from: CGRect) -> CGImage? { nil } }
