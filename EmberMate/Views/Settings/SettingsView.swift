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
    @EnvironmentObject private var bluetoothManager: BluetoothManager
    
    @Environment(\.openURL) var openURL
    
    var body: some View {
        Form {
            Section {
                Picker("Temperature Unit", selection: Binding(
                    get: { appState.effectiveTemperatureUnit(from: bluetoothManager.mugs) },
                    set: { appState.temperatureUnit = $0 }
                )) {
                    Text("℉").tag(TemperatureUnit.fahrenheit)
                    Text("℃").tag(TemperatureUnit.celcius)
                }
            }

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
        appState.effectiveTemperatureUnit(from: bluetoothManager.mugs)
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

    var body: some View {
        VStack(spacing: 0) {
            Text("Your Mugs")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
                .padding(.top)
            
            if bluetoothManager.mugs.isEmpty {
                Text("No mugs added yet.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            } else {
                List {
                    ForEach(bluetoothManager.mugs) { mug in
                        MugSettingsRow(
                            mug: mug,
                            onConnect: { bluetoothManager.connect(mug: mug) },
                            onDisconnect: {
                                if appState.selectedMugId == mug.id {
                                    appState.selectedMugId = nil
                                }
                                bluetoothManager.forgetMug(mug)
                            }
                        )
                    }
                    .onMove { source, destination in
                        bluetoothManager.reorderMugs(from: source, to: destination)
                    }
                }
                .listStyle(.inset)
            }
            
            Divider()
                .padding(.vertical)
            
            
            HStack {
                Text("Add Mug")
                    .font(.headline)
                Spacer()
                if bluetoothManager.discoveredPeripherals.isEmpty {
                    HStack(spacing: 8) {
                        Text("Searching...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ProgressView().scaleEffect(0.6).frame(height: 10)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal)
            .padding(.bottom)
            
            VStack(alignment: .leading, spacing: 8) {
                if !bluetoothManager.discoveredPeripherals.isEmpty {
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
                
                Text("Put the mug in pairing mode (hold the power button) if it does not appear.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
            }
            .padding(.horizontal)
            .padding(.bottom)
        }
        .onAppear {
            bluetoothManager.startScanning()
        }
    }
}

final class MugColorPanelController: NSObject {
    weak var mug: EmberMug?

    func show(for mug: EmberMug) {
        self.mug = mug
        let panel = NSColorPanel.shared
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        panel.isContinuous = true
        panel.showsAlpha = false
        panel.color = NSColor(mug.color)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func colorChanged(_ sender: NSColorPanel) {
        guard let mug else { return }
        let newColor = Color(nsColor: sender.color)
        mug.color = newColor
        mug.setColor(newColor)
    }
}

struct MugSettingsRow: View {
    @ObservedObject var mug: EmberMug
    @EnvironmentObject private var appState: AppState
    let onConnect: () -> Void
    let onDisconnect: () -> Void

    @State private var nameDraft: String = ""
    @State private var colorPanelController = MugColorPanelController()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 10, weight: .regular))
                    .frame(width: 12, height: 12)
                    .padding(.top, 9)
                
                Button(action: {
                    colorPanelController.show(for: mug)
                }) {
                    Circle()
                        .fill(mug.color)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.secondary.opacity(0.4), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .padding(.top, 9)
                .help("Change mug color")

                VStack(alignment: .leading, spacing: 2) {
                    TextField("Name", text: $nameDraft)
                        .labelsHidden()
                        .onSubmit { saveName() }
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
            .disabled(mug.connectionState != .connected && mug.connectionState != .disconnected && mug.connectionState != .reConnecting && mug.connectionState != .connecting)
        }
        .padding(.vertical, 4)
        .onAppear { nameDraft = currentName() }
        .onChange(of: mug.id) { _ in nameDraft = currentName() }
        .onChange(of: mug.onDeviceName) { _ in
            // Only auto-update draft if user hasn't typed a custom local nickname.
            if mug.localNickname.isEmpty {
                nameDraft = currentName()
            }
        }
        .onDisappear { saveName() }
    }

    private func currentName() -> String {
        if !mug.localNickname.isEmpty { return mug.localNickname }
        return mug.onDeviceName ?? mug.deviceName
    }

    private func saveName() {
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = currentName().trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != current else { return }
        appState.saveLocalNickname(trimmed, for: mug)
        mug.setMugName(trimmed)
        nameDraft = trimmed
    }

    private var statusText: String {
        let base: String
        switch mug.connectionState {
        case .connected:
            base = "Connected"
        case .connecting:
            base = "Connecting..."
        case .reConnecting:
            base = "Reconnecting..."
        case .disconnected:
            base = "Disconnected"
        }

        return base
    }
}
