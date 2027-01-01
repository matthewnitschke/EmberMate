//
//  ember_macosApp.swift
//  EmberMate
//
//  Created by Matthew Nitschke on 12/4/23.
//

import SwiftUI

@main
struct ember_mateApp: App {
    @ObservedObject private var bluetoothManager: BluetoothManager
    @ObservedObject private var appState: AppState

    private var notificationAdapter: NotificationAdapter

    init() {
        let manager = BluetoothManager()
        self.bluetoothManager = manager

        let state = AppState()
        self.appState = state

        self.notificationAdapter = NotificationAdapter(appState: state, bluetoothManager: manager)
    }

    var body: some Scene {
        MenuBarExtra() {
            AppView()
                .environmentObject(appState)
                .environmentObject(bluetoothManager)
        } label: {
            HStack {
                Image(systemName: getIconName())
                
                if (appState.countdown != nil) {
                    Text(formatCountdown(appState.countdown!))
                } else {
                    let activeMugs = bluetoothManager.mugs.filter {
                        $0.connectionState == .connected && $0.liquidState != .empty
                    }
                    if activeMugs.count > 1 {
                        let unit = appState.effectiveTemperatureUnit(from: bluetoothManager.mugs)
                        let temps = activeMugs.map { getFormattedTemperature($0.currentTemp, unit: unit) }
                        Text(temps.joined(separator: " | "))
                    } else if let mug = menuBarMug() {
                        if mug.liquidState != .empty {
                            Text(getFormattedTemperature(mug.currentTemp, unit: appState.effectiveTemperatureUnit(from: bluetoothManager.mugs)))
                        } else if mug.batteryLevel != 100 && mug.isCharging {
                            Text(getFormattedBatteryLevel(mug.batteryLevel))
                        }
                    }
                }
            }
        }.menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .frame(width: 430, height: 560)
                .environmentObject(appState)
                .environmentObject(bluetoothManager)
            
        }
    }

    func getIconName() -> String {
        if (appState.countdown != nil) {
            return "clock.fill"
        }

        let mug = menuBarMug()
        guard let mug else {
            return "mug"
        }

        if (mug.connectionState == .reConnecting || mug.connectionState == .disconnected) {
            // "empty" state for a reconnecting mug
            // ideally this would be a mug with a slash in it
            // but I dont want to create a custom icon
            return "mug"
        }

        if (mug.liquidState == .empty) {
            return "mug"
        }

        if (appState.selectedPreset != nil) {
            return appState.selectedPreset!.icon
        }

        return "mug.fill"
    }

    private func menuBarMug() -> EmberMug? {
        let mugs = bluetoothManager.mugs
        if mugs.isEmpty { return nil }

        // Prefer user-selected mug if it's meaningful to show (connected and not empty)
        if let selectedId = appState.selectedMugId,
           let selected = mugs.first(where: { $0.id == selectedId }) {
            if selected.connectionState == .connected && selected.liquidState != .empty {
                return selected
            }
        }

        // First connected non-empty mug
        if let nonEmpty = mugs.first(where: { $0.connectionState == .connected && $0.liquidState != .empty }) {
            return nonEmpty
        }

        // Fallbacks: selected, any connected, then any known mug
        if let selectedId = appState.selectedMugId,
           let selected = mugs.first(where: { $0.id == selectedId }) {
            return selected
        }
        return mugs.first(where: { $0.connectionState == .connected }) ?? mugs.first
    }
    
    func formatCountdown(_ countdown: Int) -> String {
        let roundedMinutes = countdown.dividedReportingOverflow(by: 60)
        let minutes = roundedMinutes.partialValue
        
        if (minutes == 0) {
            return ">1min"
        }
        return "\(minutes)min"
    }
}

private struct OpenSettingsBackportKey: EnvironmentKey {
    static let defaultValue: () -> Void = {
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

extension EnvironmentValues {
    var openSettings_backport: () -> Void {
        get {
            if #available(macOS 14.0, *) {
                return { [openSettings] in
                    openSettings()
                    NSApp.activate(ignoringOtherApps: true)
                }
            } else {
                return self[OpenSettingsBackportKey.self]
            }
        }
        set { self[OpenSettingsBackportKey.self] = newValue }
    }
}
