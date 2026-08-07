import SwiftUI
import MusicFixCore

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .frame(minWidth: 240)
        } detail: {
            ScanDetailView()
                .frame(minWidth: 560, minHeight: 420)
        }
        .toolbar { Toolbar() }
        .onAppear { model.refreshSaved() }
        .overlay(alignment: .bottom) { StatusBar() }
    }
}

// MARK: - Toolbar

private struct Toolbar: ToolbarContent {
    @EnvironmentObject var model: AppModel

    var body: some ToolbarContent {
        ToolbarItemGroup {
            Picker("Source", selection: $model.source) {
                ForEach(LibrarySource.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .help("Demo runs offline; Live edits your real Music.app library.")

            Picker("Detector", selection: $model.detectorID) {
                ForEach(model.detectors, id: \.id) { Text($0.displayName).tag($0.id) }
            }
            .frame(minWidth: 200)

            Button {
                model.scanLibrary()
            } label: {
                Label("Scan", systemImage: "magnifyingglass")
            }
            .disabled(model.isBusy)

            Button {
                model.saveCheckpoint()
            } label: {
                Label("Save", systemImage: "square.and.arrow.down")
            }
            .disabled(model.scan == nil || model.isBusy)
        }
    }
}

// MARK: - Sidebar (saved checkpoints)

private struct SidebarView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        List {
            Section("Saved scans") {
                if model.savedScans.isEmpty {
                    Text("No checkpoints yet.\nScan, then Save.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(model.savedScans) { s in
                    Button {
                        model.loadCheckpoint(s)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.name).lineLimit(1)
                            Text("\(s.groups.count) groups · \(s.approvedCount) approved · \(s.appliedCount) applied")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Delete", role: .destructive) { model.deleteCheckpoint(s) }
                    }
                }
            }
        }
    }
}

// MARK: - Scan detail (groups + decisions)

private struct ScanDetailView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if let scan = model.scan {
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading) {
                        Text(scan.name).font(.headline)
                        Text("\(scan.groups.count) detected · \(scan.approvedCount) approved · \(scan.appliedCount) applied")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        model.applyApproved()
                    } label: {
                        Label("Apply \(scan.pendingApprovedPlans().count) approved", systemImage: "checkmark.seal")
                    }
                    .disabled(model.isBusy || scan.pendingApprovedPlans().isEmpty)
                }
                .padding()
                Divider()
                if scan.groups.isEmpty {
                    ContentUnavailable("No split albums found", systemImage: "checkmark.circle")
                } else {
                    List {
                        ForEach(scan.groups) { g in
                            GroupRow(groupID: g.id)
                        }
                    }
                }
            }
        } else {
            ContentUnavailable("Scan your library to begin", systemImage: "magnifyingglass")
        }
    }
}

private struct GroupRow: View {
    @EnvironmentObject var model: AppModel
    let groupID: UUID

    private var binding: Binding<ScanGroup>? {
        guard let i = model.scan?.groups.firstIndex(where: { $0.id == groupID }) else { return nil }
        return Binding(
            get: { model.scan!.groups[i] },
            set: { model.scan!.groups[i] = $0 }
        )
    }

