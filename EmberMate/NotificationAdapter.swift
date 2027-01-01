//
//  NotificationAdapter.swift
//  EmberMate
//
//  Created by Matthew Nitschke on 12/16/23.
//

import Foundation
import SwiftUI
import Combine
import UserNotifications

class NotificationAdapter {
    private var appState: AppState
    private var bluetoothManager: BluetoothManager

    private var cancellables: Set<AnyCancellable> = []
    private var mugCancellables: [UUID: Set<AnyCancellable>] = [:]

    private var previousLiquidState: [UUID: LiquidState] = [:]
    private var lastNotifiedTemp: [UUID: Double] = [:]
    private var wasLowBattery: [UUID: Bool] = [:]
    
    init(appState: AppState, bluetoothManager: BluetoothManager) {
        self.appState = appState
        self.bluetoothManager = bluetoothManager

        bluetoothManager.$mugs
            .sink { [weak self] mugs in
                self?.attach(to: mugs)
            }
            .store(in: &cancellables)
    }

    private func attach(to mugs: [EmberMug]) {
        let currentIds = Set(mugs.map(\.id))
        mugCancellables = mugCancellables.filter { currentIds.contains($0.key) }

        for mug in mugs where mugCancellables[mug.id] == nil {
            var bag: Set<AnyCancellable> = []

            Publishers.CombineLatest(
                mug.$liquidState.dropFirst(),
                mug.$targetTemp.dropFirst()
            ).sink { [weak self] (newState, newTemp) in
                guard let self else { return }
                if newState == .stableTemperature && newTemp != self.lastNotifiedTemp[mug.id] {
                    self.notifyTemperatureReached(mug: mug)
                    self.lastNotifiedTemp[mug.id] = newTemp
                } else if self.previousLiquidState[mug.id] == .empty && newState == .filling {
                    self.lastNotifiedTemp[mug.id] = nil
                }
                self.previousLiquidState[mug.id] = newState
            }
            .store(in: &bag)

            mug.$batteryLevel
                .dropFirst()
                .sink { [weak self] newData in
                    guard let self else { return }
                    let wasLow = self.wasLowBattery[mug.id] ?? false
                    if newData <= self.appState.notifyAtBatteryPercentage.rawValue {
                        if !wasLow && !mug.isCharging {
                            self.notifyLowBattery(mug: mug)
                        }
                        self.wasLowBattery[mug.id] = true
                    } else {
                        self.wasLowBattery[mug.id] = false
                    }
                }
                .store(in: &bag)

            mugCancellables[mug.id] = bag
        }
    }


    func notifyTemperatureReached(mug: EmberMug) {
        if (!appState.notifyOnTemperatureReached) {
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "Target Temperature Reached"
        content.subtitle = "\(mug.displayName) is now \(getFormattedTemperature(mug.targetTemp, unit: appState.effectiveTemperatureUnit(from: bluetoothManager.mugs)))"
        content.sound = UNNotificationSound.default
        content.userInfo = ["icon": "AppIcon"]

        let request = UNNotificationRequest(identifier: "tempReached-\(mug.id.uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    func notifyLowBattery(mug: EmberMug) {
        if appState.notifyAtBatteryPercentage == .off {
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "Mug has low battery"
        content.subtitle = "\(mug.displayName) has reached \(appState.notifyAtBatteryPercentage) battery level. Charge to prevent the heater turning off"
        content.sound = UNNotificationSound.default
        content.userInfo = ["icon": "AppIcon"]

        let request = UNNotificationRequest(identifier: "lowBattery-\(mug.id.uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }
}
