//
//  AppState.swift
//  EmberMate
//
//  Created by Matthew Nitschke on 12/10/23.
//

import SwiftUI
import Foundation
import Combine
import UserNotifications

class AppState: ObservableObject {
    var timer: Timer?

    // this value is not persisted, only published
    @Published var selectedPreset: Preset?

    @Published var countdown: Int?

    @AppStorage("timers") var timers: [String] = ["4:00", "5:00", "6:00"]
    @AppStorage("presets") var presets: [Preset] = [
        Preset(
            icon: "cup.and.saucer.fill",
            name: "Latte",
            temperature: 52.0
        ),
        Preset(
            icon: "mug.fill",
            name: "Coffee",
            temperature: 55.0
        ),
        Preset(
            icon: "leaf.fill",
            name: "Tea",
            temperature: 60.0
        )
    ]

    @Published var notificationsDisabled = false
    
    @AppStorage("notifyOnTemperatureReached") var notifyOnTemperatureReached: Bool = true
    @AppStorage("notifyAtBatteryPercentage") var notifyAtBatteryPercentage: LowBatteryLevel = .default
    
    @Published var availableUpdate: String?
    @Published var selectedSettingsTab: String = "general"
    
    @AppStorage("primaryMugId") var primaryMugId: String = ""
    @Published var selectedMugId: UUID?

    @AppStorage("temperatureUnit") private var temperatureUnitRaw: Int = TemperatureUnit.celcius.rawValue
    @AppStorage("hasTemperatureUnitSetting") private var hasTemperatureUnitSetting: Bool = false

    var temperatureUnit: TemperatureUnit {
        get { TemperatureUnit(rawValue: temperatureUnitRaw) ?? .celcius }
        set {
            objectWillChange.send()
            temperatureUnitRaw = newValue.rawValue
            hasTemperatureUnitSetting = true
        }
    }

    func effectiveTemperatureUnit(from mugs: [EmberMug]) -> TemperatureUnit {
        if hasTemperatureUnitSetting {
            return temperatureUnit
        }
        if let firstConnected = mugs.first(where: { $0.connectionState == .connected }) {
            return firstConnected.temperatureUnit
        }
        if let first = mugs.first {
            return first.temperatureUnit
        }
        return .celcius
    }

    func isPrimary(_ mug: EmberMug) -> Bool {
        primaryMugId == mug.id.uuidString
    }

    func setPrimary(_ mug: EmberMug) {
        objectWillChange.send()
        primaryMugId = mug.id.uuidString
    }

    func clearPrimary() {
        objectWillChange.send()
        primaryMugId = ""
    }