    var body: some View {
        if let g = binding {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    ConfidenceBadge(value: g.wrappedValue.group.confidence)
                    if g.wrappedValue.group.hasSortDivergence {
                        Label("Sort split", systemImage: "textformat.abc")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.purple.opacity(0.2), in: Capsule())
                            .foregroundStyle(.purple)
                            .help("Fragments disagree on Sort Album / Sort Album Artist. Merging will unify these hidden Sorting fields to the base value.")
                    }
                    if let comp = g.wrappedValue.group.suggestedCompilation {
                        Label("Compilation", systemImage: "person.3")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.teal.opacity(0.2), in: Capsule())
                            .foregroundStyle(.teal)
                            .help("Tracks disagree on the compilation flag. Merging will set compilation = \(comp) on all tracks.")
                    }
                    if g.wrappedValue.group.isStreamed {
                        Label("Streamed", systemImage: "cloud")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.orange.opacity(0.2), in: Capsule())
                            .foregroundStyle(.orange)
                            .help("\(g.wrappedValue.group.streamedTrackCount) of \(g.wrappedValue.group.totalTrackCount) tracks are Apple Music streams. Music groups these by catalog album, so a tag merge may not visually regroup them until they're downloaded.")
                    }
                    Text(g.wrappedValue.group.suggestedAlbumArtist)
                        .font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    if g.wrappedValue.isApplied {
                        Label("Applied", systemImage: "checkmark.seal.fill").foregroundStyle(.green).font(.caption)
                        Button {
                            model.undoGroup(groupID)
                        } label: {
                            Label("Undo", systemImage: "arrow.uturn.backward")
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .disabled(model.isBusy || g.wrappedValue.undo == nil)
                    } else {
                        DecisionControl(decision: g.decision)
                    }
                }

                HStack(spacing: 12) {
                    LabeledField(label: "Album", text: Binding(
                        get: { g.wrappedValue.editedAlbum ?? g.wrappedValue.group.suggestedAlbum },
                        set: { g.wrappedValue.editedAlbum = $0 }
                    ))
                    LabeledField(label: "Album Artist", text: Binding(
                        get: { g.wrappedValue.editedAlbumArtist ?? g.wrappedValue.group.suggestedAlbumArtist },
                        set: { g.wrappedValue.editedAlbumArtist = $0 }
                    ))
                }

                ForEach(Array(g.wrappedValue.group.clusters.enumerated()), id: \.offset) { _, c in
                    HStack {
                        Image(systemName: "arrow.triangle.merge").foregroundStyle(.tertiary)
                        Text("“\(c.displayAlbum)”").font(.callout)
                        Text("· \(c.trackCount) tracks").font(.caption).foregroundStyle(.secondary)
                        if g.wrappedValue.group.hasSortDivergence {
                            Text("· Sort Album: \(c.displaySortAlbum.isEmpty ? "—" : "“\(c.displaySortAlbum)”")")
                                .font(.caption).foregroundStyle(.purple)
                        }
                    }
                }
                if g.wrappedValue.group.hasSortDivergence {
                    SortStrategyControl(group: g)
                }
                if let comp = g.wrappedValue.group.suggestedCompilation {
                    Text("→ will set compilation = \(comp ? "true" : "false") on all \(g.wrappedValue.group.totalTrackCount) tracks")
                        .font(.caption).foregroundStyle(.teal)
                }
                if g.wrappedValue.group.isStreamed {
                    Text("⚠︎ \(g.wrappedValue.group.streamedTrackCount)/\(g.wrappedValue.group.totalTrackCount) tracks are Apple Music streams (group by catalog album)")
                        .font(.caption).foregroundStyle(.orange)
                    Toggle(isOn: g.effectiveStreamedRegroup) {
                        Text("Regroup via compilation flag (files the album under “Compilations”)")
                            .font(.caption)
                    }
                    .toggleStyle(.checkbox)
                    .disabled(g.wrappedValue.isApplied)
                    .help("Apple Music streams only regroup when marked as a compilation. On = set compilation=true so the tiles merge; off = write tags only (tiles may stay split).")
                }

                if let messages = model.groupFailures[groupID], !messages.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(messages, id: \.self) { msg in
                            Label(friendlyFailure(msg), systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(6)
                    .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                }
            }
            .padding(.vertical, 6)
            .opacity(g.wrappedValue.decision == .rejected ? 0.45 : 1)
        }
    }
}

/// Turn a raw Music/AppleScript error into a human explanation, falling back to
/// the original text so nothing is hidden.
func friendlyFailure(_ raw: String) -> String {
    let lower = raw.lowercased()
    if lower.contains("-54") || lower.contains("file permission") {
        return "Music blocked the edit (error -54). These are usually Apple Music tracks that are “no longer available” — they can't be edited. \(raw)"
    }
    if lower.contains("track not found") {
        return "Track no longer in the library. \(raw)"
    }
    return raw
}

// MARK: - Small components

private struct SortStrategyControl: View {
    @Binding var group: ScanGroup

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "textformat.abc").foregroundStyle(.purple).font(.caption)
            Picker("Sort", selection: $group.effectiveSortStrategy) {
                ForEach(SortStrategy.allCases, id: \.self) { strategy in
                    Text(strategy.label).tag(strategy)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 170)
            .disabled(group.isApplied)
            .help(group.effectiveSortStrategy.detail)
            Text(preview).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var preview: String {
        let n = group.group.totalTrackCount
        switch group.targetSortValues.album {
        case nil: return "Sorting fields left unchanged"
        case let v? where v.isEmpty: return "Sort Album cleared on all \(n) tracks"
        case let v?: return "Sort Album → “\(v)” on all \(n) tracks"
        }
    }
}

private struct DecisionControl: View {
    @Binding var decision: MergeDecision
    var body: some View {
        Picker("", selection: $decision) {
            Image(systemName: "checkmark").tag(MergeDecision.approved)
            Image(systemName: "questionmark").tag(MergeDecision.pending)
            Image(systemName: "xmark").tag(MergeDecision.rejected)
        }
        .pickerStyle(.segmented)
        .frame(width: 120)
    }
}

private struct ConfidenceBadge: View {
    let value: Double
    var body: some View {
        Text("\(Int(value * 100))%")
            .font(.caption.bold())
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.2), in: Capsule())
            .foregroundStyle(color)
    }
    private var color: Color { value >= 0.8 ? .green : value >= 0.6 ? .orange : .red }
}

private struct LabeledField: View {
    let label: String
    @Binding var text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            TextField(label, text: $text).textFieldStyle(.roundedBorder)
        }
    }
}

private struct StatusBar: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        HStack {
            if model.isBusy { ProgressView().controlSize(.small) }
            Text(model.status).font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(8)
        .background(.thinMaterial)
    }
}

/// Minimal stand-in for `ContentUnavailableView` (available macOS 14+) so the app
/// builds on macOS 13 too.
private struct ContentUnavailable: View {
    let title: String
    let systemImage: String
    init(_ title: String, systemImage: String) { self.title = title; self.systemImage = systemImage }
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage).font(.system(size: 40)).foregroundStyle(.tertiary)
            Text(title).font(.title3).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
