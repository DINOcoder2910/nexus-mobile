@_exported import Foundation
@_exported import Observation
@_exported import UIKit
import UniformTypeIdentifiers
@MainActor @preconcurrency public protocol View { associatedtype Body: View; @ViewBuilder var body: Body { get } }
extension Never: View { public var body: Never { fatalError() } }
public protocol _P: View where Body == Never {}
extension _P { public var body: Never { fatalError() } }
public struct EmptyView: _P { nonisolated public init() {} }
public struct AnyView: _P { public init<V: View>(_ v: V) {}; public init<V: View>(erasing v: V) {} }
public struct TupleView<T>: _P { init() {} }
public struct _Cond<A: View, B: View>: _P { init() {} }
extension Optional: View where Wrapped: View { public var body: Never { fatalError() } }
public struct M: _P { init() {} }
@resultBuilder public enum ViewBuilder {
  public static func buildExpression<C: View>(_ c: C) -> C { c }
  public static func buildBlock() -> EmptyView { EmptyView() }
  public static func buildBlock<C: View>(_ c: C) -> C { c }
  public static func buildBlock<each C: View>(_ c: repeat each C) -> TupleView<(repeat each C)> { TupleView() }
  public static func buildIf<C: View>(_ c: C?) -> C? { c }
  public static func buildEither<A: View, B: View>(first: A) -> _Cond<A, B> { _Cond() }
  public static func buildEither<A: View, B: View>(second: B) -> _Cond<A, B> { _Cond() }
  public static func buildLimitedAvailability<C: View>(_ c: C) -> AnyView { AnyView(c) }
}
// property wrappers
public protocol DynamicProperty {}
@propertyWrapper public struct State<V>: DynamicProperty { public init(wrappedValue: V) { fatalError() }; public init(initialValue: V) { fatalError() }; public var wrappedValue: V { get { fatalError() } nonmutating set {} }; public var projectedValue: Binding<V> { fatalError() } }
extension State where V: ExpressibleByNilLiteral { public init() { fatalError() } }
@propertyWrapper @dynamicMemberLookup public struct Binding<V> { public init(get: @escaping () -> V, set: @escaping (V) -> Void) {}; public init(projectedValue: Binding<V>) {}
  public static func constant(_ v: V) -> Binding<V> { fatalError() }
  public init<T>(_ b: Binding<T>) where V == T? {}
  public init?(_ b: Binding<V?>) {}
  public var wrappedValue: V { get { fatalError() } nonmutating set {} }; public var projectedValue: Binding<V> { self }
  public subscript<S>(dynamicMember k: WritableKeyPath<V, S>) -> Binding<S> { fatalError() }
  public func animation(_ a: Animation? = nil) -> Binding<V> { self } }
extension Binding: Sequence where V: MutableCollection { public typealias Element = Binding<V.Element>; public typealias Iterator = IndexingIterator<Binding<V>> }
extension Binding: Collection where V: MutableCollection { public typealias Index = V.Index; public var startIndex: V.Index { fatalError() }; public var endIndex: V.Index { fatalError() }; public func index(after i: V.Index) -> V.Index { i }; public subscript(i: V.Index) -> Binding<V.Element> { fatalError() } }
extension Binding: BidirectionalCollection where V: BidirectionalCollection, V: MutableCollection { public func index(before i: V.Index) -> V.Index { i } }
extension Binding: RandomAccessCollection where V: RandomAccessCollection, V: MutableCollection {}
extension Binding: Identifiable where V: Identifiable { public var id: V.ID { fatalError() } }
@propertyWrapper public struct Environment<V>: DynamicProperty { public init(_ k: KeyPath<EnvironmentValues, V>) {}; public init(_ t: V.Type) where V: AnyObject, V: Observable {}; public init<T: AnyObject & Observable>(_ t: T.Type) where V == T? {}; public var wrappedValue: V { fatalError() } }
@propertyWrapper public struct AppStorage<V>: DynamicProperty { init(z: Int) {}; public var wrappedValue: V { get { fatalError() } nonmutating set {} }; public var projectedValue: Binding<V> { fatalError() } }
extension AppStorage where V == Bool { public init(wrappedValue: V, _ k: String, store: UserDefaults? = nil) {} }
extension AppStorage where V == Int { public init(wrappedValue: V, _ k: String, store: UserDefaults? = nil) {} }
extension AppStorage where V == Double { public init(wrappedValue: V, _ k: String, store: UserDefaults? = nil) {} }
extension AppStorage where V == String { public init(wrappedValue: V, _ k: String, store: UserDefaults? = nil) {} }
extension AppStorage where V: RawRepresentable, V.RawValue == String { public init(wrappedValue: V, _ k: String, store: UserDefaults? = nil) {} }
@propertyWrapper public struct ScaledMetric<V: BinaryFloatingPoint>: DynamicProperty { public init(wrappedValue: V) {}; public init(wrappedValue: V, relativeTo: Font.TextStyle) {}; public var wrappedValue: V { fatalError() } }
@propertyWrapper public struct FocusState<V: Hashable>: DynamicProperty { public init() where V == Bool {}; public init<T: Hashable>() where V == T? {}; public var wrappedValue: V { get { fatalError() } nonmutating set {} }; public var projectedValue: Binding { fatalError() }; @propertyWrapper public struct Binding { init(z: Int) {}; public var wrappedValue: V { get { fatalError() } nonmutating set {} }; public var projectedValue: Binding { self } } }
@propertyWrapper public struct GestureState<V>: DynamicProperty { public init(wrappedValue: V) {}; public var wrappedValue: V { fatalError() }; public var projectedValue: GestureState<V> { self } }
@propertyWrapper @dynamicMemberLookup public struct Bindable<V: AnyObject & Observable> { public init(wrappedValue: V) { fatalError() }; public init(_ v: V) { fatalError() }; public var wrappedValue: V; public var projectedValue: Bindable<V> { self }; public subscript<S>(dynamicMember k: ReferenceWritableKeyPath<V, S>) -> Binding<S> { fatalError() } }
@propertyWrapper public struct Namespace: DynamicProperty { public init() {}; public struct ID: Hashable {}; public var wrappedValue: ID { ID() } }
public protocol EnvironmentKey { associatedtype Value; static var defaultValue: Value { get } }
public struct EnvironmentValues { public subscript<T: AnyObject & Observable>(objectType: T.Type) -> T? { get { nil } set {} }; public subscript<K: EnvironmentKey>(k: K.Type) -> K.Value { get { fatalError() } set {} }
  public var horizontalSizeClass: UserInterfaceSizeClass?; public var verticalSizeClass: UserInterfaceSizeClass?; public var dynamicTypeSize: DynamicTypeSize; public var colorScheme: ColorScheme; public var dismiss: DismissAction; public var openURL: OpenURLAction; public var accessibilityReduceMotion: Bool { false }; public var accessibilityReduceTransparency: Bool { false }; public var scenePhase: ScenePhase; public var isEnabled: Bool; public var displayScale: CGFloat; public var isPresented: Bool { false }; public var legibilityWeight: LegibilityWeight?; public var accessibilityDifferentiateWithoutColor: Bool { false }; public var colorSchemeContrast: ColorSchemeContrast { .standard }; public var accessibilityVoiceOverEnabled: Bool { false }; public var locale: Locale; public var calendar: Calendar; public var editMode: Binding<EditMode>? }
public enum EditMode { case active, inactive }
public enum ColorSchemeContrast { case standard, increased }
public enum LegibilityWeight { case regular, bold }
public enum UserInterfaceSizeClass { case compact, regular }
public enum ColorScheme: CaseIterable { case light, dark }
public enum ScenePhase { case active, inactive, background }
@MainActor @preconcurrency public struct DismissAction { public func callAsFunction() {} }
@MainActor @preconcurrency public struct OpenURLAction { public struct Result { public static let handled = Result(); public static let discarded = Result(); public static let systemAction = Result(); public static func systemAction(_ u: URL) -> Result { Result() } }; public init(handler: @escaping (URL) -> Result) {}; public func callAsFunction(_ u: URL) {}; public func callAsFunction(_ u: URL, completion: @escaping (Bool) -> Void) {} }
public enum DynamicTypeSize: Int, Comparable, CaseIterable { case xSmall, small, medium, large, xLarge, xxLarge, xxxLarge, accessibility1, accessibility2, accessibility3, accessibility4, accessibility5; public var isAccessibilitySize: Bool { false }; public static func < (a: Self, b: Self) -> Bool { true } }
// styles
public protocol ShapeStyle: Sendable {}
public struct Color: ShapeStyle, _P, Hashable { public enum RGBColorSpace { case sRGB, displayP3 }
  public init(_ s: String) {}; public init(uiColor: UIColor) {}; public init(_ c: UIColor) {}; public init(cgColor: CGColor) {}; public init(_ c: CGColor) {}; public init(red: Double, green: Double, blue: Double, opacity: Double = 1) {}; public init(_ c: RGBColorSpace = .sRGB, red: Double, green: Double, blue: Double, opacity: Double = 1) {}; public init(white: Double, opacity: Double = 1) {}; public init(hue: Double, saturation: Double, brightness: Double, opacity: Double = 1) {}
  public func opacity(_ d: Double) -> Color { self }; public var gradient: LinearGradient { fatalError() }
  public static let clear = Color(""), black = Color(""), white = Color(""), red = Color(""), green = Color(""), blue = Color(""), orange = Color(""), yellow = Color(""), gray = Color(""), purple = Color(""), pink = Color(""), teal = Color(""), brown = Color(""), indigo = Color(""), mint = Color(""), cyan = Color(""), primary = Color(""), secondary = Color(""), accentColor = Color("") }
