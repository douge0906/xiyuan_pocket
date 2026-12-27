import '../../widgets/deer_art.dart';
import 'package:flutter/material.dart';

import '../../services/app_locale.dart';

abstract final class CampusAssets {
  static const navigation = 'assets/map/campus-navigation.html';
  static const host = 'assets/map/campus-host.js';
}

class CampusMapFailure extends StatelessWidget {
  const CampusMapFailure({super.key, required this.retry});

  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const DeerArt(EmptyArtVariant.offline),
              const SizedBox(height: 12),
              Text(
                S.tr('地图加载失败，请重试'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: retry, child: Text(S.tr('重试'))),
            ],
          ),
        ),
      );
}
