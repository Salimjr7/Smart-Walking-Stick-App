import 'dart:async';
import 'package:sensors_plus/sensors_plus.dart';
import 'dart:math';

class ShakeService {
  StreamSubscription? _accelerometerSubscription;
  final Function onShake;
  final double shakeThresholdGravity = 2.7;

  int _shakeCount = 0;
  DateTime? _lastShakeEventTime;
  DateTime? _lastTriggerTime;

  ShakeService({required this.onShake});

  void startListening() {
    _accelerometerSubscription = accelerometerEvents.listen((
      AccelerometerEvent event,
    ) {
      double gX = event.x / 9.8;
      double gY = event.y / 9.8;
      double gZ = event.z / 9.8;

      double gForce = sqrt(gX * gX + gY * gY + gZ * gZ);

      if (gForce > shakeThresholdGravity) {
        DateTime now = DateTime.now();

        // If it's been a while since the last "shake movement", reset the counter.
        // This ensures random bumps don't accumulate.
        if (_lastShakeEventTime == null ||
            now.difference(_lastShakeEventTime!) >
                Duration(milliseconds: 500)) {
          _shakeCount = 0;
        }

        _lastShakeEventTime = now;
        _shakeCount++;

        // Require 5 consecutive 'shake events' to trigger (roughly sustained shaking)
        if (_shakeCount >= 5) {
          // Debounce the actual trigger to avoid spamming
          if (_lastTriggerTime == null ||
              now.difference(_lastTriggerTime!) > Duration(seconds: 2)) {
            _lastTriggerTime = now;
            _shakeCount = 0; // Reset
            onShake();
          }
        }
      }
    });
  }

  void stopListening() {
    _accelerometerSubscription?.cancel();
  }
}
