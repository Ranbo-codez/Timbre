import SwiftUI

/// A full-width button for the update box and the Updates page.
struct PillButton: View {
    let title: String
    var prominent = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).frame(height: 26)
                .foregroundStyle(prominent ? Color.white : Color.primary)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(prominent ? Color.accentColor : Color.primary.opacity(0.1)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

/// Download progress, drawn (not a ProgressView) so it also renders in README images.
struct UpdateProgressBar: View {
    let fraction: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(Color.accentColor).frame(width: max(6, g.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 5)
    }
}

extension Updater.Phase {
    /// What an install is doing, for the panel.
    var installText: String? {
        switch self {
        case .downloading(let f): return "Downloading… \(Int((f * 100).rounded()))%"
        case .verifying: return "Checking the download…"
        case .installing: return "Installing…"
        case .restarting: return "Restarting Timbre…"
        default: return nil
        }
    }
    var installFraction: Double {
        switch self {
        case .downloading(let f): return f * 0.8
        case .verifying: return 0.85
        case .installing: return 0.93
        case .restarting: return 1
        default: return 0
        }
    }
}

/// "Update available" at the top of the panel, with Ignore and Install.
struct UpdateCard: View {
    @ObservedObject var model: Model

    var body: some View {
        let working = model.updateWorking
        let release = working.flatMap { v in model.releases.first { $0.version == v } } ?? model.availableUpdate
        let version = release?.version ?? working
        let goingBack = version.map { $0 < model.currentVersion } ?? false
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: goingBack ? "arrow.uturn.backward.circle.fill" : "arrow.down.circle.fill")
                    .font(.system(size: 24)).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(working == nil ? "Update available" : goingBack ? "Going back to \(version?.description ?? "")" : "Updating Timbre")
                        .font(.system(size: 13, weight: .semibold))
                    Button { model.page = .updates } label: {
                        (Text("Timbre \(version?.description ?? "") · you have \(model.currentVersion.description)  ")
                            + Text("What's new").foregroundColor(.accentColor))
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            if working != nil, let text = model.updatePhase.installText {
                UpdateProgressBar(fraction: model.updatePhase.installFraction)
                Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
            } else if working != nil, case .failed(let message) = model.updatePhase {
                Text(message).font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    PillButton(title: "Dismiss") { model.dismissUpdateError() }
                    if let release { PillButton(title: "Try Again", prominent: true) { model.installUpdate(release) } }
                }
            } else {
                HStack(spacing: 8) {
                    PillButton(title: "Ignore") { model.ignoreUpdate() }
                    if let release { PillButton(title: "Install", prominent: true) { model.installUpdate(release) } }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        .padding(.horizontal, 10).padding(.bottom, 8)
    }
}

final class UpdatesPageState: ObservableObject {
    @Published var expanded: String?
}

/// Options › Updates: the current version, the switches, and every version to install.
struct UpdatesPage: View {
    @ObservedObject var model: Model
    @StateObject private var state: UpdatesPageState

    init(model: Model, expanded: String? = nil) {
        self.model = model
        let s = UpdatesPageState()
        s.expanded = expanded
        _state = StateObject(wrappedValue: s)
    }

    var body: some View {
        let s = model.settings
        let busy = model.updatePhase.isBusy
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: "Updates") { model.page = .options }
            VStack(alignment: .leading, spacing: 2) {
                Text("Timbre \(model.currentVersion.description)").font(.system(size: 13, weight: .semibold))
                Text(statusText).font(.system(size: 11))
                    .foregroundStyle(isFailedCheck ? Color.orange : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 6)

            if model.updateWorking != nil, let text = model.updatePhase.installText {
                VStack(alignment: .leading, spacing: 4) {
                    UpdateProgressBar(fraction: model.updatePhase.installFraction)
                    Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16).padding(.bottom, 6)
            }
            HStack(spacing: 8) {
                PillButton(title: model.updatePhase == .checking ? "Checking…" : "Check Now",
                           enabled: s.checkForUpdates && !busy) { model.checkForUpdates() }
                if let update = model.availableUpdate {
                    PillButton(title: "Install \(update.version.description)", prominent: true, enabled: !busy) { model.installUpdate(update) }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 8)

            PanelDivider()
            SettingSwitch(title: "Check for updates",
                          subtitle: s.checkForUpdates ? "Asks GitHub for new versions every few hours"
                                                      : "Off: Timbre never connects to the internet",
                          isOn: s.checkForUpdates) { v in model.updateSettings { $0.checkForUpdates = v } }
            if s.checkForUpdates {
                SettingSwitch(title: "Show “Update available” in the panel", isOn: s.showUpdateNotice) { v in
                    model.updateSettings { $0.showUpdateNotice = v }
                }
                SettingSwitch(title: "Install updates automatically",
                              subtitle: "When you're away from the Mac. Timbre restarts in a second or two.",
                              isOn: s.autoInstallUpdates) { v in model.updateSettings { $0.autoInstallUpdates = v } }
            }

            PanelDivider()
            SectionTitle(text: "All Versions")
            if model.releases.isEmpty {
                Text(s.checkForUpdates ? "Check for updates to see every version." : "Turn on Check for updates to see every version.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.bottom, 4)
            }
            ForEach(model.releases) { r in
                VersionRow(model: model, release: r, latest: r.id == model.releases.first?.id,
                           expanded: state.expanded == r.id, busy: busy) {
                    withAnimation(.easeOut(duration: 0.15)) { state.expanded = state.expanded == r.id ? nil : r.id }
                }
            }
            Text("Every version is checked before it's installed: it must be signed with Timbre's release key, and the app inside must be Timbre with an intact code signature.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 2)
            HoverRow(action: { NSWorkspace.shared.open(ReleaseFeed.page) }) {
                Text("Releases on GitHub…").font(.system(size: 13))
            }
        }
    }

    private var isFailedCheck: Bool {
        if case .failed = model.updatePhase, model.updateWorking == nil { return true }
        return false
    }

    private var statusText: String {
        let test = Updater.shared.isTestFeed && !model.isDemo ? " (Test release list from a local file.)" : ""
        return status + test
    }

    private var status: String {
        if !model.settings.checkForUpdates { return "Update checks are off." }
        if case .failed(let message) = model.updatePhase { return message }
        if model.updatePhase == .checking { return "Checking for updates…" }
        if let update = model.availableUpdate { return "Timbre \(update.version.description) is available." }
        if let last = model.lastUpdateCheck {
            let f = RelativeDateTimeFormatter()
            f.unitsStyle = .full
            return "Up to date. Checked \(f.localizedString(for: last, relativeTo: Date()))."
        }
        return "Not checked yet."
    }
}

struct VersionRow: View {
    @ObservedObject var model: Model
    let release: Release
    let latest: Bool
    let expanded: Bool
    let busy: Bool
    let toggle: () -> Void

    var body: some View {
        let isCurrent = release.version == model.currentVersion
        VStack(alignment: .leading, spacing: 0) {
            HoverRow(action: toggle) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).opacity(isCurrent ? 1 : 0)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(release.version.description).font(.system(size: 13, weight: isCurrent ? .semibold : .regular))
                            if latest { Tag(text: "Latest") }
                            if isCurrent { Tag(text: "Installed") }
                        }
                        if let date = release.published {
                            Text(date.formatted(date: .abbreviated, time: .omitted)).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }
            }
            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    let lines = Self.summary(release.notes)
                    if !lines.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(lines.indices, id: \.self) { i in
                                Text("• " + lines[i]).font(.system(size: 11)).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    if !isCurrent {
                        if !release.isCheckable {
                            Text("Timbre has no way to check this version, so it won't install it.")
                                .font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        } else {
                            if release.version < model.currentVersion && !release.canUpdateItself {
                                Text("\(release.version.description) can't update itself. To come back to a newer version later, download it from GitHub.")
                                    .font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                            }
                            PillButton(title: release.version > model.currentVersion ? "Install \(release.version.description)"
                                                                                       : "Go Back to \(release.version.description)",
                                       prominent: release.version > model.currentVersion, enabled: !busy) {
                                model.installUpdate(release)
                            }
                        }
                    }
                }
                .padding(.leading, 36).padding(.trailing, 16).padding(.bottom, 8)
            }
        }
    }

    /// The first few points of a release's notes, as plain text.
    static func summary(_ notes: String, limit: Int = 5) -> [String] {
        var out: [String] = []
        for raw in notes.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("SHA-256") || line.lowercased().hasPrefix("apple silicon") { continue }
            if line.hasPrefix("- ") || line.hasPrefix("* ") { line.removeFirst(2) }
            line = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            if line.hasPrefix("Open Timbre.dmg") || line.hasPrefix("Or build it yourself") { break }
            if line.count > 150, let cut = line.prefix(150).lastIndex(of: " ") { line = String(line[..<cut]) + "…" }
            out.append(line)
            if out.count == limit { break }
        }
        return out
    }
}

private struct Tag: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            .padding(.horizontal, 5).padding(.vertical, 1.5)
            .background(Capsule().fill(Color.primary.opacity(0.1)))
    }
}
