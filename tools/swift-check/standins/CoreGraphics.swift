// Stand-in for CoreGraphics and the Core Foundation names Linux's Foundation lacks: signatures as Apple documents them, no behaviour.
@_exported import Foundation
@_exported import FoundationNetworking
public typealias CFArray = NSArray
public typealias CFString = NSString
public typealias CFDictionary = NSDictionary
public typealias CFData = NSData
public typealias CFURL = NSURL
public typealias CFAttributedString = NSAttributedString
public typealias CFTypeRef = AnyObject
public typealias CFTimeInterval = Double
public typealias CFAbsoluteTime = Double
public func CFAbsoluteTimeGetCurrent() -> CFAbsoluteTime { 0 }
public struct CGVector: Equatable, Hashable, Sendable { public var dx: CGFloat, dy: CGFloat; public init() { dx = 0; dy = 0 }; public init(dx: CGFloat, dy: CGFloat) { self.dx = dx; self.dy = dy }; public init(dx: Double, dy: Double) { self.dx = 0; self.dy = 0 }; public init(dx: Int, dy: Int) { self.dx = 0; self.dy = 0 }; public static let zero = CGVector() }
public struct CGAffineTransform: Equatable, Hashable, Sendable {
  public var a: CGFloat = 1, b: CGFloat = 0, c: CGFloat = 0, d: CGFloat = 1, tx: CGFloat = 0, ty: CGFloat = 0
  public init() {}
  public init(a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat, tx: CGFloat, ty: CGFloat) {}
  public init(translationX: CGFloat, y: CGFloat) {}
  public init(scaleX: CGFloat, y: CGFloat) {}
  public init(rotationAngle: CGFloat) {}
  public static let identity = CGAffineTransform()
  public var isIdentity: Bool { true }
  public func translatedBy(x: CGFloat, y: CGFloat) -> CGAffineTransform { self }
  public func scaledBy(x: CGFloat, y: CGFloat) -> CGAffineTransform { self }
  public func rotated(by: CGFloat) -> CGAffineTransform { self }
  public func concatenating(_ t: CGAffineTransform) -> CGAffineTransform { self }
  public func inverted() -> CGAffineTransform { self }
}
extension CGPoint { public func applying(_ t: CGAffineTransform) -> CGPoint { self } }
extension CGSize { public func applying(_ t: CGAffineTransform) -> CGSize { self } }
extension CGRect { public func applying(_ t: CGAffineTransform) -> CGRect { self } }
public final class CGColorSpace: @unchecked Sendable { public static let sRGB: CFString = "", displayP3: CFString = ""; public init?(name: CFString) {}; init() {} }
public func CGColorSpaceCreateDeviceRGB() -> CGColorSpace { CGColorSpace() }
public func CGColorSpaceCreateDeviceGray() -> CGColorSpace { CGColorSpace() }
public final class CGColor: @unchecked Sendable { init() {}; public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {}; public init(gray: CGFloat, alpha: CGFloat) {}; public init(srgbRed: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {}; public init?(colorSpace: CGColorSpace, components: UnsafePointer<CGFloat>) {}; public var components: [CGFloat]? { nil }; public var alpha: CGFloat { 1 }; public var numberOfComponents: Int { 0 }; public func copy(alpha: CGFloat) -> CGColor? { nil }; public static let _any = CGColor() }
public enum CGLineCap: Int32, Sendable { case butt, round, square }
public enum CGLineJoin: Int32, Sendable { case miter, round, bevel }
public enum CGPathFillRule: Int, Sendable { case winding, evenOdd }
public enum CGPathDrawingMode: Int32, Sendable { case fill, eoFill, stroke, fillStroke, eoFillStroke }
public enum CGInterpolationQuality: Int32, Sendable { case `default`, none, low, medium, high }
public enum CGTextDrawingMode: Int32, Sendable { case fill, stroke, fillStroke, invisible, fillClip, strokeClip, fillStrokeClip, clip }
public enum CGBlendMode: Int32, Sendable { case normal, multiply, screen, overlay, darken, lighten, colorDodge, colorBurn, softLight, hardLight, difference, exclusion, hue, saturation, color, luminosity, clear, copy, sourceIn, sourceOut, sourceAtop, destinationOver, destinationIn, destinationOut, destinationAtop, xor, plusDarker, plusLighter }
public enum CGImageAlphaInfo: UInt32, Sendable { case none, premultipliedLast, premultipliedFirst, last, first, noneSkipLast, noneSkipFirst, alphaOnly }
public struct CGBitmapInfo: OptionSet, Sendable { public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }; public static let byteOrder32Little = Self(rawValue: 1), byteOrder32Big = Self(rawValue: 2) }
public typealias CGGlyph = UInt16
public class CGPath: @unchecked Sendable { init() {}; public init(rect: CGRect, transform: UnsafePointer<CGAffineTransform>?) {}; public init(ellipseIn: CGRect, transform: UnsafePointer<CGAffineTransform>?) {}; public init(roundedRect: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat, transform: UnsafePointer<CGAffineTransform>?) {}; public var boundingBox: CGRect { .zero }; public var boundingBoxOfPath: CGRect { .zero }; public var isEmpty: Bool { true }; public var currentPoint: CGPoint { .zero }; public func contains(_ p: CGPoint, using: CGPathFillRule = .winding, transform: CGAffineTransform = .identity) -> Bool { false }
  public func copy() -> CGPath? { nil }; public func copy(using: UnsafePointer<CGAffineTransform>?) -> CGPath? { nil }; public func mutableCopy() -> CGMutablePath? { nil }; public func copy(strokingWithWidth: CGFloat, lineCap: CGLineCap, lineJoin: CGLineJoin, miterLimit: CGFloat, transform: CGAffineTransform = .identity) -> CGPath { self } }