extension ShapeStyle where Self == Color { public static var clear: Color { Color("") }; public static var black: Color { Color("") }; public static var white: Color { Color("") }; public static var red: Color { Color("") }; public static var green: Color { Color("") }; public static var blue: Color { Color("") }; public static var orange: Color { Color("") }; public static var yellow: Color { Color("") }; public static var gray: Color { Color("") } }
public struct HierarchicalShapeStyle: ShapeStyle {}
extension ShapeStyle where Self == HierarchicalShapeStyle { public static var primary: Self { Self() }; public static var secondary: Self { Self() }; public static var tertiary: Self { Self() }; public static var quaternary: Self { Self() } }
public struct TintShapeStyle: ShapeStyle {}
extension ShapeStyle where Self == TintShapeStyle { public static var tint: Self { Self() } }
public struct BackgroundStyle: ShapeStyle {}
extension ShapeStyle where Self == BackgroundStyle { public static var background: Self { Self() } }
public struct Material: ShapeStyle { public static let ultraThin = Material(), thin = Material(), regular = Material(), thick = Material() }
extension ShapeStyle where Self == Material { public static var ultraThinMaterial: Material { Material() }; public static var thinMaterial: Material { Material() }; public static var regularMaterial: Material { Material() }; public static var bar: Material { Material() } }
extension ShapeStyle { public func opacity(_ d: Double) -> some ShapeStyle { self }; public func shadow(_ s: ShadowStyle) -> some ShapeStyle { self } }
public struct ShadowStyle { public static func drop(color: Color = .black, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> ShadowStyle { fatalError() } }
public struct Gradient: ShapeStyle { public struct Stop: Equatable, Sendable { public init(color: Color, location: CGFloat) {} }; public init(colors: [Color]) {}; public init(stops: [Stop]) {} }
public struct LinearGradient: ShapeStyle, _P { public init(colors: [Color], startPoint: UnitPoint, endPoint: UnitPoint) {}; public init(stops: [Gradient.Stop], startPoint: UnitPoint, endPoint: UnitPoint) {}; public init(gradient: Gradient, startPoint: UnitPoint, endPoint: UnitPoint) {} }
public struct RadialGradient: ShapeStyle, _P { public init(colors: [Color], center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {}; public init(stops: [Gradient.Stop], center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {}; public init(gradient: Gradient, center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {} }
public struct EllipticalGradient: ShapeStyle, _P { public init(colors: [Color], center: UnitPoint = .center, startRadiusFraction: CGFloat = 0, endRadiusFraction: CGFloat = 0.5) {}; public init(stops: [Gradient.Stop], center: UnitPoint = .center, startRadiusFraction: CGFloat = 0, endRadiusFraction: CGFloat = 0.5) {}; public init(gradient: Gradient, center: UnitPoint = .center, startRadiusFraction: CGFloat = 0, endRadiusFraction: CGFloat = 0.5) {} }
public struct UnitPoint: Hashable, Sendable { public var x: CGFloat, y: CGFloat; public init() { x = 0; y = 0 }; public init(x: CGFloat, y: CGFloat) { self.x = x; self.y = y }; public static let center = UnitPoint(), top = UnitPoint(), bottom = UnitPoint(), leading = UnitPoint(), trailing = UnitPoint(), topLeading = UnitPoint(), topTrailing = UnitPoint(), bottomLeading = UnitPoint(), bottomTrailing = UnitPoint(), zero = UnitPoint() }
public struct Angle: Hashable, Sendable { public static let zero = Angle.degrees(0); public static func degrees(_ d: Double) -> Angle { fatalError() }; public static func radians(_ d: Double) -> Angle { fatalError() }; public init(degrees: Double) {}; public init(radians: Double) {} }
public struct Font: Hashable, Sendable { public enum TextStyle: CaseIterable, Sendable { case largeTitle, title, title2, title3, headline, subheadline, body, callout, footnote, caption, caption2 }; public struct Weight: Hashable, Sendable { public static let ultraLight = Weight(), thin = Weight(), light = Weight(), regular = Weight(), medium = Weight(), semibold = Weight(), bold = Weight(), heavy = Weight(), black = Weight() }; public enum Design: Sendable { case `default`, serif, rounded, monospaced }; public enum Leading { case tight, standard, loose }
  public static let largeTitle = Font(), title = Font(), title2 = Font(), title3 = Font(), headline = Font(), subheadline = Font(), body = Font(), callout = Font(), footnote = Font(), caption = Font(), caption2 = Font()
  public static func system(size: CGFloat, weight: Weight? = nil, design: Design? = nil) -> Font { Font() }; public static func system(_ s: TextStyle, design: Design? = nil, weight: Weight? = nil) -> Font { Font() }; public static func custom(_ n: String, size: CGFloat, relativeTo: TextStyle) -> Font { Font() }; public static func custom(_ n: String, fixedSize: CGFloat) -> Font { Font() }; public func weight(_ w: Weight) -> Font { self }; public func bold() -> Font { self }; public func italic() -> Font { self }; public func monospacedDigit() -> Font { self }; public init(_ f: UIFont) {}; init() {} }
// shapes
public struct Path: Shape, Equatable { nonisolated public var isEmpty: Bool { true }; nonisolated public init() {}; nonisolated public init(_ r: CGRect) {}; nonisolated public init(roundedRect: CGRect, cornerRadius: CGFloat) {}; nonisolated public init(ellipseIn: CGRect) {}; nonisolated public init(_ f: (inout Path) -> Void) {}
  nonisolated public func path(in r: CGRect) -> Path { self }
  nonisolated public mutating func move(to: CGPoint) {}; nonisolated public mutating func addLine(to: CGPoint) {}; nonisolated public mutating func addLines(_ p: [CGPoint]) {}; nonisolated public mutating func addCurve(to: CGPoint, control1: CGPoint, control2: CGPoint) {}; nonisolated public mutating func addQuadCurve(to: CGPoint, control: CGPoint) {}; nonisolated public mutating func addRect(_ r: CGRect) {}; nonisolated public mutating func addEllipse(in: CGRect) {}; nonisolated public mutating func addArc(center: CGPoint, radius: CGFloat, startAngle: Angle, endAngle: Angle, clockwise: Bool) {}; nonisolated public mutating func closeSubpath() {}; nonisolated public mutating func addPath(_ p: Path) {}; nonisolated public mutating func addRoundedRect(in: CGRect, cornerSize: CGSize) {}
  nonisolated public func applying(_ t: CGAffineTransform) -> Path { self }; nonisolated public var boundingRect: CGRect { .zero }; nonisolated public func trimmedPath(from: CGFloat, to: CGFloat) -> Path { self } }
public protocol Shape: View, Sendable, Animatable { nonisolated func path(in rect: CGRect) -> Path }
public protocol Animatable { associatedtype AnimatableData; nonisolated var animatableData: AnimatableData { get set } }
public struct EmptyAnimatableData { public init() {} }
extension Animatable where AnimatableData == EmptyAnimatableData { nonisolated public var animatableData: EmptyAnimatableData { get { EmptyAnimatableData() } set {} } }
extension Shape { public var body: M { M() } }
public protocol InsettableShape: Shape {}
public enum RoundedCornerStyle: Sendable { case circular, continuous }
public struct RectangleCornerRadii: Sendable { public init(topLeading: CGFloat = 0, bottomLeading: CGFloat = 0, bottomTrailing: CGFloat = 0, topTrailing: CGFloat = 0) {} }
public struct Rectangle: InsettableShape { nonisolated public init() {}; nonisolated public func path(in r: CGRect) -> Path { Path() } }
public struct Circle: InsettableShape { nonisolated public init() {}; nonisolated public func path(in r: CGRect) -> Path { Path() } }
public struct Ellipse: InsettableShape { nonisolated public init() {}; nonisolated public func path(in r: CGRect) -> Path { Path() } }
public struct Capsule: InsettableShape { nonisolated public init(style: RoundedCornerStyle = .continuous) {}; nonisolated public func path(in r: CGRect) -> Path { Path() } }
public struct RoundedRectangle: InsettableShape { nonisolated public init(cornerRadius: CGFloat, style: RoundedCornerStyle = .continuous) {}; nonisolated public func path(in r: CGRect) -> Path { Path() } }
public struct UnevenRoundedRectangle: InsettableShape { nonisolated public init(topLeadingRadius: CGFloat = 0, bottomLeadingRadius: CGFloat = 0, bottomTrailingRadius: CGFloat = 0, topTrailingRadius: CGFloat = 0, style: RoundedCornerStyle = .continuous) {}; nonisolated public init(cornerRadii: RectangleCornerRadii, style: RoundedCornerStyle = .continuous) {}; nonisolated public func path(in r: CGRect) -> Path { Path() } }
extension Shape where Self == Capsule { public static var capsule: Capsule { Capsule() } }
extension Shape where Self == Circle { public static var circle: Circle { Circle() } }
extension Shape where Self == Rectangle { public static var rect: Rectangle { Rectangle() } }
public struct StrokeStyle: Equatable, Sendable { public init(lineWidth: CGFloat = 1, lineCap: CGLineCap = .butt, lineJoin: CGLineJoin = .miter, miterLimit: CGFloat = 10, dash: [CGFloat] = [], dashPhase: CGFloat = 0) {} }
public enum CGLineCap: Sendable { case butt, round, square }
public enum CGLineJoin: Sendable { case miter, round, bevel }
public struct FillStyle: Sendable { public init(eoFill: Bool = false, antialiased: Bool = true) {} }
public struct ShapeV<S: Shape>: ShapeView { init() {} ; public var body: M { M() } }
public protocol ShapeView: View {}
extension Shape { nonisolated public func fill<S: ShapeStyle>(_ s: S, style: FillStyle = FillStyle()) -> ShapeV<Self> { fatalError() }; nonisolated public func stroke<S: ShapeStyle>(_ s: S, style: StrokeStyle, antialiased: Bool = true) -> ShapeV<Self> { fatalError() }; nonisolated public func stroke<S: ShapeStyle>(_ s: S, lineWidth: CGFloat = 1, antialiased: Bool = true) -> ShapeV<Self> { fatalError() }; nonisolated public func trim(from: CGFloat = 0, to: CGFloat = 1) -> some Shape { self }; nonisolated public func rotation(_ a: Angle, anchor: UnitPoint = .center) -> some Shape { self }; nonisolated public func stroke(style: StrokeStyle) -> some Shape { self }; nonisolated public func stroke(lineWidth: CGFloat = 1) -> some Shape { self }; nonisolated public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some Shape { self } }
extension InsettableShape { nonisolated public func inset(by: CGFloat) -> some InsettableShape { self }; nonisolated public func strokeBorder<S: ShapeStyle>(_ s: S, style: StrokeStyle, antialiased: Bool = true) -> some View { M2() }; nonisolated public func strokeBorder<S: ShapeStyle>(_ s: S, lineWidth: CGFloat = 1, antialiased: Bool = true) -> some View { M2() } }
public struct M2: _P { nonisolated init() {} }
extension ShapeView { nonisolated public func fill<S: ShapeStyle>(_ s: S, style: FillStyle = FillStyle()) -> some ShapeView { self }; nonisolated public func stroke<S: ShapeStyle>(_ s: S, lineWidth: CGFloat = 1, antialiased: Bool = true) -> some ShapeView { self }; nonisolated public func stroke<S: ShapeStyle>(_ s: S, style: StrokeStyle, antialiased: Bool = true) -> some ShapeView { self } }
// layout
public struct EdgeInsets: Equatable, Sendable { public var top: CGFloat = 0, leading: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0; public init() {}; public init(top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) {} }
public enum Edge: Int8, CaseIterable, Sendable { case top, leading, bottom, trailing; public struct Set: OptionSet, Sendable { public let rawValue: Int8; public init(rawValue: Int8) { self.rawValue = rawValue }; public static let top = Set(rawValue: 1), leading = Set(rawValue: 2), bottom = Set(rawValue: 4), trailing = Set(rawValue: 8), all = Set(rawValue: 15), horizontal = Set(rawValue: 10), vertical = Set(rawValue: 5) } }
public enum HorizontalEdge { case leading, trailing }
public enum VerticalEdge { case top, bottom; public struct Set: OptionSet { public let rawValue: Int8; public init(rawValue: Int8) { self.rawValue = rawValue }; public static let all = Set(rawValue: 3), top = Set(rawValue: 1), bottom = Set(rawValue: 2) } }
public struct Axis { public struct Set: OptionSet, Sendable { public let rawValue: Int8; public init(rawValue: Int8) { self.rawValue = rawValue }; public static let horizontal = Set(rawValue: 1), vertical = Set(rawValue: 2) }; public static let horizontal = Axis(), vertical = Axis() }
public struct ViewDimensions { public var width: CGFloat { 0 }; public var height: CGFloat { 0 }; public subscript(g: HorizontalAlignment) -> CGFloat { 0 }; public subscript(g: VerticalAlignment) -> CGFloat { 0 } }
public struct HorizontalAlignment: Equatable, Sendable { public static let leading = Self(), center = Self(), trailing = Self(), listRowSeparatorLeading = Self(), listRowSeparatorTrailing = Self() }
public struct VerticalAlignment: Equatable, Sendable { public static let top = Self(), center = Self(), bottom = Self(), firstTextBaseline = Self(), lastTextBaseline = Self() }
public struct Alignment: Equatable, Sendable { init() {}; public init(horizontal: HorizontalAlignment, vertical: VerticalAlignment) {}; public static let center = Self(), leading = Self(), trailing = Self(), top = Self(), bottom = Self(), topLeading = Self(), topTrailing = Self(), bottomLeading = Self(), bottomTrailing = Self(), leadingFirstTextBaseline = Self() }
public enum TextAlignment { case leading, center, trailing }
public struct HStack<C: View>: _P { public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
public struct VStack<C: View>: _P { public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
public struct ZStack<C: View>: _P { public init(alignment: Alignment = .center, @ViewBuilder content: () -> C) {} }
public struct PinnedScrollableViews: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let sectionHeaders = Self(rawValue: 1) }
public struct LazyVStack<C: View>: _P { public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, pinnedViews: PinnedScrollableViews = .init(), @ViewBuilder content: () -> C) {} }
public struct LazyHStack<C: View>: _P { public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil, pinnedViews: PinnedScrollableViews = .init(), @ViewBuilder content: () -> C) {} }
public struct GridItem { public enum Size { case fixed(CGFloat), flexible(minimum: CGFloat = 10, maximum: CGFloat = .infinity), adaptive(minimum: CGFloat, maximum: CGFloat = .infinity) }; public init(_ s: Size = .flexible(), spacing: CGFloat? = nil, alignment: Alignment? = nil) {} }
public struct LazyVGrid<C: View>: _P { public init(columns: [GridItem], alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, pinnedViews: PinnedScrollableViews = .init(), @ViewBuilder content: () -> C) {} }
public struct Grid<C: View>: _P { public init(alignment: Alignment = .center, horizontalSpacing: CGFloat? = nil, verticalSpacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
public struct GridRow<C: View>: _P { public init(alignment: VerticalAlignment? = nil, @ViewBuilder content: () -> C) {} }
public struct ViewThatFits<C: View>: _P { public init(in: Axis.Set = [.horizontal, .vertical], @ViewBuilder content: () -> C) {} }
public struct Group<C> {}
extension Group: View where C: View { public var body: Never { fatalError() }; public init(@ViewBuilder content: () -> C) {} }
public struct ProposedViewSize: Equatable, Sendable { public var width: CGFloat?; public var height: CGFloat?; public static let unspecified = Self(), zero = Self(), infinity = Self(); init() {}; public init(width: CGFloat?, height: CGFloat?) {}; public init(_ s: CGSize) {} ; public func replacingUnspecifiedDimensions(by: CGSize = .zero) -> CGSize { by } }
public protocol LayoutValueKey { associatedtype Value; static var defaultValue: Value { get } }
public struct LayoutSubview: Equatable { public subscript<K: LayoutValueKey>(k: K.Type) -> K.Value { fatalError() }; public var priority: Double { 0 }; public var spacing: ViewSpacing { ViewSpacing() }; public func sizeThatFits(_ p: ProposedViewSize) -> CGSize { .zero }; public func dimensions(in p: ProposedViewSize) -> ViewDimensions { fatalError() }; public func place(at: CGPoint, anchor: UnitPoint = .topLeading, proposal: ProposedViewSize) {} }
public typealias LayoutSubviews = [LayoutSubview]
public protocol Layout: Animatable { associatedtype Cache = Void; typealias Subviews = LayoutSubviews; func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize; func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) }
extension Layout { @MainActor public func callAsFunction<V: View>(@ViewBuilder _ c: () -> V) -> some View { M() } }
public struct HStackLayout: Layout { public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil) {}; public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize { .zero }; public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {} }
public struct VStackLayout: Layout { public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil) {}; public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize { .zero }; public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {} }
public struct AnyLayout: Layout { public init<L: Layout>(_ l: L) {}; public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize { .zero }; public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {} }
public struct Spacer: _P { public init(minLength: CGFloat? = nil) {} }
public struct Divider: _P { public init() {} }
public struct GeometryProxy { public subscript<T>(_ a: Anchor<T>) -> T { fatalError() }; public var size: CGSize { .zero }; public var safeAreaInsets: EdgeInsets { EdgeInsets() }; public func frame<S: CoordinateSpaceProtocol>(in: S) -> CGRect { .zero } ; public func bounds(of: NamedCoordinateSpace) -> CGRect? { nil } }
public protocol CoordinateSpaceProtocol {}
public struct NamedCoordinateSpace: CoordinateSpaceProtocol {}
public struct GlobalCoordinateSpace: CoordinateSpaceProtocol {}
public struct LocalCoordinateSpace: CoordinateSpaceProtocol {}
extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace { public static func named(_ n: some Hashable) -> Self { Self() } }
extension CoordinateSpaceProtocol where Self == GlobalCoordinateSpace { public static var global: Self { Self() } }
extension CoordinateSpaceProtocol where Self == LocalCoordinateSpace { public static var local: Self { Self() } }
public struct GeometryReader<C: View>: _P { public init(@ViewBuilder content: @escaping (GeometryProxy) -> C) {} }
public struct ScrollView<C: View>: _P { public init(_ a: Axis.Set = .vertical, showsIndicators: Bool = true, @ViewBuilder content: () -> C) {} }
public struct ScrollViewProxy { public func scrollTo<ID: Hashable>(_ i: ID, anchor: UnitPoint? = nil) {} }
public struct ScrollViewReader<C: View>: _P { public init(@ViewBuilder content: @escaping (ScrollViewProxy) -> C) {} }
public struct ForEach<D: RandomAccessCollection, ID: Hashable, C> {}
extension ForEach: View where C: View { public var body: Never { fatalError() } }
extension ForEach where ID == D.Element.ID, C: View, D.Element: Identifiable { public init(_ d: D, @ViewBuilder content: @escaping (D.Element) -> C) {} }
extension ForEach where C: View { public init(_ d: D, id: KeyPath<D.Element, ID>, @ViewBuilder content: @escaping (D.Element) -> C) {} }
public protocol DynamicViewContent: View {}
extension ForEach: DynamicViewContent where C: View {}
extension DynamicViewContent { nonisolated public func onDelete(perform: ((IndexSet) -> Void)?) -> some DynamicViewContent { ForEach<Range<Int>, Int, EmptyView>() }; nonisolated public func onMove(perform: ((IndexSet, Int) -> Void)?) -> some DynamicViewContent { ForEach<Range<Int>, Int, EmptyView>() }; nonisolated public func onInsert(of: [UTType], perform: @escaping (Int, [NSItemProvider]) -> Void) -> some DynamicViewContent { ForEach<Range<Int>, Int, EmptyView>() } }
extension MutableCollection { public mutating func move(fromOffsets: IndexSet, toOffset: Int) {} }
extension RangeReplaceableCollection where Self: MutableCollection { public mutating func remove(atOffsets: IndexSet) {} }
extension ForEach where C: View { public init<B>(_ d: Binding<B>, id: KeyPath<B.Element, ID>, @ViewBuilder content: @escaping (Binding<B.Element>) -> C) where D == LazyMapSequence<B.Indices, (B.Index, ID)>, B: MutableCollection & RandomAccessCollection, B.Index: Hashable {}; public init<B>(_ d: Binding<B>, @ViewBuilder content: @escaping (Binding<B.Element>) -> C) where D == LazyMapSequence<B.Indices, (B.Index, ID)>, B: MutableCollection & RandomAccessCollection, B.Element: Identifiable, B.Element.ID == ID, B.Index: Hashable {} }
extension ForEach where D == Range<Int>, ID == Int, C: View { public init(_ d: Range<Int>, @ViewBuilder content: @escaping (Int) -> C) {} }
public protocol TimelineSchedule {}
public struct PeriodicTimelineSchedule: TimelineSchedule {}
public struct AnimationTimelineSchedule: TimelineSchedule { public init(minimumInterval: Double? = nil, paused: Bool = false) {} }
public struct EveryMinuteTimelineSchedule: TimelineSchedule {}
extension TimelineSchedule where Self == PeriodicTimelineSchedule { public static func periodic(from: Date, by: TimeInterval) -> Self { Self() } }
extension TimelineSchedule where Self == AnimationTimelineSchedule { public static var animation: Self { Self() }; public static func animation(minimumInterval: Double? = nil, paused: Bool = false) -> Self { Self() } }
extension TimelineSchedule where Self == EveryMinuteTimelineSchedule { public static var everyMinute: Self { Self() } }
public struct TimelineViewDefaultContext { public var date: Date }
public struct TimelineView<S: TimelineSchedule, C: View>: _P { public init(_ s: S, @ViewBuilder content: @escaping (TimelineViewDefaultContext) -> C) {} }
// text & controls
public struct LocalizedStringKey: ExpressibleByStringInterpolation, Equatable { public init(stringLiteral: String) {}; public init(_ s: String) {} }
public struct Text: _P, Equatable { nonisolated public init(verbatim: String) {}; @_disfavoredOverload nonisolated public init<S: StringProtocol>(_ s: S) {}; nonisolated public init(_ k: LocalizedStringKey) {}; @_disfavoredOverload nonisolated public init(_ a: AttributedString) {}; nonisolated public init(_ i: Image) {}; public enum DateStyle { case time, date, relative, timer }; nonisolated public init(_ d: Date, style: DateStyle) {}; nonisolated public init<F: FormatStyle>(_ d: F.FormatInput, format: F) where F.FormatOutput == String {}; public enum TruncationMode { case head, middle, tail }; public enum Case { case uppercase, lowercase }
  nonisolated public init(timerInterval: ClosedRange<Date>, pauseTime: Date? = nil, countsDown: Bool = true, showsHours: Bool = true) {}
  nonisolated public static func + (a: Text, b: Text) -> Text { a }
  nonisolated public func font(_ f: Font?) -> Text { self }; nonisolated public func foregroundStyle<S: ShapeStyle>(_ s: S) -> Text { self }; nonisolated public func foregroundColor(_ c: Color?) -> Text { self }; nonisolated public func bold() -> Text { self }; nonisolated public func italic() -> Text { self }; nonisolated public func fontWeight(_ w: Font.Weight?) -> Text { self }; nonisolated public func monospacedDigit() -> Text { self }; nonisolated public func strikethrough(_ b: Bool = true, color: Color? = nil) -> Text { self }; nonisolated public func underline(_ b: Bool = true, color: Color? = nil) -> Text { self }; nonisolated public func kerning(_ k: CGFloat) -> Text { self }; nonisolated public func tracking(_ k: CGFloat) -> Text { self }; nonisolated public func baselineOffset(_ k: CGFloat) -> Text { self } }
public struct Image: _P, Equatable { nonisolated public init(systemName: String) {}; nonisolated public init(_ n: String, bundle: Bundle? = nil) {}; nonisolated public init(uiImage: UIImage) {}; public enum TemplateRenderingMode { case template, original }; public enum Interpolation { case none, low, medium, high }; public enum Scale { case small, medium, large }; nonisolated public func resizable() -> Image { self }; nonisolated public func renderingMode(_ m: TemplateRenderingMode?) -> Image { self }; nonisolated public func interpolation(_ i: Interpolation) -> Image { self } ; nonisolated public func symbolRenderingMode(_ m: SymbolRenderingMode?) -> Image { self }}
public struct SymbolRenderingMode: Sendable { public static let hierarchical = Self(), monochrome = Self(), multicolor = Self(), palette = Self() }
public struct Label<T: View, I: View>: _P { public init(@ViewBuilder title: () -> T, @ViewBuilder icon: () -> I) {} }
extension Label where T == LabelStyleConfiguration.Title, I == LabelStyleConfiguration.Icon { public init(_ c: LabelStyleConfiguration) {} }
extension Label where T == Text, I == Image { public init(_ k: LocalizedStringKey, systemImage: String) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, systemImage: String) {} }
public struct LabelStyleConfiguration { public struct Title: _P {}; public struct Icon: _P {}; public var title: Title { Title() }; public var icon: Icon { Icon() } }
@MainActor @preconcurrency public protocol LabelStyle { associatedtype Body: View; @ViewBuilder func makeBody(configuration: Configuration) -> Body; typealias Configuration = LabelStyleConfiguration }
public struct IconOnlyLabelStyle: LabelStyle { public func makeBody(configuration: Configuration) -> M { M() } }
public struct TitleAndIconLabelStyle: LabelStyle { public func makeBody(configuration: Configuration) -> M { M() } }
public struct TitleOnlyLabelStyle: LabelStyle { public func makeBody(configuration: Configuration) -> M { M() } }
extension LabelStyle where Self == IconOnlyLabelStyle { public static var iconOnly: Self { Self() } }
extension LabelStyle where Self == TitleAndIconLabelStyle { public static var titleAndIcon: Self { Self() } }
extension LabelStyle where Self == TitleOnlyLabelStyle { public static var titleOnly: Self { Self() } }
public struct ButtonRole: Equatable, Sendable { public static let destructive = Self(), cancel = Self() }
public struct Button<L: View>: _P { public init(action: @escaping @MainActor () -> Void, @ViewBuilder label: () -> L) {}; public init(role: ButtonRole?, action: @escaping @MainActor () -> Void, @ViewBuilder label: () -> L) {} }
extension Button where L == Text { public init(_ k: LocalizedStringKey, action: @escaping @MainActor () -> Void) {}; public init(_ k: LocalizedStringKey, role: ButtonRole?, action: @escaping @MainActor () -> Void) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, action: @escaping @MainActor () -> Void) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, role: ButtonRole?, action: @escaping @MainActor () -> Void) {} }
extension Button where L == Label<Text, Image> { public init(_ k: LocalizedStringKey, systemImage: String, action: @escaping @MainActor () -> Void) {}; public init(_ k: LocalizedStringKey, systemImage: String, role: ButtonRole?, action: @escaping @MainActor () -> Void) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, systemImage: String, action: @escaping @MainActor () -> Void) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, systemImage: String, role: ButtonRole?, action: @escaping @MainActor () -> Void) {} }
public struct ButtonStyleConfiguration { public struct Label: _P {}; public let role: ButtonRole?; public let label: Label; public let isPressed: Bool }
@MainActor @preconcurrency public protocol ButtonStyle { associatedtype Body: View; @ViewBuilder func makeBody(configuration: Configuration) -> Body; typealias Configuration = ButtonStyleConfiguration }
@MainActor @preconcurrency public protocol PrimitiveButtonStyle {}
public struct PlainButtonStyle: PrimitiveButtonStyle {}; public struct BorderlessButtonStyle: PrimitiveButtonStyle {}; public struct BorderedButtonStyle: PrimitiveButtonStyle {}; public struct BorderedProminentButtonStyle: PrimitiveButtonStyle {}
extension PrimitiveButtonStyle where Self == PlainButtonStyle { public static var plain: Self { Self() } }
extension PrimitiveButtonStyle where Self == BorderlessButtonStyle { public static var borderless: Self { Self() } }
extension PrimitiveButtonStyle where Self == BorderedButtonStyle { public static var bordered: Self { Self() } }
extension PrimitiveButtonStyle where Self == BorderedProminentButtonStyle { public static var borderedProminent: Self { Self() } }
public struct Menu<L: View, C: View>: _P { public init(@ViewBuilder content: () -> C, @ViewBuilder label: () -> L) {}; public init(@ViewBuilder content: () -> C, @ViewBuilder label: () -> L, primaryAction: @escaping () -> Void) {} }
extension Menu where L == Text { public init(_ k: LocalizedStringKey, @ViewBuilder content: () -> C) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, @ViewBuilder content: () -> C) {} }
extension Menu where L == Label<Text, Image> { public init(_ k: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> C) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, systemImage: String, @ViewBuilder content: () -> C) {} }
public struct Toggle<L: View>: _P { public init(isOn: Binding<Bool>, @ViewBuilder label: () -> L) {} }
extension Toggle where L == Text { public init(_ k: LocalizedStringKey, isOn: Binding<Bool>) {}; @_disfavoredOverload public init<S: StringProtocol>(_ k: S, isOn: Binding<Bool>) {} }
public struct Picker<L: View, V: Hashable, C: View>: _P { public init(selection: Binding<V>, @ViewBuilder content: () -> C, @ViewBuilder label: () -> L) {} }
extension Picker where L == Text { public init(_ k: LocalizedStringKey, selection: Binding<V>, @ViewBuilder content: () -> C) {}; @_disfavoredOverload public init<S: StringProtocol>(_ k: S, selection: Binding<V>, @ViewBuilder content: () -> C) {} }
public struct DatePickerComponents: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let date = Self(rawValue: 1), hourAndMinute = Self(rawValue: 2) }
public struct DatePicker<L: View>: _P { public init(selection: Binding<Date>, displayedComponents: DatePickerComponents = [.date, .hourAndMinute], @ViewBuilder label: () -> L) {} }
extension DatePicker where L == Text { public init(_ k: LocalizedStringKey, selection: Binding<Date>, in: PartialRangeThrough<Date>, displayedComponents: DatePickerComponents = [.date, .hourAndMinute]) {}; public init(_ k: LocalizedStringKey, selection: Binding<Date>, in: ClosedRange<Date>, displayedComponents: DatePickerComponents = [.date, .hourAndMinute]) {}; public init(_ k: LocalizedStringKey, selection: Binding<Date>, displayedComponents: DatePickerComponents = [.date, .hourAndMinute]) {}; public init(_ k: LocalizedStringKey, selection: Binding<Date>, in: PartialRangeFrom<Date>, displayedComponents: DatePickerComponents = [.date, .hourAndMinute]) {}; @_disfavoredOverload public init<S: StringProtocol>(_ k: S, selection: Binding<Date>, displayedComponents: DatePickerComponents = [.date, .hourAndMinute]) {} }
public struct Stepper<L: View>: _P { public init<V: Strideable>(value: Binding<V>, in: ClosedRange<V>, step: V.Stride = 1, @ViewBuilder label: () -> L) {} ; public init(@ViewBuilder label: () -> L, onIncrement: (() -> Void)?, onDecrement: (() -> Void)?) {} }
extension Stepper where L == Text { public init<V: Strideable>(_ k: LocalizedStringKey, value: Binding<V>, in: ClosedRange<V>, step: V.Stride = 1) {}; @_disfavoredOverload public init<S: StringProtocol, V: Strideable>(_ k: S, value: Binding<V>, in: ClosedRange<V>, step: V.Stride = 1) {} }
public struct Slider<L: View, VL: View>: _P {}
extension Slider where VL == EmptyView { public init<V: BinaryFloatingPoint>(value: Binding<V>, in: ClosedRange<V> = 0...1, @ViewBuilder label: () -> L, onEditingChanged: @escaping (Bool) -> Void = { _ in }) where V.Stride: BinaryFloatingPoint {}; public init<V: BinaryFloatingPoint>(value: Binding<V>, in: ClosedRange<V>, step: V.Stride = 1, @ViewBuilder label: () -> L, onEditingChanged: @escaping (Bool) -> Void = { _ in }) where V.Stride: BinaryFloatingPoint {} }
extension Slider { public init<V: BinaryFloatingPoint>(value: Binding<V>, in: ClosedRange<V> = 0...1, @ViewBuilder label: () -> L, @ViewBuilder minimumValueLabel: () -> VL, @ViewBuilder maximumValueLabel: () -> VL, onEditingChanged: @escaping (Bool) -> Void = { _ in }) where V.Stride: BinaryFloatingPoint {}; public init<V: BinaryFloatingPoint>(value: Binding<V>, in: ClosedRange<V>, step: V.Stride = 1, @ViewBuilder label: () -> L, @ViewBuilder minimumValueLabel: () -> VL, @ViewBuilder maximumValueLabel: () -> VL, onEditingChanged: @escaping (Bool) -> Void = { _ in }) where V.Stride: BinaryFloatingPoint {} }
extension Slider where L == EmptyView, VL == EmptyView { public init<V: BinaryFloatingPoint>(value: Binding<V>, in: ClosedRange<V> = 0...1, onEditingChanged: @escaping (Bool) -> Void = { _ in }) where V.Stride: BinaryFloatingPoint {}; public init<V: BinaryFloatingPoint>(value: Binding<V>, in: ClosedRange<V>, step: V.Stride = 1, onEditingChanged: @escaping (Bool) -> Void = { _ in }) where V.Stride: BinaryFloatingPoint {} }
public struct TextField<L: View>: _P {}
extension TextField where L == Text { public init(_ k: LocalizedStringKey, text: Binding<String>) {}; public init(_ k: LocalizedStringKey, text: Binding<String>, axis: Axis) {}; @_disfavoredOverload public init<S: StringProtocol>(_ k: S, text: Binding<String>) {}; @_disfavoredOverload public init<S: StringProtocol>(_ k: S, text: Binding<String>, axis: Axis) {}; public init(_ k: LocalizedStringKey, text: Binding<String>, prompt: Text?) {}; public init(_ k: LocalizedStringKey, text: Binding<String>, prompt: Text?, axis: Axis) {}; public init<F: ParseableFormatStyle>(_ k: LocalizedStringKey, value: Binding<F.FormatInput>, format: F, prompt: Text? = nil) where F.FormatOutput == String {} }
public struct TextEditor: _P { public init(text: Binding<String>) {} }
public struct ProgressView<L: View>: _P { public init() where L == EmptyView {}; public init(_ s: String) where L == Text {}; public init<V: BinaryFloatingPoint>(value: V?, total: V = 1) where L == EmptyView {} }
public struct Link<L: View>: _P { public init(destination: URL, @ViewBuilder label: () -> L) {}; public init(_ s: LocalizedStringKey, destination: URL) where L == Text {} }
public struct DisclosureGroup<L: View, C: View>: _P { public init(@ViewBuilder content: @escaping () -> C, @ViewBuilder label: () -> L) {}; public init(isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> C, @ViewBuilder label: () -> L) {} }
extension DisclosureGroup where L == Text { public init(_ s: LocalizedStringKey, @ViewBuilder content: @escaping () -> C) {}; public init(_ s: LocalizedStringKey, isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> C) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, @ViewBuilder content: @escaping () -> C) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> C) {} }
public struct Section<P, C, F> {}
extension Section: View where P: View, C: View, F: View { public var body: Never { fatalError() } ; public init(@ViewBuilder content: () -> C, @ViewBuilder header: () -> P, @ViewBuilder footer: () -> F) {} }
extension Section where P == EmptyView, C: View, F: View { public init(@ViewBuilder content: () -> C, @ViewBuilder footer: () -> F) {} }
extension Section where P: View, C: View, F == EmptyView { public init(@ViewBuilder content: () -> C, @ViewBuilder header: () -> P) {} }
extension Section where P == EmptyView, C: View, F == EmptyView { public init(@ViewBuilder content: () -> C) {} }
extension Section where P: View, C: View, F == EmptyView { public init(isExpanded: Binding<Bool>, @ViewBuilder content: () -> C, @ViewBuilder header: () -> P) {} }
extension Section where P == Text, C: View, F == EmptyView { public init(_ k: LocalizedStringKey, @ViewBuilder content: () -> C) {}; @_disfavoredOverload public init<S: StringProtocol>(_ k: S, @ViewBuilder content: () -> C) {} }
public struct List<Sel, C: View>: _P {}
extension List where Sel == Never { public init(@ViewBuilder content: () -> C) {} }
extension List where Sel == Never { public init<D: RandomAccessCollection, R: View>(_ d: D, @ViewBuilder rowContent: @escaping (D.Element) -> R) where C == ForEach<D, D.Element.ID, R>, D.Element: Identifiable {}; public init<D: RandomAccessCollection, I: Hashable, R: View>(_ d: D, id: KeyPath<D.Element, I>, @ViewBuilder rowContent: @escaping (D.Element) -> R) where C == ForEach<D, I, R> {} }
extension List where Sel: Hashable { public init(selection: Binding<Sel?>?, @ViewBuilder content: () -> C) {} }
public struct Form<C: View>: _P { public init(@ViewBuilder content: () -> C) {} }
public struct NavigationStack<D, C: View>: _P { public init(@ViewBuilder root: () -> C) where D == Never {}; public init(path: Binding<D>, @ViewBuilder root: () -> C) {} }
public struct NavigationLink<L: View, D: View>: _P { public init(@ViewBuilder destination: () -> D, @ViewBuilder label: () -> L) {} ; public init<P: Hashable>(value: P?, @ViewBuilder label: () -> L) where D == Never {} ; public init(_ s: LocalizedStringKey, @ViewBuilder destination: () -> D) where L == Text {} }
public struct ContentUnavailableView: _P { public init(_ s: String, systemImage: String, description: Text? = nil) {} }
// canvas
public struct GraphicsContext { public struct Shading { public static func color(_ c: Color) -> Shading { Shading() }; public static func style<S: ShapeStyle>(_ s: S) -> Shading { Shading() }; public static func linearGradient(_ g: Gradient, startPoint: CGPoint, endPoint: CGPoint) -> Shading { Shading() }; public static func radialGradient(_ g: Gradient, center: CGPoint, startRadius: CGFloat, endRadius: CGFloat) -> Shading { Shading() } }
  public struct Filter { public static func blur(radius: CGFloat) -> Filter { Filter() } }; public struct ResolvedText { public var shading: Shading; public func measure(in: CGSize) -> CGSize { .zero } }
  public var opacity: Double; public var blendMode: BlendMode; public mutating func addFilter(_ f: Filter) {}; public mutating func translateBy(x: CGFloat, y: CGFloat) {}; public mutating func scaleBy(x: CGFloat, y: CGFloat) {}; public mutating func rotate(by: Angle) {}; public mutating func clip(to: Path) {}
  public func fill(_ p: Path, with: Shading, style: FillStyle = FillStyle()) {}; public func stroke(_ p: Path, with: Shading, style: StrokeStyle) {}; public func stroke(_ p: Path, with: Shading, lineWidth: CGFloat = 1) {}; public func resolve(_ t: Text) -> ResolvedText { fatalError() }; public func draw(_ t: Text, at: CGPoint, anchor: UnitPoint = .center) {}; public func draw(_ t: ResolvedText, at: CGPoint, anchor: UnitPoint = .center) {}; public func drawLayer(content: (inout GraphicsContext) throws -> Void) rethrows {} }
