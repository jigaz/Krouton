import Foundation
import NetworkSpool
import OpticalCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Settings › Labels & Printers, Notifications, Accessibility & Language

extension SettingsWindowView {

    var labelsPrintersPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsCard(title: "Auto-Label") {
                Toggle(KroutonL10n.tr("Turn volume and file names into a readable title with Apple Intelligence"),
                       isOn: Bindable(store).labelSuggestionsEnabled)
                Text(LabelSuggester.isAvailable
                     ? KroutonL10n.tr("Runs on this Mac; nothing is sent anywhere. Only titles that look like file or volume names, such as SUMMER_2026_FINAL, are changed. Tidy Titles in the Audio CD editor also uses it to fix the capitalization of track titles, and Read Track List from Photo to correct misread letters.")
                     : KroutonL10n.tr("Needs macOS 26 or later on Apple silicon with Apple Intelligence turned on. Until then, Auto-Label uses titles as they are."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            settingsCard(title: "Disc Sizes and Tray Offsets") {
                ForEach(Array(store.labelPresets.enumerated()), id: \.element.id) { idx, preset in
                    SettingsRow {
                        HStack {
                            Image(systemName: "circle.circle")
                                .foregroundStyle(store.activeAccent)
                            Text(verbatim: preset.name)
                                .fontWeight(.semibold)
                        }
                    } control: {
                        HStack(spacing: 8) {
                            Text(verbatim: String(format: KroutonL10n.tr("Outer: %.1fmm | Hole: %.1fmm | Offset X:%.1f Y:%.1fmm"), preset.outerDiameterMM, preset.innerDiameterMM, preset.offsetXMM, preset.offsetYMM))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                            if store.labelPresets.count > 1 {
                                Button {
                                    store.labelPresets.remove(at: idx)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(KroutonL10n.tr("Delete Label Preset"))
                                .help(KroutonL10n.tr("Delete Label Preset"))
                            }
                        }
                    }
                    Divider()
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        TextField("Preset Name", text: $newPresetName)
                            .textFieldStyle(.roundedBorder)
                            .frame(minWidth: 120, maxWidth: 260)
                        Spacer(minLength: 0)
                        Button {
                            store.labelPresets.append(
                                DiscLabelGeometry(
                                    name: newPresetName,
                                    outerDiameterMM: newOuterMM,
                                    innerDiameterMM: newInnerMM,
                                    offsetXMM: newOffsetX,
                                    offsetYMM: newOffsetY
                                )
                            )
                        } label: {
                            Label(KroutonL10n.tr("Save Preset"), systemImage: "plus.circle.fill")
                        }
                    }
                    WrappingLayout(spacing: 10, lineSpacing: 6) {
                        Text(KroutonL10n.tr("Outer:"))
                            .font(.caption)
                        TextField("120", value: $newOuterMM, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 55)
                        Text(KroutonL10n.tr("Inner:"))
                            .font(.caption)
                        TextField("18", value: $newInnerMM, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 50)
                        Text(KroutonL10n.tr("X/Y Offset:"))
                            .font(.caption)
                        TextField("0.0", value: $newOffsetX, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 45)
                        TextField("0.0", value: $newOffsetY, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 45)
                    }
                }
            }
        }
    }

    var notificationsPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            settingsCard(title: "Notifications") {
                ForEach(Array(store.notificationMatrix.enumerated()), id: \.element.id) { idx, row in
                    VStack(spacing: 8) {
                        SettingsRow {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: row.title)
                                    .font(.system(size: 13, weight: .medium))
                                Text(verbatim: row.subtitle)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        } control: {
                            HStack(spacing: 8) {
                                iconCircleToggle(
                                    sfSymbol: "bell.fill",
                                    helpText: "macOS Notification Banner",
                                    isOn: Bindable(store).notificationMatrix[idx].bannerEnabled
                                )
                                iconCircleToggle(
                                    sfSymbol: "speaker.wave.2.fill",
                                    helpText: "Play a Sound",
                                    isOn: Bindable(store).notificationMatrix[idx].soundEnabled
                                )
                                NotificationSoundControlView(
                                    sound: Bindable(store).notificationMatrix[idx].sound,
                                    eventTitle: row.title,
                                    isEnabled: row.soundEnabled,
                                    accent: store.activeAccent
                                )
                                .frame(minWidth: 150, alignment: .trailing)
                            }
                        }
                        if idx < store.notificationMatrix.count - 1 {
                            Divider()
                        }
                    }
                }
                Divider()
                Toggle(KroutonL10n.tr("Give each drive its own pitch, so you can tell by ear which burner finished or wants a disc"),
                       isOn: Bindable(store).distinctDriveVoices)
                Toggle(KroutonL10n.tr("Tap the trackpad with each sound (Force Touch trackpads, while a finger rests on it)"),
                       isOn: Bindable(store).trackpadHaptics)
                Picker(KroutonL10n.tr("Show progress in the menu bar"), selection: Bindable(store).menuBarStatusMode) {
                    ForEach(LiveStatus.MenuBarMode.allCases) { mode in
                        Text(verbatim: mode.title).tag(mode)
                    }
                }
                .fixedSize()
                Divider()
                HStack {
                    Text(verbatim: NotificationPoster.shared.lastDispatchedBannerText)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                    pillToggleButton(title: "Send Test Notification", sfSymbol: "bell.badge.fill", isSelected: false) {
                        NotificationPoster.shared.dispatchEvent(
                            id: "done", title: KroutonL10n.tr("Krouton Test Notification"),
                            subtitle: KroutonL10n.tr("Notifications are working."), store: store
                        )
                    }
                }
            }
        }
    }

    var accessibilityLanguagePane: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsCard(title: "VoiceOver") {
                Toggle(KroutonL10n.tr("Have VoiceOver read out what Krouton reports"), isOn: Bindable(store).voiceOverSpokenTelemetry)
                    .fontWeight(.semibold)
                Text(KroutonL10n.tr("When VoiceOver is on, Krouton speaks each notification, and says when a file is turned away or a task's report is ready."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Divider()
                HStack {
                    Text(KroutonL10n.tr("Hear an Announcement"))
                    Spacer()
                    pillToggleButton(title: "Speak", sfSymbol: "speaker.wave.3.fill", isSelected: false) {
                        let drv = driveController.selectedDrive?.displayName ?? "no burner"
                        store.announceForVoiceOver("Krouton announcements are on. Selected burner: \(drv).")
                        OSDesktopBridge.playAcousticCue()
                    }
                }
            }

            settingsCard(title: "Display") {
                Toggle(KroutonL10n.tr("Increase contrast: stronger borders in the Format Chooser, track lists and Phase Scope"), isOn: Bindable(store).a11yIncreaseContrast)
                Text(KroutonL10n.tr("Reduce Motion in System Settings › Accessibility › Display turns off Krouton's animations."))
                    .font(.caption)
                    .foregroundStyle(.secondary)

            }

            settingsCard(title: "Language") {
                HStack {
                    Text(KroutonL10n.tr("Application Language"))
                        .fontWeight(.semibold)
                    Spacer()
                    Picker("", selection: Bindable(store).appLanguage) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(verbatim: lang.title).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 230)
                }
                Divider()
                Text(KroutonL10n.tr("Takes effect the next time Krouton opens. Krouton is in English; translations are being added, and until then other languages change only a few labels. You can also choose the language in System Settings › General › Language & Region › Applications."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Shared Controls

    /// A titled card. `title` is a String Catalog key: pass a literal (`extract-strings.py`
    /// collects the first argument of `settingsCard` and `pillToggleButton`).
    func settingsCard<Content: View>(title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title) // extract-strings: localized (a LocalizedStringKey; the file also has a String `title`)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .padding(14)
            .background(Color.kroutonControlSurface)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(store.enableSecondaryAccentUITints ? store.activeSecondaryAccent.opacity(0.30) : Color.primary.opacity(0.08), lineWidth: 1))
        }
    }

    /// A capsule button; `title` is a String Catalog key, as for `settingsCard`.
    func pillToggleButton(title: LocalizedStringKey, sfSymbol: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        pillToggleButton(label: Text(title), sfSymbol: sfSymbol, isSelected: isSelected, action: action) // extract-strings: localized (a LocalizedStringKey)
    }

    /// A capsule button showing `title` as given: text that is already localized, or data
    /// such as a file-name token.
    func pillToggleButton(verbatim title: String, sfSymbol: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        pillToggleButton(label: Text(verbatim: title), sfSymbol: sfSymbol, isSelected: isSelected, action: action)
    }

    private func pillToggleButton(label: Text, sfSymbol: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: sfSymbol)
                    .font(.system(size: 11, weight: .semibold))
                label
                    .font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(isSelected ? store.uiSecondaryAccent.opacity(0.22) : Color.kroutonWindowSurface)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(isSelected ? store.uiSecondaryAccent : Color.secondary.opacity(0.3), lineWidth: isSelected ? 1.5 : 1.0))
        }
        .buttonStyle(.plain)
    }

    func iconCircleToggle(sfSymbol: String, helpText: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Image(systemName: sfSymbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isOn.wrappedValue ? .white : .secondary)
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(isOn.wrappedValue ? store.activeAccent : Color.secondary.opacity(0.15))
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
        .accessibilityLabel(helpText)
        .accessibilityValue(isOn.wrappedValue ? KroutonL10n.tr("Enabled") : KroutonL10n.tr("Disabled"))
    }
}

// MARK: - Notification Event Names

extension NotificationEventSetting {
    /// The event's name as shown, looked up by `id` so the String Catalog sees each key;
    /// `eventTitle` (English, from the defaults) is the fallback.
    var title: String {
        switch id {
        case "start": return KroutonL10n.tr("Burn or rip started")
        case "done": return KroutonL10n.tr("Burn or rip finished")
        case "err": return KroutonL10n.tr("Burn or rip failed")
        case "swap": return KroutonL10n.tr("Insert the next blank")
        case "depot": return KroutonL10n.tr("Depot download checked")
        default: return eventTitle
        }
    }

    /// When the event fires, as shown under its name.
    var subtitle: String {
        switch id {
        case "start": return KroutonL10n.tr("When a destination card starts or a rip begins")
        case "done": return KroutonL10n.tr("When a destination card or a rip finishes without error")
        case "err": return KroutonL10n.tr("When a destination card or a rip stops with an error")
        case "swap": return KroutonL10n.tr("Auto-Load is waiting for a blank disc")
        case "depot": return KroutonL10n.tr("An image was downloaded and matched its SHA-256")
        default: return eventSubtitle
        }
    }
}
