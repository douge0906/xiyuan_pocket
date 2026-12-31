import 'package:flutter/material.dart';
import '../services/app_locale.dart';
import '../theme/app_theme.dart';

/// 让小窗内的操作数量、取消和确认同时可见，长任务名可以单独滚动。
Future<bool> confirmTaskAction(BuildContext context, String title,
        String message, String action) async =>
    await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          final color = ctx.dangerColor;
          void cancel() => Navigator.pop(ctx, false);
          final heading = Row(children: [
            Expanded(
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(title,
                            style: TextStyle(
                                fontSize: AppTheme.fontHeading,
                                fontWeight: FontWeight.w600,
                                color: ctx.textPrimary))))),
            IconButton(
                tooltip: S.tr('关闭'),
                onPressed: cancel,
                icon: const Icon(Icons.close_rounded, size: 20)),
          ]);
          final actions = Row(children: [
            Expanded(
                child: TextButton(
                    onPressed: cancel,
                    style: TextButton.styleFrom(minimumSize: const Size(0, 46)),
                    child: FittedBox(
                        fit: BoxFit.scaleDown, child: Text(S.tr('取消'))))),
            const SizedBox(width: 8),
            Expanded(
                child: FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    style: FilledButton.styleFrom(
                        backgroundColor: color,
                        foregroundColor: AppTheme.foregroundOn(color),
                        minimumSize: const Size(0, 46),
                        padding: const EdgeInsets.symmetric(horizontal: 8)),
                    child:
                        FittedBox(fit: BoxFit.scaleDown, child: Text(action)))),
          ]);
          final body = Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 16),
              child: Text(message,
                  style: TextStyle(
                      color: ctx.textSecondary,
                      fontSize: AppTheme.fontBody,
                      height: 1.5)));
          return Dialog(
              backgroundColor: ctx.cardColor,
              surfaceTintColor: Colors.transparent,
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                  side: BorderSide(color: ctx.borderColor)),
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 410),
                  child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 6, 12, 14),
                      child: LayoutBuilder(builder: (ctx, box) {
                        if (box.maxHeight < 166) {
                          return SingleChildScrollView(
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [heading, body, actions]));
                        }
                        return Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              heading,
                              Flexible(
                                  child: SingleChildScrollView(child: body)),
                              actions
                            ]);
                      }))));
        }) ==
    true;
