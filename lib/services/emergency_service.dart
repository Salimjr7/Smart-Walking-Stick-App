import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:smart_stick_app/utils/preferences_helper.dart';

class EmergencyService {
  // Define the platform channel
  static const platform = MethodChannel('com.ietp.smartstick/sms');

  // Gets current location and sends SMS to all saved contacts
  Future<void> triggerEmergency() async {
    try {
      // 1. Get Location
      Position position = await _determinePosition();
      String googleMapsLink =
          "https://www.google.com/maps/search/?api=1&query=${position.latitude},${position.longitude}";
      String message = "EMERGENCY! I need help. My location: $googleMapsLink";

      // 2. Get Contacts
      List<String> recipients = await PreferencesHelper.getContacts();

      if (recipients.isEmpty) {
        print("No emergency contacts saved.");
        return;
      }

      // 3. Send SMS via Native Channel
      for (String number in recipients) {
        try {
          final String result = await platform.invokeMethod('sendSMS', {
            'phone': number,
            'message': message,
          });
          print("SMS Result for $number: $result");
        } on PlatformException catch (e) {
          print("Failed to send SMS to $number: '${e.message}'.");
        }
      }
    } catch (e) {
      print("Emergency failed: $e");
    }
  }

  Future<Position> _determinePosition() async {
    bool serviceEnabled;
    LocationPermission permission;

    // Test if location services are enabled.
    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return Future.error('Location services are disabled.');
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        return Future.error('Location permissions are denied');
      }
    }

    if (permission == LocationPermission.deniedForever) {
      return Future.error('Location permissions are permanently denied.');
    }

    return await Geolocator.getCurrentPosition();
  }
}
