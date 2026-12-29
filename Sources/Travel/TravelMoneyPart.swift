import SwiftUI
import UIKit
import NexusCore

/// Travel › Money: two amounts, either typed in, the other worked out from the day's rates; round amounts under them, a tap fills one.
struct TravelMoneyPart: View {
    private enum Side: String, Identifiable {
        case top, bottom
        var id: String { rawValue }
    }

    @Environment(\.space) private var space
    @Environment(\.scenePhase) private var phase
    @AppStorage("travel.from") private var from = "JPY"
    @AppStorage("travel.to") private var to = "INR"
    /// what was typed, and in which of the two
    @State private var typed = "1000"
    @State private var side = Side.top
    @State private var picking: Side?
    @State private var width: CGFloat = 0
    @FocusState private var focus: Side?

    private var rates: TravelMoney.Rates { TravelRates.shared.now }

    var body: some View {
        ScrollView {
            Group {
                if width >= 720 {
                    HStack(alignment: .top, spacing: space.partGap) {
                        VStack(alignment: .leading, spacing: space.partGap) { amounts; about }
                        rounds.frame(width: 340)
                    }
                } else {
                    VStack(alignment: .leading, spacing: space.partGap) { amounts; about; rounds }
                }
            }
            .padding(.horizontal, space.colPad)
            .padding(.top, 8)
            .padding(.bottom, space.partGap + 72) // (clear of the iPhone's +)
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }.accessibilityIdentifier("travel-done")
            }
        }
        .onChange(of: focus) { _, now in if let now { begin(now) } }
        .onChange(of: phase) { _, now in if now == .active { Task { await TravelRates.shared.refresh() } } }
        .task { await TravelRates.shared.refresh() }
        .sheet(item: $picking) { s in
            TravelCurrencyPick(rates: rates.rates, on: code(s)) { pick($0, for: s) }
        }
    }

    // MARK: the two amounts

    private var amounts: some View {
        VStack(spacing: 0) {
            row(.top)
            HStack {
                Rectangle().fill(Kit.line).frame(height: 1)
                Button { swap() } label: {
                    Image(systemName: "arrow.up.arrow.down").font(.nx(size: 18, .semibold)).foregroundStyle(Theme.accent)
                        .frame(width: 48, height: 48).background(Kit.hover, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Swap the currencies")
                .accessibilityIdentifier("travel-swap")
                Rectangle().fill(Kit.line).frame(height: 1)
            }
            row(.bottom)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, space.compact ? 6 : 12)
        .kitSurface()
    }

    private func row(_ s: Side) -> some View {
        HStack(spacing: 10) {
            Button { focus = nil; picking = s } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(code(s)).font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
                        Image(systemName: "chevron.down").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                    }
                    Text(TravelMoney.name(code(s))).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                }
                .frame(width: 116, alignment: .leading)
                .frame(minHeight: 60)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(TravelMoney.name(code(s))), change")
            .accessibilityIdentifier("travel-currency-" + s.rawValue)
            TextField("0", text: field(s))
                .font(.nx(size: 40, .semibold, display: true, relativeTo: .largeTitle))
                .foregroundStyle(Kit.ink)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .minimumScaleFactor(0.4)
                .focused($focus, equals: s)
                .frame(minHeight: 60)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .accessibilityLabel("Amount in \(TravelMoney.name(code(s)))")
                .accessibilityIdentifier("travel-amount-" + s.rawValue)
        }
    }

    private func code(_ s: Side) -> String { s == .top ? from : to }

    /// The other side's amount, worked out; nil while what was typed isn't a number.
    private var other: Double? {
        guard let x = TravelMoney.amount(typed) else { return nil }
        return side == .top ? TravelMoney.convert(x, from: from, to: to, rates.rates) : TravelMoney.convert(x, from: to, to: from, rates.rates)
    }

    private func words(_ s: Side) -> String {
        if s == side {
            // (with its commas once the keyboard is away)
            if focus != s, let x = TravelMoney.amount(typed) { return TravelMoney.written(x, code(s)) }
            return typed
        }
        return other.map { TravelMoney.written($0, code(s)) } ?? ""
    }

    private func field(_ s: Side) -> Binding<String> {
        Binding(get: { words(s) }, set: { new in
            guard new != words(s) else { return }
            side = s
            typed = new
        })
    }

    /// A box is gone into: it holds plain digits to change, all of them picked so the next key starts a new amount.
    private func begin(_ s: Side) {
        if s != side {
            typed = other.map { TravelMoney.written($0, code(s)).replacingOccurrences(of: ",", with: "") } ?? ""
            side = s
        } else {
            typed = typed.isEmpty ? "" : TravelMoney.amount(typed).map { TravelMoney.written($0, code(s)).replacingOccurrences(of: ",", with: "") } ?? typed
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            if focus == s { UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) }
        }
    }

    private func swap() {
        let was = from
        from = to
        to = was
    }

    private func pick(_ new: String, for s: Side) {
        // the other side's own currency: they change places
        if new == code(s == .top ? .bottom : .top) { swap(); return }
        if s == .top { from = new } else { to = new }
    }

    // MARK: the rate

    private var about: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let line = TravelMoney.rateLine(from: from, to: to, rates.rates) {
                Text(line).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).accessibilityIdentifier("travel-rate")
            }
            if !rates.day.isEmpty {
                Text("Rate from \(TravelMoney.dayName(rates.day)). A new one comes each day you are online.")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("travel-rate-day")
            }
            if let site = URL(string: "https://www.exchangerate-api.com") {
                Link(destination: site) {
                    Text("Rates by Exchange Rate API").font(.nx(.footnote)).underline().foregroundStyle(Kit.muted)
                        .frame(minHeight: 32).contentShape(Rectangle())
                }
                .accessibilityIdentifier("travel-credit")
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: round amounts

    private var rounds: some View {
        let all = TravelMoney.rounds(from, rates.rates)
        return VStack(spacing: 0) {
            ForEach(all, id: \.self) { x in
                Button { focus = nil; side = .top; typed = TravelMoney.written(x, from).replacingOccurrences(of: ",", with: "") } label: {
                    HStack {
                        Text(TravelMoney.money(x, from)).foregroundStyle(Kit.ink)
                        Spacer(minLength: 12)
                        Text(TravelMoney.convert(x, from: from, to: to, rates.rates).map { TravelMoney.money($0, to) } ?? "").foregroundStyle(Kit.muted)
                    }
                    .font(.nx(.body, .medium)).monospacedDigit()
                    .padding(.horizontal, 16)
                    .frame(minHeight: max(44, space.row))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("travel-round-\(Int(x))")
                if x != all.last { Rectangle().fill(Kit.line).frame(height: 1).padding(.leading, 16) }
            }
        }
        .kitSurface()
    }
}

/// Every currency there is a rate for, the common ones first, found by its name, its code or its everyday word ("yen").
struct TravelCurrencyPick: View {
    let rates: [String: Double]
    let on: String
    let done: (String) -> Void
    @State private var words = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let found = TravelMoney.pick(words, rates)
        NavigationStack {
            List {
                ForEach(found, id: \.self) { c in
                    Button { done(c); dismiss() } label: {
                        HStack(spacing: 12) {
                            Text(c).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink).frame(width: 56, alignment: .leading)
                            Text(TravelMoney.name(c)).font(.nx(.body)).foregroundStyle(Kit.ink)
                            Spacer(minLength: 4)
                            if c == on { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                        }
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("travel-pick-" + c)
                }
                if found.isEmpty { Text("No currency called “\(words)”.").foregroundStyle(Kit.muted) }
            }
            .listStyle(.plain)
            .searchable(text: $words, placement: .navigationBarDrawer(displayMode: .always), prompt: "Yen, dirham, THB")
            .navigationTitle("Currency")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.accessibilityIdentifier("travel-pick-close") } }
        }
    }
}
