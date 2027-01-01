//
//  MugControlView.swift
//  EmberMate
//
//  Created by Matthew Nitschke on 12/5/23.
//

import Foundation
import SwiftUI
import UserNotifications

struct MugControlView: View {
    @ObservedObject var mug: EmberMug
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var bluetoothManager: BluetoothManager
    
    @Environment(\.openSettings_backport) private var openSettings
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack {
            HStack(alignment: .center) {
                if bluetoothManager.mugs.count == 1, let m = bluetoothManager.mugs.first {
                    HStack(spacing: 5) {
                        Text((appState.shouldShowSnowfall ? "☃️ " : "") + m.displayName)
                            .font(.caption)
                            .lineLimit(1)
                        if m.connectionState != .connected {
                            Image(systemName: "wifi.slash")
                                .font(.system(size: 8))
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(bluetoothManager.mugs) { m in
                                let isSelected = appState.selectedMugId == m.id
                                Button(action: { appState.selectedMugId = m.id }) {
                                    HStack(spacing: 5) {
                                        Text(((appState.shouldShowSnowfall && m.id == mug.id) ? "☃️ " : "") + m.displayName)
                                            .font(.caption)
                                            .lineLimit(1)
                                        if m.connectionState != .connected {
                                            Image(systemName: "wifi.slash")
                                                .font(.system(size: 8))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(isSelected ? Color.black.opacity(0.35) : Color.black.opacity(0.12))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.white.opacity(isSelected ? 0.25 : 0.0), lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Spacer(minLength: 8)

                BatteryView(
                    display: .both,
                    batteryLevel: mug.batteryLevel,
                    isCharging: mug.isCharging,
                    textFont: .caption
                )
                Button(action: {
                    dismiss()
                    openSettings()
                }) {
                    Image(systemName: "gearshape.fill")
                }.buttonStyle(PlainButtonStyle())
            }

            HStack {
                Button(action: {
                    setTemperature(delta: -0.5)
                }) {
                    Image(systemName: "chevron.left")
                        .font(.title2)
                        .frame(width: 30, height: 100)
                        .background(Color.black.opacity(0.29))
                }.buttonStyle(PlainButtonStyle()).cornerRadius(9)

                Spacer()

                VStack {
                    if mug.connectionState != .connected {
                        Text(statusLabel)
                            .font(.title3)
                        Text(mug.displayName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(
                            mug.liquidState == LiquidState.empty
                                ? "Empty"
                                : getFormattedTemperature(mug.currentTemp, unit: appState.effectiveTemperatureUnit(from: bluetoothManager.mugs))
                        ).font(.largeTitle)

                        Text("Target: \(getFormattedTemperature(mug.targetTemp, unit: appState.effectiveTemperatureUnit(from: bluetoothManager.mugs)))")
                    }
                }

                Spacer()

                Button(action: {
                    setTemperature(delta: 0.5)
                }) {
                    Image(systemName: "chevron.right")
                        .font(.title2)
                        .frame(width: 30, height: 100)
                        .background(Color.black.opacity(0.29))
                }.buttonStyle(PlainButtonStyle()).cornerRadius(9)
            }

            HStack {
                ForEach(appState.presets, id: \.id) { preset in
                    TemperaturePresetButton(
                        preset: preset,
                        temperatureUnit: appState.effectiveTemperatureUnit(from: bluetoothManager.mugs),
                        isSelected: appState.selectedPreset?.id == preset.id,
                        onSelect: {
                            appState.selectedPreset = preset
                            mug.setTargetTemp(temp: $0)
                        },
                        onLongPress: { _ in
                            if let index = appState.presets.firstIndex(where: { $0.id == preset.id }) {
                                let updatedPreset = Preset(
                                    icon: appState.presets[index].icon,
                                    name: appState.presets[index].name,
                                    temperature: mug.targetTemp
                                )
                                updatedPreset.id = appState.presets[index].id
                                appState.presets[index] = updatedPreset
                            }
                        }
                    )
                }
            }

            if !appState.timers.isEmpty {
                TimerView()
            }

            if appState.shouldShowUpdateBanner, let availableUpdate = appState.availableUpdate {
                HStack(spacing: 0) {
                    Button(action: {
                        dismiss()
                        openURL(URL(string: "https://github.com/matthewnitschke/EmberMate/releases/latest")!)
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down.circle.fill")
                            Text("Update Available (v\(availableUpdate))")
                                .font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button(action: {
                        appState.dismissAvailableUpdate()
                    }) {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Skip version \(availableUpdate)")
                }
                .foregroundColor(.white)
                .padding(.trailing, 4)
                .background(Color.accentColor.opacity(0.8))
                .cornerRadius(6)
            }

        }.padding(10).background(LinearGradient(
            colors: getBackgroundGradientForMugState(),
            startPoint: .top,
            endPoint: .bottom
        ))
        .environment(\.colorScheme, .dark) // Ignore OS level light mode, UI is designed for "dark" mode
    }

    private var statusLabel: String {
        switch mug.connectionState {
        case .connected: return "Connected"
        case .connecting: return "Connecting..."
        case .reConnecting: return "Reconnecting..."
        case .disconnected: return "Disconnected"
        }
    }

    private func setTemperature(delta: Double) {
        appState.selectedPreset = nil

        let nextTemp = round((self.mug.targetTemp + delta) * 2) / 2
        self.mug.setTargetTemp(temp: nextTemp)
    }

    private func getBackgroundGradientForMugState() -> [Color] {
        if (mug.liquidState == LiquidState.empty || mug.connectionState != .connected) {
            return [getColor(212, 212, 212), getColor(69, 69, 69)]
        }

        let currentTemp = mug.currentTemp

        var val = 0.0
        if (currentTemp <= 50) {
            val = 0.0
        } else if (currentTemp >= 63) {
            val = 13.0
        } else {
            val = Double(currentTemp - 50)
        }

        return getBackgroundGradient(val)
    }
}
