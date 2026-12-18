import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_locale.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';

/// Keep the provider visible. The attribution link replaces a long raw URL.
class WeatherSource extends StatelessWidget {
  const WeatherSource(this.weather, {super.key, this.full = false});

  final WeatherSnapshot weather;
  final bool full;

  @override
  Widget build(BuildContext context) {
    final style =
        TextStyle(fontSize: 12, color: context.textSecondary, height: 1.4);
    final link = weather.credits.contains(WeatherSnapshot.qweatherUrl);
    final others = weather.credits.where((s) =>
        s != WeatherSnapshot.qweatherUrl &&
        (full || (s != 'QWeather' && s != 'QWeather Developers License')));
    final label = Text(
      [S.tr('来源'), S.tr(weather.sourceLabel) + (link ? ' ↗' : '')].join(' · '),
      style: style,
    );
    return Wrap(
      alignment: full ? WrapAlignment.center : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        if (!link)
          label
        else
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () async {
              try {
                if (await launchUrl(Uri.parse(WeatherSnapshot.qweatherUrl),
                    mode: LaunchMode.externalApplication)) {
                  return;
                }
              } catch (_) {
                // Keep the full URL accessible on devices without a browser.
              }
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: SelectableText(WeatherSnapshot.qweatherUrl)));
              }
            },
            child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3), child: label),
          ),
        for (final text in others) Text(text, style: style),
      ],
    );
  }
}
