import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var engine: FinderEngine

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    statusCard
                    ringButton
                    sonarCard
                    backgroundCard
                    howToCard
                    shortcutsCard
                    statusFooter
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("AirPing")
            .onOpenURL { url in engine.handle(url: url) }
            .onAppear { engine.onAppear() }
        }
    }

    // MARK: Status
    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: engine.airPodsConnected ? "airpodspro" : "airpods")
                    .font(.system(size: 38))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(engine.airPodsConnected ? Color.accentColor : Color.secondary)
                    .frame(width: 52, height: 52)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(engine.airPodsConnected ? "AirPods connected" : "No AirPods connected")
                        .font(.headline)
                    Text(engine.airPodsConnected
                         ? (engine.airPodsName ?? "Bluetooth audio")
                         : "Put in your AirPods to begin")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Divider()
            Toggle(isOn: Binding(
                get: { engine.isArmed },
                set: { engine.setArmed($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("AirPods trigger armed")
                        .font(.headline)
                    Text(engine.isArmed
                         ? "Listening for a stem press in the background"
                         : "Turn on to listen for stem presses")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Color.accentColor)
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: Ring
    private var ringButton: some View {
        Button {
            engine.ringNow()
        } label: {
            Label(engine.isRinging ? "Stop Ringing" : "Ring My iPhone",
                  systemImage: engine.isRinging ? "bell.slash.fill" : "bell.fill")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 30)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .tint(engine.isRinging ? Color.red : Color.accentColor)
        .accessibilityHint(engine.isRinging
                           ? "Stops the alarm."
                           : "Plays a loud siren on the speaker, flashes the torch and vibrates this iPhone.")
    }

    // MARK: Sonar
    private var sonarCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                Text("Hot / cold sonar")
                    .font(.headline)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { engine.sonarEnabled },
                    set: { engine.setSonar($0) }
                ))
                .labelsHidden()
                .tint(Color.accentColor)
                .accessibilityLabel("Hot or cold sonar")
            }
            if engine.sonarEnabled {
                VStack(alignment: .leading, spacing: 10) {
                    Text(proximityLabel)
                        .font(.title2.weight(.semibold))
                    ProgressView(value: engine.proximity)
                        .tint(proximityColor)
                        .accessibilityLabel("Closeness")
                        .accessibilityValue(proximityLabel)
                    HStack {
                        Text(engine.scanState)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let rssi = engine.rssi {
                            Text("\(rssi) dBm")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let meters = engine.distanceMeters, let name = engine.detectedName {
                        Text("≈ \(formattedDistance(meters)) · \(name)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Text("Ticks play in your AirPods and speed up as you get closer to this iPhone. Most reliable while AirPing is on screen.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Sweep the room with your AirPods in. AirPing listens for their Bluetooth signal and turns it into faster ticks as you near this iPhone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var proximityLabel: String {
        guard engine.rssi != nil else { return "Searching for signal…" }
        switch engine.proximity {
        case 0.75...: return "Very close"
        case 0.5..<0.75: return "Close"
        case 0.25..<0.5: return "Getting warmer"
        default: return "Far"
        }
    }

    private var proximityColor: Color {
        switch engine.proximity {
        case 0.75...: return .green
        case 0.5..<0.75: return .mint
        case 0.25..<0.5: return .orange
        default: return .secondary
        }
    }

    private func formattedDistance(_ meters: Double) -> String {
        if meters < 10 { return String(format: "%.1f m", meters) }
        return String(format: "%.0f m", meters)
    }

    // MARK: Background & Siri trigger
    private var backgroundCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Background & Siri trigger")
                .font(.headline)
            Toggle(isOn: Binding(
                get: { engine.autoArmOnBackground },
                set: { engine.setAutoArmOnBackground($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Auto-arm when leaving the app")
                        .font(.subheadline.weight(.semibold))
                    Text("Locks or switching apps arms the AirPods trigger. This takes over Now Playing — turn off for normal media use.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Color.accentColor)
            Toggle(isOn: Binding(
                get: { engine.restoreArmedOnLaunch },
                set: { engine.setRestoreArmedOnLaunch($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Restore armed state after relaunch")
                        .font(.subheadline.weight(.semibold))
                    Text("If AirPing was armed when it last ran, arm again when it reopens.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Color.accentColor)
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text(engine.loopbackStatus)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Text("While AirPing is alive, a Shortcut can trigger it without launching the app: GET http://127.0.0.1:8765/ring, /stop, /found, /lost or /status. Loopback only — nothing outside this iPhone can reach it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: How-to
    private var howToCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How to use it")
                .font(.headline)
            tip(icon: "1.circle.fill",
                text: "Arm AirPing with the switch above, or run the Siri shortcut (see below). Once armed, you can lock the phone or switch apps — the trigger keeps listening in the background.")
            tip(icon: "2.circle.fill",
                text: "With your AirPods connected, press the stem once, twice or three times: play/pause, next and previous all ring the iPhone.")
            tip(icon: "3.circle.fill",
                text: "The iPhone plays a loud siren from its speaker, flashes the torch and vibrates. Press your AirPods again to silence it.")
            tip(icon: "4.circle.fill",
                text: "For hot/cold sonar, turn on the toggle while the phone is at hand, then walk around listening to the ticks in your AirPods.")
            Text("Works within AirPods Bluetooth range (about 10 m). It does not use Apple's Find My network or UWB precision finding.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: Shortcuts
    private var shortcutsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Siri & Shortcuts")
                .font(.headline)
            Text("In Shortcuts, use LiveContainer's “Launch App” action and pass the command in open-url. The app stays unarmed until a shortcut or the switch arms it, so AirPods clicks keep controlling your music normally.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            commandRow("Lost mode (arm + sonar)", "airping://lost")
            commandRow("Found (stop + disarm)", "airping://found")
            commandRow("Ring now", "airping://ring")
            commandRow("Stop ringing", "airping://stop")
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func commandRow(_ title: String, _ command: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            Text(command)
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }

    private func tip(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Status footer
    private var statusFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("Last event", value: engine.lastEvent)
            LabeledContent("Audio route", value: engine.routeDescription)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

#Preview {
    ContentView()
        .environmentObject(FinderEngine())
}
