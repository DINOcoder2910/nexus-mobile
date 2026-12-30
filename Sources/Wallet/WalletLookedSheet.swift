import NexusCore
import SwiftUI

/// What Claude looked at, from the Wallet's menu: newest first, titles only. It is this device's own list.
struct WalletLookedSheet: View {
    @Environment(\.dismiss) private var dismiss
    private var model: WalletModel { .shared }

    var body: some View {
        let lines = model.claudeLooked?.lines ?? []
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text("On this \(Device.name), the last \(WalletLooked.most) times. A value is never written here.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true).padding(.bottom, 12)
                    if lines.isEmpty {
                        Text("Claude hasn’t looked at anything yet.").font(.nx(.body)).foregroundStyle(Kit.ink).accessibilityIdentifier("wallet-looked-none")
                    }
                    ForEach(lines) { l in
                        row(l)
                        Divider()
                    }
                }
                .padding(20)
            }
            .background(Kit.page)
            .navigationTitle("What Claude looked at")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("wallet-looked-done") } }
        }
        .walletOnScreen()
    }

    private func row(_ l: WalletLooked.Line) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(l.title.isEmpty ? "An item" : l.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                Text(l.at.formatted(date: .abbreviated, time: .shortened)).font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            if let s = l.secret {
                Label("Given: \(WalletKinds.label("", s))", systemImage: "key").font(.nx(.callout)).foregroundStyle(Kit.ink)
            }
            if !l.chat.isEmpty { Text("In “\(l.chat)”").font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1) }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("wallet-looked-row")
    }
}
