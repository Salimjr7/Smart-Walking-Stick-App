import 'dart:async';
import 'dart:convert';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class AppBluetoothService {
  BluetoothDevice? connectedDevice;
  BluetoothCharacteristic? targetCharacteristic;
  StreamSubscription? _connectionSubscription;
  StreamSubscription? _scanSubscription;

  final StreamController<String> _dataStreamController =
      StreamController<String>.broadcast();
  Stream<String> get dataStream => _dataStreamController.stream;

  Future<void> startScan(Function(List<ScanResult>) onResults) async {
    // Start scanning
    await FlutterBluePlus.startScan(timeout: Duration(seconds: 15));

    _scanSubscription = FlutterBluePlus.scanResults.listen((results) {
      onResults(results);
    });
  }

  Future<void> stopScan() async {
    await FlutterBluePlus.stopScan();
    _scanSubscription?.cancel();
  }

  Future<void> connect(BluetoothDevice device) async {
    await device.connect(autoConnect: false);
    connectedDevice = device;

    _connectionSubscription = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected) {
        connectedDevice = null;
        targetCharacteristic = null;
      }
    });

    await _findTargetCharacteristic(device);
  }

  Future<void> _findTargetCharacteristic(BluetoothDevice device) async {
    // Note: The library returns a type that might be named BluetoothService,
    // so we use 'var' or the fully qualified name if needed, but 'var' usually suffices.
    List<BluetoothService> services = await device.discoverServices();

    for (var service in services) {
      // Look for characteristics that allow Write and Notify
      for (var characteristic in service.characteristics) {
        if (characteristic.properties.notify &&
            characteristic.properties.write) {
          targetCharacteristic = characteristic;

          // Listen for incoming data
          await characteristic.setNotifyValue(true);
          characteristic.lastValueStream.listen((value) {
            String data = utf8.decode(value);
            _dataStreamController.add(data);
          });

          return; // Found it
        }
      }
    }
  }

  Future<void> disconnect() async {
    await connectedDevice?.disconnect();
    _connectionSubscription?.cancel();
    _scanSubscription?.cancel();
    connectedDevice = null;
    targetCharacteristic = null;
  }

  Future<void> sendData(String data) async {
    if (connectedDevice != null && targetCharacteristic != null) {
      await targetCharacteristic!.write(
        utf8.encode(data),
        withoutResponse: true,
      );
    }
  }
}
