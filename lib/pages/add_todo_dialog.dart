import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/todo.dart';
import '../services/app_locale.dart';
import '../theme/app_theme.dart';
import '../widgets/entry_dialog.dart';
import 'date_pick_dialog.dart';

const todoReminderOptions = [-1, 0, 5, 10, 15, 30, 60, 120, 1440];

/// 录入页与默认提醒页共用同一套文案。保留自定义偏移时不改写原时间。
String todoReminderLabel(int minutes) => switch (minutes) {
      -2 => S.tr('保留自定义提醒时间'),
      < 0 => S.tr('不提醒'),
      0 => S.tr('截止时提醒'),
      60 => S.tr('提前 1 小时提醒'),
      120 => S.tr('提前 2 小时提醒'),
      1440 => S.tr('提前 1 天提醒'),
      _ => S.trArgs('提前 {n} 分钟提醒', {'n': minutes}),
    };

/// 新增待办弹窗（2026-10-17 第二版）。
///
/// **强制居中盒子**：用户点名的 UI 铁律 —— 表单/弹窗一律用 Dialog，
/// 禁止上滑式底部弹窗；右上角必须能点 × 关闭。
///
/// 第二版改动（用户要求）：
///   · **去掉「类型」选择**；
///   · 时间改成**上下滚轮**（时 / 分），不再用系统时钟盘；
///   · 内容加提示「可省略，填了可以直接点任务查看」。
class AddTodoDialog extends StatefulWidget {
  const AddTodoDialog({
    super.key,
    this.initialDate,
    this.editTodo,
    this.initialTitle,
    this.initialDescription,
    this.initialHour,
    this.initialMinute,
  });

  /// 从某一天进入时预填（可选）。
  final DateTime? initialDate;

  /// 非 null 时进入**编辑模式**（2026-10-31）。
  ///
  /// ⚠️ 原来编辑走的是另一个组件 `AddTodoSheet`（底部抽屉），
  ///    违反项目死律「弹窗一律居中、右上角可关」，而且两套表单字段
  ///    各写各的（滚轮 vs 系统选择器、有无提醒/优先级/重复）。
  ///    现在统一到这一个居中弹窗，编辑与新增**同一套交互**。
  final Todo? editTodo;

  /// 预填标题。
  final String? initialTitle;

  /// 预填描述（内容）。
  final String? initialDescription;

  /// 预填时刻。
  final int? initialHour;

  /// 预填分钟。与 [initialHour] 成对使用。
  final int? initialMinute;

  static Future<Todo?> show(
    BuildContext context, {
    DateTime? initialDate,
    Todo? editTodo,
    String? initialTitle,
    String? initialDescription,
    int? initialHour,
    int? initialMinute,
  }) {
    return showDialog<Todo>(
      context: context,
      // UI_GUIDE：表单弹窗不能点外面关掉，否则输入到一半的待办会丢。
      barrierDismissible: false,
      builder: (_) => AddTodoDialog(
        initialDate: initialDate,
        editTodo: editTodo,
        initialTitle: initialTitle,
        initialDescription: initialDescription,
        initialHour: initialHour,
        initialMinute: initialMinute,
      ),
    );
  }

  /// 「这条提醒该不该被打回」——把 [_submit] 的守卫逻辑抽成纯函数。
  ///
  /// 规则（2026-11-02）：
  ///   · 没开提醒 → 不拦。
  ///   · 提醒时刻在未来 → 不拦。
  ///   · 提醒时刻已过去，但**编辑的是一条本来就这么旧的历史待办、
  ///     且用户这次没动过时间** → 不拦（用户只想改错别字）。
  ///   · 其余已过期的情况 → 拦下，避免存一条永远不响的提醒。
  @visibleForTesting
  static bool shouldBlockPastReminder({
    required DateTime? reminder,
    required bool isEdit,
    required DateTime? originalReminder,
    required DateTime now,
  }) {
    if (reminder == null) return false;
    if (reminder.isAfter(now)) return false;
    // 原始值一字未动 → 是历史遗留，不是用户这次选的过去时间。
    final untouched = isEdit &&
        originalReminder != null &&
        reminder.isAtSameMomentAs(originalReminder);
    return !untouched;
  }

