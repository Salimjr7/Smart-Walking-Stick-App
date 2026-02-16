import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:smart_stick_app/screens/settings_screen.dart';
import 'package:smart_stick_app/screens/gemini_live_screen.dart';
import 'package:smart_stick_app/services/bluetooth_service.dart';
import 'package:smart_stick_app/services/emergency_service.dart';
import 'package:smart_stick_app/services/shake_service.dart';
import 'package:geolocator/geolocator.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.onLogout});

  final Future<void> Function()? onLogout;

  @override
  _HomeScreenState createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final AppBluetoothService _bluetoothService = AppBluetoothService();
  final EmergencyService _emergencyService = EmergencyService();
  late ShakeService _shakeService;

  String _statusMessage = "Disconnected";
  bool _isConnecting = false;

  @override
  void initState() {
    super.initState();
    _shakeService = ShakeService(onShake: _onPhoneShake);
    _shakeService.startListening();

    // Auto-check services on startup
    _checkPermissionsAndServices();

    // Listen to data from stick (e.g., 'E' for Emergency)
    _bluetoothService.dataStream.listen((data) {
      if (data.contains('E')) {
        _onStickEmergencySignal();
      }
    });
  }

  Future<void> _checkPermissionsAndServices() async {
    // 1. Auto-turn on Bluetooth (Android only)
    if (await FlutterBluePlus.adapterState.first == BluetoothAdapterState.off) {
      try {
        await FlutterBluePlus.turnOn();
      } catch (e) {
        print("Could not turn on Bluetooth: $e");
      }
    }

    // 2. Check Permissions & Location Service
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    // 3. Auto-request Location Service (GPS) if off
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      // We cannot forcefully turn it on, but we can open the settings
      // Showing a dialog to be polite
      _showLocationDialog();
    }
  }

  void _showLocationDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text("Enable Location"),
        content: Text(
          "To send emergency alerts with your location, please enable GPS.",
        ),
        actions: [
          TextButton(
            child: Text("Cancel"),
            onPressed: () => Navigator.pop(context),
          ),
          TextButton(
            child: Text("Open Settings"),
            onPressed: () {
              Geolocator.openLocationSettings();
              Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _shakeService.stopListening();
    _bluetoothService.disconnect();
    super.dispose();
  }

  void _onPhoneShake() {
    print("Shake Detected! Finding Stick...");
    _findStick();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("Shake Detected! Beeping Stick..."),
        duration: Duration(seconds: 1),
      ),
    );
  }

  void _onStickEmergencySignal() {
    print("Emergency Signal Received from Stick!");
    _emergencyService.triggerEmergency();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("Emergency Button Pressed on Stick! Sending SMS..."),
        backgroundColor: Colors.red,
        duration: Duration(seconds: 4),
      ),
    );
  }

  void _scanAndConnect() async {
    setState(() {
      _isConnecting = true;
      _statusMessage = "Scanning...";
    });

    try {
      await _bluetoothService.startScan((results) async {
        for (ScanResult r in results) {
          // Replace 'HC-05' with your module's actual name
          if (r.device.name == "HC-05" ||
              r.device.name == "HM-10" ||
              r.device.name.contains("Stick")) {
            await _bluetoothService.stopScan();
            setState(() {
              _statusMessage = "Connecting to ${r.device.name}...";
            });

            await _bluetoothService.connect(r.device);
            setState(() {
              _statusMessage = "Connected to ${r.device.name}";
              _isConnecting = false;
            });
            break;
          }
        }
      });
    } catch (e) {
      setState(() {
        _isConnecting = false;
        _statusMessage = "Connection Failed: $e";
      });
    }
  }

  void _findStick() {
    if (_bluetoothService.connectedDevice != null) {
      _bluetoothService.sendData("F");
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Stick not connected!")));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Smart Stick App"),
        actions: [
          if (widget.onLogout != null)
            IconButton(
              tooltip: 'Logout',
              icon: const Icon(Icons.logout),
              onPressed: () async {
                await widget.onLogout!.call();
              },
            ),
          IconButton(
            icon: Icon(Icons.settings),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => SettingsScreen()),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Status Card
            Card(
              color: Colors.blue.shade50,
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Column(
                  children: [
                    Icon(Icons.bluetooth, size: 50, color: Colors.blue),
                    SizedBox(height: 10),
                    Text(
                      _statusMessage,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: 10),
                    if (!_statusMessage.startsWith("Connected"))
                      ElevatedButton(
                        onPressed: _isConnecting ? null : _scanAndConnect,
                        child: Text(
                          _isConnecting ? "Scanning..." : "Connect to Stick",
                        ),
                      )
                    else
                      ElevatedButton(
                        onPressed: () async {
                          await _bluetoothService.disconnect();
                          setState(() {
                            _statusMessage = "Disconnected";
                          });
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red,
                        ),
                        child: Text("Disconnect"),
                      ),
                  ],
                ),
              ),
            ),

            Spacer(),

            // Giant Accessibility Button
            Expanded(
              flex: 2,
              child: ElevatedButton.icon(
                onPressed: _findStick,
                icon: Icon(Icons.volume_up, size: 60),
                label: Text("FIND MY STICK", style: TextStyle(fontSize: 28)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
              ),
            ),

            SizedBox(height: 20),

            // Emergency Manual Override
            ElevatedButton.icon(
              onPressed: () => _emergencyService.triggerEmergency(),
              icon: Icon(Icons.warning, color: Colors.white),
              label: Text("SEND EMERGENCY ALERT MANUAL"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                padding: EdgeInsets.all(20),
              ),
            ),

            SizedBox(height: 16),

            // Voice Assistant Button
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF6366f1), Color(0xFF8b5cf6)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Color(0xFF6366f1).withOpacity(0.3),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: ElevatedButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => GeminiLiveScreen()),
                ),
                icon: Icon(Icons.mic, color: Colors.white, size: 28),
                label: Text(
                  "VOICE ASSISTANT",
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  padding: EdgeInsets.symmetric(vertical: 16, horizontal: 24),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),

            SizedBox(height: 20),
            Spacer(),
          ],
        ),
      ),
    );
  }
}
