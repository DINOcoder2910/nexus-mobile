import SwiftUI
import NexusCore

/// The sync view (the Nexus repo's docs/sync.md "What's moving"), opened from the sync chip and from Settings › Sync: this device,
/// the hub and the other devices with what goes up and what comes down and who is sending; every file on its way (name, folder,
/// from or to, size, a bar while it moves, the speed); the total left, the speed and the time left; today's totals; the last
/// transfers; and what isn't synced. The numbers are NexusCore's SyncTransfers, in the laptop's words (Settings › Sync there).
/// Light on battery: it reads the tracker once a second only while it is open and something moves, else when a cycle ends.
struct SyncActivityView: View {
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: sync.isMoving ? 1 : 30)) { ctx in
                // (transfersSeen: read again when a cycle ends)
                let _ = sync.transfersSeen
                SyncActivityList(snap: sync.transfers.snapshot(at: ctx.date.timeIntervalSince1970 * 1000), now: ctx.date)
            }
            .navigationTitle("Sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .onAppear { sync.feedDemo() }
    }
}

/// The view's sections for one moment's snapshot.
private struct SyncActivityList: View {
    @Environment(SyncService.self) private var sync
    @Environment(NexusStore.self) private var store
    /// Fixed by itself (SyncFixesSection), loaded on the head line, which is always there
    @State private var fixes: [SyncFixesSection.Fix] = []
    let snap: SyncTransfersSnapshot
    let now: Date

    var body: some View {
        List {
            Section {
                SyncFlow(snap: snap, me: sync.thisDevice, devices: sync.hubDevices, now: now)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                Text(headline)
                    .font(.nx(.subheadline, .medium))
                    .monospacedDigit()
                    .accessibilityIdentifier("xfer-head")
                    .task { fixes = await SyncFixesSection.load(folder: store.folder) }
            } header: {
                SectionTitle(title: "What's moving")
            }

            if snap.isMoving {
                Section {
                    ForEach(snap.moving) { t in SyncTransferRow(t: t, speed: snap.speed(t.dir)) }
                    ForEach(snap.waiting) { t in SyncTransferRow(t: t, speed: nil) }
                    if snap.waitingCount > snap.waiting.count {
                        Text("and \(Self.files(snap.waitingCount - snap.waiting.count)) more waiting")
                            .font(.nx(.footnote))
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    SectionTitle(title: "On the way", count: snap.left.files)
                }
            }

            Section {
                todayRow(in: true)
                todayRow(in: false)
            } header: {
                SectionTitle(title: "Today")
            }

            if !snap.recent.isEmpty {
                Section {
                    ForEach(snap.recent) { t in SyncTransferRow(t: t, speed: nil) }
                } header: {
                    SectionTitle(title: "Last transfers")
                }
            }

            if !sync.problems.isEmpty {
                Section {
                    ForEach(sync.problems, id: \.self) { p in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.path).font(.callout.monospaced())
                            Text(p.message).font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    SectionTitle(title: "Not synced", count: sync.problems.count)
                }
            }

            SyncFixesSection(fixes: fixes)

            Section {
                NavigationLink {
                    Form { SyncSettings() }
                        .navigationTitle("Sync settings")
                } label: {
                    Label("Sync settings", systemImage: "gearshape")
                }
            } footer: {
                Text("The hub's address and token, this \(Device.name)'s name, Sync now and conflict copies.")
            }
        }
    }

    static func files(_ n: Int) -> String { n == 1 ? "1 file" : "\(n) files" }

    private var headline: String {
        guard snap.isMoving else { return "Nothing moving now" }
        var parts: [String] = []
        let size = snap.left.bytes > 0 ? ", " + SyncTransfers.sizeWords(snap.left.bytes) : ""
        parts.append(Self.files(snap.left.files) + size + " to go")
        let speed = SyncTransfers.speedWords(snap.speedIn ?? snap.speedOut)
        if !speed.isEmpty { parts.append(speed) }
        let eta = SyncTransfers.etaWords(snap.eta)
        if !eta.isEmpty { parts.append(eta) }
        return parts.joined(separator: " · ")
    }

    private func todayRow(in incoming: Bool) -> some View {
        let side = incoming ? snap.today.incoming : snap.today.outgoing
        let size = side.bytes > 0 ? ", " + SyncTransfers.sizeWords(side.bytes) : ""
        return HStack(spacing: 10) {
            SyncArrow(incoming: incoming)
            Text(incoming ? "Came in" : "Went out")
            Spacer()
            Text(Self.files(side.files) + size)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityIdentifier(incoming ? "xfer-today-in" : "xfer-today-out")
        }
    }
}

/// In: green, coming down. Out: blue, going up.
struct SyncArrow: View {
    let incoming: Bool
    var body: some View {
        let c = incoming ? Theme.planned : Theme.claude
        Image(systemName: incoming ? "arrow.down" : "arrow.up")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(c)
            .frame(width: 24, height: 24)
            .background(c.opacity(0.13), in: Circle())
            .accessibilityHidden(true)
    }
}

/// This device, the hub, the other devices: what goes each way now (or today, while nothing moves), and who is sending.
private struct SyncFlow: View {
    let snap: SyncTransfersSnapshot
    let me: String
    let devices: [HubDevice]
    let now: Date