public enum BlendMode: Sendable { case normal, plusLighter, screen, multiply, overlay }
public struct Canvas: _P { public init(opaque: Bool = false, rendersAsynchronously: Bool = false, renderer: @escaping (inout GraphicsContext, CGSize) -> Void) {} }
// animation
public struct Animation: Hashable, Sendable { public static let `default` = Self(), linear = Self(), easeIn = Self(), easeOut = Self(), easeInOut = Self(), smooth = Self(), snappy = Self(), bouncy = Self(), spring = Self(); public static func easeOut(duration: Double) -> Self { Self() }; public static func easeIn(duration: Double) -> Self { Self() }; public static func easeInOut(duration: Double) -> Self { Self() }; public static func linear(duration: Double) -> Self { Self() }; public static func spring(response: Double = 0.5, dampingFraction: Double = 0.8, blendDuration: Double = 0) -> Self { Self() }; public static func spring(duration: Double = 0.5, bounce: Double = 0) -> Self { Self() }; public static func snappy(duration: Double = 0.5, extraBounce: Double = 0) -> Self { Self() }; public static func smooth(duration: Double = 0.5, extraBounce: Double = 0) -> Self { Self() }; public static func timingCurve(_ a: Double, _ b: Double, _ c: Double, _ d: Double, duration: Double = 0.35) -> Self { Self() }; public func delay(_ d: Double) -> Self { self }; public func speed(_ d: Double) -> Self { self }; public func repeatForever(autoreverses: Bool = true) -> Self { self }; public func repeatCount(_ n: Int, autoreverses: Bool = true) -> Self { self } }
public func withAnimation<R>(_ a: Animation? = .default, _ b: () throws -> R) rethrows -> R { try b() }
public func withTransaction<R>(_ t: Transaction, _ b: () throws -> R) rethrows -> R { try b() }
public struct Transaction { public init() {}; public init(animation: Animation?) {}; public var disablesAnimations: Bool = false; public var animation: Animation? }
public struct AnyTransition { public static let opacity = Self(), identity = Self(), slide = Self(), scale = Self(); public static func move(edge: Edge) -> Self { Self() }; public static func scale(scale: CGFloat, anchor: UnitPoint = .center) -> Self { Self() }; public static func asymmetric(insertion: Self, removal: Self) -> Self { Self() }; public static func offset(x: CGFloat = 0, y: CGFloat = 0) -> Self { Self() }; public func combined(with: Self) -> Self { self }; public func animation(_ a: Animation?) -> Self { self } }
public struct ContentTransition: Sendable { public static let opacity = Self(), identity = Self(), interpolate = Self(); public static func numericText(countsDown: Bool = false) -> Self { Self() } }
public struct SensoryFeedback: Equatable { public static let success = Self(), selection = Self(), warning = Self(), error = Self(), impact = Self(); public static func impact(weight: Weight = .medium, intensity: Double = 1) -> Self { Self() }; public enum Weight { case light, medium, heavy } }
// gestures
@MainActor @preconcurrency public protocol Gesture<Value> { associatedtype Value }
extension Gesture { public func onEnded(_ a: @escaping (Value) -> Void) -> G<Value> { G() }; public func updating<S>(_ s: GestureState<S>, body: @escaping (Value, inout S, inout Transaction) -> Void) -> G<Value> { G() } }
extension Gesture where Value: Equatable { public func onChanged(_ a: @escaping (Value) -> Void) -> G<Value> { G() } }
public struct G<Value>: Gesture { }
public struct DragGesture: Gesture { public struct Value: Equatable { public var time: Date { Date() }; public var translation: CGSize { .zero }; public var location: CGPoint { .zero }; public var startLocation: CGPoint { .zero }; public var predictedEndTranslation: CGSize { .zero }; public var velocity: CGSize { .zero } }; public init(minimumDistance: CGFloat = 10, coordinateSpace: some CoordinateSpaceProtocol = .local) {} }
public struct TapGesture: Gesture { public typealias Value = Void; public init(count: Int = 1) {} }
public struct LongPressGesture: Gesture { public typealias Value = Bool; public init(minimumDuration: Double = 0.5) {} }
public struct GestureMask { public static let all = Self(), subviews = Self(), gesture = Self() }
// toolbars
@MainActor @preconcurrency public protocol ToolbarContent { associatedtype Body: ToolbarContent; @ToolbarContentBuilder var body: Body { get } }
extension Never: ToolbarContent {}
extension Optional: ToolbarContent where Wrapped: ToolbarContent { public var body: Never { return fatalError() } }
public struct TB: ToolbarContent { public var body: Never { return fatalError() } }
@resultBuilder public enum ToolbarContentBuilder { public static func buildBlock<each C: ToolbarContent>(_ c: repeat each C) -> TB { TB() }; public static func buildExpression<C: ToolbarContent>(_ c: C) -> C { c }; public static func buildIf<C: ToolbarContent>(_ c: C?) -> C? { c }; public static func buildEither<A: ToolbarContent, B: ToolbarContent>(first: A) -> _CondTB<A, B> { _CondTB() }; public static func buildEither<A: ToolbarContent, B: ToolbarContent>(second: B) -> _CondTB<A, B> { _CondTB() } }
public struct _CondTB<A: ToolbarContent, B: ToolbarContent>: ToolbarContent { public var body: Never { return fatalError() } }
public struct ToolbarItemPlacement { public static let automatic = Self(), principal = Self(), primaryAction = Self(), topBarLeading = Self(), topBarTrailing = Self(), cancellationAction = Self(), confirmationAction = Self(), bottomBar = Self(), keyboard = Self(), navigation = Self(), destructiveAction = Self(), status = Self(), secondaryAction = Self(), navigationBarLeading = Self(), navigationBarTrailing = Self(), topBarPinnedTrailing = Self() }
public struct ToolbarItem<C: View>: ToolbarContent { public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> C) {}; public var body: Never { return fatalError() } }
public struct ToolbarItemGroup<C: View>: ToolbarContent { public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> C) {}; public var body: Never { return fatalError() } }
// modifiers
public struct _VMC<X>: _P {}
@MainActor @preconcurrency public protocol ViewModifier { associatedtype Body: View; typealias Content = _VMC<Self>; @ViewBuilder func body(content: Content) -> Body }
public struct PresentationDetent: Hashable, Sendable { public static let medium = Self(), large = Self(); public static func height(_ h: CGFloat) -> Self { Self() }; public static func fraction(_ h: CGFloat) -> Self { Self() } }
public struct AccessibilityTraits: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let isButton = Self(rawValue: 1), isHeader = Self(rawValue: 2), isSelected = Self(rawValue: 4), isImage = Self(rawValue: 8), isStaticText = Self(rawValue: 16), isLink = Self(rawValue: 32), updatesFrequently = Self(rawValue: 64), isModal = Self(rawValue: 128), isToggle = Self(rawValue: 256) }
public struct AccessibilityChildBehavior { public static let ignore = Self(), combine = Self(), contain = Self() }
public struct AccessibilityActionKind: Equatable { public static let `default` = Self(), escape = Self(), magicTap = Self(); public init(named: Text) {}; init() {} }
public enum AccessibilityAdjustmentDirection { case increment, decrement }
public enum Visibility { case automatic, visible, hidden }
public enum ControlSize { case mini, small, regular, large }
public struct SubmitLabel { public static let done = Self(), go = Self(), send = Self(), next = Self(), search = Self(), `return` = Self() }
public struct SubmitTriggers { public static let search = Self(), text = Self() }
public struct ContentMarginPlacement { public static let automatic = Self(), scrollContent = Self(), scrollIndicators = Self() }
public struct ScrollIndicatorVisibility { public static let automatic = Self(), visible = Self(), hidden = Self(), never = Self() }
public struct SafeAreaRegions: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let all = Self(rawValue: 3), container = Self(rawValue: 1), keyboard = Self(rawValue: 2) }
public struct ScrollDismissesKeyboardMode { public static let interactively = Self(), immediately = Self(), never = Self(), automatic = Self() }
public protocol ListStyle {}; public protocol PickerStyle {}; public protocol TextFieldStyle {};  public protocol DatePickerStyle {}; public protocol FormStyle {}
public struct PlainListStyle: ListStyle {}; public struct InsetGroupedListStyle: ListStyle {}; public struct SidebarListStyle: ListStyle {}
extension ListStyle where Self == PlainListStyle { public static var plain: Self { Self() } }
extension ListStyle where Self == InsetGroupedListStyle { public static var insetGrouped: Self { Self() } }
extension ListStyle where Self == InsetGroupedListStyle { public static var grouped: Self { Self() } }
extension ListStyle where Self == SidebarListStyle { public static var sidebar: Self { Self() } }
public struct SegmentedPickerStyle: PickerStyle {}; public struct MenuPickerStyle: PickerStyle {}; public struct InlinePickerStyle: PickerStyle {}; public struct WheelPickerStyle: PickerStyle {}
extension PickerStyle where Self == SegmentedPickerStyle { public static var segmented: Self { Self() } }
extension PickerStyle where Self == MenuPickerStyle { public static var menu: Self { Self() } }
extension PickerStyle where Self == InlinePickerStyle { public static var inline: Self { Self() } }
public struct PlainTextFieldStyle: TextFieldStyle {}; public struct RoundedBorderTextFieldStyle: TextFieldStyle {}
extension TextFieldStyle where Self == PlainTextFieldStyle { public static var plain: Self { Self() } }
extension TextFieldStyle where Self == RoundedBorderTextFieldStyle { public static var roundedBorder: Self { Self() } }
public struct SwitchToggleStyle: ToggleStyle { nonisolated public init() {}; public func makeBody(configuration: Configuration) -> some View { EmptyView() } }
extension ToggleStyle where Self == SwitchToggleStyle { public static var `switch`: Self { Self() } }
public struct CompactDatePickerStyle: DatePickerStyle {}; public struct GraphicalDatePickerStyle: DatePickerStyle {}
extension DatePickerStyle where Self == CompactDatePickerStyle { public static var compact: Self { Self() } }
extension DatePickerStyle where Self == GraphicalDatePickerStyle { public static var graphical: Self { Self() } }
public struct NavigationBarItem { public enum TitleDisplayMode { case automatic, inline, large } }
public struct ToolbarPlacement { public static let navigationBar = Self(), tabBar = Self(), bottomBar = Self() }
public protocol Transferable {}
extension String: Transferable {}; extension URL: Transferable {}; extension Data: Transferable {}
public struct DropInfo { public var location: CGPoint { .zero }; public func itemProviders(for: [UTType]) -> [NSItemProvider] { [] }; public func hasItemsConforming(to: [UTType]) -> Bool { true } }
public enum DropOperation { case cancel, copy, move, forbidden }
public struct DropProposal { public init(operation: DropOperation) {} }
@MainActor @preconcurrency public protocol DropDelegate { func performDrop(info: DropInfo) -> Bool; func dropEntered(info: DropInfo); func dropExited(info: DropInfo); func dropUpdated(info: DropInfo) -> DropProposal?; func validateDrop(info: DropInfo) -> Bool }
extension DropDelegate { public func dropEntered(info: DropInfo) {}; public func dropExited(info: DropInfo) {}; public func dropUpdated(info: DropInfo) -> DropProposal? { nil }; public func validateDrop(info: DropInfo) -> Bool { true } }
public struct PresentationSizingRoot {}
public struct PresentationSizingContext {}
public protocol PresentationSizing { func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize }
public struct PagePS: PresentationSizing { public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize { fatalError() } }
extension PresentationSizing where Self == PagePS { public static var page: Self { Self() }; public static var form: Self { Self() }; public static var fitted: Self { Self() } }
public struct HoverEffect { public static let automatic = Self(), highlight = Self(), lift = Self() }
public struct ScrollBounceBehavior { public static let automatic = Self(), always = Self(), basedOnSize = Self() }
public struct ScrollTargetBehaviorX { public static let viewAligned = Self(), paging = Self() }
extension View {
  nonisolated public func onDrop<D: DropDelegate>(of: [UTType], delegate: D) -> some View { M2() }
  nonisolated public func onDrag(_ d: @escaping () -> NSItemProvider) -> some View { M2() }
  nonisolated public func inspector<V: View>(isPresented: Binding<Bool>, @ViewBuilder content: () -> V) -> some View { M2() }
  nonisolated public func inspectorColumnWidth(min: CGFloat? = nil, ideal: CGFloat, max: CGFloat? = nil) -> some View { M2() }
  nonisolated public func inspectorColumnWidth(_ w: CGFloat) -> some View { M2() }
  @available(iOS 18, *) nonisolated public func presentationSizing(_ p: some PresentationSizing) -> some View { M2() }
  nonisolated public func onTapGesture(count: Int = 1, coordinateSpace: some CoordinateSpaceProtocol = .local, perform: @escaping (CGPoint) -> Void) -> some View { M2() }
  nonisolated public func sensoryFeedback<T: Equatable>(_ f: SensoryFeedback, trigger: T, condition: @escaping (T, T) -> Bool) -> some View { M2() }
  nonisolated public func onDrop(of: [UTType], isTargeted: Binding<Bool>?, perform: @escaping ([NSItemProvider]) -> Bool) -> some View { M2() }
  nonisolated public func modifier<T>(_ m: T) -> some View { M2() }
  nonisolated public func font(_ f: Font?) -> some View { M2() }
  nonisolated public func fontWeight(_ f: Font.Weight?) -> some View { M2() }
  nonisolated public func bold(_ b: Bool = true) -> some View { M2() }
  nonisolated public func italic(_ b: Bool = true) -> some View { M2() }
  nonisolated public func monospacedDigit() -> some View { M2() }
  nonisolated public func strikethrough(_ b: Bool = true, color: Color? = nil) -> some View { M2() }
  nonisolated public func underline(_ b: Bool = true, color: Color? = nil) -> some View { M2() }
  nonisolated public func tracking(_ k: CGFloat) -> some View { M2() }
  nonisolated public func lineSpacing(_ k: CGFloat) -> some View { M2() }
  nonisolated public func textCase(_ c: Text.Case?) -> some View { M2() }
  nonisolated public func truncationMode(_ c: Text.TruncationMode) -> some View { M2() }
  nonisolated public func minimumScaleFactor(_ k: CGFloat) -> some View { M2() }
  nonisolated public func allowsTightening(_ k: Bool) -> some View { M2() }
  nonisolated public func multilineTextAlignment(_ a: TextAlignment) -> some View { M2() }
  nonisolated public func lineLimit(_ n: Int?) -> some View { M2() }
  nonisolated public func lineLimit(_ n: ClosedRange<Int>) -> some View { M2() }
  nonisolated public func lineLimit(_ n: PartialRangeFrom<Int>) -> some View { M2() }
  nonisolated public func lineLimit(_ n: Int, reservesSpace: Bool) -> some View { M2() }
  nonisolated public func foregroundStyle<S: ShapeStyle>(_ s: S) -> some View { M2() }
  nonisolated public func foregroundStyle<S: ShapeStyle, T: ShapeStyle>(_ s: S, _ t: T) -> some View { M2() }
  nonisolated public func foregroundColor(_ c: Color?) -> some View { M2() }
  nonisolated public func tint(_ c: Color?) -> some View { M2() }
  nonisolated public func tint<S: ShapeStyle>(_ c: S?) -> some View { M2() }
  nonisolated public func padding(_ i: EdgeInsets) -> some View { M2() }
  nonisolated public func padding(_ e: Edge.Set = .all, _ l: CGFloat? = nil) -> some View { M2() }
  nonisolated public func padding(_ l: CGFloat) -> some View { M2() }
  nonisolated public func frame(width: CGFloat? = nil, height: CGFloat? = nil, alignment: Alignment = .center) -> some View { M2() }
  nonisolated public func frame(minWidth: CGFloat? = nil, idealWidth: CGFloat? = nil, maxWidth: CGFloat? = nil, minHeight: CGFloat? = nil, idealHeight: CGFloat? = nil, maxHeight: CGFloat? = nil, alignment: Alignment = .center) -> some View { M2() }
  nonisolated public func fixedSize() -> some View { M2() }
  nonisolated public func fixedSize(horizontal: Bool, vertical: Bool) -> some View { M2() }
  nonisolated public func layoutPriority(_ d: Double) -> some View { M2() }
  nonisolated public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some View { M2() }
  nonisolated public func offset(_ s: CGSize) -> some View { M2() }
  nonisolated public func position(x: CGFloat = 0, y: CGFloat = 0) -> some View { M2() }
  nonisolated public func position(_ p: CGPoint) -> some View { M2() }
  nonisolated public func alignmentGuide(_ a: HorizontalAlignment, computeValue: @escaping (ViewDimensions) -> CGFloat) -> some View { M2() }
  nonisolated public func alignmentGuide(_ a: VerticalAlignment, computeValue: @escaping (ViewDimensions) -> CGFloat) -> some View { M2() }
  nonisolated public func aspectRatio(_ r: CGFloat? = nil, contentMode: ContentMode) -> some View { M2() }
  nonisolated public func scaledToFit() -> some View { M2() }
  nonisolated public func scaledToFill() -> some View { M2() }
  nonisolated public func ignoresSafeArea(_ r: SafeAreaRegions = .all, edges: Edge.Set = .all) -> some View { M2() }
  @MainActor public func safeAreaInset<V: View>(edge: VerticalEdge, alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> V) -> some View { M2() }
  nonisolated public func safeAreaPadding(_ e: Edge.Set = .all, _ l: CGFloat? = nil) -> some View { M2() }
  nonisolated public func contentMargins(_ e: Edge.Set = .all, _ l: CGFloat?, for: ContentMarginPlacement = .automatic) -> some View { M2() }
  nonisolated public func contentMargins(_ e: Edge.Set = .all, _ l: EdgeInsets, for: ContentMarginPlacement = .automatic) -> some View { M2() }
  nonisolated public func background<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View { M2() }
  @_disfavoredOverload nonisolated public func background<V: View>(_ v: V, alignment: Alignment = .center) -> some View { M2() }
  nonisolated public func background<S: ShapeStyle>(_ s: S, ignoresSafeAreaEdges: Edge.Set = .all) -> some View { M2() }
  nonisolated public func background<S: ShapeStyle, T: Shape>(_ s: S, in: T, fillStyle: FillStyle = FillStyle()) -> some View { M2() }
  nonisolated public func overlay<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View { M2() }
  nonisolated public func overlay<S: ShapeStyle>(_ s: S, ignoresSafeAreaEdges: Edge.Set = .all) -> some View { M2() }
  @_disfavoredOverload nonisolated public func overlay<V: View>(_ v: V, alignment: Alignment = .center) -> some View { M2() }
  nonisolated public func overlay<S: ShapeStyle, T: Shape>(_ s: S, in: T, fillStyle: FillStyle = FillStyle()) -> some View { M2() }
  nonisolated public func mask<V: View>(alignment: Alignment = .center, @ViewBuilder _ m: () -> V) -> some View { M2() }
  nonisolated public func clipShape<S: Shape>(_ s: S, style: FillStyle = FillStyle()) -> some View { M2() }
  nonisolated public func clipped(antialiased: Bool = false) -> some View { M2() }
  nonisolated public func cornerRadius(_ k: CGFloat, antialiased: Bool = true) -> some View { M2() }
  nonisolated public func contentShape<S: Shape>(_ s: S, eoFill: Bool = false) -> some View { M2() }
  nonisolated public func equatable() -> some View where Self: Equatable { M2() }
  nonisolated public func compositingGroup() -> some View { M2() }
  nonisolated public func drawingGroup(opaque: Bool = false) -> some View { M2() }
  nonisolated public func blendMode(_ m: BlendMode) -> some View { M2() }
  nonisolated public func opacity(_ d: Double) -> some View { M2() }
  nonisolated public func blur(radius: CGFloat, opaque: Bool = false) -> some View { M2() }
  nonisolated public func brightness(_ d: Double) -> some View { M2() }
  nonisolated public func saturation(_ d: Double) -> some View { M2() }
  nonisolated public func shadow(color: Color = .black, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> some View { M2() }
  nonisolated public func scaleEffect(_ s: CGFloat, anchor: UnitPoint = .center) -> some View { M2() }
  nonisolated public func scaleEffect(x: CGFloat = 1, y: CGFloat = 1, anchor: UnitPoint = .center) -> some View { M2() }
  nonisolated public func rotationEffect(_ a: Angle, anchor: UnitPoint = .center) -> some View { M2() }
  nonisolated public func zIndex(_ d: Double) -> some View { M2() }
  nonisolated public func hidden() -> some View { M2() }
  nonisolated public func disabled(_ b: Bool) -> some View { M2() }
  nonisolated public func allowsHitTesting(_ b: Bool) -> some View { M2() }
  nonisolated public func id<I: Hashable>(_ i: I) -> some View { M2() }
  nonisolated public func tag<I: Hashable>(_ i: I) -> some View { M2() }
  nonisolated public func labelStyle<S: LabelStyle>(_ s: S) -> some View { M2() }
  nonisolated public func buttonStyle<S: ButtonStyle>(_ s: S) -> some View { M2() }
  nonisolated public func buttonStyle<S: PrimitiveButtonStyle>(_ s: S) -> some View { M2() }
  nonisolated public func listStyle<S: ListStyle>(_ s: S) -> some View { M2() }
  nonisolated public func pickerStyle<S: PickerStyle>(_ s: S) -> some View { M2() }
  nonisolated public func textFieldStyle<S: TextFieldStyle>(_ s: S) -> some View { M2() }
  nonisolated public func toggleStyle<S: ToggleStyle>(_ s: S) -> some View { M2() }
  nonisolated public func datePickerStyle<S: DatePickerStyle>(_ s: S) -> some View { M2() }
  nonisolated public func labelsHidden() -> some View { M2() }
  nonisolated public func controlSize(_ s: ControlSize) -> some View { M2() }
  nonisolated public func imageScale(_ s: Image.Scale) -> some View { M2() }
  nonisolated public func symbolRenderingMode(_ m: SymbolRenderingMode?) -> some View { M2() }
  nonisolated public func contentTransition(_ m: ContentTransition) -> some View { M2() }
  nonisolated public func menuIndicator(_ m: Visibility) -> some View { M2() }
  nonisolated public func menuStyle(_ m: Int) -> some View { M2() }
  nonisolated public func keyboardType(_ m: UIKeyboardType) -> some View { M2() }
  nonisolated public func autocorrectionDisabled(_ m: Bool = true) -> some View { M2() }
  nonisolated public func textInputAutocapitalization(_ m: TextInputAutocapitalization?) -> some View { M2() }
  nonisolated public func submitLabel(_ m: SubmitLabel) -> some View { M2() }
  nonisolated public func onSubmit(of: SubmitTriggers = .text, _ a: @escaping () -> Void) -> some View { M2() }
  nonisolated public func focused<V: Hashable>(_ b: FocusState<V>.Binding, equals: V) -> some View { M2() }
  nonisolated public func focused(_ b: FocusState<Bool>.Binding) -> some View { M2() }
  nonisolated public func textSelection(_ m: TextSelectabilityX) -> some View { M2() }
  nonisolated public func hoverEffect(_ m: HoverEffect = .automatic) -> some View { M2() }
  nonisolated public func environment<V>(_ k: WritableKeyPath<EnvironmentValues, V>, _ v: V) -> some View { M2() }
  nonisolated public func environment<T: AnyObject & Observable>(_ o: T?) -> some View { M2() }
  nonisolated public func dynamicTypeSize(_ d: DynamicTypeSize) -> some View { M2() }
  nonisolated public func dynamicTypeSize<T: RangeExpression>(_ d: T) -> some View where T.Bound == DynamicTypeSize { M2() }
  nonisolated public func preferredColorScheme(_ c: ColorScheme?) -> some View { M2() }
  nonisolated public func animation<V: Equatable>(_ a: Animation?, value: V) -> some View { M2() }
  nonisolated public func transition(_ t: AnyTransition) -> some View { M2() }
  nonisolated public func transaction(_ t: @escaping (inout Transaction) -> Void) -> some View { M2() }
  nonisolated public func onAppear(perform: (() -> Void)? = nil) -> some View { M2() }
  nonisolated public func onDisappear(perform: (() -> Void)? = nil) -> some View { M2() }
  nonisolated public func onChange<V: Equatable>(of: V, initial: Bool = false, _ a: @escaping (V, V) -> Void) -> some View { M2() }
  nonisolated public func onChange<V: Equatable>(of: V, initial: Bool = false, _ a: @escaping () -> Void) -> some View { M2() }
  nonisolated public func onReceive(_ p: NotificationCenter.Publisher, perform: @escaping (Notification) -> Void) -> some View { M2() }
  nonisolated public func onGeometryChange<T: Equatable & Sendable>(for: T.Type, of: @escaping @Sendable (GeometryProxy) -> T, action: @escaping (T) -> Void) -> some View { M2() }
  nonisolated public func task(priority: TaskPriority = .userInitiated, @_inheritActorContext _ a: sending @escaping @isolated(any) () async -> Void) -> some View { M2() }
  nonisolated public func task<T: Equatable>(id: T, priority: TaskPriority = .userInitiated, @_inheritActorContext _ a: sending @escaping @isolated(any) () async -> Void) -> some View { M2() }
  nonisolated public func refreshable(action: @escaping @Sendable () async -> Void) -> some View { M2() }
  nonisolated public func onTapGesture(count: Int = 1, perform: @escaping () -> Void) -> some View { M2() }
  nonisolated public func onLongPressGesture(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10, perform: @escaping () -> Void, onPressingChanged: ((Bool) -> Void)? = nil) -> some View { M2() }
  nonisolated public func gesture<T: Gesture>(_ g: T, including: GestureMask = .all) -> some View { M2() }
  nonisolated public func simultaneousGesture<T: Gesture>(_ g: T, including: GestureMask = .all) -> some View { M2() }
  nonisolated public func highPriorityGesture<T: Gesture>(_ g: T, including: GestureMask = .all) -> some View { M2() }
  nonisolated public func contextMenu<V: View>(@ViewBuilder menuItems: () -> V) -> some View { M2() }
  nonisolated public func contextMenu<V: View, P: View>(@ViewBuilder menuItems: () -> V, @ViewBuilder preview: () -> P) -> some View { M2() }
  nonisolated public func swipeActions<V: View>(edge: HorizontalEdge = .trailing, allowsFullSwipe: Bool = true, @ViewBuilder content: () -> V) -> some View { M2() }
  nonisolated public func draggable<T: Transferable>(_ p: @autoclosure @escaping () -> T) -> some View { M2() }
  nonisolated public func draggable<T: Transferable, V: View>(_ p: @autoclosure @escaping () -> T, @ViewBuilder preview: () -> V) -> some View { M2() }
  nonisolated public func dropDestination<T: Transferable>(for: T.Type = T.self, action: @escaping ([T], CGPoint) -> Bool, isTargeted: @escaping (Bool) -> Void = { _ in }) -> some View { M2() }
  nonisolated public func listRowInsets(_ i: EdgeInsets?) -> some View { M2() }
  nonisolated public func listRowSeparator(_ v: Visibility, edges: VerticalEdge.Set = .all) -> some View { M2() }
  nonisolated public func listRowBackground<V: View>(_ v: V?) -> some View { M2() }
  nonisolated public func scrollContentBackground(_ v: Visibility) -> some View { M2() }
  nonisolated public func scrollIndicators(_ v: ScrollIndicatorVisibility, axes: Axis.Set = [.vertical, .horizontal]) -> some View { M2() }
  nonisolated public func scrollDismissesKeyboard(_ v: ScrollDismissesKeyboardMode) -> some View { M2() }
  nonisolated public func scrollBounceBehavior(_ v: ScrollBounceBehavior, axes: Axis.Set = [.vertical]) -> some View { M2() }
  nonisolated public func scrollDisabled(_ v: Bool) -> some View { M2() }
  nonisolated public func scrollClipDisabled(_ v: Bool = true) -> some View { M2() }
  nonisolated public func scrollTargetLayout(isEnabled: Bool = true) -> some View { M2() }
  nonisolated public func scrollTargetBehavior(_ v: ScrollTargetBehaviorX) -> some View { M2() }
  nonisolated public func scrollPosition<I: Hashable>(id: Binding<I?>, anchor: UnitPoint? = nil) -> some View { M2() }
  nonisolated public func defaultScrollAnchor(_ v: UnitPoint?) -> some View { M2() }
  nonisolated public func defaultScrollAnchor(_ v: UnitPoint?, for role: ScrollAnchorRole) -> some View { M2() }
  nonisolated public func navigationTitle(_ s: LocalizedStringKey) -> some View { M2() }
  @_disfavoredOverload nonisolated public func navigationTitle<S: StringProtocol>(_ s: S) -> some View { M2() }
  nonisolated public func navigationBarTitleDisplayMode(_ s: NavigationBarItem.TitleDisplayMode) -> some View { M2() }
  nonisolated public func navigationBarBackButtonHidden(_ s: Bool = true) -> some View { M2() }
  nonisolated public func navigationDestination<D: Hashable, C: View>(for: D.Type, @ViewBuilder destination: @escaping (D) -> C) -> some View { M2() }
  nonisolated public func navigationDestination<V: View>(isPresented: Binding<Bool>, @ViewBuilder destination: () -> V) -> some View { M2() }
  nonisolated public func navigationDestination<D: Hashable, C: View>(item: Binding<D?>, @ViewBuilder destination: @escaping (D) -> C) -> some View { M2() }
  nonisolated public func toolbar<C: View>(@ViewBuilder content: () -> C) -> some View { M2() }
  @MainActor public func toolbar<C: ToolbarContent>(@ToolbarContentBuilder content: () -> C) -> some View { M2() }
  nonisolated public func toolbar(_ v: Visibility, for: ToolbarPlacement...) -> some View { M2() }
  nonisolated public func toolbarBackground(_ v: Visibility, for: ToolbarPlacement...) -> some View { M2() }
  nonisolated public func toolbarBackground<S: ShapeStyle>(_ v: S, for: ToolbarPlacement...) -> some View { M2() }
  nonisolated public func toolbarColorScheme(_ s: ColorScheme?, for: ToolbarPlacement...) -> some View { M2() }
  nonisolated public func sheet<C: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> C) -> some View { M2() }
  nonisolated public func sheet<I: Identifiable, C: View>(item: Binding<I?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (I) -> C) -> some View { M2() }
  nonisolated public func fullScreenCover<C: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> C) -> some View { M2() }
  nonisolated public func fullScreenCover<I: Identifiable, C: View>(item: Binding<I?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (I) -> C) -> some View { M2() }
  nonisolated public func popover<C: View>(isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor, arrowEdge: Edge? = nil, @ViewBuilder content: @escaping () -> C) -> some View { M2() }
  nonisolated public func popover<C: View>(isPresented: Binding<Bool>, arrowEdge: Edge? = nil, @ViewBuilder content: @escaping () -> C) -> some View { M2() }
  nonisolated public func popover<I: Identifiable, C: View>(item: Binding<I?>, arrowEdge: Edge? = nil, @ViewBuilder content: @escaping (I) -> C) -> some View { M2() }
  nonisolated public func presentationDetents(_ d: Set<PresentationDetent>) -> some View { M2() }
  nonisolated public func presentationDetents(_ d: Set<PresentationDetent>, selection: Binding<PresentationDetent>) -> some View { M2() }
  nonisolated public func presentationDragIndicator(_ v: Visibility) -> some View { M2() }
  nonisolated public func presentationBackground<S: ShapeStyle>(_ v: S) -> some View { M2() }
  nonisolated public func presentationCornerRadius(_ v: CGFloat?) -> some View { M2() }
  nonisolated public func presentationCompactAdaptation(_ v: PresentationAdaptation) -> some View { M2() }
  nonisolated public func interactiveDismissDisabled(_ b: Bool = true) -> some View { M2() }
  nonisolated public func alert<A: View>(_ k: LocalizedStringKey, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A) -> some View { M2() }
  nonisolated public func alert<A: View, B: View>(_ k: LocalizedStringKey, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> B) -> some View { M2() }
  @_disfavoredOverload nonisolated public func alert<S: StringProtocol, A: View>(_ k: S, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A) -> some View { M2() }
  @_disfavoredOverload nonisolated public func alert<S: StringProtocol, A: View, B: View>(_ k: S, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> B) -> some View { M2() }
  nonisolated public func alert<A: View, B: View, T>(_ k: LocalizedStringKey, isPresented: Binding<Bool>, presenting: T?, @ViewBuilder actions: (T) -> A, @ViewBuilder message: (T) -> B) -> some View { M2() }
  nonisolated public func confirmationDialog<A: View>(_ k: LocalizedStringKey, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A) -> some View { M2() }
  @_disfavoredOverload nonisolated public func confirmationDialog<S: StringProtocol, A: View>(_ k: S, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A) -> some View { M2() }
  nonisolated public func confirmationDialog<A: View, B: View>(_ k: LocalizedStringKey, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> B) -> some View { M2() }
  @_disfavoredOverload nonisolated public func confirmationDialog<S: StringProtocol, A: View, B: View>(_ k: S, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> B) -> some View { M2() }
  nonisolated public func confirmationDialog<A: View, B: View, T>(_ k: LocalizedStringKey, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, presenting: T?, @ViewBuilder actions: (T) -> A, @ViewBuilder message: (T) -> B) -> some View { M2() }
  @_disfavoredOverload nonisolated public func confirmationDialog<S: StringProtocol, A: View, T>(_ k: S, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, presenting: T?, @ViewBuilder actions: (T) -> A) -> some View { M2() }
  nonisolated public func searchable(text: Binding<String>, isPresented: Binding<Bool>, placement: SearchFieldPlacement = .automatic, prompt: Text? = nil) -> some View { M2() }
  nonisolated public func searchable(text: Binding<String>, placement: SearchFieldPlacement = .automatic, prompt: Text? = nil) -> some View { M2() }
  @_disfavoredOverload nonisolated public func searchable<S: StringProtocol>(text: Binding<String>, placement: SearchFieldPlacement = .automatic, prompt: S) -> some View { M2() }
  nonisolated public func searchable(text: Binding<String>, isPresented: Binding<Bool>, placement: SearchFieldPlacement = .automatic, prompt: LocalizedStringKey) -> some View { M2() }
  nonisolated public func searchable(text: Binding<String>, placement: SearchFieldPlacement = .automatic, prompt: LocalizedStringKey) -> some View { M2() }
  nonisolated public func sensoryFeedback<T: Equatable>(_ f: SensoryFeedback, trigger: T) -> some View { M2() }
  nonisolated public func accessibilityLabel(_ k: LocalizedStringKey) -> AX<Self> { fatalError() }
  @_disfavoredOverload nonisolated public func accessibilityLabel<S: StringProtocol>(_ s: S) -> AX<Self> { fatalError() }
  nonisolated public func accessibilityLabel(_ s: Text) -> AX<Self> { fatalError() }
  nonisolated public func accessibilityValue(_ k: LocalizedStringKey) -> AX<Self> { fatalError() }
  @_disfavoredOverload nonisolated public func accessibilityValue<S: StringProtocol>(_ s: S) -> AX<Self> { fatalError() }
  nonisolated public func accessibilityValue(_ s: Text) -> AX<Self> { fatalError() }
  nonisolated public func accessibilityHint(_ k: LocalizedStringKey) -> AX<Self> { fatalError() }
  @_disfavoredOverload nonisolated public func accessibilityHint<S: StringProtocol>(_ s: S) -> AX<Self> { fatalError() }
  nonisolated public func accessibilityIdentifier(_ s: String) -> AX<Self> { fatalError() }
  nonisolated public func accessibilityHidden(_ b: Bool) -> AX<Self> { fatalError() }
  nonisolated public func accessibilityAddTraits(_ b: AccessibilityTraits) -> AX<Self> { fatalError() }
  nonisolated public func accessibilityRemoveTraits(_ b: AccessibilityTraits) -> AX<Self> { fatalError() }
  nonisolated public func accessibilityElement(children: AccessibilityChildBehavior = .ignore) -> some View { M2() }
  nonisolated public func accessibilityAction(_ k: AccessibilityActionKind = .default, _ a: @escaping () -> Void) -> AX<Self> { fatalError() }
  nonisolated public func accessibilityAction(named: LocalizedStringKey, _ a: @escaping () -> Void) -> AX<Self> { fatalError() }
  @_disfavoredOverload nonisolated public func accessibilityAction<S: StringProtocol>(named: S, _ a: @escaping () -> Void) -> AX<Self> { fatalError() }
  nonisolated public func accessibilityAdjustableAction(_ a: @escaping (AccessibilityAdjustmentDirection) -> Void) -> some View { M2() }
  nonisolated public func accessibilityActions<C: View>(@ViewBuilder _ c: () -> C) -> some View { M2() }
  nonisolated public func accessibilitySortPriority(_ d: Double) -> AX<Self> { fatalError() }
}
public struct AX<C>: _P {}
public enum ContentMode { case fit, fill }
public struct PresentationAdaptation { public static let popover = Self(), sheet = Self(), none = Self() }
public struct TextSelectabilityX { public static let enabled = Self(), disabled = Self() }
public struct TextInputAutocapitalization { public static let never = Self(), sentences = Self(), words = Self(), characters = Self() }
@MainActor @preconcurrency @propertyWrapper public struct UIApplicationDelegateAdaptor<D: NSObject & UIApplicationDelegate>: DynamicProperty { public init(_ t: D.Type = D.self) {}; public var wrappedValue: D { fatalError() } }
@MainActor @preconcurrency public protocol App { associatedtype Body: Scene; @SceneBuilder var body: Body { get }; init() }
extension App { public static func main() {} }
@MainActor @preconcurrency public protocol Scene { associatedtype Body: Scene; @SceneBuilder var body: Body { get } }
extension Never: Scene {}
extension Scene where Body == Never { public var body: Never { fatalError() } }
public struct _S: Scene { public typealias Body = Never }
@resultBuilder public enum SceneBuilder { public static func buildExpression<S: Scene>(_ s: S) -> S { s }; public static func buildBlock<each S: Scene>(_ s: repeat each S) -> _S { _S() } }
public struct WindowGroup<C: View>: Scene { public init(@ViewBuilder content: () -> C) {}; public init(id: String, @ViewBuilder content: () -> C) {}; public init<D: Codable & Hashable, V: View>(id: String, for: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> V) where C == Optional<V> {}; public init<D: Codable & Hashable, V: View>(for: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> V) where C == Optional<V> {}; public typealias Body = Never }
@MainActor @preconcurrency public struct OpenWindowAction { public func callAsFunction(id: String) {}; public func callAsFunction<D: Codable & Hashable>(id: String, value: D) {}; public func callAsFunction<D: Codable & Hashable>(value: D) {} }
@MainActor @preconcurrency public struct DismissWindowAction { public func callAsFunction(id: String) {}; public func callAsFunction() {} }
extension EnvironmentValues { public var openWindow: OpenWindowAction { fatalError() }; public var dismissWindow: DismissWindowAction { fatalError() }; public var supportsMultipleWindows: Bool { true }; public var undoManager: UndoManager? { nil } }
// UIKit inside SwiftUI
@MainActor @preconcurrency public struct UIViewRepresentableContext<R: UIViewRepresentable> { public var coordinator: R.Coordinator { fatalError() }; public var transaction: Transaction { fatalError() }; public var environment: EnvironmentValues { fatalError() } }
@MainActor @preconcurrency public protocol UIViewRepresentable: View where Body == Never { associatedtype UIViewType: UIView; associatedtype Coordinator = Void; typealias Context = UIViewRepresentableContext<Self>
  func makeUIView(context: Context) -> UIViewType; func updateUIView(_ v: UIViewType, context: Context); static func dismantleUIView(_ v: UIViewType, coordinator: Coordinator); func makeCoordinator() -> Coordinator; func sizeThatFits(_ p: ProposedViewSize, uiView: UIViewType, context: Context) -> CGSize? }
