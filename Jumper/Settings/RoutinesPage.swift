import AppKit
import ServiceManagement
import SwiftUI

/// Settings → Routines: missed-run policy, routine list with live status and
/// inline schedule editor, file import, and prompt creation with retry.
struct RoutinesPage: View {
    @ObservedObject var controller: LauncherController
    @ObservedObject var navigation: SettingsNavigation
    @State private var openID: String? = RoutinesPage.debugOpenRoutine
    @State private var problem: String?
    @State private var addProblem: String?
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?
    @StateObject private var maker = RoutinesMake()

    /// Debug: `JUMPER_SETTINGS_ROUTINE` opens Settings with that routine expanded.
    private static var debugOpenRoutine: String? {
        #if DEBUG
        return ProcessInfo.processInfo.environment["JUMPER_SETTINGS_ROUTINE"]
        #else
        return nil
        #endif
    }

    private var routines: [Action] {
        _ = controller.actionsVersion
        _ = controller.routinesVersion
        return controller.store.routines
    }

    private var hidden: [ActionProblem] {
        _ = controller.actionsVersion
        return controller.store.problems(for: .routine)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PageTitle(text: L("Routines"), symbol: "arrow.triangle.2.circlepath")

            if !opensAtLogin {
                VStack(alignment: .leading, spacing: 6) {
                    FixableWarning(
                        text: L("Routines only run while Jumper is open. Turn on Launch at login so they keep running after a restart."),
                        buttonTitle: L("Turn on")
                    ) {
                        enableLaunchAtLogin()
                    }
                    if let loginProblem {
                        Footnote(text: loginProblem, color: Tint.settingsError)
                    }
                }
            }

            makePanel

            Panel {
                VStack(alignment: .leading, spacing: 8) {
                    LabeledLine(title: L("Missed runs")) {
                        Picker(L("Missed runs"), selection: Binding(
                            get: { controller.config.missedRoutines },
                            set: { policy in controller.updateConfig { $0.missedRoutines = policy } }
                        )) {
                            Text(L("Run once")).tag(MissedRoutinePolicy.runOnce)
                            Text(L("Skip")).tag(MissedRoutinePolicy.skip)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                    Footnote(text: L("Runs missed for over 5 minutes because Jumper was closed or the Mac was asleep. “Run once” runs the latest one once when Jumper is back; “Skip” waits for the next scheduled time."))
                }
            }

            Panel {
                VStack(alignment: .leading, spacing: 10) {
                    if routines.isEmpty {
                        Footnote(text: L("No routines yet. Describe one above, use make, or add a script file."))
                    }
                    ForEach(routines, id: \.id) { routine in
                        VStack(alignment: .leading, spacing: 6) {
                            RoutineLine(
                                routine: routine,
                                state: routineState(for: routine),
                                running: controller.scheduler.isRunning(routine.id),
                                nextRun: controller.scheduler.nextRun(for: routine),
                                open: openID == routine.id,
                                toggle: { openID = openID == routine.id ? nil : routine.id },
                                setEnabled: { enabled in setEnabled(enabled, for: routine) }
                            )
                            if openID == routine.id {
                                RoutineEditor(routine: routine, controller: controller, navigation: navigation) { openID = nil }
                                    .id(routine.id)
                            }
                        }
                    }
                    if !hidden.isEmpty { hiddenList }
                    HStack {
                        Spacer()
                        Button(L("Open routines folder")) {
                            try? FileManager.default.createDirectory(
                                at: controller.store.routinesDirectory, withIntermediateDirectories: true
                            )
                            NSWorkspace.shared.open(controller.store.routinesDirectory)
                        }
                    }
                    .padding(.top, 4)
                    if let problem { Footnote(text: problem, color: Tint.settingsError) }
                }
            }
        }
        .onAppear {
            opensAtLogin = SMAppService.mainApp.status == .enabled
            applyNavigationTarget()
            acknowledgeVisibleFailuresIfShowing()
        }
        .onChange(of: navigation.openRoutineID) { _, _ in
            applyNavigationTarget()
            acknowledgeVisibleFailuresIfShowing()
        }
        .onChange(of: navigation.isWindowVisible) { _, _ in
            acknowledgeVisibleFailuresIfShowing()
        }
        .onChange(of: navigation.section) { _, _ in
            acknowledgeVisibleFailuresIfShowing()
        }
        .onChange(of: controller.routinesVersion) { _, _ in
            acknowledgeVisibleFailuresIfShowing()
        }
    }

    private var hiddenList: some View {
        VStack(alignment: .leading, spacing: 8) {
            SeparatorLine(indent: 0).padding(.vertical, 4)
            Text(L("Not shown")).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            ForEach(hidden, id: \.folder) { item in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.folder.lastPathComponent + "/").font(.system(size: 12, design: .monospaced))
                        Footnote(text: item.reason)
                    }
                    Spacer()
                    Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([item.folder]) }
                        .font(.system(size: 11))
                }
            }
        }
    }

    private var makePanel: some View {
        Panel {
            VStack(alignment: .leading, spacing: 8) {
                CreateHeader(title: L("New routine"), detail: L("Describe what to do and when, and AI writes the script and adds it to the list below."))
                HStack {
                    TextField(L("e.g. Tell me the USD rate every morning at 9"), text: $maker.prompt)
                        .textFieldStyle(.roundedBorder)
                        .disabled(maker.busy)
                        .onSubmit(startMake)
                    if maker.busy {
                        Button(L("Cancel")) { maker.cancel() }
                    } else {
                        Button(L("Make routine"), action: startMake)
                            .buttonStyle(.borderedProminent)
                            .disabled(maker.prompt.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if let status = maker.status {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            if maker.busy { ProgressView().controlSize(.small) }
                            Text(status).font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        if let detail = maker.statusDetail, !detail.isEmpty {
                            Text(detail)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .padding(.leading, 20)
                        }
                    }
                }
                if let warning = maker.nameWarning, !warning.isEmpty {
                    Footnote(text: warning, color: .orange)
                }
                if let answer = maker.answer, !answer.isEmpty {
                    Label(answer, systemImage: "sparkle")
                        .font(.system(size: 12))
                        .selectableParagraph()
                }
                if let runError = maker.runError, !runError.isEmpty {
                    Footnote(text: runError, color: Tint.settingsError)
                }
                if let blocked = maker.blockedRoutineID, !controller.hasFullDiskAccess {
                    FullDiskAccessNotice { controller.openFullDiskAccessGuide(blocked) }
                }
                if let error = maker.error {
                    Footnote(text: error.message, color: Tint.settingsError)
                }
                if maker.suggestsSettings {
                    Button(L("Open AI Settings")) { navigation.section = .ai }.controlSize(.small)
                }
                Footnote(text: makeFootnote)
                SeparatorLine(indent: 0).padding(.vertical, 2)
                HStack {
                    Text(L("Already have a script?")).font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Add from file…"), action: addFromFile)
                }
                if let addProblem { Footnote(text: addProblem, color: Tint.settingsError) }
            }
        }
    }

    private var makeFootnote: String {
        guard let provider = controller.providerName else {
            return L("Choose an AI provider in Settings → AI first.")
        }
        if controller.config.autoRunAfterMake {
            return L("Uses %@ (Settings → AI). New routines run once and enable scheduling if they succeed.", provider)
        }
        return L("Uses %@ (Settings → AI). Auto-run is off, so new routines are saved paused without running.", provider)
    }

    private func routineState(for routine: Action) -> RoutineState {
        guard let dir = routine.directory else { return RoutineState() }
        return controller.scheduler.stateStore.loadState(for: dir)
    }

    private func applyNavigationTarget() {
        if let target = navigation.openRoutineID {
            openID = target
            navigation.openRoutineID = nil
        }
    }

    private func acknowledgeVisibleFailuresIfShowing() {
        guard navigation.isWindowVisible && navigation.section == .routines else { return }
        let dirs = controller.store.routines.compactMap(\.directory)
        controller.scheduler.stateStore.acknowledgeAllFailures(in: dirs)
    }

    private func enableLaunchAtLogin() {
        do {
            try SMAppService.mainApp.register()
            opensAtLogin = SMAppService.mainApp.status == .enabled
            loginProblem = nil
        } catch {
            loginProblem = error.localizedDescription
        }
    }

    private func setEnabled(_ enabled: Bool, for routine: Action) {
        guard routine.manifest.schedule != nil else { return }
        var m = routine.manifest
        m.enabled = enabled ? nil : false
        do {
            try controller.store.update(routine, with: m)
            problem = nil
            controller.actionsChanged()
        } catch {
            problem = error.localizedDescription
        }
    }

    private func startMake() {
        maker.start(controller: controller) { routine in openID = routine.id }
    }

    private func addFromFile() {
        let chooser = NSOpenPanel()
        chooser.canChooseFiles = true
        chooser.canChooseDirectories = false
        chooser.allowsMultipleSelection = false
        chooser.message = L("Choose a script. .sh runs with bash, .py with python3, anything else as an executable.")
        NSApp.activate(ignoringOtherApps: true)
        guard chooser.runModal() == .OK, let file = chooser.url else { return }
        let runner: ActionManifest.Runner = switch file.pathExtension.lowercased() {
        case "sh", "bash": .bash
        case "py": .python
        default: .executable
        }
        let stem = file.deletingPathExtension().lastPathComponent
        let baseName = stem.isEmpty ? "routine" : stem
        do {
            let (added, resolved) = try controller.store.addUniqueWithResolution(
                ActionManifest(
                    name: baseName,
                    input: .none,
                    runner: runner,
                    entry: file.path,
                    timeout: ActionManifest.defaultRoutineTimeout,
                    origin: "file",
                    enabled: false,
                    schedule: nil
                ),
                kind: .routine,
                maxLength: 40
            )
            controller.actionsChanged()
            openID = added.id
            let runnable = runner != .executable || FileManager.default.isExecutableFile(atPath: file.path)
            if !runnable {
                addProblem = L("The file is not executable: %@ (chmod +x)", file.path)
            } else {
                addProblem = resolved.conflictWarning
            }
        } catch {
            addProblem = error.localizedDescription
        }
    }
}

/// Prompt creation from Settings → Routines: uses the same `makeAndRun`
/// + runtime-error retry flow as the launcher.
@MainActor
final class RoutinesMake: ObservableObject {
    @Published var prompt = ""
    @Published private(set) var busy = false
    @Published private(set) var status: String?
    @Published private(set) var statusDetail: String?
    @Published private(set) var answer: String?
    @Published private(set) var nameWarning: String?
    @Published private(set) var runError: String?
    @Published private(set) var error: AIError?
    @Published private(set) var suggestsSettings = false
    /// The new routine, when its first run lacked Full Disk Access.
    @Published private(set) var blockedRoutineID: String?

    private var activeMaker: ActionMaker?

    func start(controller: LauncherController, done: @escaping (Action) -> Void) {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        busy = true
        answer = nil
        nameWarning = nil
        runError = nil
        error = nil
        suggestsSettings = false
        blockedRoutineID = nil
        status = ActionMaker.Stage.generating.label
        statusDetail = nil

        let maker = ActionMaker(store: controller.store, config: controller.config)
        activeMaker = maker
        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await maker.makeAndRun(
                    prompt: text,
                    mode: .routineOnly,
                    autoRun: controller.config.autoRunAfterMake,
                    stateStore: controller.scheduler.stateStore,
                    stage: { [weak self] stage in
                        Task { @MainActor [weak self] in
                            guard let self, self.busy else { return }
                            self.status = stage.label
                            self.statusDetail = stage.detail
                        }
                    }
                )
                self.activeMaker = nil
                controller.rememberModel(result.modelID)
                controller.actionsChanged()
                let nextRun = controller.scheduler.nextRun(for: result.action)
                var withoutWarning = result
                withoutWarning.nameWarning = nil
                self.status = L("Added “%@”.", result.action.name)
                self.statusDetail = nil
                self.nameWarning = result.nameWarning
                self.answer = ActionMaker.formattedAnswer(for: withoutWarning, nextRun: nextRun)
                if case .failure(let message) = result.outcome?.kind {
                    let stderr = (result.outcome?.errorOutput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    var parts: [String] = []
                    if !stderr.isEmpty { parts.append(stderr) }
                    parts.append(message)
                    if let note = result.retryNote, !note.isEmpty { parts.append(note) }
                    self.runError = parts.joined(separator: "\n")
                } else if case .cancelled = result.outcome?.kind {
                    self.runError = L("Cancelled.")
                }
                self.suggestsSettings = result.retrySuggestsSettings
                if let outcome = result.outcome, FullDiskAccess.isBlamed(for: outcome) {
                    controller.refreshFullDiskAccess()
                    self.blockedRoutineID = result.action.id
                }
                self.prompt = ""
                done(result.action)
            } catch {
                self.activeMaker = nil
                self.status = nil
                self.statusDetail = nil
                if (error as? AIError) == .cancelled {
                    self.error = nil
                } else {
                    let aiError = (error as? AIError) ?? .failed(controller.config.aiProvider ?? .claude, error.localizedDescription)
                    self.error = aiError
                    self.suggestsSettings = aiError.suggestsSettings
                }
            }
            self.busy = false
        }
    }

    func cancel() {
        activeMaker?.cancel()
    }
}

