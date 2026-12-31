//
//  AppView.swift
//  EmberMate
//
//  Created by Matthew Nitschke on 12/3/23.
//

import Foundation
import SwiftUI

struct AppView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var bluetoothManager: BluetoothManager
    @Environment(\.openSettings_backport) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            if bluetoothManager.mugs.isEmpty {
                ConnectMugView()
            } else {
                MugSwitcherView()
            }
        }
        .overlay {
            if appState.shouldShowSnowfall {
                SnowfallView()
            }
        }
        .contextMenu {
            Button("Settings") {
                openSettings()
            }
            Button("Quit") {
                NSApp.terminate(nil)
            }
        }
        .onAppear {
            syncSelection()
        }
        .onChange(of: bluetoothManager.mugs.map(\.id.uuidString)) { _ in
            syncSelection()
        }
        .onChange(of: selectedMug?.liquidState == .empty) { _ in
            // if selected becomes empty, prefer showing a non-empty mug when opening
            if selectedMug?.liquidState == .empty {
                if let fallback = firstNonEmptyConnectedMug() {
                    appState.selectedMugId = fallback.id
                }
            }
        }
    }

    private var selectedMug: EmberMug? {
        guard let id = appState.selectedMugId else { return nil }
        return bluetoothManager.mugs.first(where: { $0.id == id })
    }

    private func firstNonEmptyConnectedMug() -> EmberMug? {
        bluetoothManager.mugs.first(where: { $0.connectionState == .connected && $0.liquidState != .empty })
    }

    private func syncSelection() {
        let mugs = bluetoothManager.mugs
        guard !mugs.isEmpty else {
            appState.selectedMugId = nil
            return
        }

        // If current selection is valid and meaningful, keep it.
        if let selected = selectedMug {
            if selected.connectionState == .connected && selected.liquidState != .empty {
                return
            }
        }

        // Prefer primary if connected+non-empty, else any non-empty, else primary, else first.
        if !appState.primaryMugId.isEmpty,
           let primary = mugs.first(where: { $0.id.uuidString == appState.primaryMugId }),
           primary.connectionState == .connected,
           primary.liquidState != .empty {
            appState.selectedMugId = primary.id
            return
        }

        if let nonEmpty = firstNonEmptyConnectedMug() {
            appState.selectedMugId = nonEmpty.id
            return
        }

        if let selected = selectedMug {
            // keep existing selection (even if empty/disconnected) as fallback
            appState.selectedMugId = selected.id
            return
        }

        if !appState.primaryMugId.isEmpty,
           let primary = mugs.first(where: { $0.id.uuidString == appState.primaryMugId }) {
            appState.selectedMugId = primary.id
            return
        }

        appState.selectedMugId = mugs.first?.id
    }
}

struct MugSwitcherView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var bluetoothManager: BluetoothManager

    var body: some View {
        Group {
            if let mug = selectedMug {
                MugControlView(mug: mug)
                    .id(mug.id)
            } else {
                Text("No mug selected").padding()
            }
        }
    }

    private var selectedMug: EmberMug? {
        guard let id = appState.selectedMugId else { return bluetoothManager.mugs.first }
        return bluetoothManager.mugs.first(where: { $0.id == id }) ?? bluetoothManager.mugs.first
    }
}