extension UIViewRepresentable where Coordinator == Void { public func makeCoordinator() -> Coordinator { return () } }
extension UIViewRepresentable { public var body: Never { fatalError() }; public static func dismantleUIView(_ v: UIViewType, coordinator: Coordinator) {}; public func sizeThatFits(_ p: ProposedViewSize, uiView: UIViewType, context: Context) -> CGSize? { nil } }
@MainActor @preconcurrency public struct UIViewControllerRepresentableContext<R: UIViewControllerRepresentable> { public var coordinator: R.Coordinator { fatalError() }; public var transaction: Transaction { fatalError() }; public var environment: EnvironmentValues { fatalError() } }
@MainActor @preconcurrency public protocol UIViewControllerRepresentable: View where Body == Never { associatedtype UIViewControllerType: UIViewController; associatedtype Coordinator = Void; typealias Context = UIViewControllerRepresentableContext<Self>
  func makeUIViewController(context: Context) -> UIViewControllerType; func updateUIViewController(_ v: UIViewControllerType, context: Context); static func dismantleUIViewController(_ v: UIViewControllerType, coordinator: Coordinator); func makeCoordinator() -> Coordinator; func sizeThatFits(_ p: ProposedViewSize, uiViewController: UIViewControllerType, context: Context) -> CGSize? }
