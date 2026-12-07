//
//  BLEDeviceStore.swift
//  Christmas Light Controller
//
//  Created by Terry Burdett on 12/17/25.
//
//
//  BLEDeviceStore.swift
//  Christmas Light Controller
//
//  Created by Terry Burdett on 12/17/25.
//


import CoreBluetooth

final class BLEDeviceStore {

    static let shared = BLEDeviceStore()

    private(set) var devices: [BLEDevice] = []

    /// Adds or refreshes a device and stamps `lastSeen`.
    /// Returns true only when the list itself changed (new device), so callers
    /// can avoid reloading the table on every repeated advertisement.
    @discardableResult
    func upsert(
        peripheral: CBPeripheral,
        id: String
    ) -> Bool {
        if let index = devices.firstIndex(where: { $0.id == id }) {
            devices[index].peripheral = peripheral
            devices[index].lastSeen = Date()
            return false
        } else {
            devices.append(
                BLEDevice(
                    id: id,
                    peripheral: peripheral,
                    isConnected: false,
                    lastSeen: Date()
                )
            )
            return true
        }
    }

    func setConnectionState(
        _ peripheral: CBPeripheral,
        connected: Bool
    ) {
        guard let index = devices.firstIndex(
            where: { $0.peripheral == peripheral }
        ) else { return }

        devices[index].isConnected = connected
        // Give a just-disconnected device a fresh grace period so it isn't
        // pruned before it has had a chance to start advertising again.
        devices[index].lastSeen = Date()
    }

    /// Removes devices that have not been seen for `timeout` seconds.
    /// Devices that are connected (or connecting) are kept, since a connected
    /// peripheral normally stops advertising.
    /// Returns true if anything was removed.
    @discardableResult
    func removeStale(olderThan timeout: TimeInterval) -> Bool {
        let cutoff = Date().addingTimeInterval(-timeout)
        let before = devices.count
        devices.removeAll { device in
            let inUse = device.isConnected
                || device.peripheral.state == .connected
                || device.peripheral.state == .connecting
            return !inUse && device.lastSeen < cutoff
        }
        return devices.count != before
    }

    /// Used by the manual rescan: drop everything except active connections;
    /// whatever is still out there will be rediscovered by the new scan.
    func removeAllDisconnected() {
        devices.removeAll { device in
            !(device.isConnected
              || device.peripheral.state == .connected
              || device.peripheral.state == .connecting)
        }
    }
}
/*

import CoreBluetooth

final class BLEDeviceStore {

    static let shared = BLEDeviceStore()

    private(set) var devices: [BLEDevice] = []

    func upsert(
        peripheral: CBPeripheral,
        id: String
    ) {
        if let index = devices.firstIndex(where: { $0.id == id }) {
            devices[index].peripheral = peripheral
        } else {
            devices.append(
                BLEDevice(
                    id: id,
                    peripheral: peripheral,
                    isConnected: false
                )
            )
        }
    }

    func setConnectionState(
        _ peripheral: CBPeripheral,
        connected: Bool
    ) {
        guard let index = devices.firstIndex(
            where: { $0.peripheral == peripheral }
        ) else { return }

        devices[index].isConnected = connected
    }
}
*/
