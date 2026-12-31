//
//  Test.swift
//  EmberMate
//
//  Created by Matthew Nitschke on 12/5/23.
//

import Foundation

import Cocoa
import UserNotifications
import SwiftUI

class ContextMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu()

    private var bluetoothManager: BluetoothManager
    private var openSettings: () -> Void

    init(bluetoothManager: BluetoothManager, openSettings: @escaping () -> Void) {
        self.bluetoothManager = bluetoothManager
        self.openSettings = openSettings

        super.init()

        let preferencesMenuItem = NSMenuItem(
            title: "Preferences",
            action: #selector(preferencesClicked(_:)),
            keyEquivalent: ",",
        )
        preferencesMenuItem.target = self
        menu.addItem(preferencesMenuItem)
        
        menu.addItem(NSMenuItem.separator())

        menu.addItem(NSMenuItem(
            title: "Quit",
            action: #selector(NSApplication.shared.terminate(_:)),
            keyEquivalent: "Q"
        ))

        // Set the menu delegate
        menu.delegate = self
    }
    
    @objc open func preferencesClicked(_ sender: NSMenuItem) {
        NSApp.activate(ignoringOtherApps: true)
        self.openSettings()
    }
}