extension UIViewControllerRepresentable where Coordinator == Void { public func makeCoordinator() -> Coordinator { return () } }
extension UIViewControllerRepresentable { public var body: Never { fatalError() }; public static func dismantleUIViewController(_ v: UIViewControllerType, coordinator: Coordinator) {}; public func sizeThatFits(_ p: ProposedViewSize, uiViewController: UIViewControllerType, context: Context) -> CGSize? { nil } }
public struct UIHostingControllerSizingOptions: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let preferredContentSize = Self(rawValue: 1), intrinsicContentSize = Self(rawValue: 2) }
@MainActor open class UIHostingController<Content: View>: UIViewController { public init(rootView: Content) { super.init(nibName: nil, bundle: nil) }; public init?(coder: NSCoder, rootView: Content) { super.init(coder: coder) }; @MainActor public required dynamic init?(coder: NSCoder) { super.init(coder: coder) }; public var rootView: Content { get { fatalError() } set {} }; public var sizingOptions: UIHostingControllerSizingOptions = []; public var safeAreaRegions: SafeAreaRegions { get { fatalError() } set {} }; public func sizeThatFits(in: CGSize) -> CGSize { .zero } }
// Combine
public protocol ObservableObject: AnyObject { associatedtype ObjectWillChangePublisher = ObservableObjectPublisher; var objectWillChange: ObjectWillChangePublisher { get } }
public final class ObservableObjectPublisher: @unchecked Sendable { public init() {}; public func send() {} }
extension ObservableObject where ObjectWillChangePublisher == ObservableObjectPublisher { public var objectWillChange: ObservableObjectPublisher { ObservableObjectPublisher() } }
@propertyWrapper public struct Published<V> { public init(wrappedValue: V) { self.wrappedValue = wrappedValue }; public init(initialValue: V) { wrappedValue = initialValue }; public var wrappedValue: V; public struct Publisher {}; public var projectedValue: Publisher { Publisher() } }
@dynamicMemberLookup public struct _ObjectWrapper<O: ObservableObject> { public var wrappedValue: O { fatalError() }; public subscript<S>(dynamicMember k: ReferenceWritableKeyPath<O, S>) -> Binding<S> { fatalError() } }
@MainActor @preconcurrency @propertyWrapper public struct StateObject<O: ObservableObject>: DynamicProperty { nonisolated public init(wrappedValue: @autoclosure @escaping () -> O) {}; public var wrappedValue: O { fatalError() }; public var projectedValue: _ObjectWrapper<O> { fatalError() } }
@MainActor @preconcurrency @propertyWrapper public struct ObservedObject<O: ObservableObject>: DynamicProperty { nonisolated public init(wrappedValue: O) {}; public var wrappedValue: O { get { fatalError() } set {} }; public var projectedValue: _ObjectWrapper<O> { fatalError() } }
@MainActor @preconcurrency @propertyWrapper public struct EnvironmentObject<O: ObservableObject>: DynamicProperty { nonisolated public init() {}; public var wrappedValue: O { fatalError() }; public var projectedValue: _ObjectWrapper<O> { fatalError() } }
// keyboard
public struct KeyEquivalent: Hashable, Sendable, ExpressibleByExtendedGraphemeClusterLiteral { public init(_ c: Character) {}; public init(extendedGraphemeClusterLiteral: Character) {}; public var character: Character { " " }; public static let upArrow = Self(" "), downArrow = Self(" "), leftArrow = Self(" "), rightArrow = Self(" "), escape = Self(" "), delete = Self(" "), deleteForward = Self(" "), home = Self(" "), end = Self(" "), pageUp = Self(" "), pageDown = Self(" "), clear = Self(" "), tab = Self(" "), space = Self(" "), `return` = Self(" ") }
public struct EventModifiers: OptionSet, Sendable, Hashable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let capsLock = Self(rawValue: 1), shift = Self(rawValue: 2), control = Self(rawValue: 4), option = Self(rawValue: 8), command = Self(rawValue: 16), numericPad = Self(rawValue: 32), all = Self(rawValue: 63) }
public struct KeyboardShortcut: Hashable, Sendable { public init(_ k: KeyEquivalent, modifiers: EventModifiers = .command) { key = k; self.modifiers = modifiers }; public var key: KeyEquivalent, modifiers: EventModifiers; public static let defaultAction = Self(.return), cancelAction = Self(.escape) }
public struct KeyPress { public enum Result: Sendable { case handled, ignored }; public struct Phases: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let down = Self(rawValue: 1), `repeat` = Self(rawValue: 2), up = Self(rawValue: 4), all = Self(rawValue: 7) }; public let key: KeyEquivalent, characters: String, modifiers: EventModifiers, phase: Phases }
extension View { nonisolated public func keyboardShortcut(_ k: KeyEquivalent, modifiers: EventModifiers = .command) -> some View { EmptyView() }; nonisolated public func keyboardShortcut(_ k: KeyboardShortcut) -> some View { EmptyView() }; nonisolated public func keyboardShortcut(_ k: KeyboardShortcut?) -> some View { EmptyView() }
  nonisolated public func onKeyPress(_ k: KeyEquivalent, action: @escaping () -> KeyPress.Result) -> some View { EmptyView() }; nonisolated public func onKeyPress(_ k: KeyEquivalent, phases: KeyPress.Phases, action: @escaping (KeyPress) -> KeyPress.Result) -> some View { EmptyView() }; nonisolated public func onKeyPress(keys: Set<KeyEquivalent>, phases: KeyPress.Phases = [.down, .repeat], action: @escaping (KeyPress) -> KeyPress.Result) -> some View { EmptyView() }; nonisolated public func onKeyPress(phases: KeyPress.Phases = [.down, .repeat], action: @escaping (KeyPress) -> KeyPress.Result) -> some View { EmptyView() }; nonisolated public func onKeyPress(characters: CharacterSet, phases: KeyPress.Phases = [.down, .repeat], action: @escaping (KeyPress) -> KeyPress.Result) -> some View { EmptyView() }
  nonisolated public func help(_ t: LocalizedStringKey) -> some View { EmptyView() }; nonisolated public func help(_ t: Text) -> some View { EmptyView() }; @_disfavoredOverload nonisolated public func help<S: StringProtocol>(_ t: S) -> some View { EmptyView() } }