    var body: some View {
        let moving = snap.isMoving
        VStack(spacing: 6) {
            others
            connector(live: moving)
            node(icon: "externaldrive.connected.to.line.below", title: "Hub", note: "on the G14, passes files on")
            HStack(spacing: 10) {
                lane(incoming: false, side: moving ? snap.leftWays.outgoing : snap.today.outgoing, moving: moving)
                lane(incoming: true, side: moving ? snap.leftWays.incoming : snap.today.incoming, moving: moving)
            }
            node(icon: Device.isPhone ? "iphone" : "ipad", title: me, note: "this \(Device.name)")
        }
        .frame(maxWidth: .infinity)
    }

    private var otherDevices: [HubDevice] { devices.filter { !$0.name.isEmpty && $0.name != me } }

    /// files on the way from each device
    private var sending: [String: Int] {
        var out: [String: Int] = [:]
        for t in snap.moving where t.isIn { out[t.peer.isEmpty ? "hub" : t.peer, default: 0] += 1 }
        for t in snap.waiting where t.isIn { out[t.peer.isEmpty ? "hub" : t.peer, default: 0] += 1 }
        return out
    }

    private var others: some View {
        let list = otherDevices
        let from = sending
        return HStack(spacing: 8) {
            if list.isEmpty {
                Text("No other device has synced yet").font(.nx(.caption)).foregroundStyle(.secondary)
            }
            ForEach(list, id: \.name) { d in
                VStack(spacing: 2) {
                    Image(systemName: d.name.lowercased().contains("ip") ? "ipad.and.iphone" : "laptopcomputer")
                        .foregroundStyle(.secondary)
                    Text(d.name).font(.nx(.subheadline, .semibold)).lineLimit(1)
                    Text(peerNote(d, from[d.name] ?? 0))
                        .font(.nx(.caption2))
                        .foregroundStyle((from[d.name] ?? 0) > 0 ? Theme.planned : Color.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("xfer-peer")
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private func peerNote(_ d: HubDevice, _ n: Int) -> String {
        if n > 0 { return "sending " + SyncActivityList.files(n) }
        guard let iso = d.lastSeen, let at = Self.date(iso) else { return "" }
        let m = Int(now.timeIntervalSince(at) / 60)
        if m < 2 { return "online now" }
        if m < 60 { return "seen \(m) min ago" }
        let h = (Double(m) / 60).rounded()
        if h < 36 { return "seen \(Int(h)) h ago" }
        return "seen \(Int((h / 24).rounded())) days ago"
    }

    /// a hub time, with or without its milliseconds
    private static func date(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return d }
        return ISO8601DateFormatter().date(from: iso)
    }

    private func node(icon: String, title: String, note: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(.secondary)
            Text(title).font(.nx(.subheadline, .semibold))
            Text(note).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func connector(live: Bool) -> some View {
        Rectangle()
            .fill(Color.secondary.opacity(live ? 0.5 : 0.25))
            .frame(width: 2, height: 14)
    }

    private func lane(incoming: Bool, side: SyncSide, moving: Bool) -> some View {
        let c = incoming ? Theme.planned : Theme.claude
        let size = side.bytes > 0 ? " · " + SyncTransfers.sizeWords(side.bytes) : ""
        let count = side.files > 0 ? SyncActivityList.files(side.files) + size : "nothing"
        let speed = moving && side.files > 0 ? SyncTransfers.speedWords(snap.speed(incoming ? "in" : "out")) : ""
        let when = moving ? "" : " today"
        return HStack(spacing: 6) {
            Image(systemName: incoming ? "arrow.down" : "arrow.up")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(c)
                .symbolEffect(.pulse, isActive: moving && side.files > 0)
            VStack(alignment: .leading, spacing: 1) {
                Text((incoming ? "Coming down" : "Going up") + when)
                    .font(.nx(.caption))
                    .foregroundStyle(.secondary)
                Text(count)
                    .font(.nx(.footnote, .semibold))
                    .monospacedDigit()
                    .accessibilityIdentifier(incoming ? "xfer-lane-in" : "xfer-lane-out")
                if !speed.isEmpty {
                    Text(speed).font(.nx(.caption2)).foregroundStyle(c).monospacedDigit()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .background(c.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// One file: which way, its name and folder, who it is with, its size, a bar while it moves, or when it arrived.
struct SyncTransferRow: View {
    let t: SyncTransfer
    let speed: Int64?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            SyncArrow(incoming: t.isIn)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(t.name)
                        .font(.nx(.subheadline, .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .accessibilityIdentifier("xfer-name")
                    if !t.folder.isEmpty {
                        Text(t.folder).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                    }
                }
                Text(detail)
                    .font(.nx(.caption))
                    .foregroundStyle(t.state == "failed" ? Theme.late : Color.secondary)
                    .monospacedDigit()
                    .lineLimit(2)
                    .accessibilityIdentifier("xfer-detail")
                if t.state == "moving" && t.size > 0 {
                    ProgressView(value: Double(t.done), total: Double(t.size))
                        .tint(t.isIn ? Theme.planned : Theme.claude)
                }
            }
            Spacer(minLength: 0)
            trailing
        }
    }

    private var who: String {
        if !t.isIn { return t.kind == "delete" ? "deletion sent to the hub" : "to the hub" }
        let from = t.peer.isEmpty ? "the hub" : t.peer
        return t.kind == "delete" ? "deleted on \(from)" : "from \(from)"
    }

    private var size: String {
        if t.kind == "delete" { return "" }
        if t.state == "moving" && t.done > 0 && t.done < t.size {
            return SyncTransfers.sizeWords(t.done) + " of " + SyncTransfers.sizeWords(t.size)
        }
        return SyncTransfers.sizeWords(t.size)
    }

    private var detail: String {
        var parts = [who]
        if !size.isEmpty { parts.append(size) }
        if t.state == "moving", let speed { parts.append(SyncTransfers.speedWords(speed)) }
        if t.state == "failed", let note = t.note, !note.isEmpty { parts.append(note) }
        return parts.joined(separator: " · ")
    }

    private var percent: String {
        guard t.size > 0 else { return "" }
        let share: Double = Double(t.done) / Double(t.size)
        let p: Int = Int((share * 100).rounded())
        return "\(p)%"
    }

    @ViewBuilder private var trailing: some View {
        switch t.state {
        case "waiting":
            Text("waiting").font(.nx(.caption)).foregroundStyle(.secondary)
        case "moving":
            Text(percent)
                .font(.nx(.caption, .semibold))
                .monospacedDigit()
                .foregroundStyle(t.isIn ? Theme.planned : Theme.claude)
        case "failed":
            Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.late)
        default:
            if let ended = t.ended {
                Label {
                    Text(Date(timeIntervalSince1970: ended / 1000), style: .time)
                } icon: {
                    Image(systemName: "checkmark")
                }
                .font(.nx(.caption))
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
            }
        }
    }
}

/// A sheet with the sync view, for a button anywhere (Settings › Sync).
struct SyncActivityButton: View {
    @State private var showing = false
    var body: some View {
        Button {
            showing = true
        } label: {
            Label("What's moving", systemImage: "arrow.up.arrow.down")
        }
        .accessibilityIdentifier("sync-whats-moving")
        .sheet(isPresented: $showing) { SyncActivityView() }
    }
}
