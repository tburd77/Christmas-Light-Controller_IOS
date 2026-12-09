//
//  ViewController.swift
//  BLE_Test3
//
//  Created by Terry Burdett on 12/13/25.
//
//
//  ViewController.swift
//  BLE_Test3
//
//  Created by Terry Burdett on 12/13/25.
//

import UIKit
import CoreBluetooth

var selectedDeviceID: String?

class ViewController: UIViewController {

    @IBOutlet weak var tableView: UITableView!

    @IBAction func rescanForBLEDevices(_ sender: Any) {
        reScan()
    }
    var centralManager: CBCentralManager!
    var peripherals: [CBPeripheral] = []
    var peripheralNames: [UUID: String] = [:]



    // MARK: - Connected peripheral
    var connectedPeripheral: CBPeripheral?
    var rxChar: CBCharacteristic?
    var txChar: CBCharacteristic?
    var minuteTimer: Timer?

    /// The last command that couldn't be sent because the controller wasn't
    /// ready yet. Sent as soon as the connection is ready.
    var pendingCommand: String?

    // MARK: - Auto-reconnect (foreground only)
    /// The controller the user picked. If it drops while the app is open,
    /// a reconnect is left pending so it comes back on its own.
    var reconnectPeripheral: CBPeripheral?

    // MARK: - Stale device pruning
    /// A controller not heard from for this long is removed from the table.
    let staleTimeout: TimeInterval = 8
    /// How often the table is checked for stale controllers.
    let pruneInterval: TimeInterval = 2
    var pruneTimer: Timer?

    /// Duplicates must be allowed so every advertisement refreshes `lastSeen`;
    /// otherwise iOS reports each controller once and we can't tell it went away.
    let scanOptions: [String: Any] = [
        CBCentralManagerScanOptionAllowDuplicatesKey: true
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(setColor), name: Notification.Name(rawValue: "setColor"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appDidEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)

        tableView.dataSource = self
        tableView.delegate = self
        tableView.allowsSelection = true

        centralManager = CBCentralManager(delegate: self, queue: .main)

        startPruneTimer()
    }

    deinit {
        pruneTimer?.invalidate()
    }

    func startPruneTimer() {
        pruneTimer?.invalidate()
        pruneTimer = Timer.scheduledTimer(withTimeInterval: pruneInterval,
                                          repeats: true) { [weak self] _ in
            self?.pruneStaleDevices()
        }
    }

    func pruneStaleDevices() {
        guard centralManager.state == .poweredOn else { return }
        if BLEDeviceStore.shared.removeStale(olderThan: staleTimeout) {
            reloadTable()
        }
    }

    /// reloadData() drops the highlighted row, so put it back afterwards.
    func reloadTable() {
        tableView.reloadData()
        if let id = selectedDeviceID,
           let row = BLEDeviceStore.shared.devices.firstIndex(where: { $0.id == id }) {
            tableView.selectRow(at: IndexPath(row: row, section: 0),
                                animated: false,
                                scrollPosition: .none)
        }
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        
        if let id = selectedDeviceID,
              let row = BLEDeviceStore.shared.devices.firstIndex(
                  where: { $0.id == id }
              ) {
               tableView.selectRow(
                   at: IndexPath(row: row, section: 0),
                   animated: false,
                   scrollPosition: .none
               )
           }
    }