// more views
public struct AnyShapeStyle: ShapeStyle { public init<S: ShapeStyle>(_ s: S) {} }
public struct AnyShape: Shape { public init<S: Shape>(_ s: S) {}; nonisolated public func path(in: CGRect) -> Path { Path() } }
public struct SecureField<L: View>: _P { public init(text: Binding<String>, prompt: Text? = nil, @ViewBuilder label: () -> L) {} }
extension SecureField where L == Text { public init(_ t: LocalizedStringKey, text: Binding<String>) {}; public init(_ t: LocalizedStringKey, text: Binding<String>, prompt: Text?) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, text: Binding<String>) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, text: Binding<String>, prompt: Text?) {} }
public struct LabeledContent<L: View, C: View>: _P { public init(@ViewBuilder content: () -> C, @ViewBuilder label: () -> L) {} }
extension LabeledContent where L == Text { public init(_ t: LocalizedStringKey, @ViewBuilder content: () -> C) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, @ViewBuilder content: () -> C) {} }
extension LabeledContent where L == Text, C == Text { public init<S: StringProtocol>(_ t: LocalizedStringKey, value: S) {}; @_disfavoredOverload public init<S: StringProtocol, T: StringProtocol>(_ t: S, value: T) {} }
public struct ControlGroup<C: View>: _P { public init(@ViewBuilder content: () -> C) {} }
public struct ColorPicker<L: View>: _P { public init(selection: Binding<Color>, supportsOpacity: Bool = true, @ViewBuilder label: () -> L) {} }
extension ColorPicker where L == Text { public init(_ t: LocalizedStringKey, selection: Binding<Color>, supportsOpacity: Bool = true) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, selection: Binding<Color>, supportsOpacity: Bool = true) {} }
public struct EditButton: _P { nonisolated public init() {} }
public struct TabView<S: Hashable, C: View>: _P { public init(selection: Binding<S>?, @ViewBuilder content: () -> C) {} }
extension TabView where S == Int { public init(@ViewBuilder content: () -> C) {} }
public enum AsyncImagePhase { case empty, success(Image), failure(any Error); public var image: Image? { nil }; public var error: (any Error)? { nil } }
public struct AsyncImage<C: View>: _P { public init(url: URL?, scale: CGFloat = 1) where C == Image {}; public init<I: View, P: View>(url: URL?, scale: CGFloat = 1, @ViewBuilder content: @escaping (Image) -> I, @ViewBuilder placeholder: @escaping () -> P) where C == _Cond<I, P> {}; public init(url: URL?, scale: CGFloat = 1, transaction: Transaction? = nil, @ViewBuilder content: @escaping (AsyncImagePhase) -> C) {} }
public struct SharePreview<I, C> {}
extension SharePreview where I == Never, C == Never { public init(_ t: LocalizedStringKey) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S) {} }
extension SharePreview where C == Never { public init(_ t: LocalizedStringKey, image: I) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, image: I) {} }
public struct ShareLink<D, PI, PC, L: View>: _P {}
extension ShareLink where PI == Never, PC == Never, D == [URL] { public init(item: URL, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> L) {}; public init(item: URL, subject: Text? = nil, message: Text? = nil) where L == Label<Text, Image> {}; public init(_ t: LocalizedStringKey, item: URL, subject: Text? = nil, message: Text? = nil) where L == Label<Text, Image> {} }
extension ShareLink where PI == Never, PC == Never, D == [String] { public init(item: String, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> L) {}; public init(item: String, subject: Text? = nil, message: Text? = nil) where L == Label<Text, Image> {}; public init(_ t: LocalizedStringKey, item: String, subject: Text? = nil, message: Text? = nil) where L == Label<Text, Image> {} }
extension ShareLink { public init<I: Transferable>(item: I, subject: Text? = nil, message: Text? = nil, preview: SharePreview<PI, PC>, @ViewBuilder label: () -> L) where D == [I] {}; public init(items: D, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> L) where D: Collection, D.Element == URL, PI == Never, PC == Never {} }
public struct PasteButton: _P { public init(supportedContentTypes: [UTType], payloadAction: @escaping ([NSItemProvider]) -> Void) {}; public init<T: Transferable>(payloadType: T.Type, onPaste: @escaping ([T]) -> Void) {} }
public struct SpatialTapGesture: Gesture { public struct Value: Equatable { public var location: CGPoint { .zero } }; public init(count: Int = 1, coordinateSpace: some CoordinateSpaceProtocol = .local) {} }
public struct NavigationSplitViewVisibility: Equatable, Sendable { public static let automatic = Self(), all = Self(), doubleColumn = Self(), detailOnly = Self() }
public struct NavigationSplitViewColumn: Hashable, Sendable { public static let sidebar = Self(), content = Self(), detail = Self() }
public struct NavigationSplitView<S: View, C: View, D: View>: _P { public init(columnVisibility: Binding<NavigationSplitViewVisibility>, @ViewBuilder sidebar: () -> S, @ViewBuilder content: () -> C, @ViewBuilder detail: () -> D) {}; public init(@ViewBuilder sidebar: () -> S, @ViewBuilder detail: () -> D) where C == EmptyView {}; public init(columnVisibility: Binding<NavigationSplitViewVisibility>, @ViewBuilder sidebar: () -> S, @ViewBuilder detail: () -> D) where C == EmptyView {}; public init(columnVisibility: Binding<NavigationSplitViewVisibility>, preferredCompactColumn: Binding<NavigationSplitViewColumn>, @ViewBuilder sidebar: () -> S, @ViewBuilder detail: () -> D) where C == EmptyView {}; public init(preferredCompactColumn: Binding<NavigationSplitViewColumn>, @ViewBuilder sidebar: () -> S, @ViewBuilder detail: () -> D) where C == EmptyView {} }
public struct ToggleStyleConfiguration { public struct Label: _P {}; public let label: Label; public var isOn: Bool { get { true } nonmutating set {} } }
@MainActor @preconcurrency public protocol ToggleStyle { associatedtype Body: View; @ViewBuilder func makeBody(configuration: Configuration) -> Body; typealias Configuration = ToggleStyleConfiguration }
public struct ButtonToggleStyle: ToggleStyle { nonisolated public init() {}; public func makeBody(configuration: Configuration) -> some View { EmptyView() } }
extension ToggleStyle where Self == ButtonToggleStyle { public static var button: Self { Self() } }
public struct SearchFieldPlacement: Sendable { public struct NavigationBarDrawerDisplayMode: Sendable { public static let automatic = Self(), always = Self() }; public static let automatic = Self(), toolbar = Self(), sidebar = Self(), navigationBarDrawer = Self(); public static func navigationBarDrawer(displayMode: NavigationBarDrawerDisplayMode) -> Self { Self() } }
@MainActor @preconcurrency public protocol ProgressViewStyle {}
public struct CircularProgressViewStyle: ProgressViewStyle { nonisolated public init() {} }
public struct LinearProgressViewStyle: ProgressViewStyle { nonisolated public init() {} }
extension ProgressViewStyle where Self == CircularProgressViewStyle { public static var circular: Self { Self() } }
extension ProgressViewStyle where Self == LinearProgressViewStyle { public static var linear: Self { Self() } }
extension ProgressView { public init(@ViewBuilder label: () -> L) {}; public init(timerInterval: ClosedRange<Date>, countsDown: Bool = true, @ViewBuilder label: () -> L) {}; public init<V: BinaryFloatingPoint>(value: V?, total: V = 1, @ViewBuilder label: () -> L) {}; public init<V: BinaryFloatingPoint, CL: View>(value: V?, total: V = 1, @ViewBuilder label: () -> L, @ViewBuilder currentValueLabel: () -> CL) {}; public init<CL: View>(timerInterval: ClosedRange<Date>, countsDown: Bool = true, @ViewBuilder label: () -> L, @ViewBuilder currentValueLabel: () -> CL) {} }
public struct SymbolEffectOptions: Sendable { public static let `default` = Self(), repeating = Self(), nonRepeating = Self(); public static func `repeat`(_ n: Int) -> Self { Self() }; public static func speed(_ s: Double) -> Self { Self() }; public func speed(_ s: Double) -> Self { self }; public func `repeat`(_ n: Int) -> Self { self } }
public protocol SymbolEffect {}
public protocol IndefiniteSymbolEffect {}
public protocol DiscreteSymbolEffect {}
public struct PulseSymbolEffect: SymbolEffect, IndefiniteSymbolEffect, DiscreteSymbolEffect, Sendable { public var byLayer: Self { self }; public var wholeSymbol: Self { self } }
public struct BounceSymbolEffect: SymbolEffect, DiscreteSymbolEffect, Sendable { public var up: Self { self }; public var down: Self { self }; public var byLayer: Self { self }; public var wholeSymbol: Self { self } }
public struct VariableColorSymbolEffect: SymbolEffect, IndefiniteSymbolEffect, DiscreteSymbolEffect, Sendable { public var iterative: Self { self }; public var cumulative: Self { self }; public var reversing: Self { self }; public var nonReversing: Self { self }; public var dimInactiveLayers: Self { self }; public var hideInactiveLayers: Self { self } }
extension SymbolEffect where Self == PulseSymbolEffect { public static var pulse: Self { Self() } }
extension SymbolEffect where Self == BounceSymbolEffect { public static var bounce: Self { Self() } }
extension SymbolEffect where Self == VariableColorSymbolEffect { public static var variableColor: Self { Self() } }
extension View { nonisolated public func symbolEffect<T: IndefiniteSymbolEffect & SymbolEffect>(_ e: T, options: SymbolEffectOptions = .default, isActive: Bool = true) -> some View { EmptyView() }; nonisolated public func symbolEffect<T: DiscreteSymbolEffect & SymbolEffect, U: Equatable>(_ e: T, options: SymbolEffectOptions = .default, value: U) -> some View { EmptyView() }
  nonisolated public func progressViewStyle<S: ProgressViewStyle>(_ s: S) -> some View { EmptyView() }; nonisolated public func monospaced(_ f: Bool = true) -> some View { EmptyView() }; nonisolated public func gridColumnAlignment(_ a: HorizontalAlignment) -> some View { EmptyView() }; nonisolated public func gridCellColumns(_ n: Int) -> some View { EmptyView() }; nonisolated public func gridCellUnsizedAxes(_ a: Axis.Set) -> some View { EmptyView() }
  nonisolated public func badge(_ n: Int) -> some View { EmptyView() }; nonisolated public func badge(_ t: Text?) -> some View { EmptyView() }; nonisolated public func onHover(perform: @escaping (Bool) -> Void) -> some View { EmptyView() }; nonisolated public func statusBarHidden(_ f: Bool = true) -> some View { EmptyView() }; nonisolated public func tabItem<V: View>(@ViewBuilder _ l: () -> V) -> some View { EmptyView() }; nonisolated public func matchedGeometryEffect<I: Hashable>(id: I, in: Namespace.ID, properties: MatchedGeometryProperties = .frame, anchor: UnitPoint = .center, isSource: Bool = true) -> some View { EmptyView() }; nonisolated public func menuActionDismissBehavior(_ b: MenuActionDismissBehavior) -> some View { EmptyView() }; nonisolated public func coordinateSpace(_ n: NamedCoordinateSpace) -> some View { EmptyView() }; nonisolated public func presentationBackgroundInteraction(_ i: PresentationBackgroundInteraction) -> some View { EmptyView() }; nonisolated public func navigationSplitViewColumnWidth(_ w: CGFloat) -> some View { EmptyView() }; nonisolated public func navigationSplitViewColumnWidth(min: CGFloat? = nil, ideal: CGFloat, max: CGFloat? = nil) -> some View { EmptyView() }; nonisolated public func navigationSplitViewStyle<S: NavigationSplitViewStyle>(_ s: S) -> some View { EmptyView() }
  nonisolated public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType], onCompletion: @escaping (Result<URL, any Error>) -> Void) -> some View { EmptyView() }; nonisolated public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType], allowsMultipleSelection: Bool, onCompletion: @escaping (Result<[URL], any Error>) -> Void) -> some View { EmptyView() }; nonisolated public func fileExporter<D: FileDocument>(isPresented: Binding<Bool>, document: D?, contentType: UTType, defaultFilename: String? = nil, onCompletion: @escaping (Result<URL, any Error>) -> Void) -> some View { EmptyView() }; nonisolated public func fileMover(isPresented: Binding<Bool>, file: URL?, onCompletion: @escaping (Result<URL, any Error>) -> Void) -> some View { EmptyView() } }
