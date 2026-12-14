import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One store shared with the Android widget and background job.
/// A missing preference never opts the user into notifications.
class WeatherPreferences {
  static const channel = MethodChannel('xiyuan/weather');
  static const defaults = {
    'rain': 1,
    'clothing': 1,
    'wind': 1,
    'course': 1,
    'lead': 20,
    'brief': 0,
    'hour': 7,
    'notifyRain': 0,
  };
  static final values = ValueNotifier<Map<String, int>>(defaults);
  static int get(String key) => values.value[key] ?? defaults[key]!;
  static bool on(String key) => get(key) == 1;

  static Future<void>? _ready;
  static bool _loaded = false;
  static Future<void> load() {
    if (_loaded) return Future.value();
    return _ready ??= _load();
  }

  static Future<void> _load() async {
    try {
      final stored = await channel.invokeMapMethod<String, int>('read');
      _loaded = true;
      values.value = {...defaults, ...?stored};
    } on PlatformException {
      // Use defaults until the next read.
    } on MissingPluginException {
      _loaded = true;
    } finally {
      _ready = null;
    }
  }

  static Future<void> change(String key, int value) async {
    await load();
    final next = {...values.value, key: value};
    await channel.invokeMethod<void>('save', next);
    values.value = Map.unmodifiable(next);
  }
}