    func reScan() {
        print("rescan start")
        guard centralManager.state == .poweredOn else { return }

        centralManager.stopScan()

        DispatchQueue.main.async {
            self.peripherals.removeAll()
            self.peripheralNames.removeAll()
            BLEDeviceStore.shared.removeAllDisconnected()
            self.reloadTable()
        }

        // Give CoreBluetooth time to reset the scan
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            self.centralManager.scanForPeripherals(withServices: nil, options: self.scanOptions)
        }
        print("rescan end")
    }
    
    @objc func appDidBecomeActive() {
        if centralManager.state == .poweredOn {
            startReconnectIfNeeded()
            reScan()
        }
    }

    /// Going to the background: drop any pending reconnect so nothing keeps
    /// listening for an out-of-range controller while the app isn't in use.
    @objc func appDidEnterBackground() {
        if let p = reconnectPeripheral, p.state == .connecting {
            print("BLE reconnect paused (app in background)")
            centralManager.cancelPeripheralConnection(p)
        }
    }

    /// Leave a pending connect for the selected controller, but only while
    /// the app is open. iOS completes it whenever the controller is in range.
    func startReconnectIfNeeded() {
        guard UIApplication.shared.applicationState == .active,
              centralManager.state == .poweredOn,
              let p = reconnectPeripheral,
              p.state == .disconnected else { return }
        print("BLE reconnect pending: \(p.identifier)")
        p.delegate = self
        centralManager.connect(p, options: nil)
    }
    
    @objc func setColor() {
        send(bleSendText)
    }
}

// MARK: - CBCentralManagerDelegate
extension ViewController: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            peripherals.removeAll()
            
            central.scanForPeripherals(withServices: nil, options: scanOptions)

        }
        
        
        DispatchQueue.main.async {
                switch central.state {
                case .poweredOn:
                    self.navigationItem.title = "Scanning BLE Devices"

                case .poweredOff:
                    self.navigationItem.title = "Bluetooth Off"

                default:
                    self.navigationItem.title = "Bluetooth Unavailable"
                }
            }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String : Any],
                        rssi RSSI: NSNumber) {

        
        // Duplicates are now allowed, so this fires for every advertisement.
        // Only controllers (devices that advertise a name in manufacturer data)
        // are kept; other nearby Bluetooth devices are ignored.
        guard let data = advertisementData[
            CBAdvertisementDataManufacturerDataKey
        ] as? Data else { return }

        // Keep a strong reference to the peripheral (CoreBluetooth needs one).
        if !peripherals.contains(where: { $0.identifier == peripheral.identifier }) {
            peripherals.append(peripheral)
        }

        let id = String(decoding: data, as: UTF8.self)
        peripheralNames[peripheral.identifier] = id

        // upsert refreshes lastSeen; it only returns true for a brand-new
        // controller, so the table isn't reloaded on every advertisement.
        if BLEDeviceStore.shared.upsert(peripheral: peripheral, id: id) {
            reloadTable()
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didConnect peripheral: CBPeripheral) {
        // Forget the previous device's characteristics until discovery finishes
        rxChar = nil
        txChar = nil

        BLEDeviceStore.shared.setConnectionState(
                peripheral,
                connected: true
            )
            reloadTable()
        
        connectedPeripheral = peripheral
        peripheral.delegate = self
        peripheral.discoverServices([serviceUUID])
    }
    
    func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        print("BLE disconnected: \(peripheral.identifier) error: \(String(describing: error))")

        if peripheral.identifier == connectedPeripheral?.identifier {
            connectedPeripheral = nil
            rxChar = nil
            txChar = nil
        }

        BLEDeviceStore.shared.setConnectionState(
            peripheral,
            connected: false
        )
        reloadTable()

        // Auto-reconnect the selected controller (only while the app is open)
        if peripheral.identifier == reconnectPeripheral?.identifier {
            startReconnectIfNeeded()
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        print("BLE connect failed: \(peripheral.identifier) error: \(String(describing: error))")
        if peripheral.identifier == reconnectPeripheral?.identifier {
            startReconnectIfNeeded()
        }
    }

    
}

// MARK: - CBPeripheralDelegate
extension ViewController: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverServices error: Error?) {
        if let error = error {
            print("BLE service discovery error: \(error)")
        }
        guard let services = peripheral.services else { return }

        for service in services where service.uuid == serviceUUID {
            peripheral.discoverCharacteristics([rxUUID, txUUID], for: service)
  
        }
        
        
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        if let error = error {
            print("BLE characteristic discovery error: \(error)")
        }