// MARK: - Routine row

private struct RoutineLine: View {
    let routine: Action
    let state: RoutineState
    let running: Bool
    let nextRun: Date?
    let open: Bool
    let toggle: () -> Void
    let setEnabled: (Bool) -> Void

    private var hasSchedule: Bool { routine.manifest.schedule != nil }
    private var isScheduledOn: Bool { routine.isScheduled }

    private var failureText: String? {
        guard state.lastStatus == .failure else { return nil }
        let ts = state.lastFinishedAt.map { RoutineAlert.formatDateTime($0, calendar: .autoupdatingCurrent) }
        let line = state.lastError ?? state.unseenFailure?.message ?? ""
        switch (ts, line.isEmpty ? nil : line) {
        case let (t?, l?): return "\(t) · \(l)"
        case let (t?, nil): return t
        case let (nil, l?): return l
        default: return nil
        }
    }

    private var statusText: String? {
        if running { return L("Running…") }
        if let nextRun {
            return LauncherController.nextRunLabel(nextRun, now: Date(), calendar: .autoupdatingCurrent)
        }
        if hasSchedule && !routine.isEnabled { return L("Paused") }
        return nil
    }

    var body: some View {
        HStack(spacing: 8) {
            Toggle(L("Enable “%@”", routine.name), isOn: Binding(
                get: { isScheduledOn },
                set: { setEnabled($0) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(!hasSchedule)
            .accessibilityLabel(L("Enable “%@”", routine.name))

            Button(action: toggle) {
                HStack(spacing: 10) {
                    RoutineRing(action: routine, size: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(routine.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            if !routine.aliases.isEmpty {
                                Text(verbatim: routine.aliases.joined(separator: ", "))
                                    .font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
                            }
                        }
                        if let about = routine.manifest.description, !about.isEmpty {
                            Text(about).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        if let failureText {
                            Text(failureText)
                                .font(.system(size: 11))
                                .foregroundStyle(Tint.settingsError)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    if !routine.entryExists {
                        Label(L("Script missing"), systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11)).foregroundStyle(.orange)
                    }
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(routine.manifest.schedule?.summary ?? L("No schedule"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if let statusText {
                            Text(statusText)
                                .font(.system(size: 10))
                                .foregroundStyle(running ? Color.accentColor : Color.secondary)
                                .lineLimit(1)
                        }
                    }
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 8)
                .background(open ? RowHighlight(corner: Metrics.boxCorner) : nil)
                .contentShape(Rectangle())
                .opacity(isScheduledOn || !hasSchedule ? 1 : 0.65)
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? L("Closes the editor") : L("Opens the editor"))
        }
    }
}

// MARK: - Routine editor

private struct RoutineEditor: View {
    enum Mode: Hashable { case none, calendar, interval }
    enum Cadence: Hashable { case daily, everyDays, weekly, monthly, yearly }

    let routine: Action
    @ObservedObject var controller: LauncherController
    @ObservedObject var navigation: SettingsNavigation
    let onDeleted: () -> Void

    @State private var name = ""
    @State private var nameProblem: String?
    @State private var mode = Mode.none
    @State private var cadence = Cadence.daily
    @State private var everyDays = 2
    @State private var weekday = 2
    @State private var month = 1
    @State private var day = 1
    @State private var hour = 9
    @State private var minute = 0
    @State private var intervalDays = 0
    @State private var intervalHours = 1
    @State private var intervalMinutes = 0
    @State private var seconds = ActionManifest.defaultRoutineTimeout
    @State private var saveProblem: String?
    @State private var askDelete = false
    @State private var picking = false
    @State private var loadedFields = false
    @State private var lastOutput: RoutineOutput?

    private var isRunning: Bool {
        _ = controller.routinesVersion
        return controller.scheduler.isRunning(routine.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            field(L("Icon")) {
                Button { picking = true } label: {
                    HStack(spacing: 8) {
                        RoutineRing(action: routine, size: 26)
                        Text(L("Change icon and colour…")).font(.system(size: 12))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Change icon and colour"))
                .popover(isPresented: $picking, arrowEdge: .trailing) {
                    IconColorPicker(icon: routine.manifest.icon, color: routine.manifest.color) { icon, color in
                        saveLook(icon: icon, color: color)
                    }
                }
            }

            HStack(alignment: .firstTextBaseline) {
                Text(L("Name")).font(.system(size: 12)).frame(width: 84, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    TextField(L("Name"), text: $name)
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .onSubmit { _ = saveName() }
                        .onChange(of: name) { _, new in
                            if new.trimmingCharacters(in: .whitespacesAndNewlines) == routine.name {
                                nameProblem = nil
                            }
                        }
                    if let nameProblem {
                        Footnote(text: nameProblem, color: Tint.settingsError)
                    }
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(L("Aliases")).font(.system(size: 12)).frame(width: 84, alignment: .leading)
                AliasField(action: routine, controller: controller, navigation: navigation)
            }

            field(L("Run mode")) {
                Picker(L("Run mode"), selection: $mode) {
                    Text(L("None")).tag(Mode.none)
                    Text(L("Schedule")).tag(Mode.calendar)
                    Text(L("After last run")).tag(Mode.interval)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .onChange(of: mode) { _, _ in if loadedFields { saveSettings() } }
            }

            if mode == .calendar {
                calendarControls
            } else if mode == .interval {
                intervalControls
            } else {
                Footnote(text: L("Pick a schedule to enable automatic runs."))
            }

            field(L("Time limit")) {
                Stepper(value: $seconds, in: 1...3600, step: 5) {
                    Text(L("%d seconds", seconds)).monospacedDigit()
                }
                .onChange(of: seconds) { _, _ in if loadedFields { saveSettings() } }
            }

            SeparatorLine(indent: 0)

            lastResultSection

            if let entry = routine.entryURL {
                Text(verbatim: entry.path)
                    .lineLimit(2)
                    .textSelection(.enabled)
                    .pathText()
            }
            if let prompt = routine.manifest.prompt, !prompt.isEmpty {
                Footnote(text: L("Prompt: %@", prompt))
            }
            HStack {
                Button(L("Open code")) { if let url = routine.entryURL { CodeOpener.open(url) } }
                    .disabled(!routine.entryExists)
                Button(L("Show in Finder")) {
                    let target = routine.entryExists ? routine.entryURL : routine.directory
                    if let target { NSWorkspace.shared.activateFileViewerSelecting([target]) }
                }
                Spacer()
                Button(L("Delete…"), role: .destructive) { askDelete = true }
            }
            if let saveProblem { Footnote(text: saveProblem, color: Tint.settingsError) }
        }
        .padding(12)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: Metrics.boxCorner))
        .onAppear {
            loadFields()
            reloadOutput()
        }
        .onChange(of: controller.routinesVersion) { _, _ in reloadOutput() }
        .onChange(of: routine.manifest.name) { _, new in
            name = new
            nameProblem = nil
        }
        .onChange(of: routine.manifest.schedule) { _, _ in loadScheduleFields() }
        .onChange(of: routine.manifest.timeout) { _, new in
            loadedFields = false
            seconds = new ?? ActionManifest.defaultRoutineTimeout
            loadedFields = true
        }
        .onChange(of: navigation.closeCount) { _, _ in
            saveSettings()
            if !saveName() {
                name = routine.name
                nameProblem = nil
            }
        }
        .onDisappear {
            saveSettings()
            _ = saveName()
        }
        .alert(L("Delete “%@”?", routine.name), isPresented: $askDelete) {
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Delete"), role: .destructive) {
                try? controller.store.delete(routine)
                controller.actionsChanged()
                onDeleted()
            }
        } message: {
            let inside = routine.entryURL?.path.hasPrefix(routine.directory?.path ?? "/") ?? false
            Text(inside ? L("The routine folder and its script are removed.")
                        : L("The routine is removed. Your script file is left where it is."))
        }
    }

    @ViewBuilder private var calendarControls: some View {
        field(L("Repeat")) {
            HStack(spacing: 8) {
                Picker(L("Repeat"), selection: $cadence) {
                    Text(L("Every day")).tag(Cadence.daily)
                    Text(L("Every N days")).tag(Cadence.everyDays)
                    Text(L("Weekly")).tag(Cadence.weekly)
                    Text(L("Monthly")).tag(Cadence.monthly)
                    Text(L("Yearly")).tag(Cadence.yearly)
                }
                .labelsHidden()
                .fixedSize()
                .onChange(of: cadence) { _, _ in if loadedFields { saveSettings() } }

                switch cadence {
                case .daily:
                    EmptyView()
                case .everyDays:
                    Stepper(value: $everyDays, in: 2...365) {
                        Text(L("%d days", everyDays)).monospacedDigit()
                    }
                    .fixedSize()
                    .onChange(of: everyDays) { _, _ in if loadedFields { saveSettings() } }
                case .weekly:
                    Picker(L("Weekday"), selection: $weekday) {
                        ForEach(1...7, id: \.self) { w in
                            Text(Self.weekdayTitle(w)).tag(w)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: weekday) { _, _ in if loadedFields { saveSettings() } }
                case .monthly:
                    Picker(L("Day"), selection: $day) {
                        ForEach(1...31, id: \.self) { d in
                            Text(L("Day %d", d)).tag(d)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: day) { _, _ in if loadedFields { saveSettings() } }
                case .yearly:
                    Picker(L("Month"), selection: $month) {
                        ForEach(1...12, id: \.self) { m in
                            Text(Self.monthTitle(m)).tag(m)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: month) { _, newMonth in
                        let maxDay = CalendarDay.maxDaysInMonth(newMonth)
                        if day > maxDay { day = maxDay }
                        if loadedFields { saveSettings() }
                    }
                    Picker(L("Day"), selection: $day) {
                        ForEach(1...CalendarDay.maxDaysInMonth(month), id: \.self) { d in
                            Text(L("Day %d", d)).tag(d)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: day) { _, _ in if loadedFields { saveSettings() } }
                }
            }
        }

        field(L("Time")) {
            HStack(spacing: 4) {
                Picker(L("Hour"), selection: $hour) {
                    ForEach(0..<24, id: \.self) { h in
                        Text(String(format: "%02d", h)).tag(h)
                    }
                }
                .labelsHidden()
                .frame(width: 62)
                .onChange(of: hour) { _, _ in if loadedFields { saveSettings() } }

                Text(verbatim: ":").foregroundStyle(.secondary)

                Picker(L("Minute"), selection: $minute) {
                    ForEach(0..<60, id: \.self) { m in
                        Text(String(format: "%02d", m)).tag(m)
                    }
                }
                .labelsHidden()
                .frame(width: 62)
                .onChange(of: minute) { _, _ in if loadedFields { saveSettings() } }
            }
        }
    }

    private var intervalControls: some View {
        field(L("Interval")) {
            HStack(spacing: 10) {
                numberBox(value: $intervalDays, range: 0...365, unit: L("d"))
                numberBox(value: $intervalHours, range: 0...23, unit: L("h"))
                numberBox(value: $intervalMinutes, range: 0...59, unit: L("min"))
            }
        }
    }

    private func numberBox(value: Binding<Int>, range: ClosedRange<Int>, unit: String) -> some View {
        HStack(spacing: 4) {
            TextField("", value: value, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 48)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .onChange(of: value.wrappedValue) { _, newValue in
                    let clamped = min(max(newValue, range.lowerBound), range.upperBound)
                    if clamped != newValue { value.wrappedValue = clamped }
                    if loadedFields { saveSettings() }
                }
            Text(unit).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private var lastResultSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if isRunning {
                    ProgressView().controlSize(.small)
                    Text(L("Running…")).font(.system(size: 12)).foregroundStyle(.secondary)
                    Button(L("Cancel")) { controller.scheduler.cancelRun(routineID: routine.id) }
                        .controlSize(.small)
                } else {
                    Button(L("Run now")) {
                        let target = routine
                        controller.usage.record(UsageStore.actionKey(target.name))
                        Task {
                            _ = await controller.scheduler.runNow(target)
                            reloadOutput()
                        }
                    }
                    .controlSize(.small)
                    .disabled(!routine.entryExists)
                }
                Spacer()
                if let out = lastOutput {
                    Text(RoutineAlert.formatDateTime(out.finishedAt, calendar: .autoupdatingCurrent))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if let out = lastOutput,
               controller.needsFullDiskAccess([out.stdout, out.stderr], failed: !out.succeeded) {
                FullDiskAccessNotice { controller.openFullDiskAccessGuide(routine.id) }
            }

            VStack(alignment: .leading, spacing: 4) {
                if let out = lastOutput {
                    let stdout = out.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                    let stderr = out.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !stdout.isEmpty {
                        ScrollView {
                            Text(OutputPane.clipped(stdout))
                                .font(.system(size: 11, design: .monospaced))
                                .selectableParagraph()
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 100)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    if !out.succeeded {
                        let errText = [stderr, out.error ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
                        if !errText.isEmpty {
                            ScrollView {
                                Text(OutputPane.ending(of: errText))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Tint.settingsError)
                                    .selectableParagraph()
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxHeight: 80)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    } else if stdout.isEmpty {
                        Text(L("No output.")).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                } else {
                    Text(L("Not run yet.")).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func field<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(alignment: .center) {
            Text(title).font(.system(size: 12)).frame(width: 84, alignment: .leading)
            content()
        }
    }

    private func loadFields() {
        loadedFields = false
        name = routine.name
        nameProblem = nil
        saveProblem = nil
        seconds = routine.manifest.timeout ?? ActionManifest.defaultRoutineTimeout
        applyScheduleToFields(routine.manifest.schedule)
        loadedFields = true
    }

    private func loadScheduleFields() {
        loadedFields = false
        applyScheduleToFields(routine.manifest.schedule)
        loadedFields = true
    }

    private func applyScheduleToFields(_ schedule: RoutineSchedule?) {
        switch schedule {
        case nil:
            mode = .none
        case .daily(let t):
            mode = .calendar; cadence = .daily; hour = t.hour; minute = t.minute
        case .everyDays(let n, _, let t):
            mode = .calendar; cadence = n <= 1 ? .daily : .everyDays
            everyDays = max(2, n); hour = t.hour; minute = t.minute
        case .weekly(let w, let t):
            mode = .calendar; cadence = .weekly; weekday = w; hour = t.hour; minute = t.minute
        case .monthly(let d, let t):
            mode = .calendar; cadence = .monthly; day = d; hour = t.hour; minute = t.minute
        case .yearly(let m, let d, let t):
            mode = .calendar; cadence = .yearly; month = m; day = d; hour = t.hour; minute = t.minute
        case .interval(let mins):
            mode = .interval
            intervalDays = mins / 1440
            intervalHours = (mins % 1440) / 60
            intervalMinutes = mins % 60
        }
    }

    private func reloadOutput() {
        lastOutput = routine.directory.flatMap { controller.scheduler.stateStore.loadOutput(for: $0) }
    }

    private func builtSchedule() -> RoutineSchedule? {
        switch mode {
        case .none:
            return nil
        case .calendar:
            let time = ClockTime(hour: hour, minute: minute) ?? ClockTime(hour: 9, minute: 0)!
            switch cadence {
            case .daily:
                return .daily(time: time)
            case .everyDays:
                let existingAnchor: CalendarDay? = {
                    if case .everyDays(_, let a, _) = routine.manifest.schedule { return a }
                    return nil
                }()
                let today = CalendarDay(date: Date(), calendar: RoutineSchedule.gregorianCalendar())
                return .everyDays(max(2, everyDays), anchor: existingAnchor ?? today, time: time)
            case .weekly:
                return .weekly(weekday: weekday, time: time)
            case .monthly:
                return .monthly(day: day, time: time)
            case .yearly:
                let clamped = min(day, CalendarDay.maxDaysInMonth(month))
                return .yearly(month: month, day: clamped, time: time)
            }
        case .interval:
            let total = max(1, intervalDays * 1440 + intervalHours * 60 + intervalMinutes)
            return .interval(minutes: total)
        }
    }

    private func saveSettings() {
        guard let current = controller.store.item(id: routine.id) else { return }
        var m = current.manifest
        m.timeout = seconds
        m.applySchedule(builtSchedule())
        write(m)
    }

    @discardableResult
    private func saveName() -> Bool {
        // The aliases may have been saved a moment ago, so start from the stored one.
        guard let current = controller.store.item(id: routine.id) else { return true }
        if name.trimmingCharacters(in: .whitespacesAndNewlines) == routine.manifest.name {
            name = routine.name
            nameProblem = nil
            return true
        }
        var m = current.manifest
        m.name = name
        do {
            try controller.store.update(routine, with: m)
            nameProblem = nil
            saveProblem = nil
            controller.actionsChanged()
            return true
        } catch let error as ActionStore.StoreError {
            nameProblem = error.localizedDescription
            return false
        } catch {
            saveProblem = error.localizedDescription
            return false
        }
    }

    private func saveLook(icon: String?, color: String?) {
        guard let current = controller.store.item(id: routine.id) else { return }
        var m = current.manifest
        m.icon = icon
        m.color = color
        write(m)
    }

    private func write(_ m: ActionManifest) {
        guard m != controller.store.item(id: routine.id)?.manifest else { return }
        do {
            try controller.store.update(routine, with: m)
            saveProblem = nil
            controller.actionsChanged()
        } catch {
            saveProblem = error.localizedDescription
        }
    }

    private static func weekdayTitle(_ w: Int) -> String {
        switch w {
        case 1: return L("Sunday")
        case 2: return L("Monday")
        case 3: return L("Tuesday")
        case 4: return L("Wednesday")
        case 5: return L("Thursday")
        case 6: return L("Friday")
        case 7: return L("Saturday")
        default: return ""
        }
    }

    private static func monthTitle(_ m: Int) -> String {
        switch m {
        case 1: return L("Jan")
        case 2: return L("Feb")
        case 3: return L("Mar")
        case 4: return L("Apr")
        case 5: return L("May")
        case 6: return L("Jun")
        case 7: return L("Jul")
        case 8: return L("Aug")
        case 9: return L("Sep")
        case 10: return L("Oct")
        case 11: return L("Nov")
        case 12: return L("Dec")
        default: return ""
        }
    }
}
