//
//  SettingsView.swift
//  EmberMate
//
//  Created by Matthew Nitschke on 12/10/23.
//

import Foundation
import SwiftUI
import AppKit
import LaunchAtLogin
import UserNotifications
import CoreBluetooth

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        TabView(selection: $appState.selectedSettingsTab) {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gear") }
                .tag("general")
            MugsSettingsView()
                .tabItem { Label("Mugs", systemImage: "mug.fill") }
                .tag("mugs")
            PresetsSettingsView()
                .tabItem { Label("Presets", systemImage: "square.and.arrow.down") }
                .tag("presets")
            AboutSettingsView()
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag("about")
        }
        .navigationTitle("Settings")
    }
}

struct GeneralSettingsView: View {
    @EnvironmentObject private var appState: AppState
    
    @Environment(\.openURL) var openURL
    
    var body: some View {
        Form {
            Section {
                if appState.notificationsDisabled {
                    LabeledContent {
                        Button("System Settings") {
                            self.openURL(.notificationSettings)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text("Notifications are disabled")
                        }
                    }
                }
                
                Toggle(isOn: appState.$notifyOnTemperatureReached) {
                    Text("Notify when temperature is reached")
                        .opacity(appState.notificationsDisabled ? 0.5 : 1)
                }
                .disabled(appState.notificationsDisabled)
                
                Picker(selection: appState.$notifyAtBatteryPercentage) {
                    ForEach(AppState.LowBatteryLevel.allCases, id: \.rawValue) { level in
                        Text(level.description)
                            .tag(level)
                    }
                } label: {
                    Text("Notify at battery percentage")
                        .opacity(appState.notificationsDisabled ? 0.5 : 1)
                }
                .disabled(appState.notificationsDisabled)
            }
            
            Section {
                LaunchAtLogin.Toggle()
                
                Toggle(isOn: appState.$autoCheckForUpdates) {
                    Text("Automatically check for updates")
                }
            }

            if appState.isDecember {
                Section {
                    Toggle(isOn: appState.$christmasModeEnabled) {
                        Text("Christmas Mode (Falling Snow)")
                    }
                }
            }
        
        }
        .formStyle(.grouped)
        .task {
            await appState.updateNotificationsDisabled()
        }
    }
}

struct PresetsSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var bluetoothManager: BluetoothManager

    private var displayUnit: TemperatureUnit {
        if let selectedId = appState.selectedMugId,
           let mug = bluetoothManager.mugs.first(where: { $0.id == selectedId }) {
            return mug.temperatureUnit
        }
        return bluetoothManager.mugs.first?.temperatureUnit ?? .celcius
    }

    var body: some View {
        Form {
            Section {
                ForEach($appState.presets, id: \.id) { preset in
                    PresetEntry(
                        preset: preset,
                        temperatureUnit: displayUnit,
                        onDelete: { appState.presets.removeAll(where: { $0.id == preset.id }) }
                    )
                }
            } header: {
                Text("Temperature")
            } footer: {
                HStack {
                    Spacer()
                    Button("+") {
                        appState.presets.append(Preset())
                    }
                }
            }

            Section {
                if (!appState.timers.isEmpty) {
                    ForEach(appState.timers.indices, id: \.self) { index in
                        HStack {
                            Button(action: {
                                appState.timers.remove(at: index)
                            }) {
                                Image(systemName: "trash")
                            }.buttonStyle(.plain)

                            TextField("Duration", text: Binding(
                                get: {
                                    // zombie child render issue, ensure that [index] always referes to a value
                                    if (appState.timers.count - 1 < index) {
                                        return ""
                                    }
                                    return appState.timers[index]
                                },
                                set: { newValue in
                                    appState.timers[index] = newValue
                                }
                            )).labelsHidden()
                        }
                    }
                }
            } header: {
                Text("Timer")
            } footer: {
                HStack {
                    Spacer()
                    Button("+") {
                        appState.timers.append("4:00")
                    }
                }
            }

        }
        .formStyle(.grouped)
    }
}

struct AboutSettingsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Form {
            Section {
                HStack {
                    Spacer()
                    VStack(spacing: 9) {
                        Image(nsImage: NSApp.applicationIconImage!)
                            .resizable()
                            .frame(width: 64, height: 64)
                        
                        Text("EmberMate")
                            .font(.title)
                        
                        Text("Version \(Bundle.main.appVersion)")
                            .font(.footnote)
                        
                        HStack(spacing: 1.5) {
                            Text("Made with").font(.footnote)
                            Image(systemName: "heart.fill")
                                .foregroundColor(.red)
                                .font(.footnote)
                            Text("by").font(.footnote)
                            Link("Matthew Nitschke", destination: URL(string: "https://github.com/matthewnitschke")!).font(.footnote)
                        }
                    }
                    Spacer()
                }
            }
            
