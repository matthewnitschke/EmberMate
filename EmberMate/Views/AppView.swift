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
        Group {
            switch bluetoothManager.state {
            case .connected: MugControlView()
            case .disconnected, .connecting: ConnectMugView()
            case .reConnecting: Text("Device Lost, Searching...").padding()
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
    }
}
