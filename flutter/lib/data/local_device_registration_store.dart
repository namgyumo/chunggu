import 'package:shared_preferences/shared_preferences.dart';

class LocalDeviceRegistrationStore {
  LocalDeviceRegistrationStore({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const defaultDeviceId = 'induction-01';
  static const _deviceIdKey = 'kitchen_guard.registered_device_id';
  static const _legacyRegistrationCompletedKey =
      'kitchen_guard.device_registration_completed';

  final SharedPreferencesAsync _preferences;

  Future<String?> loadDeviceId() async {
    try {
      final storedDeviceId = await _preferences.getString(_deviceIdKey);
      if (storedDeviceId != null && storedDeviceId.trim().isNotEmpty) {
        return storedDeviceId.trim().toLowerCase();
      }

      final legacyRegistrationCompleted =
          await _preferences.getBool(_legacyRegistrationCompletedKey) ?? false;
      return legacyRegistrationCompleted ? defaultDeviceId : null;
    } on Exception {
      return null;
    }
  }

  Future<void> saveDeviceId(String deviceId) async {
    final normalizedDeviceId = deviceId.trim().toLowerCase();
    if (normalizedDeviceId.isEmpty) return;

    await _preferences.setString(_deviceIdKey, normalizedDeviceId);
    await _preferences.setBool(_legacyRegistrationCompletedKey, true);
  }
}
