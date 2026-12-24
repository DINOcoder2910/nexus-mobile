import SwiftUI
import UniformTypeIdentifiers
public struct PhotosPickerItem: Hashable, Sendable { public var supportedContentTypes: [UTType] { [] }; public func loadTransferable<T: Transferable>(type: T.Type) async throws -> T? { nil } }
public final class PHPhotoLibrary: @unchecked Sendable { public static func shared() -> PHPhotoLibrary { PHPhotoLibrary() } }
public struct PHPickerFilter { public static let images = Self(), videos = Self(); public static func any(of: [Self]) -> Self { Self() } }
public struct PhotosPicker<L: View>: View { public init(selection: Binding<[PhotosPickerItem]>, maxSelectionCount: Int? = nil, matching: PHPickerFilter? = nil, @ViewBuilder label: () -> L) {}; public init(selection: Binding<PhotosPickerItem?>, matching: PHPickerFilter? = nil, @ViewBuilder label: () -> L) {}; public var body: Never { return fatalError() } }
extension View { nonisolated public func photosPicker(isPresented: Binding<Bool>, selection: Binding<[PhotosPickerItem]>, maxSelectionCount: Int? = nil, matching: PHPickerFilter? = nil) -> some View { EmptyView() } }

extension View { nonisolated public func photosPicker(isPresented: Binding<Bool>, selection: Binding<PhotosPickerItem?>, matching: PHPickerFilter? = nil) -> some View { EmptyView() }; nonisolated public func photosPicker(isPresented: Binding<Bool>, selection: Binding<[PhotosPickerItem]>, maxSelectionCount: Int? = nil, matching: PHPickerFilter? = nil, photoLibrary: PHPhotoLibrary) -> some View { EmptyView() } }