public struct MatchedGeometryProperties: OptionSet, Sendable { public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }; public static let position = Self(rawValue: 1), size = Self(rawValue: 2), frame = Self(rawValue: 3) }
public struct MenuActionDismissBehavior: Equatable, Sendable { public static let automatic = Self(), enabled = Self(), disabled = Self() }
public struct PresentationBackgroundInteraction: Sendable { public static let automatic = Self(), enabled = Self(), disabled = Self(); public static func enabled(upThrough: PresentationDetent) -> Self { Self() } }
@MainActor @preconcurrency public protocol NavigationSplitViewStyle {}
public struct BalancedNavigationSplitViewStyle: NavigationSplitViewStyle { nonisolated public init() {} }
public struct ProminentDetailNavigationSplitViewStyle: NavigationSplitViewStyle { nonisolated public init() {} }
extension NavigationSplitViewStyle where Self == BalancedNavigationSplitViewStyle { public static var balanced: Self { Self() } }
extension NavigationSplitViewStyle where Self == ProminentDetailNavigationSplitViewStyle { public static var prominentDetail: Self { Self() } }
public struct FileDocumentReadConfiguration { public let contentType: UTType; public let file: FileWrapper }
public struct FileDocumentWriteConfiguration { public let contentType: UTType; public let existingFile: FileWrapper? }
@preconcurrency public protocol FileDocument { static var readableContentTypes: [UTType] { get }; static var writableContentTypes: [UTType] { get }; init(configuration: ReadConfiguration) throws; func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper; typealias ReadConfiguration = FileDocumentReadConfiguration; typealias WriteConfiguration = FileDocumentWriteConfiguration }
extension FileDocument { public static var writableContentTypes: [UTType] { [] } }
extension Font { public func monospaced() -> Font { self } }
extension Text { public func monospaced(_ f: Bool = true) -> Text { self }; public struct LineStyle: Hashable, Sendable { public enum Pattern: Sendable { case solid, dot, dash, dashDot, dashDotDot }; public init(pattern: Pattern = .solid, color: Color? = nil) {}; public static let single = Self() } }
extension NSUnderlineStyle { public init(_ l: Text.LineStyle) { self.init(rawValue: 0) } }
extension AttributedString { public struct MarkdownParsingOptions: Sendable { public enum InterpretedSyntax: Sendable { case full, inlineOnly, inlineOnlyPreservingWhitespace }; public enum FailurePolicy: Sendable { case throwError, returnPartiallyParsedIfPossible }; public init(allowsExtendedAttributes: Bool = false, interpretedSyntax: InterpretedSyntax = .full, failurePolicy: FailurePolicy = .throwError, languageCode: String? = nil) {} }; public init(markdown: String, options: MarkdownParsingOptions = .init(), baseURL: URL? = nil) throws { self.init(markdown) } }
extension View { nonisolated public func coordinateSpace<N: Hashable>(name: N) -> some View { EmptyView() }; nonisolated public func persistentSystemOverlays(_ v: Visibility) -> some View { EmptyView() }; @_disfavoredOverload nonisolated public func mask<V: View>(_ v: V) -> some View { EmptyView() } }
extension ShapeStyle where Self == Color { public static var indigo: Color { Color("") } }
public struct _SwiftUIAttributes { public var font: Font?, foregroundColor: Color?, backgroundColor: Color?, underlineStyle: Text.LineStyle?, strikethroughStyle: Text.LineStyle?, kern: CGFloat?, tracking: CGFloat?, baselineOffset: CGFloat? }
extension AttributeContainer { public var swiftUI: _SwiftUIAttributes { get { fatalError() } set {} }; public var font: Font? { get { nil } set {} }; public var foregroundColor: Color? { get { nil } set {} }; public var backgroundColor: Color? { get { nil } set {} }; public var underlineStyle: Text.LineStyle? { get { nil } set {} }; public var strikethroughStyle: Text.LineStyle? { get { nil } set {} } }
extension AttributedString { public var swiftUI: _SwiftUIAttributes { get { fatalError() } set {} }; public var font: Font? { get { nil } set {} }; public var foregroundColor: Color? { get { nil } set {} }; public var backgroundColor: Color? { get { nil } set {} }; public var underlineStyle: Text.LineStyle? { get { nil } set {} }; public var strikethroughStyle: Text.LineStyle? { get { nil } set {} } }
extension AttributedSubstring { public var swiftUI: _SwiftUIAttributes { get { fatalError() } set {} }; public var font: Font? { get { nil } set {} }; public var foregroundColor: Color? { get { nil } set {} }; public var backgroundColor: Color? { get { nil } set {} }; public var underlineStyle: Text.LineStyle? { get { nil } set {} }; public var strikethroughStyle: Text.LineStyle? { get { nil } set {} } }
extension NavigationLink where L == Text { @_disfavoredOverload public init<S: StringProtocol>(_ s: S, @ViewBuilder destination: () -> D) {} }
extension NavigationLink where L == Text, D == Never { public init<P: Hashable>(_ s: LocalizedStringKey, value: P?) {}; @_disfavoredOverload public init<S: StringProtocol, P: Hashable>(_ s: S, value: P?) {} }
public struct ViewSpacing: Sendable { public init() {}; public func distance(to: ViewSpacing, along: Axis) -> CGFloat { 0 } }
public protocol VisualEffect {}
public struct EmptyVisualEffect: VisualEffect, Sendable { public init() {} }
extension VisualEffect { nonisolated public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some VisualEffect { self }; nonisolated public func offset(_ o: CGSize) -> some VisualEffect { self }; nonisolated public func opacity(_ o: Double) -> some VisualEffect { self }; nonisolated public func scaleEffect(_ s: CGFloat, anchor: UnitPoint = .center) -> some VisualEffect { self }; nonisolated public func scaleEffect(x: CGFloat = 1, y: CGFloat = 1, anchor: UnitPoint = .center) -> some VisualEffect { self }; nonisolated public func rotationEffect(_ a: Angle, anchor: UnitPoint = .center) -> some VisualEffect { self }; nonisolated public func blur(radius: CGFloat, opaque: Bool = false) -> some VisualEffect { self }; nonisolated public func brightness(_ a: Double) -> some VisualEffect { self } }
public struct ScrollGeometry: Equatable, Sendable { public var contentOffset: CGPoint, contentSize: CGSize, contentInsets: EdgeInsets, containerSize: CGSize; public var visibleRect: CGRect { .zero }; public var bounds: CGRect { .zero } }
public enum ScrollPhase: Equatable, Sendable { case idle, tracking, interacting, decelerating, animating; public var isScrolling: Bool { false } }
public struct ButtonBorderShape: Equatable, Sendable { public static let automatic = Self(), capsule = Self(), roundedRectangle = Self(), circle = Self(), buttonBorder = Self(); public static func roundedRectangle(radius: CGFloat) -> Self { Self() } }
public struct SpacerSizing: Sendable { public static let fixed = Self(), flexible = Self() }
public struct ToolbarSpacer: ToolbarContent { nonisolated public init(_ s: SpacerSizing = .flexible, placement: ToolbarItemPlacement = .automatic) {}; public var body: Never { return fatalError() } }
extension View { nonisolated public func visualEffect(_ e: @escaping @Sendable (EmptyVisualEffect, GeometryProxy) -> some VisualEffect) -> some View { EmptyView() }; nonisolated public func buttonBorderShape(_ s: ButtonBorderShape) -> some View { EmptyView() }; nonisolated public func onScrollGeometryChange<T: Equatable>(for: T.Type, of: @escaping (ScrollGeometry) -> T, action: @escaping (T, T) -> Void) -> some View { EmptyView() }; nonisolated public func onScrollPhaseChange(_ a: @escaping (ScrollPhase, ScrollPhase) -> Void) -> some View { EmptyView() }; nonisolated public func layoutValue<K: LayoutValueKey>(key: K.Type, value: K.Value) -> some View { EmptyView() }; nonisolated public func listRowSpacing(_ s: CGFloat?) -> some View { EmptyView() }; nonisolated public func listSectionSpacing(_ s: CGFloat) -> some View { EmptyView() } }
extension Font { public struct Width: Hashable, Sendable { public var value: CGFloat = 0; public init(_ v: CGFloat) {}; public static let compressed = Self(0), condensed = Self(0), standard = Self(0), expanded = Self(0) }; public func width(_ w: Width) -> Font { self } }
extension View { nonisolated public func fontWidth(_ w: Font.Width?) -> some View { EmptyView() } }
extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace { public static var scrollView: Self { Self() }; public static func scrollView(axis: Axis) -> Self { Self() } }
extension View { nonisolated public func listRowSeparatorTint(_ c: Color?, edges: VerticalEdge.Set = .all) -> some View { EmptyView() }; nonisolated public func listSectionSeparator(_ v: Visibility, edges: VerticalEdge.Set = .all) -> some View { EmptyView() } }

