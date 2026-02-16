import 'package:shared_preferences/shared_preferences.dart';

class PreferencesHelper {
  static const String _contactsKey = 'emergency_contacts';

  // Save a list of phone numbers
  static Future<void> saveContacts(List<String> contacts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_contactsKey, contacts);
  }

  // Get the list of phone numbers
  static Future<List<String>> getContacts() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_contactsKey) ?? [];
  }

  // Add a single contact
  static Future<void> addContact(String number) async {
    List<String> current = await getContacts();
    if (!current.contains(number)) {
      current.add(number);
      await saveContacts(current);
    }
  }

  // Remove a contact
  static Future<void> removeContact(String number) async {
    List<String> current = await getContacts();
    current.remove(number);
    await saveContacts(current);
  }
}
