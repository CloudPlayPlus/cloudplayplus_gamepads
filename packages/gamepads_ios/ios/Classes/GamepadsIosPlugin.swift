import Flutter
import UIKit
import GameController

public class GamepadsIosPlugin: NSObject, FlutterPlugin {
  private var channel: FlutterMethodChannel!
  private var controllerIds = [GCController: Int]()
  private var nextControllerId = 1
  private var systemGesturesEnabled = true
  private var rumbleBackend: Any?
  @available(iOS 14.0, *)
  private var rumble: GamepadRumble {
    if let value = rumbleBackend as? GamepadRumble { return value }
    let value = GamepadRumble()
    rumbleBackend = value
    return value
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = GamepadsIosPlugin()
    instance.channel = FlutterMethodChannel(name: "xyz.luan/gamepads", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: instance.channel)

    NotificationCenter.default.addObserver(
      instance,
      selector: #selector(instance.controllerConnected),
      name: .GCControllerDidConnect,
      object: nil
    )

    NotificationCenter.default.addObserver(
      instance,
      selector: #selector(instance.controllerDisconnected),
      name: .GCControllerDidDisconnect,
      object: nil
    )

    for controller in GCController.controllers() {
      instance.setupController(controller)
    }
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if ["hasRumble", "rumble", "stopRumble"].contains(call.method) {
      guard #available(iOS 14.0, *), let args = call.arguments as? [String: Any],
            let id = args["gamepadId"] as? String, let number = Int(id),
            let controller = controllerIds.first(where: { $0.value == number })?.key
            else { result(false); return }
      if call.method == "hasRumble" { result(rumble.has(controller)); return }
      if call.method == "stopRumble" { result(rumble.stop(controller)); return }
      guard let low = args["lowFrequency"] as? Double,
            let high = args["highFrequency"] as? Double,
            let duration = args["durationMillis"] as? Int else { result(false); return }
      result(rumble.set(controller, low: low, high: high, duration: duration))
    } else if call.method == "setSystemGesturesEnabled" {
      guard #available(iOS 14.0, *), let args = call.arguments as? [String: Any],
            let enabled = args["enabled"] as? Bool else { result(false); return }
      systemGesturesEnabled = enabled
      for controller in GCController.controllers() {
        applySystemGestureState(controller)
      }
      result(true)
    } else if call.method == "listGamepads" {
      let gamepads = controllerIds.compactMap { (controller, id) -> [String: Any]? in
        guard let vendorName = controller.vendorName else { return nil }
        return [
          "id": String(id),
          "name": vendorName
        ]
      }
      result(gamepads)
    } else {
      result(FlutterMethodNotImplemented)
    }
  }

  @objc private func controllerConnected(notification: Notification) {
    if let controller = notification.object as? GCController {
      setupController(controller)
    }
  }

  @objc private func controllerDisconnected(notification: Notification) {
    if let controller = notification.object as? GCController {
      controllerIds.removeValue(forKey: controller)
      // Optional: send disconnection event
    }
  }

  private func setupController(_ controller: GCController) {
    if controllerIds[controller] == nil {
      controllerIds[controller] = nextControllerId
      nextControllerId += 1
    }

    if #available(iOS 14.0, *) { applySystemGestureState(controller) }

    guard let gamepad = controller.extendedGamepad else { return }
    let gamepadId = controllerIds[controller]!

    // D-Pad
    gamepad.dpad.valueChangedHandler = { [weak self] _, xValue, yValue in
      self?.sendEvent(gamepadId: gamepadId, key: "dpad - xAxis", value: xValue, isAnalog: true)
      self?.sendEvent(gamepadId: gamepadId, key: "dpad - yAxis", value: yValue, isAnalog: true)
    }

    // Left stick
    gamepad.leftThumbstick.valueChangedHandler = { [weak self] _, xValue, yValue in
      self?.sendEvent(gamepadId: gamepadId, key: "leftStick - xAxis", value: xValue, isAnalog: true)
      self?.sendEvent(gamepadId: gamepadId, key: "leftStick - yAxis", value: yValue, isAnalog: true)
    }

    // Right stick
    gamepad.rightThumbstick.valueChangedHandler = { [weak self] _, xValue, yValue in
      self?.sendEvent(gamepadId: gamepadId, key: "rightStick - xAxis", value: xValue, isAnalog: true)
      self?.sendEvent(gamepadId: gamepadId, key: "rightStick - yAxis", value: yValue, isAnalog: true)
    }

    // Triggers (ANALOG)
    gamepad.leftTrigger.valueChangedHandler = { [weak self] _, value, _ in
      self?.sendEvent(gamepadId: gamepadId, key: "leftTrigger", value: value, isAnalog: true)
    }

    gamepad.rightTrigger.valueChangedHandler = { [weak self] _, value, _ in
      self?.sendEvent(gamepadId: gamepadId, key: "rightTrigger", value: value, isAnalog: true)
    }

    // Digital buttons
    var buttons: [(GCControllerButtonInput?, String)] = [
      (gamepad.buttonA, "buttonA"),
      (gamepad.buttonB, "buttonB"),
      (gamepad.buttonX, "buttonX"),
      (gamepad.buttonY, "buttonY"),
      (gamepad.leftShoulder, "leftShoulder"),
      (gamepad.rightShoulder, "rightShoulder"),
      (gamepad.leftThumbstickButton, "leftThumbstickButton"),
      (gamepad.rightThumbstickButton, "rightThumbstickButton")
    ]

    if #available(iOS 14.0, *) {
      buttons.append((gamepad.buttonMenu, "buttonMenu"))
      buttons.append((gamepad.buttonOptions, "buttonOptions"))
      buttons.append((gamepad.buttonHome, "buttonHome"))
    }

    for (button, name) in buttons {
      button?.valueChangedHandler = { [weak self] _, _, pressed in
        self?.sendEvent(gamepadId: gamepadId, key: name, value: pressed ? 1.0 : 0.0, isAnalog: false)
      }
    }
  }

  /// Back (screenshot / screen recording) and Home (game overlay) are claimed
  /// by the system by default, which delays or withholds them from the app.
  @available(iOS 14.0, *)
  private func applySystemGestureState(_ controller: GCController) {
    guard let gamepad = controller.extendedGamepad else { return }
    let state: GCControllerElement.SystemGestureState = systemGesturesEnabled ? .enabled : .disabled
    gamepad.buttonOptions?.preferredSystemGestureState = state
    gamepad.buttonHome?.preferredSystemGestureState = state
  }

  private func sendEvent(gamepadId: Int, key: String, value: Float, isAnalog: Bool) {
    channel.invokeMethod("onGamepadEvent", arguments: [
      "type": isAnalog ? "analog" : "button",
      "gamepadId": String(gamepadId),
      "key": key,
      "value": value,
      "time": Int(Date().timeIntervalSince1970 * 1000)
    ])
  }
}