        guard let characteristics = service.characteristics else { return }

        for char in characteristics {
            switch char.uuid {
            case rxUUID:
                rxChar = char
            case txUUID:
                txChar = char
                peripheral.setNotifyValue(true, for: char)
            default:
                break
            }
        }
        
        if rxChar != nil && txChar != nil {
            send("Hello ESP32 from IOS")

            // Send anything picked while the connection was still starting
            if let command = pendingCommand {
                pendingCommand = nil
                send(command)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {

        guard characteristic.uuid == txUUID,
              let data = characteristic.value,
              let text = String(data: data, encoding: .utf8) else { return }

        print("Received from ESP32:", text)

        // "STATE 0 <effect> r g b;1 <effect> r g b": what each channel is
        // showing, sent by the controller when the app connects
        if text.hasPrefix("STATE ") {
            let deviceID = BLEDeviceStore.shared.devices
                .first(where: { $0.peripheral.identifier == peripheral.identifier })?.id
                ?? selectedDeviceID ?? ""
            for part in text.dropFirst("STATE ".count).split(separator: ";") {
                let field = part.split(separator: " ")
                guard field.count == 5,
                      let channel = Int(field[0]),
                      let r = Float(field[2]),
                      let g = Float(field[3]),
                      let b = Float(field[4]) else { continue }
                ColorPickerViewController.applyControllerState(
                    deviceID: deviceID, channel: channel,
                    effect: String(field[1]), rgb: [r, g, b])
            }
            // Let the color screen show it, if it's open
            NotificationCenter.default.post(name: Notification.Name("controllerState"),
                                            object: deviceID)
        }
    }
}

// MARK: - UITableViewDataSource
extension ViewController: UITableViewDataSource {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return BLEDeviceStore.shared.devices.count
    }

    func tableView(_ tableView: UITableView,
                   cellForRowAt indexPath: IndexPath) -> UITableViewCell {

        let cell = tableView.dequeueReusableCell(withIdentifier: "BLECell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "BLECell")
    
        let device =
               BLEDeviceStore.shared.devices[indexPath.row]

        cell.backgroundColor = UIColor.green
        
           cell.textLabel?.text = device.id
           cell.detailTextLabel?.text =
               device.isConnected ? "Connected" : "Available"

        return cell
    }
}

// MARK: - UITableViewDelegate
extension ViewController: UITableViewDelegate {

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return "BLE Devices"
    }
    
     func tableView(
        _ tableView: UITableView,
        didSelectRowAt indexPath: IndexPath
    ) {

        let device = BLEDeviceStore.shared.devices[indexPath.row]
        selectedDeviceID = device.id

        // Disconnect a different controller that is still connected (or
        // connecting), so it starts advertising again and shows in the list.
        let previous = [connectedPeripheral, reconnectPeripheral].compactMap { $0 }
        reconnectPeripheral = device.peripheral      // set first, so the old one isn't auto-reconnected
        for old in previous
            where old.identifier != device.peripheral.identifier && old.state != .disconnected {
            centralManager.cancelPeripheralConnection(old)
        }
        pendingCommand = nil                         // don't send an old command to the new controller
 
        device.peripheral.delegate = self
        centralManager.connect(device.peripheral, options: nil)
        
        
        let vc = storyboard?.instantiateViewController(
            withIdentifier: "ColorPicker"
        )

        navigationController?.pushViewController(vc!, animated: true)
    }

}

// MARK: - Write to ESP32
extension ViewController {
    func send(_ text: String) {
        guard let rxChar = rxChar,
              let peripheral = connectedPeripheral,
              peripheral.state == .connected else {
            print("BLE send waiting (not connected yet): \(text)")
            pendingCommand = text      // sent when the connection is ready
            return
        }

        let data = text.data(using: .utf8)!
        peripheral.writeValue(data, for: rxChar, type: .withResponse)
    }
}