    func saveLocalNickname(_ nickname: String, for mug: EmberMug) {
        let trimmed = String(nickname.prefix(16))
        let key = "mugNickname_\(mug.id.uuidString)"
        if trimmed.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
            mug.localNickname = ""
            if let onDeviceName = mug.onDeviceName, !onDeviceName.isEmpty {
                mug.deviceName = onDeviceName
            } else if let peripheralName = mug.peripheral?.name, !peripheralName.isEmpty {
                mug.deviceName = peripheralName
            } else {
                mug.deviceName = "Ember Mug"
            }
        } else {
            UserDefaults.standard.set(trimmed, forKey: key)
            mug.localNickname = trimmed
            mug.deviceName = trimmed
        }
    }

    // Seasonal snowfall. Only shown during December
    @AppStorage("christmasModeEnabled") var christmasModeEnabled: Bool = true

    var isDecember: Bool {
        Calendar.current.component(.month, from: Date()) == 12
    }

    var shouldShowSnowfall: Bool {
        isDecember && christmasModeEnabled
    }

    @AppStorage("autoCheckForUpdates") var autoCheckForUpdates: Bool = true
    @AppStorage("lastUpdateCheck") private var lastUpdateCheck: Double = 0
    // Only ever holds the single version the user dismissed. Cleared once a newer version is found
    @AppStorage("ignoredUpdateVersion") private var ignoredUpdateVersion: String = ""
    
    private var cancellables: Set<AnyCancellable> = []

    init() {
        Task { @MainActor in
            migrateUserDefaults()
            await requestNotificationAuthorization(provisional: true)
            await updateNotificationsDisabled()
        }
        if autoCheckForUpdates {
            checkForUpdates()
            lastUpdateCheck = Date().timeIntervalSince1970
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationDidBecomeActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    @objc private func applicationDidBecomeActive() {
        guard autoCheckForUpdates else { return }
        let now = Date().timeIntervalSince1970
        let hoursSinceLastCheck = (now - lastUpdateCheck) / 3600
        if hoursSinceLastCheck >= 24 {
            lastUpdateCheck = now
            checkForUpdates()
        }
    }

    func checkForUpdates() {
        Task {
            guard let latest = await getLatestVersion(), latest != Bundle.main.appVersion else {
                return
            }

            await MainActor.run {
                // The ignored version is no longer the latest, so there is no reason to keep it around
                if latest != self.ignoredUpdateVersion {
                    self.ignoredUpdateVersion = ""
                }
                self.availableUpdate = latest
            }
        }
    }

    // The main page hides the version the user dismissed. Everything else (e.g. About) always shows the latest
    var shouldShowUpdateBanner: Bool {
        guard autoCheckForUpdates, let availableUpdate else { return false }
        return availableUpdate != ignoredUpdateVersion
    }

    func dismissAvailableUpdate() {
        guard let update = availableUpdate else { return }

        objectWillChange.send()
        ignoredUpdateVersion = update
    }
    
    @MainActor
    func migrateUserDefaults() {
        if let oldValue = UserDefaults.standard.object(forKey: "notifyOnLowBattery") as? Bool {
            self.notifyAtBatteryPercentage = oldValue ? .default : .off
            UserDefaults.standard.removeObject(forKey: "notifyOnLowBattery")
        }
    }
    
    @MainActor
    func updateNotificationsDisabled() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        self.notificationsDisabled = settings.authorizationStatus == .denied
    }

    @MainActor
    private func requestNotificationAuthorization(provisional: Bool) async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        
        guard settings.authorizationStatus == .notDetermined
            || !provisional && settings.authorizationStatus == .provisional
        else {
            return
        }
        
        do {
            var options: UNAuthorizationOptions = [.alert, .sound]
            if provisional {
                options.insert(.provisional)
            }
            
            let authorized = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: options)
            
            print("Notifications \(authorized ? "" : "not ")authorized")
        } catch {
            print("Notifications not authorized: \(error)")
        }
    }
    
    func startTimer(_ time: Int) {
        timer?.invalidate()
        
        Task { @MainActor in
            await requestNotificationAuthorization(provisional: false)
        }
        
        self.countdown = time
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { t in
            self.countdown! -= 1
            if self.countdown! == 0 {
                self.stopTimer()

                let content = UNMutableNotificationContent()
                content.title = "Ember Timer Complete"
                content.subtitle = "Your timer is complete"
                content.sound = UNNotificationSound.default
                content.userInfo = ["icon": "AppIcon"]

                let request = UNNotificationRequest(identifier: "timerDone", content: content, trigger: nil)
                UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
            }
        }
    }

    func stopTimer() {
        timer?.invalidate()
        countdown = nil
    }
}

class Preset: Identifiable, ObservableObject, Codable {
    var id = UUID().uuidString
    @Published var icon: String = "mug.fill"
    @Published var name: String = "Coffee"
    @Published var temperature: Double = 55.0

    private enum CodingKeys: String, CodingKey {
        case id
        case icon
        case name
        case temperature
    }

    init(
        icon: String = "mug.fill",
        name: String = "Coffee",
        temperature: Double = 55.0
    ) {
        self.icon = icon
        self.name = name
        self.temperature = temperature
    }

    required init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        icon = try container.decode(String.self, forKey: .icon)
        name = try container.decode(String.self, forKey: .name)
        temperature = try container.decode(Double.self, forKey: .temperature)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(icon, forKey: .icon)
        try container.encode(name, forKey: .name)
        try container.encode(temperature, forKey: .temperature)
    }
}

extension AppState {
    enum LowBatteryLevel: Int, CaseIterable, CustomStringConvertible {
        static let `default` = LowBatteryLevel.fifteen
        
        case off     = 0
        case five    = 5
        case ten     = 10
        case fifteen = 15
        case twenty  = 20
        
        init?(rawValue: Int) {
            switch rawValue {
            case 0: self = .off
            case 5: self = .five
            case 10: self = .ten
            case 15: self = .fifteen
            case 20: self = .twenty
            default: self = LowBatteryLevel.default
            }
        }
        
        var description: String {
            if self == .off {
                return "Off"
            }
            
            return getFormattedBatteryLevel(self.rawValue)
        }
    }
}
