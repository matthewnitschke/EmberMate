//
//  BluetoothManager.swift
//  EmberMate
//
//  Created by Matthew Nitschke on 11/28/23.
//

import CoreBluetooth
import AppKit
import Combine

class BluetoothManager: NSObject, ObservableObject {
    // How often we actively poke the mug to prove the link is still alive.
    private let heartbeatInterval: TimeInterval = 5
    // If the mug hasn't responded at all within this window, we treat the
    // connection as stale ("zombie") and force a reconnect.
    private let staleThreshold: TimeInterval = 12

    private var centralManager: CBCentralManager?
    @Published var discoveredPeripherals: [CBPeripheral] = []
    @Published var mugs: [EmberMug] = []

    private var mugCancellables: [UUID: AnyCancellable] = [:]

    private var recentlySeen: Set<CBPeripheral> = []
    private var staleTimer: Timer?
    private var heartbeatTimer: Timer?
    private var isScanning = false

    private let knownMugsDefaultsKey = "knownMugIds"
    private let legacyPeripheralIdentifierKey = "peripheralIdentifier"

    var knownMugIds: [UUID] {
        get {
            let stored = UserDefaults.standard.stringArray(forKey: knownMugsDefaultsKey) ?? []
            return stored.compactMap(UUID.init(uuidString:))
        }
        set {
            let values = newValue.map(\.uuidString)
            UserDefaults.standard.set(values, forKey: knownMugsDefaultsKey)
        }
    }

    override init() {
        super.init()
        migrateLegacyPeripheralIdentifier()
        self.centralManager = CBCentralManager(delegate: self, queue: .main)

        // After the machine wakes, BLE connections are frequently stale but
        // macOS still reports them as connected. Give the mug a fresh grace
        // window to respond before the heartbeat starts forcing reconnects.
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }

    private func migrateLegacyPeripheralIdentifier() {
        guard knownMugIds.isEmpty,
              let existingIdentifier = UserDefaults.standard.string(forKey: legacyPeripheralIdentifierKey),
              let uuid = UUID(uuidString: existingIdentifier) else {
            return
        }
        knownMugIds = [uuid]
    }

    @objc private func systemDidWake() {
        for mug in mugs where mug.connectionState == .connected {
            mug.markAlive()
            mug.ping()
        }
    }

    private func sortDiscoveredPeripherals() {
        discoveredPeripherals.sort { lhs, rhs in
            let lhsName = lhs.name ?? ""
            let rhsName = rhs.name ?? ""
            if lhsName != rhsName { return lhsName < rhsName }
            return lhs.identifier.uuidString < rhs.identifier.uuidString
        }
    }

    func stopScanning() {
        isScanning = false
        centralManager?.stopScan()
        staleTimer?.invalidate()
        staleTimer = nil
    }

    func startScanning() {
        guard centralManager?.state == .poweredOn else { return }
        isScanning = true
        centralManager?.scanForPeripherals(
            withServices: [CBUUID(string: "fc543622-236c-4c94-8fa9-944a3e5353fa")],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )

        staleTimer?.invalidate()
        staleTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let seen = self.recentlySeen
            self.recentlySeen.removeAll()

            // Keep only currently-discovered/unknown peripherals in the add list.
            let connectedIds = Set(self.mugs.compactMap { $0.peripheral?.identifier })
            self.discoveredPeripherals = seen.filter { !connectedIds.contains($0.identifier) && !self.knownMugIds.contains($0.identifier) }
            self.sortDiscoveredPeripherals()
        }
    }

    func mug(for peripheral: CBPeripheral) -> EmberMug? {
        mugs.first(where: { $0.id == peripheral.identifier })
    }

    private func track(mug: EmberMug) {
        mugCancellables[mug.id] = mug.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    func addMug(peripheral: CBPeripheral) {
        if let existing = mug(for: peripheral) {
            if existing.connectionState == .disconnected {
                connect(mug: existing, peripheral: peripheral)
            }
            return
        }

        let mug = EmberMug(id: peripheral.identifier, peripheral: peripheral)
        mug.deviceName = peripheral.name ?? ""
        mugs.append(mug)
        track(mug: mug)
        knownMugIds = Array(Set(knownMugIds).union([peripheral.identifier]))
        loadMugOrder()
        connect(mug: mug, peripheral: peripheral)
        startScanning()
    }

    func connect(mug: EmberMug, peripheral: CBPeripheral? = nil) {
        guard let centralManager else { return }
        let targetPeripheral = peripheral ?? mug.peripheral
        guard let targetPeripheral else { return }

        mug.userRequestedDisconnect = false
        mug.connectionState = .connecting
        mug.peripheral = targetPeripheral
        targetPeripheral.delegate = mug
        centralManager.connect(targetPeripheral, options: nil)

        knownMugIds = Array(Set(knownMugIds).union([targetPeripheral.identifier]))
        startScanning()
    }

    func connectKnownMug(id: UUID) {
        guard let centralManager, centralManager.state == .poweredOn else { return }
        let peripherals = centralManager.retrievePeripherals(withIdentifiers: [id])
        guard let peripheral = peripherals.first else { return }

        let mug = mug(for: peripheral) ?? {
            let newMug = EmberMug(id: id, peripheral: peripheral)
            newMug.deviceName = peripheral.name ?? ""
            mugs.append(newMug)
            track(mug: newMug)
            loadMugOrder()
            return newMug
        }()

        if mug.connectionState == .disconnected || mug.connectionState == .reConnecting {
            connect(mug: mug, peripheral: peripheral)
        }
    }

    func disconnect(mug: EmberMug) {
        mug.userRequestedDisconnect = true
        mug.connectionState = .disconnected
        if let peripheral = mug.peripheral {
            centralManager?.cancelPeripheralConnection(peripheral)
        }
    }

    func forgetMug(_ mug: EmberMug) {
        disconnect(mug: mug)
        knownMugIds = knownMugIds.filter { $0 != mug.id }
        UserDefaults.standard.removeObject(forKey: "mugNickname_\(mug.id.uuidString)")
        mugCancellables.removeValue(forKey: mug.id)
        mugs.removeAll { $0.id == mug.id }
    }

    // MARK: - Heartbeat

    private func startHeartbeat() {
        stopHeartbeat()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: heartbeatInterval, repeats: true) { [weak self] _ in
            self?.checkHeartbeats()
        }
    }

    private func stopHeartbeat() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
    }

    private func checkHeartbeats() {
        for mug in mugs where mug.connectionState == .connected {
            let elapsed = Date().timeIntervalSince(mug.lastResponseTime)
            if elapsed > staleThreshold {
                print("Mug connection stale (\(Int(elapsed))s with no response) for \(mug.displayName). Forcing reconnect.")
                forceReconnect(mug: mug)
                continue
            }
            mug.ping()
        }
    }

    private func forceReconnect(mug: EmberMug) {
        guard let peripheral = mug.peripheral else { return }
        mug.connectionState = .reConnecting
        centralManager?.cancelPeripheralConnection(peripheral)

        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, mug.connectionState == .reConnecting else { return }
            self.centralManager?.connect(peripheral, options: nil)
        }
    }

    func reorderMugs(from source: IndexSet, to destination: Int) {
        mugs.move(fromOffsets: source, toOffset: destination)
        saveMugOrder()
    }
    
    private func saveMugOrder() {
        let order = mugs.map { $0.id.uuidString }
        UserDefaults.standard.set(order, forKey: "mugOrder")
    }
    
    private func loadMugOrder() {
        guard let order = UserDefaults.standard.stringArray(forKey: "mugOrder") else { return }
        
        let orderedIds = order.compactMap { UUID(uuidString: $0) }
        var orderedMugs: [EmberMug] = []
        
        // Add mugs in the saved order
        for id in orderedIds {
            if let mug = mugs.first(where: { $0.id == id }) {
                orderedMugs.append(mug)
            }
        }
        
        // Add any new mugs that weren't in the saved order
        for mug in mugs {
            if !orderedMugs.contains(where: { $0.id == mug.id }) {
                orderedMugs.append(mug)
            }
        }
        
        mugs = orderedMugs
    }
    
    func connectedMugs() -> [EmberMug] {
        mugs.filter { $0.connectionState == .connected }
    }
}

