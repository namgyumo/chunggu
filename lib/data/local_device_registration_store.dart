import 'package:shared_preferences/shared_preferences.dart';

class LocalDeviceRegistrationStore {
  LocalDeviceRegistrationStore({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const _registrationCompletedKey =
      'kitchen_guard.device_registration_completed';

  final SharedPreferencesAsync _preferences;

  Future<bool> isRegistrationCompleted() async {
    try {
      return await _preferences.getBool(_registrationCompletedKey) ?? false;
    } on Exception {
      return false;
    }
  }

  Future<void> markRegistrationCompleted() async {
    await _preferences.setBool(_registrationCompletedKey, true);
  }
}