public class CGMutablePath: CGPath, @unchecked Sendable { public override init() { super.init() }
  public func move(to: CGPoint, transform: CGAffineTransform = .identity) {}; public func addLine(to: CGPoint, transform: CGAffineTransform = .identity) {}; public func addLines(between: [CGPoint], transform: CGAffineTransform = .identity) {}; public func addQuadCurve(to: CGPoint, control: CGPoint, transform: CGAffineTransform = .identity) {}; public func addCurve(to: CGPoint, control1: CGPoint, control2: CGPoint, transform: CGAffineTransform = .identity) {}; public func addRect(_ r: CGRect, transform: CGAffineTransform = .identity) {}; public func addEllipse(in: CGRect, transform: CGAffineTransform = .identity) {}; public func addArc(center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool, transform: CGAffineTransform = .identity) {}; public func addRoundedRect(in: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat, transform: CGAffineTransform = .identity) {}; public func addPath(_ p: CGPath, transform: CGAffineTransform = .identity) {}; public func closeSubpath() {} }
public final class CGDataProvider: @unchecked Sendable { public init?(data: CFData) {}; public init?(url: CFURL) {}; public var data: CFData? { nil } }
public final class CGImage: @unchecked Sendable { init() {}; public var width: Int { 0 }; public var height: Int { 0 }; public var bytesPerRow: Int { 0 }; public var bitsPerPixel: Int { 0 }; public var dataProvider: CGDataProvider? { nil }; public var colorSpace: CGColorSpace? { nil }; public var alphaInfo: CGImageAlphaInfo { .none }; public func cropping(to: CGRect) -> CGImage? { nil } }
public struct CGGradientDrawingOptions: OptionSet, Sendable { public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }; public static let drawsBeforeStartLocation = Self(rawValue: 1), drawsAfterEndLocation = Self(rawValue: 2) }
public final class CGGradient: @unchecked Sendable { public init?(colorsSpace: CGColorSpace?, colors: CFArray, locations: UnsafePointer<CGFloat>?) {} }
public class CGContext { init() {}; public static var _any: CGContext { CGContext() }
  public init?(data: UnsafeMutableRawPointer?, width: Int, height: Int, bitsPerComponent: Int, bytesPerRow: Int, space: CGColorSpace, bitmapInfo: UInt32) {}
  public init?(consumer: AnyObject, mediaBox: UnsafePointer<CGRect>?, _ auxiliaryInfo: CFDictionary?) {}; public init?(_ url: CFURL, mediaBox: UnsafePointer<CGRect>?, _ auxiliaryInfo: CFDictionary?) {}
  public func saveGState() {}; public func restoreGState() {}; public func translateBy(x: CGFloat, y: CGFloat) {}; public func scaleBy(x: CGFloat, y: CGFloat) {}; public func rotate(by: CGFloat) {}; public func concatenate(_ t: CGAffineTransform) {}; public var ctm: CGAffineTransform { .identity }
  public func setStrokeColor(_ c: CGColor) {}; public func setFillColor(_ c: CGColor) {}; public func setStrokeColor(gray: CGFloat, alpha: CGFloat) {}; public func setStrokeColor(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {}; public func setFillColor(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {}; public func setFillColor(gray: CGFloat, alpha: CGFloat) {}
  public func setLineWidth(_ w: CGFloat) {}; public func setLineCap(_ c: CGLineCap) {}; public func setLineJoin(_ j: CGLineJoin) {}; public func setLineDash(phase: CGFloat, lengths: [CGFloat]) {}; public func setAlpha(_ a: CGFloat) {}; public func setBlendMode(_ m: CGBlendMode) {}; public func setShadow(offset: CGSize, blur: CGFloat) {}; public func setShadow(offset: CGSize, blur: CGFloat, color: CGColor?) {}; public func setTextDrawingMode(_ m: CGTextDrawingMode) {}
  public var interpolationQuality: CGInterpolationQuality = .default; public var textMatrix: CGAffineTransform = .identity; public var textPosition: CGPoint = .zero; public var width: Int { 0 }; public var height: Int { 0 }; public var data: UnsafeMutableRawPointer? { nil }; public var boundingBoxOfClipPath: CGRect { .zero }
  public func beginPath() {}; public func closePath() {}; public func move(to: CGPoint) {}; public func addLine(to: CGPoint) {}; public func addLines(between: [CGPoint]) {}; public func addQuadCurve(to: CGPoint, control: CGPoint) {}; public func addCurve(to: CGPoint, control1: CGPoint, control2: CGPoint) {}; public func addRect(_ r: CGRect) {}; public func addPath(_ p: CGPath) {}; public func addEllipse(in: CGRect) {}; public func addArc(center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool) {}
  public func strokePath() {}; public func fillPath(using: CGPathFillRule = .winding) {}; public func drawPath(using: CGPathDrawingMode) {}; public func clip(using: CGPathFillRule = .winding) {}; public func clip(to: CGRect) {}; public func stroke(_ r: CGRect) {}; public func stroke(_ r: CGRect, width: CGFloat) {}; public func fill(_ r: CGRect) {}; public func fill(_ r: [CGRect]) {}; public func clear(_ r: CGRect) {}; public func fillEllipse(in: CGRect) {}; public func strokeEllipse(in: CGRect) {}; public func strokeLineSegments(between: [CGPoint]) {}
  public func draw(_ i: CGImage, in: CGRect, byTiling: Bool = false) {}; public func makeImage() -> CGImage? { nil }; public func drawLinearGradient(_ g: CGGradient, start: CGPoint, end: CGPoint, options: CGGradientDrawingOptions) {}; public func drawRadialGradient(_ g: CGGradient, startCenter: CGPoint, startRadius: CGFloat, endCenter: CGPoint, endRadius: CGFloat, options: CGGradientDrawingOptions) {}
  public func beginPDFPage(_ d: CFDictionary?) {}; public func endPDFPage() {}; public func closePDF() {}; public func drawPDFPage(_ p: CGPDFPage) {} }
public enum CGPDFBox: Int32, Sendable { case mediaBox, cropBox, bleedBox, trimBox, artBox }
public final class CGPDFPage: @unchecked Sendable { public func getBoxRect(_ b: CGPDFBox) -> CGRect { .zero }; public var rotationAngle: Int32 { 0 }; public var dictionary: CGPDFDictionaryRef? { nil }; public var pageNumber: Int { 0 } }
public final class CGPDFDocument: @unchecked Sendable { public init?(_ u: CFURL) {}; public init?(_ p: CGDataProvider) {}; public var numberOfPages: Int { 0 }; public func page(at: Int) -> CGPDFPage? { nil }; public var catalog: CGPDFDictionaryRef? { nil } }
public typealias CGPDFDictionaryRef = OpaquePointer
public typealias CGPDFStringRef = OpaquePointer
public typealias CGPDFArrayRef = OpaquePointer
public func CGPDFDictionaryGetDictionary(_ d: CGPDFDictionaryRef, _ k: UnsafePointer<CChar>, _ v: UnsafeMutablePointer<CGPDFDictionaryRef?>?) -> Bool { false }
public func CGPDFDictionaryGetString(_ d: CGPDFDictionaryRef, _ k: UnsafePointer<CChar>, _ v: UnsafeMutablePointer<CGPDFStringRef?>?) -> Bool { false }
public func CGPDFStringCopyTextString(_ s: CGPDFStringRef) -> CFString? { nil }
public let kCGPDFContextCreator: CFString = ""
