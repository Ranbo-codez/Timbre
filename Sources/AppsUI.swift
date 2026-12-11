import AppKit
import SwiftUI

/// One app's volume: its icon (click to mute), its name, and a slider.
struct AppRow: View {
    @ObservedObject var model: Model
    let app: AudioApp
    var compact = false
    @Environment(\.theme) private var theme

    var body: some View {
        let volume = model.appVolumes[app.id] ?? 1
        let muted = model.appMuted.contains(app.id)
        HStack(spacing: 8) {
            Button { model.setAppMuted(app.id, !muted) } label: {
                ZStack(alignment: .bottomTrailing) {
                    Group {
                        if let icon = model.isDemo ? Self.demoIcon(app.id) : app.icon {
                            Image(nsImage: icon).resizable().interpolation(.high)
                        } else {
                            Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: compact ? 20 : 24, height: compact ? 20 : 24)
                    .saturation(muted ? 0 : 1).opacity(muted ? 0.55 : 1)
                    if muted {
                        Image(systemName: "speaker.slash.fill").font(.system(size: 7, weight: .bold)).foregroundStyle(.white)
                            .padding(2).background(Circle().fill(Color.red))
                            .offset(x: 3, y: 3)
                    }
                }
            }
            .buttonStyle(.plain)
            .help(muted ? "Unmute \(app.name)" : "Mute \(app.name)")
            .accessibilityLabel(muted ? "Unmute \(app.name)" : "Mute \(app.name)")
            VStack(alignment: .leading, spacing: compact ? 0 : 2) {
                HStack(spacing: 4) {
                    Text(app.name).tfont(compact ? 11.5 : 12.5).lineLimit(1)
                    if app.isPlaying && !compact {
                        Image(systemName: "waveform").font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if !compact || model.settings.showPercentages {
                        Text(muted ? "Muted" : "\(Int((volume * 100).rounded()))%").tfont(10.5, mono: true).foregroundStyle(.secondary)
                    }
                }
                PanelSlider(value: muted ? 0 : volume, onChange: { model.setAppVolume(app.id, $0) },
                            leading: "", trailing: "", compact: true)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, compact ? 2 : 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(app.name) volume")
    }

    /// Icons for the README pictures: apps that come with every Mac.
    static func demoIcon(_ id: String) -> NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }
}

/// Home page: the apps playing now, each with its own volume.
struct AppsSection: View {
    @ObservedObject var model: Model
    static let maxRows = 4

    var body: some View {
        let shown = model.shownApps
        VStack(alignment: .leading, spacing: 0) {
            HeaderRow(title: "Apps", subtitle: subtitle(shown)) { model.page = .apps }
            ForEach(shown.prefix(Self.maxRows)) { app in
                AppRow(model: model, app: app, compact: true)
            }
            if shown.count > Self.maxRows {
                Button { model.page = .apps } label: {
                    Text("\(shown.count - Self.maxRows) more…").tfont(11).foregroundStyle(.secondary)
                        .padding(.horizontal, 16).padding(.vertical, 3)
                }
                .buttonStyle(.plain)
            }
            if !model.adjustedApps.isEmpty, case .failed(let why) = model.engineState, !model.sound.isActive {
                EngineProblem(model: model, why: why)
            }
        }
        .padding(.bottom, shown.isEmpty ? 0 : 4)
    }

    private func subtitle(_ shown: [AudioApp]) -> String {
        let quieter = model.adjustedApps.count
        if shown.isEmpty { return quieter > 0 ? "\(quieter) with a volume of their own" : "A volume for each app" }
        let playing = shown.filter(\.isPlaying).count
        return playing == 0 ? "Nothing playing" : (playing == 1 ? "1 playing" : "\(playing) playing")
    }
}

/// Main page › Apps: every app that uses sound, with its own volume.
struct AppsPage: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: "Apps") { model.page = .main }
            if model.apps.isEmpty {
                Note("No app is using sound right now. Apps show up here once they play something.")
            } else {
                ForEach(model.apps.sorted { ($0.isPlaying ? 0 : 1, $0.name) < ($1.isPlaying ? 0 : 1, $1.name) }) { app in
                    AppRow(model: model, app: app)
                }
            }
            if !model.adjustedApps.isEmpty, case .failed(let why) = model.engineState {
                EngineProblem(model: model, why: why)
            }
            PanelDivider().padding(.top, 6)
            Text("Turn an app down and it stays that way, even after it quits. Click an app's icon to mute it. Your Mac's volume still sets the level for everything.")
                .tfont(11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16).padding(.vertical, 6)
            if !model.appVolumes.isEmpty || !model.appMuted.isEmpty {
                HoverRow(action: { model.resetApps() }) { Text("Set Every App to Full Volume").tfont(13) }
            }
        }
    }
}
