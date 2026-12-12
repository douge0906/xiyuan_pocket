import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../theme/app_theme.dart';
import '../widgets/settings_rows.dart';
import '../widgets/style_chrome.dart';
import '../services/storage_service.dart';
import 'home_layout_settings_page.dart';
import 'message_settings_page.dart';
import 'nav_bar_settings_page.dart';
import 'service_settings_page.dart';
import 'tools/course_table_settings_page.dart';

class LayoutManagementPage extends StatefulWidget {
  const LayoutManagementPage({super.key});

  @override
  State<LayoutManagementPage> createState() => _LayoutManagementPageState();
}

class _LayoutManagementPageState extends State<LayoutManagementPage> {
  bool _loadingServices = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: context.scaffoldColor,
        appBar: AppBar(title: Text(S.tr('布局管理'))),
        body: StyleAtmosphereBackdrop(
          child: SafeArea(
              top: false,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [_layoutEntries()],
              )),
        ),
      );

  Future<void> _openServiceManager() async {
    if (_loadingServices) return;
    _loadingServices = true;
    try {
      final hidden = await ServiceSettingsPage.managedHidden();
      final favorites = await StorageService.loadFavoriteServices();
      final grouped = await StorageService.loadServicesGrouped();
      final sortMode = await StorageService.loadServiceSortMode();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      _push(ServiceSettingsPage(
        hidden: hidden,
        favorites: favorites,
        grouped: grouped,
        sortMode: sortMode,
      ));
    } catch (_) {
      if (mounted) _status(S.tr('操作失败，请重试'));
    } finally {
      _loadingServices = false;
    }
  }

  Widget _layoutEntries() => SettingsCard(
        children: settingsWithDividers(context, [
          SettingsEntryRow(
            icon: Icons.dashboard_outlined,
            title: S.t('display_home'),
            onTap: () => _push(const HomeLayoutSettingsPage()),
          ),
          SettingsEntryRow(
            icon: Icons.calendar_month_outlined,
            title: S.t('item_course_style'),
            onTap: () => _push(const CourseTableSettingsPage.appearance()),
          ),
          SettingsEntryRow(
            icon: Icons.apps_rounded,
            title: S.t('item_service_manager'),
            onTap: _openServiceManager,
          ),
          SettingsEntryRow(
            icon: Icons.view_agenda_outlined,
            title: S.t('display_nav'),
            onTap: () => _push(const NavBarSettingsPage()),
          ),
          SettingsEntryRow(
            icon: Icons.inbox_outlined,
            title: S.t('item_message'),
            onTap: () => _push(const MessageSettingsPage()),
          ),
        ]),
      );

  void _push(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  void _status(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}
