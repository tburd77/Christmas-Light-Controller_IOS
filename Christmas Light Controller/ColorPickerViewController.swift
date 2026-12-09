//
//  SelectableObject.swift
//  Christmas Light Controller
//
//  Created by Terry Burdett on 12/13/25.
//
//
//  SelectableObject.swift
//  Christmas Light Controller
//
//  Created by Terry Burdett on 12/13/25.
//


import UIKit

/*struct SelectableObject {
    let id: Int
    let name: String
}*/

class ColorPickerViewController: UIViewController {

    // MARK: - UI

    @IBOutlet weak var previewView: UIView!
    @IBAction func redSlider(_ sender: Any) {
    }
    @IBAction func greenSlider(_ sender: Any) {
    }
    @IBAction func blueSlider(_ sender: Any) {
    }
    
    @IBOutlet weak var channel_Outlet: UISegmentedControl!
    @IBAction func channel(_ sender: Any) {
        switch channel_Outlet.selectedSegmentIndex
        {
        case 0: channelSelected = 0
        case 1: channelSelected = 1
        default:
            break
        }
        // Show which effect and color are active on the newly shown channel.
        refreshEffectList()
        restoreSliders()
      //  channelSelected =  channel_Outlet.selectedSegmentIndex
    }
    @IBOutlet weak var blueSlider_Outlet: UISlider!
    @IBOutlet weak var greenSlider_Outlet: UISlider!
    @IBOutlet weak var redSlider_Outlet: UISlider!
    @IBOutlet weak var tableView: UITableView!

    // MARK: - Data
    static let effectNames: [String] = [
        "RGB",
        "Rainbow",
        "Chase",
        "LarsonScanner",
        "PaletteCrossfade",
        "Sparkle",
        "Twinkle",
        "Fire2012",
       // "FadeStep",
        "Random",
        "CandyCane",
        "XmasTwinkle",
        "RedGreen",
        "Breathe",
        "ColorWipe",
        "TheaterChase",
        "Snowfall",
        "Confetti",
        "Swap"
    ]
    var objects: [String] { Self.effectNames }
    var channelSelected = 0
    private var selectedRow = 0

    /// Effects that use the RGB sliders' color. Their commands carry the color,
    /// and moving a slider updates them live.
    private let colorEffects: Set<String> = ["RGB", "Chase", "LarsonScanner", "Sparkle", "Twinkle",
                                             "Breathe", "TheaterChase", "Snowfall", "Swap"]

    /// Pending live update while a slider moves (limits sends to one per 0.15 s).
    private var pendingColorSend: DispatchWorkItem?

    /// Last effect sent per controller, per channel: [deviceID: [channel: row]].
    /// Static so it survives leaving and re-opening this screen.
    private static var activeEffects: [String: [Int: Int]] = [:]

    /// Last color sent per controller, per channel: [deviceID: [channel: [r, g, b]]].
    private static var activeColors: [String: [Int: [Float]]] = [:]

    private var deviceKey: String { selectedDeviceID ?? "" }

    /// Record what a controller reports it is showing (it sends this when the
    /// app connects), so the checkmark and sliders match the lights.
    static func applyControllerState(deviceID: String, channel: Int, effect: String, rgb: [Float]) {
        if let row = effectNames.firstIndex(of: effect) {
            activeEffects[deviceID, default: [:]][channel] = row
        }
        activeColors[deviceID, default: [:]][channel] = rgb
    }

    /// The controller reported its effects and colors: show them now.
    @objc private func controllerStateReceived(_ note: Notification) {
        guard (note.object as? String) == deviceKey else { return }
        refreshEffectList()
        restoreSliders()
    }

    /// Row of the effect that is active on the channel currently shown.
    private var activeRow: Int? {
        Self.activeEffects[deviceKey]?[channelSelected]
    }

    /// Reload the effects list so the checkmark and highlight match the
    /// active effect of the channel currently shown.
    private func refreshEffectList() {
        tableView.reloadData()
        if let row = activeRow {
            tableView.selectRow(at: IndexPath(row: row, section: 0),
                                animated: false,
                                scrollPosition: .none)
        }
    }


    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        title = selectedDeviceID//"RGB Controller"
        view.backgroundColor = .systemBackground
     
        setupUI()
        updatePreview()