// preferences and anchors
public protocol PreferenceKey { associatedtype Value; static var defaultValue: Value { get }; static func reduce(value: inout Value, nextValue: () -> Value) }
extension PreferenceKey where Value: ExpressibleByNilLiteral { public static var defaultValue: Value { nil } }
public struct Anchor<Value>: @unchecked Sendable { public struct Source: Sendable {} }
extension Anchor.Source where Value == CGRect { public static var bounds: Anchor<CGRect>.Source { .init() }; public static func rect(_ r: CGRect) -> Anchor<CGRect>.Source { .init() } }
extension Anchor.Source where Value == CGPoint { public static var topLeading: Anchor<CGPoint>.Source { .init() }; public static var top: Anchor<CGPoint>.Source { .init() }; public static var topTrailing: Anchor<CGPoint>.Source { .init() }; public static var leading: Anchor<CGPoint>.Source { .init() }; public static var center: Anchor<CGPoint>.Source { .init() }; public static var trailing: Anchor<CGPoint>.Source { .init() }; public static var bottomLeading: Anchor<CGPoint>.Source { .init() }; public static var bottom: Anchor<CGPoint>.Source { .init() }; public static var bottomTrailing: Anchor<CGPoint>.Source { .init() } }
extension View {
  nonisolated public func preference<K: PreferenceKey>(key: K.Type = K.self, value: K.Value) -> some View { M2() }
  nonisolated public func anchorPreference<A, K: PreferenceKey>(key _: K.Type = K.self, value: Anchor<A>.Source, transform: @escaping (Anchor<A>) -> K.Value) -> some View { M2() }
  nonisolated public func onPreferenceChange<K: PreferenceKey>(_ key: K.Type = K.self, perform: @escaping (K.Value) -> Void) -> some View where K.Value: Equatable { M2() }
  nonisolated public func overlayPreferenceValue<K: PreferenceKey, V: View>(_ key: K.Type = K.self, alignment: Alignment = .center, @ViewBuilder _ transform: @escaping (K.Value) -> V) -> some View { M2() }
  nonisolated public func backgroundPreferenceValue<K: PreferenceKey, V: View>(_ key: K.Type = K.self, alignment: Alignment = .center, @ViewBuilder _ transform: @escaping (K.Value) -> V) -> some View { M2() }
}
extension UIColor { public convenience init(_ color: Color) { self.init(white: 0, alpha: 1) } }
public enum PopoverAttachmentAnchor { case rect(Anchor<CGRect>.Source), point(UnitPoint) }
extension EnvironmentValues { public var timeZone: TimeZone { get { .current } set {} } }
extension View { nonisolated public func privacySensitive(_ sensitive: Bool = true) -> some View { EmptyView() } }

extension View {
    nonisolated public func typesettingLanguage(_ language: Locale.Language, isEnabled: Bool = true) -> some View { self }
}

// the iPhone's page (PhonePage.swift)
public struct TabBarMinimizeBehavior: Sendable { public static let automatic = Self(), onScrollDown = Self(), onScrollUp = Self(), never = Self() }
extension View { nonisolated public func tabBarMinimizeBehavior(_ b: TabBarMinimizeBehavior) -> some View { EmptyView() } }
public struct Glass: Equatable, Sendable {
    public static var regular: Glass { Glass() }
    public static var clear: Glass { Glass() }
    public static var identity: Glass { Glass() }
    public func tint(_ color: Color?) -> Glass { self }
    public func interactive(_ on: Bool = true) -> Glass { self }
}
extension View { nonisolated public func glassEffect(_ glass: Glass = .regular, in shape: some Shape) -> some View { EmptyView() } }
extension ToolbarContent { nonisolated public func sharedBackgroundVisibility(_ v: Visibility) -> some ToolbarContent { ToolbarSpacer() } }

public struct ScrollAnchorRole: Hashable, Sendable { public static let initialOffset = Self(), sizeChanges = Self(), alignment = Self() }
