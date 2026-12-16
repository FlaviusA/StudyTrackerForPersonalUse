import SwiftUI

struct PomodoroView: View {
    @EnvironmentObject var pomo: PomodoroModel
    @EnvironmentObject var store: Store

    var body: some View {
        HStack(alignment: .top, spacing: 30) {
            timerColumn.frame(maxWidth: .infinity)
            settings.frame(width: 340)
        }
        .padding(24)
        .navigationTitle("Pomodoro")
    }

    private var timerColumn: some View {
        VStack(spacing: 22) {
            Text(pomo.phase.rawValue).font(.title2.bold()).foregroundStyle(pomo.phase.color)
            PomodoroRing(clock: pomo.clock, phase: pomo.phase, total: pomo.phaseTotal)
                .frame(width: 260, height: 260)

            HStack(spacing: 12) {
                Button { pomo.running ? pomo.pause() : pomo.start() } label: {
                    Label(pomo.running ? "Pause" : "Start", systemImage: pomo.running ? "pause.fill" : "play.fill")
                        .frame(width: 90)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                Button { pomo.reset() } label: { Label("Reset", systemImage: "arrow.counterclockwise") }
                    .controlSize(.large)
                Button { pomo.skip() } label: { Label("Skip", systemImage: "forward.end.fill") }
                    .controlSize(.large)
            }

            if pomo.phase == .focus {
                LogSoFarButton(pomo: pomo, clock: pomo.clock).controlSize(.large)
            }
            if let msg = pomo.lastLogged {
                Label(msg, systemImage: "checkmark.circle.fill").font(.callout).foregroundStyle(.green)
            }

            if pomo.ringing {
                Button { pomo.stopSound() } label: { Label("Stop alarm", systemImage: "bell.slash.fill") }
                    .buttonStyle(.borderedProminent).tint(.orange).controlSize(.large)
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 8) {
                ForEach(0..<max(pomo.cycles, 1), id: \.self) { i in
                    Circle()
                        .fill(i < pomo.completedFocus % max(pomo.cycles, 1) ||
                              (pomo.completedFocus > 0 && pomo.completedFocus % max(pomo.cycles, 1) == 0 && pomo.phase == .longBreak)
                              ? Color.red : Color.secondary.opacity(0.25))
                        .frame(width: 12, height: 12)
                }
            }
            Text("\(pomo.completedFocus) focus session\(pomo.completedFocus == 1 ? "" : "s") completed")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var settings: some View {
        Form {
            SwiftUI.Section("Durations") {
                LabeledContent("Focus") { DurationPicker(seconds: $pomo.focusSec) }
                LabeledContent("Short break") { DurationPicker(seconds: $pomo.shortSec) }
                LabeledContent("Long break") { DurationPicker(seconds: $pomo.longSec) }
                Stepper("Long break every \(pomo.cycles) sessions", value: $pomo.cycles, in: 2...10)
                Toggle("Auto-start next phase", isOn: $pomo.autoStart)
            }
            SwiftUI.Section("Study log") {
                Toggle("Log finished focus sessions", isOn: $pomo.logToStudy)
                HStack {
                    TextField("Subject", text: $pomo.subject)
                    if !store.knownSubjects.isEmpty {
                        Menu {
                            ForEach(store.knownSubjects, id: \.self) { s in Button(s) { pomo.subject = s } }
                        } label: { Image(systemName: "list.bullet") }
                        .menuStyle(.borderlessButton).frame(width: 30)
                    }
                }
            }
            SwiftUI.Section("Alarm sound") {
                Picker("Sound", selection: $pomo.soundID) {
                    if !PomodoroModel.ringtones.isEmpty {
                        SwiftUI.Section("Ringtones (longer)") {
                            ForEach(PomodoroModel.ringtones, id: \.id) { Text($0.name).tag($0.id) }
                        }
                    }
                    if !PomodoroModel.alertTones.isEmpty {
                        SwiftUI.Section("Alert tones") {
                            ForEach(PomodoroModel.alertTones, id: \.id) { Text($0.name).tag($0.id) }
                        }
                    }
                    SwiftUI.Section("macOS sounds") {
                        ForEach(pomo.systemSoundOptions, id: \.id) { Text($0.name).tag($0.id) }
                    }
                    if !pomo.customSounds.isEmpty {
                        SwiftUI.Section("My sounds") {
                            ForEach(pomo.customSoundOptions, id: \.id) { Text($0.name).tag($0.id) }
                        }
                    }
                }
                Picker("Keep ringing", selection: $pomo.ringMode) {
                    ForEach(PomodoroModel.RingMode.allCases) { Text($0.label).tag($0) }
                }
                if pomo.ringMode == .timed {
                    LabeledContent("Ring for") { DurationPicker(seconds: $pomo.ringTime, showHours: false) }
                }
                HStack {
                    Button { pomo.playSelected() } label: { Label("Preview", systemImage: "speaker.wave.2.fill") }
                    Button { pomo.stopSound() } label: { Label("Stop", systemImage: "stop.fill") }
                }
                HStack {
                    Button { pomo.uploadSound() } label: { Label("Upload my own…", systemImage: "square.and.arrow.up") }
                    if pomo.soundID.hasPrefix("custom:") {
                        Button(role: .destructive) { pomo.removeSelectedCustom() } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// The ring and the time left. Its own view observing only the clock, so the once-a-second tick redraws
/// just this and not the rest of the Pomodoro screen.
/// "Log 18m 32s": ends the focus session early and logs what's done. Watches the clock so the time stays current.
struct LogSoFarButton: View {
    @ObservedObject var pomo: PomodoroModel
    @ObservedObject var clock: PomodoroClock

    var body: some View {
        let done = max(Int(pomo.phaseTotal - clock.remaining), 0)
        Button { pomo.logFocusSoFar() } label: {
            Label(done > 0 ? "Log \(formatDuration(done)) & stop" : "Log time so far", systemImage: "square.and.arrow.down")
        }
        .disabled(done == 0)
        .help("Stop now and add the focus time you've done to the Study Log under the subject below. It doesn't count as a finished session.")
    }
}

struct PomodoroRing: View {
    @ObservedObject var clock: PomodoroClock
    let phase: PomodoroPhase
    let total: TimeInterval

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 14)
            Circle().trim(from: 0, to: clock.progress(of: total))
                .stroke(phase.color, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // No animation: a new one every tick kept SwiftUI redrawing at the screen's refresh rate.
            Text(clock.text).font(.system(size: 56, weight: .semibold, design: .rounded)).monospacedDigit()
        }
    }
}
