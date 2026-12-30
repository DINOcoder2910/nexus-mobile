import SwiftUI
extension View { nonisolated public func quickLookPreview(_ i: Binding<URL?>) -> some View { EmptyView() } }
extension View { nonisolated public func quickLookPreview<Items: RandomAccessCollection>(_ i: Binding<Items.Element?>, in items: Items) -> some View where Items.Element == URL { EmptyView() } }