  @override
  State<AddTodoDialog> createState() => _AddTodoDialogState();

  /// 新建待办时的默认时刻：**下一个整点或半点**。
  ///
  /// 🔴 2026-11-02 之前用的是「此刻」，会制造一个必现死锁：
  ///    用户点「+」不改时间直接保存 → `dueAt` = 此刻整分 →
  ///    `reminder = dueAt - lead` → `reminder.isAfter(now)` 为 false
  ///    （秒数已经走过去）→ 弹「提醒时间已过」→ **存不进去**。
  ///    表现是「打开新增待办就这样，还得先随便改改才能保存」。
  ///
  /// 取整规则：**严格晚于 now 的下一个整点或半点**。
  ///   16:57:30 → 17:00 / 16:27 → 16:30 / 16:29:30 → 16:30 /
  ///   16:30:00 → 17:00 / 23:58 → 次日 00:00。
  ///
  /// 不能用「now + 固定缓冲再取整」：缓冲会把 16:29:30 推到 17:00
  /// （凭空多等半小时），而缓冲太小又会算出等于 now 的时刻 ——
  /// 那样 `reminder.isAfter(now)` 仍为 false，死锁照旧。
  @visibleForTesting
  static DateTime defaultDueAt(DateTime now) {
    const block = 30 * 60; // 半小时 = 1800 秒
    final midnight = DateTime(now.year, now.month, now.day);
    final secs = now.difference(midnight).inSeconds;
    // 向下整除 +1 = 严格大于 now 的下一个边界。
    final next = ((secs ~/ block) + 1) * block;
    return midnight.add(Duration(seconds: next));
  }

  /// 提交时这条待办该不该带「自己的」提醒时间。
  ///
  /// 🔴 课程待办（id 以 `course_` 开头）**不写** `reminderTime`：上课提醒
  ///    统一由 `CourseReminderService` 负责（见
  ///    course_todo_service.dart:310 的审查说明），写了会与「距上课 N 分钟」
  ///    重复响铃；而过去的上课时刻又会让 [shouldBlockPastReminder] 把
  ///    「只改错别字」的编辑拦死。新建待办准点提醒，编辑已有待办时保留原来的提前量。
  @visibleForTesting
  static DateTime? submitReminder({
    required DateTime dueAt,
    required Todo? editTodo,
  }) {
    final isCourseTodo = editTodo?.id.startsWith('course_') ?? false;
    if (isCourseTodo) return null;
    final previousDue = editTodo?.dueAt;
    final previousReminder = editTodo?.reminderTime;
    if (previousDue == null || previousReminder == null) return dueAt;
    return dueAt.subtract(previousDue.difference(previousReminder));
  }
}

class _AddTodoDialogState extends State<AddTodoDialog> {
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  final _notesFocus = FocusNode();

  late DateTime _day;
  late int _hour;
  late int _minute;

  /// true 时盒子内容换成日期选择面板（同一个 Dialog 内切换，不叠第二层）。
  int _advance = 0;
  bool changedLead = false;
  bool _pickingDate = false;

  /// 重复规则（2026-10-18）：null=不重复 / 'daily'=每天 / 'weekly'=每周几。
  String? _repeatType;

  /// 优先级：0=普通，1=重要，2=紧急。
  int _priority = 0;

  /// 「每周几」选中的星期（1=周一 … 7=周日）。
  final Set<int> _weekdays = <int>{};

  // 只有新选「每周」时自动勾选的星期跟随改期。已保存或手选的星期保留。
  bool _followStartDay = false;
  String? _err;

