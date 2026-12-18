import 'dart:async';

import 'package:flutter/widgets.dart';

import '../services/weather_service.dart';
import '../services/weather_preferences.dart';

mixin WeatherFeed<Page extends StatefulWidget>
    on State<Page>, WidgetsBindingObserver {
  Timer? _refresh;
  WeatherSnapshot? get weather => WeatherService.latest.value;
  bool weatherLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WeatherPreferences.values.addListener(_preferenceChanged);
    WeatherService.latest.addListener(_received);
    unawaited(loadWeather());
  }

  Future<void> loadWeather({bool force = false}) async {
    if (force) setState(() => weatherLoading = true);
    try {
      await WeatherService.load(force: force);
    } finally {
      if (mounted) _received();
    }
  }

  void _preferenceChanged() {
    setState(() {});
    if (weather != null) unawaited(loadWeather());
  }

  void _received() {
    setState(() => weatherLoading = false);
    _refresh?.cancel();
    final now = WeatherService.nowWuxi;
    final midnight = DateTime.utc(now.year, now.month, now.day + 1);
    final untilMidnight = midnight.difference(now);
    final snapshot = weather;
    var delay = snapshot?.bulletins == null
        ? WeatherService.cacheTtl
        : const Duration(minutes: 3);
    if (snapshot != null && !snapshot.needsRefresh) {
      delay -= snapshot.cacheAge;
    }
    _refresh =
        Timer(untilMidnight < delay ? untilMidnight : delay, _refreshIfVisible);
  }

  void _refreshIfVisible() {
    if (!mounted ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
      return;
    }
    unawaited(loadWeather());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && (weather?.needsRefresh ?? true)) {
      _refreshIfVisible();
    }
  }

  @override
  void dispose() {
    _refresh?.cancel();
    WeatherPreferences.values.removeListener(_preferenceChanged);
    WeatherService.latest.removeListener(_received);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