extension BluetoothManager: CBCentralManagerDelegate {


    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            // Try to reconnect to known devices
            for id in knownMugIds {
                connectKnownMug(id: id)
            }
            startScanning()
            startHeartbeat()
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String : Any],
        rssi RSSI: NSNumber
    ) {
        recentlySeen.insert(peripheral)

        // If this is a known mug, make sure we have a model for it and connect if needed.
        if knownMugIds.contains(peripheral.identifier) {
            let mug = mug(for: peripheral) ?? {
                let newMug = EmberMug(id: peripheral.identifier, peripheral: peripheral)
                newMug.deviceName = peripheral.name ?? ""
                mugs.append(newMug)
                track(mug: newMug)
                loadMugOrder()
                return newMug
            }()
            if let name = peripheral.name, !name.isEmpty, mug.deviceName.isEmpty {
                mug.deviceName = name
            }
            if !mug.userRequestedDisconnect && (mug.connectionState == .disconnected || mug.connectionState == .reConnecting) {
                connect(mug: mug, peripheral: peripheral)
            }
            return
        }

        // Unknown mug: expose for "Add Mug" UI
        if !discoveredPeripherals.contains(peripheral) {
            self.discoveredPeripherals.append(peripheral)
            sortDiscoveredPeripherals()
        }
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        print("Failed to connect: \(error?.localizedDescription ?? "unknown error")")
        guard let mug = mug(for: peripheral) else { return }
        guard mug.connectionState == .reConnecting || mug.connectionState == .connecting else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, mug.connectionState == .reConnecting || mug.connectionState == .connecting else { return }
            self.centralManager?.connect(peripheral, options: nil)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let mug = mug(for: peripheral) ?? {
            let newMug = EmberMug(id: peripheral.identifier, peripheral: peripheral)
            newMug.deviceName = peripheral.name ?? ""
            mugs.append(newMug)
            track(mug: newMug)
            loadMugOrder()
            return newMug
        }()

        mug.peripheral = peripheral
        mug.connectionState = .connected
        mug.markAlive()
        if let name = peripheral.name, !name.isEmpty { mug.deviceName = name }
        peripheral.delegate = mug
        peripheral.discoverServices(nil)

        // Keep scanning so we can discover additional mugs / reconnect others.
        startScanning()
        startHeartbeat()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard let mug = mug(for: peripheral) else { return }

        // Re-connect whenever we were connected (unexpected drop) or are
        // explicitly re-connecting (stale link detected by the heartbeat).
        // A user-initiated disconnect leaves `state == .disconnected`, so we
        // correctly do NOT reconnect in that case.
        if mug.connectionState == .connected || mug.connectionState == .reConnecting {
            mug.connectionState = .reConnecting
            central.connect(peripheral, options: nil)
        } else {
            mug.connectionState = .disconnected
        }

        startScanning()
    }
}