            Section {
                if let availableUpdate = appState.availableUpdate {
                    if availableUpdate == Bundle.main.appVersion {
                        Text("No updates available")
                    } else {
                        VStack(spacing: 4) {
                            Text("Update available!")
                                .font(.headline)
                            Link("Download \(availableUpdate) from GitHub",
                                  destination: URL(string: "https://github.com/matthewnitschke/EmberMate/releases/latest")!)
                                .font(.subheadline)
                        }
                    }
                } else {
                    Button("Check for Updates") {
                        appState.checkForUpdates()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

extension Array: RawRepresentable where Element: Codable {
    public init?(rawValue: String) {
        guard let data = rawValue.data(using: .utf8),
              let result = try? JSONDecoder().decode([Element].self, from: data)
        else {
            return nil
        }
        self = result
    }

    public var rawValue: String {
        guard let data = try? JSONEncoder().encode(self),
              let result = String(data: data, encoding: .utf8)
        else {
            return "[]"
        }
        return result
    }
}

extension URL {
    static let notificationSettings: URL = {
        let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!
        
        guard let bundleId = Bundle.main.bundleIdentifier else {
            return url
        }
        
        return url.appending(queryItems: [
            .init(name: "id", value: bundleId)
        ])
    }()
}

struct MugsSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var bluetoothManager: BluetoothManager

    @State private var selectedPeripheral: CBPeripheral?
    @State private var editingName: [UUID: String] = [:]

    var body: some View {
        Form {
            Section {
                if bluetoothManager.mugs.isEmpty {
                    Text("No mugs added yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(bluetoothManager.mugs) { mug in
                        MugSettingsRow(
                            mug: mug,
                            isPrimary: appState.isPrimary(mug),
                            nicknameDraft: Binding(
                                get: { editingName[mug.id] ?? (mug.localNickname.isEmpty ? (mug.onDeviceName ?? mug.deviceName) : mug.localNickname) },
                                set: { editingName[mug.id] = $0 }
                            ),
                            onSetPrimary: {
                                if appState.isPrimary(mug) {
                                    appState.clearPrimary()
                                } else {
                                    appState.setPrimary(mug)
                                }
                            },
                            onSaveName: {
                                let draft = editingName[mug.id] ?? ""
                                appState.saveLocalNickname(draft, for: mug)
                                mug.setMugName(draft)
                            },
                            onConnect: { bluetoothManager.connect(mug: mug) },
                            onDisconnect: { bluetoothManager.disconnect(mug: mug) },
                            onForget: {
                                if appState.selectedMugId == mug.id {
                                    appState.selectedMugId = nil
                                }
                                bluetoothManager.forgetMug(mug)
                            }
                        )
                    }
                }
            } header: {
                Text("Your Mugs")
            } footer: {
                Text("Nicknames are stored on-device when supported. For mugs that don't support renaming, the nickname is stored locally on this Mac.")
            }

            Section {
                if bluetoothManager.discoveredPeripherals.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.6).frame(height: 10)
                        Text("Searching for nearby Ember mugs...")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(bluetoothManager.discoveredPeripherals, id: \.self) { peripheral in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(peripheral.name ?? "Unknown Device")
                                Text(peripheral.identifier.uuidString)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if selectedPeripheral == peripheral {
                                ProgressView().controlSize(.small)
                            } else {
                                Button("Add") {
                                    selectedPeripheral = peripheral
                                    bluetoothManager.addMug(peripheral: peripheral)
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                        if selectedPeripheral == peripheral { selectedPeripheral = nil }
                                    }
                                }
                            }
                        }
                    }
                }
            } header: {
                Text("Add Mug")
            } footer: {
                Text("Put the mug in pairing mode (hold the power button) if it does not appear.")
            }
        }
        .formStyle(.grouped)
        .onAppear {
            bluetoothManager.startScanning()
        }
    }
}

struct MugSettingsRow: View {
    @ObservedObject var mug: EmberMug
    let isPrimary: Bool
    @Binding var nicknameDraft: String
    let onSetPrimary: () -> Void
    let onSaveName: () -> Void
    let onConnect: () -> Void
    let onDisconnect: () -> Void
    let onForget: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle()
                    .fill(mug.color)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().stroke(Color.secondary.opacity(0.4), lineWidth: 1))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(mug.displayName)
                            .fontWeight(.medium)
                        if isPrimary {
                            Text("Primary")
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.15))
                                .cornerRadius(4)
                        }
                    }
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if mug.connectionState == .connected {
                    Button("Disconnect", action: onDisconnect)
                } else {
                    Button("Connect", action: onConnect)
                }
            }

            HStack(spacing: 8) {
                TextField("Nickname", text: $nicknameDraft)
                    .textFieldStyle(.roundedBorder)
                Button("Save Name", action: onSaveName)
            }

            HStack {
                Picker("Temperature Unit", selection: Binding(
                    get: { mug.temperatureUnit },
                    set: { mug.setTemperatureUnit($0) }
                )) {
                    Text("℉").tag(TemperatureUnit.fahrenheit)
                    Text("℃").tag(TemperatureUnit.celcius)
                }
                .labelsHidden()
                .frame(width: 80)

                ColorPicker("LED Color", selection: Binding(
                    get: { mug.color },
                    set: { mug.color = $0; mug.setColor($0) }
                ))
                .labelsHidden()

                Spacer()

                Button(isPrimary ? "Unset Primary" : "Set Primary", action: onSetPrimary)
                Button("Remove", role: .destructive, action: onForget)
            }
            .disabled(mug.connectionState != .connected && mug.connectionState != .disconnected && mug.connectionState != .reConnecting && mug.connectionState != .connecting)
        }
        .padding(.vertical, 4)
    }

    private var statusText: String {
        switch mug.connectionState {
        case .connected:
            return mug.supportsOnDeviceName ? "Connected" : "Connected (nickname stored locally if unsupported on-device)"
        case .connecting:
            return "Connecting..."
        case .reConnecting:
            return "Reconnecting..."
        case .disconnected:
            return "Disconnected"
        }
    }
}