  /// 编辑模式下的**原始**提醒时刻（2026-11-02）。
  ///
  /// 🔴 为什么必须记住：`_submit` 里有一条「提醒时间已过就打回」的守卫，
  ///    防止用户新建一条永远不响的提醒。但对**已经过去的待办**做编辑时
  ///    这条守卫是误伤 —— 用户只想改个错别字，时间本来就在昨天，
  ///    一保存就被弹「提醒时间已过」，除了改时间无路可走。
  ///    有了原始值就能区分「用户主动改了时间」与「时间本来就过期」：
  ///    前者照旧拦截，后者放行（历史记录不该被强行改期）。
  DateTime? _originalReminder;

  late FixedExtentScrollController _hourCtrl;
  late FixedExtentScrollController _minuteCtrl;

  bool get _isEdit => widget.editTodo != null;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final edit = widget.editTodo;
    if (edit == null) {
      SharedPreferences.getInstance().then((p) {
        if (mounted && !changedLead) {
          setState(() => _advance = p.getInt('todo_advance') ?? 0);
        }
      });
    } else {
      _advance = edit.reminderTime == null
          ? -1
          : edit.dueAt?.difference(edit.reminderTime!).inMinutes ?? 0;
    }
    if (edit != null && _advance < 0 && edit.reminderTime != null) {
      _advance = -2;
    }
    if (edit != null) {
      // 编辑模式：预填已有数据。
      _day = DateTime(edit.date.year, edit.date.month, edit.date.day);
      // 时间滚轮显示截止时间，只有旧记录缺截止时间时才回退到提醒。
      final t = edit.dueAt ?? edit.reminderTime;
      _hour = t?.hour ?? now.hour;
      _minute = t?.minute ?? now.minute;
      _titleCtrl.text = edit.title;
      _descCtrl.text = edit.description ?? '';
      _priority = edit.priority;
      _repeatType = edit.repeatType;
      _weekdays.addAll(edit.repeatDays);
      _originalReminder = edit.reminderTime;
    } else {
      final base = widget.initialDate ?? now;
      _day = DateTime(base.year, base.month, base.day);
      // 🔴 2026-11-02 修：默认时刻原来是「此刻」（now.hour/now.minute）。
      //
      //    后果是一个必现的死循环：用户点「+」什么都不改直接保存 →
      //    dueAt = 此刻整分 → reminder = dueAt − 0 → `reminder.isAfter(now)`
      //    永远为 false（秒数已经走过去）→ 弹「提醒时间已过」→ 存不进去。
      //    用户看到的是「打开就这样，还得先瞎改一下日期才能保存」。
      //
      //    现在落到**下一个整点或半点**（见 [defaultDueAt]）。
      final rounded = AddTodoDialog.defaultDueAt(now);
      final today = DateTime(now.year, now.month, now.day);
      if (_day == today && rounded.day != today.day) {
        // 只在「用户没指定日期」且跨零点时才推进日期。
        _day = DateTime(rounded.year, rounded.month, rounded.day);
      }
      _hour = rounded.hour;
      _minute = rounded.minute;
      // 预填：标题原样填入，时刻通过 [initialHour]/[initialMinute] 显式传入。
      final pre = widget.initialTitle;
      if (pre != null && pre.isNotEmpty) {
        _titleCtrl.text = pre;
      }
      if (widget.initialHour != null) _hour = widget.initialHour!;
      if (widget.initialMinute != null) _minute = widget.initialMinute!;
      final preDesc = widget.initialDescription;
      if (preDesc != null && preDesc.isNotEmpty) {
        _descCtrl.text = preDesc;
      }
    }
    _hourCtrl = FixedExtentScrollController(initialItem: _hour);
    _minuteCtrl = FixedExtentScrollController(initialItem: _minute);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _notesFocus.dispose();
    _hourCtrl.dispose();
    _minuteCtrl.dispose();
    super.dispose();
  }

  // 2026-10-18：日期选择改为**在本弹窗内切换内容**，不再开第二层 Dialog
  //（两层叠加时下层白底会从上层四周透出一圈灰边）。
  void _pickDay() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _pickingDate = true);
  }

  DateTime get _pickFirst {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day)
        .subtract(const Duration(days: 30));
  }

  DateTime get _pickLast => DateTime.now().add(const Duration(days: 730));

  String get _dayLabel {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = _day.difference(today).inDays;
    if (diff == 0) return S.tr('今天');
    if (diff == 1) return S.tr('明天');
    if (diff == -1) return S.tr('昨天');
    return S.trArgs('{m}月{d}日', {'m': _day.month, 'd': _day.day});
  }

  /// 「11月2日」旁边的「周一」—— 只报日期时用户还要自己算今天星期几。
  String get _weekdayLabel {
    const names = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return S.tr(names[_day.weekday - 1]);
  }

  /// 把两个滚轮对齐到当前的 [_hour] / [_minute]（不重建 controller）。
  ///
  /// 放在下一帧做：`_submit` 里刚调过 setState，此时滚轮可能还没有 layout，
  /// 直接 `jumpToItem` 会抛 `_positions.isNotEmpty` 断言。
  void _syncWheels() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_hourCtrl.hasClients && _hourCtrl.selectedItem != _hour) {
        _hourCtrl.jumpToItem(_hour);
      }
      if (_minuteCtrl.hasClients && _minuteCtrl.selectedItem != _minute) {
        _minuteCtrl.jumpToItem(_minute);
      }
    });
  }

  void _submit() {
    // 打什么就存什么：时刻请用日历与滚轮显式选择，不对标题做隐式解析。
    final title = _titleCtrl.value.text.trim();
    if (title.isEmpty) {
      setState(() => _err = S.tr('请填写待办名称'));
      _syncWheels();
      return;
    }
    // 选了「每周」但一天都没勾 → 拦一下，否则规则等于不生效。
    if (_repeatType == 'weekly' && _weekdays.isEmpty) {
      setState(() => _err = S.tr('请至少选择一个星期'));
      _syncWheels();
      return;
    }
    final desc = _descCtrl.value.text.trim();
    final base = widget.editTodo;

    // 当天的具体时刻（展示用）。
    final dueAt = DateTime(_day.year, _day.month, _day.day, _hour, _minute);

    // 提醒时间：普通待办 = 当天该时刻（默认开启、准点）；课程待办留空，
    // 上课提醒交由 CourseReminderService 统一排程，避免重复响铃与误拦编辑。
    // 是否真正排铃由「通知与提醒」里的全局开关统一门控。
    final keepCustom = !changedLead &&
        base?.reminderTime != null &&
        base?.dueAt != null &&
        base!.reminderTime!.isAfter(base.dueAt!);
    final reminder = base?.id.startsWith('course_') == true
        ? null
        : keepCustom
            ? base.reminderTime!.add(dueAt.difference(base.dueAt!))
            : _advance < 0
                ? null
                : dueAt.subtract(Duration(minutes: _advance));
    // 时间已过：明确拦截，不静默存一条永远不响的提醒。
    // 编辑**已经过期**的待办时放行 —— 用户可能只改错别字，时间本就在过去，
    // 不该逼他顺带改期。判据是「这次有没有动过时间」而非「现在是不是过去」。
    final blocked = AddTodoDialog.shouldBlockPastReminder(
      reminder: reminder,
      isEdit: _isEdit,
      originalReminder: _originalReminder,
      now: DateTime.now(),
    );
    if (blocked) {
      setState(() => _err = S.tr('提醒时间已过，请调整日期或时间'));
      _syncWheels();
      return;
    }

    // 课程待办 reminderTime 为空 → 必须显式清空，否则 copyWith 的 `??`
    // 语义会保留编辑前可能存在的旧提醒时间。
    final clearReminder = reminder == null;

    // 🔴 编辑时必须以**原对象为基底** copyWith，不能新造一个 Todo。
    //
    // 2026-11-04 修：此前这里 `Navigator.pop(Todo(...))` 全新构造，只搬了
    // title/desc/date/dueAt/reminder/priority/repeat 六个字段，
    // `completed` / `completedDay` / `completedDates` 三个完成态字段全部丢失。
    // 而 `TodoRepository.update` 是 `list[idx] = todo;` 整行覆盖 → 编辑一个
    // 已完成待办，它会变回未完成；编辑一条重复待办，它的全部历史打卡被清空。
    // 新建路径 base 为 null，走 else 分支，行为不变。
    final built = base == null
        ? Todo(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            title: title,
            description: desc.isEmpty ? null : desc,
            date: _day,
            dueAt: dueAt,
            reminderTime: reminder,
            remindLeadMinutes: reminder == null ? 0 : _advance,
            priority: _priority,
            repeatType: _repeatType,
            // 只有「每周」才需要 repeatDays：不重复 / 每天写进去是脏数据
            // （`_weekdays` 在「不重复」「每天」chip 上不会被清空）。
            repeatDays: _repeatType == 'weekly'
                ? (_weekdays.toList()..sort())
                : const <int>[],
          )
        : base.copyWith(
            title: title,
            description: desc.isEmpty ? null : desc,
            clearDescription: desc.isEmpty,
            date: _day,
            completedDay: base.completedDayAfterMove(_day),
            dueAt: dueAt,
            reminderTime: reminder,
            clearReminder: clearReminder,
            remindLeadMinutes:
                reminder == null ? 0 : dueAt.difference(reminder).inMinutes,
            priority: _priority,
            repeatType: _repeatType,
            clearRepeat: _repeatType == null,
            repeatDays: _repeatType == 'weekly'
                ? (_weekdays.toList()..sort())
                : const <int>[],
          );

    Navigator.of(context).pop(built);
  }

  Widget _choices(
      List<({String label, bool selected, VoidCallback onTap, Color? tone})>
          items) {
    final textSize = MediaQuery.textScalerOf(context).scale(AppTheme.fontSmall);
    final en = AppLocale.current == AppLanguage.en;
    return LayoutBuilder(builder: (context, box) {
      final stacked =
          (textSize * (en ? 5.4 : 3.2) + 8) * items.length + 12 > box.maxWidth;
      final children = <Widget>[];
      for (final item in items) {
        final active = item.selected;
        final tone = item.tone;
        final fill =
            tone == null ? context.actionColor : tone.withValues(alpha: .12);
        final fg = tone ?? AppTheme.foregroundOn(fill);
        final option = Semantics(
          selected: active,
          button: true,
          child: InkWell(
            borderRadius: AppTheme.radiusMdAll,
            onTap: item.onTap,
            child: Container(
              alignment: Alignment.center,
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              decoration: BoxDecoration(
                color:
                    active ? fill : context.textPrimary.withValues(alpha: .045),
                border: Border.all(
                    color: active && tone != null ? tone : Colors.transparent),
                borderRadius: AppTheme.radiusMdAll,
              ),
              child: Text(item.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: active ? fg : context.textSecondary,
                      fontSize: AppTheme.fontSmall,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400)),
            ),
          ),
        );
        if (children.isNotEmpty) {
          children
              .add(SizedBox(width: stacked ? 0 : 6, height: stacked ? 6 : 0));
        }
        children.add(stacked ? option : Expanded(child: option));
      }
      return stacked ? Column(children: children) : Row(children: children);
    });
  }

  @override
  Widget build(BuildContext context) {
    final border = context.borderColor;
    final labelColor = context.textSecondary;
    final wheelExtent =
        (MediaQuery.textScalerOf(context).scale(AppTheme.fontHeading) * 1.5)
            .clamp(34.0, 80.0);

    Widget sectionLabel(String text) => Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 7),
          child: Text(
            text,
            style: TextStyle(
              fontSize: AppTheme.fontSmall,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
              color: labelColor,
            ),
          ),
        );

    // 滚轮：两位数字
    Widget wheelColumn({
      required FixedExtentScrollController ctrl,
      required int count,
      required ValueChanged<int> onChanged,
    }) {
      return SizedBox(
        width: wheelExtent.clamp(62.0, 78.0),
        height: wheelExtent * 1.8,
        child: ShaderMask(
          shaderCallback: (rect) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
            // 淡出区间收窄：让上下邻居露出足够多，能看出「还有数字可以转」。
            stops: [0.0, 0.16, 0.84, 1.0],
          ).createShader(rect),
          blendMode: BlendMode.dstIn,
          child: CupertinoPicker(
            scrollController: ctrl,
            itemExtent: wheelExtent,
            // 放大倍数压到最小，否则当前值会被上下裁边。
            useMagnifier: true,
            magnification: 1.02,
            // 仍不画上下分隔线：外层 Container 已有 1px 边框。
            selectionOverlay: const SizedBox.shrink(),
            onSelectedItemChanged: onChanged,
            children: [
              for (int i = 0; i < count; i++)
                Center(
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        i.toString().padLeft(2, '0'),
                        style: TextStyle(
                            color: context.textPrimary,
                            fontSize: AppTheme.fontHeading,
                            fontWeight: FontWeight.w500),
                      )),
                ),
            ],
          ),
        ),
      );
    }

    Widget weekdayDot(int weekday) {
      final active = _weekdays.contains(weekday);
      final accent = context.actionColor;
      final label =
          S.tr(const ['一', '二', '三', '四', '五', '六', '日'][weekday - 1]);
      return Semantics(
        selected: active,
        button: true,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => setState(() {
            _followStartDay = false;
            if (!_weekdays.remove(weekday)) _weekdays.add(weekday);
          }),
          child: SizedBox.square(
              dimension: 44,
              child: Center(
                child: Container(
                  width: 40,
                  height: 40,
                  padding: const EdgeInsets.all(4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: active ? accent : Colors.transparent,
                      border: Border.all(
                          color: active ? accent : context.borderColor)),
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label,
                          style: TextStyle(
                              fontSize: AppTheme.fontSmall,
                              color: active
                                  ? AppTheme.foregroundOn(accent)
                                  : context.textSecondary))),
                ),
              )),
        ),
      );
    }

    if (_pickingDate) {
      void closePicker([DateTime? picked]) {
        setState(() {
          if (picked != null) {
            _day = picked;
            if (_followStartDay) {
              _weekdays
                ..clear()
                ..add(picked.weekday);
            }
          }
          _pickingDate = false;
        });
        _syncWheels();
      }

      return PopScope<Todo>(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) closePicker();
        },
        child: Dialog(
          backgroundColor: context.cardColor,
          surfaceTintColor: Colors.transparent,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            side: BorderSide(color: border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 410),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
              child: DatePickPanel(
                initial: _day,
                first: _pickFirst,
                last: _pickLast,
                onCancel: closePicker,
                onConfirm: closePicker,
              ),
            ),
          ),
        ),
      );
    }

    return EntryDialog(
      title: _isEdit ? S.tr('编辑待办') : S.tr('新增待办'),
      action: _isEdit ? S.tr('保存修改') : S.tr('保存'),
      onSave: _submit,
      error: _err,
      pinActionAboveKeyboard: true,
      children: [
        TextField(
          controller: _titleCtrl,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => _notesFocus.requestFocus(),
          style: const TextStyle(
              fontSize: AppTheme.fontTitle,
              fontWeight: FontWeight.w500,
              height: 1.3),
          decoration: EntryDialog.field(context, S.tr('要做什么？'),
              icon: Icons.task_alt_rounded),
        ),
        const SizedBox(height: 16),

        // 备注
        sectionLabel(S.tr('备注')),
        TextField(
          controller: _descCtrl,
          focusNode: _notesFocus,
          scrollPadding: const EdgeInsets.all(12),
          minLines: 1,
          maxLines: 4,
          style: const TextStyle(fontSize: AppTheme.fontBody, height: 1.4),
          decoration: EntryDialog.field(context, S.tr('补充说明（可选）'),
              icon: Icons.notes_rounded),
        ),
        const SizedBox(height: 16),

        // ② 时间 —— 日期与时刻**合成一张卡**。
        //    原来「选择日期」和「两个滚轮」是两个独立方框，
        //    中间还隔了 10px，看起来像两件不相干的事：
        //    用户经常只改了日期、忘了改时间，或者反过来。
        sectionLabel(S.tr('时间')),
        Container(
          decoration: BoxDecoration(
            color: context.textPrimary.withValues(alpha: .04),
            borderRadius: AppTheme.radiusMdAll,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                key: const ValueKey('task-change-date'),
                onTap: _pickDay,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(11)),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
                  child: Row(
                    children: [
                      Icon(Icons.calendar_today_outlined,
                          size: 18, color: labelColor),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Text('$_dayLabel  $_weekdayLabel',
                              style: const TextStyle(
                                  fontSize: AppTheme.fontBody,
                                  fontWeight: FontWeight.w600))),
                      Icon(Icons.chevron_right_rounded,
                          color: labelColor, size: 20),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, thickness: 1, color: border),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    wheelColumn(
                      ctrl: _hourCtrl,
                      count: 24,
                      onChanged: (v) => setState(() => _hour = v),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(':',
                          style: TextStyle(
                              fontSize: AppTheme.fontHeading,
                              fontWeight: FontWeight.w600,
                              color: labelColor)),
                    ),
                    wheelColumn(
                      ctrl: _minuteCtrl,
                      count: 60,
                      onChanged: (v) => setState(() => _minute = v),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        if (widget.editTodo?.id.startsWith('course_') != true) ...[
          sectionLabel(S.tr('提醒')),
          DropdownButton<int>(
              isExpanded: true,
              itemHeight: null,
              borderRadius: AppTheme.radiusMdAll,
              value: _advance,
              onChanged: (v) => setState(() {
                    if (v == _advance && _advance < -1) return;
                    changedLead = true;
                    _advance = v!;
                  }),
              items: [
                for (final n in {...todoReminderOptions, _advance})
                  DropdownMenuItem(
                      value: n,
                      child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Text(todoReminderLabel(n),
                              style: TextStyle(
                                  fontSize: AppTheme.fontBody,
                                  color: context.textPrimary))))
              ]),
          const SizedBox(height: 12),
        ],
        sectionLabel(S.tr('优先级')),
        _choices([
          for (final (value, label, tone) in [
            (
              0,
              '普通',
              context.tokens.isAiry ? context.actionColor : context.textPrimary
            ),
            (1, '重要', context.warningColor),
            (2, '紧急', context.dangerColor),
          ])
            (
              label: S.tr(label),
              selected: _priority == value,
              tone: tone,
              onTap: () => setState(() => _priority = value)
            ),
        ]),
        const SizedBox(height: 16),
        sectionLabel(S.tr('重复')),
        _choices([
          for (final (type, label) in const [
            (null, '不重复'),
            ('daily', '每天'),
            ('weekly', '每周')
          ])
            (
              label: S.tr(label),
              selected: _repeatType == type,
              tone: null,
              onTap: () => setState(() {
                    _repeatType = type;
                    if (type == 'weekly' && _weekdays.isEmpty) {
                      _weekdays.add(_day.weekday);
                      _followStartDay = true;
                    }
                  })
            ),
        ]),
        if (_repeatType == 'weekly') ...[
          const SizedBox(height: 10),
          Wrap(
              alignment: WrapAlignment.center,
              runSpacing: 4,
              children: [for (var i = 1; i <= 7; i++) weekdayDot(i)]),
        ],
      ],
    );
  }
}