        NotificationCenter.default.addObserver(self, selector: #selector(controllerStateReceived(_:)),
                                               name: Notification.Name("controllerState"), object: nil)
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        selectedRow = 0
        refreshEffectList()
        restoreSliders()
    }

    /// Put the sliders back to the last color sent to the channel shown.
    /// (Setting a slider's value in code doesn't send anything.)
    private func restoreSliders() {
        guard let c = Self.activeColors[deviceKey]?[channelSelected], c.count == 3 else { return }
        redSlider_Outlet.value = c[0]
        greenSlider_Outlet.value = c[1]
        blueSlider_Outlet.value = c[2]
        updatePreview()
    }
    
    @objc private func sliderChanged() {
        updatePreview()
        scheduleLiveColorUpdate()
    }

    /// While a slider moves, send the new color to the effect running on the
    /// channel shown — only if that effect uses a color. At most one send per
    /// 0.15 s, and the last slider position is always sent.
    private func scheduleLiveColorUpdate() {
        guard pendingColorSend == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.pendingColorSend = nil
            guard let row = self.activeRow,
                  row < self.objects.count,
                  self.colorEffects.contains(self.objects[row]) else { return }
            self.sendColorIfReady(row: row)
        }
        pendingColorSend = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func updatePreview() {
        previewView.backgroundColor = currentColor
    }

    private var currentColor: UIColor {
        UIColor(
            red: CGFloat(redSlider_Outlet.value / 255),
            green: CGFloat(greenSlider_Outlet.value / 255),
            blue: CGFloat(blueSlider_Outlet.value / 255),
            alpha: 1
        )
    }

    private func sendColorIfReady(row: Int? = nil) {
        let selectedRow = row ?? self.selectedRow
   
        if selectedRow < objects.count {

            let r = Int(redSlider_Outlet.value)
            let g = Int(greenSlider_Outlet.value)
            let b = Int(blueSlider_Outlet.value)
            
            var command = ""
            if selectedRow == 0 {
                command = "\(channelSelected) RGB \(r) \(g) \(b)\n"
            } else if colorEffects.contains(objects[selectedRow]) {
                // Color effects (see colorEffects): send the color with the effect
                command = "\(channelSelected) \(objects[selectedRow]) \(r) \(g) \(b)\n"
            }else {
              //  if selectedRow == 0 {
               //     command = "\(channelSelected) STEADY \(r) \(g) \(b)\n"
               // }else {
                command = String(channelSelected) + " " + objects[selectedRow]
               // }
            }
            // Remember the color for this channel when the command carries one
            if selectedRow == 0 || colorEffects.contains(objects[selectedRow]) {
                Self.activeColors[deviceKey, default: [:]][channelSelected] =
                    [redSlider_Outlet.value, greenSlider_Outlet.value, blueSlider_Outlet.value]
            }
            bleSendText = command
            NotificationCenter.default.post(name: Notification.Name(rawValue: "setColor"), object: nil)
        }
  
    }

    
}

private extension ColorPickerViewController {

    func setupUI() {

        previewView.layer.cornerRadius = 12
        previewView.layer.borderWidth = 1
        previewView.layer.borderColor = UIColor.secondaryLabel.cgColor

        [redSlider_Outlet, greenSlider_Outlet, blueSlider_Outlet].forEach {
            $0.minimumValue = 0
            $0.maximumValue = 255
            $0.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        }
        
        blueSlider_Outlet.value = 255

        redSlider_Outlet.tintColor = .systemRed
        greenSlider_Outlet.tintColor = .systemGreen
        blueSlider_Outlet.tintColor = .systemBlue

        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.delegate = self
        tableView.dataSource = self
    }

}

extension ColorPickerViewController: UITableViewDelegate, UITableViewDataSource {

    func tableView(_ tableView: UITableView,
                   numberOfRowsInSection section: Int) -> Int {
        objects.count
    }

    func tableView(_ tableView: UITableView,
                   cellForRowAt indexPath: IndexPath) -> UITableViewCell {
      
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        cell.textLabel?.text = objects[indexPath.row]

        // Annotate the effect that is active on the channel being shown.
        let isActive = indexPath.row == activeRow
        cell.accessoryType = isActive ? .checkmark : .none
        cell.textLabel?.font = isActive
            ? .boldSystemFont(ofSize: UIFont.labelFontSize)
            : .systemFont(ofSize: UIFont.labelFontSize)

        return cell
    }

    func tableView(_ tableView: UITableView,
                   didSelectRowAt indexPath: IndexPath) {

        
        selectedRow = indexPath.row
        Self.activeEffects[deviceKey, default: [:]][channelSelected] = indexPath.row

        refreshEffectList()
        sendColorIfReady()
    }
}
