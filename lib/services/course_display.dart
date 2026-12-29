part of 'course_storage.dart';

/// 一份课表的显示参数。正常页面共享正在使用的那份，预览可单独解析。
/// 解析、限幅和日历列顺序只在这里定义，预览不向主页面发送背景变更。
class CourseDisplay {
  CourseDisplay._defaults();

  CourseDisplay.fromMap(Map<String, dynamic> values) {
    _read(values);
  }

  bool showGridLines = true;
  bool showOtherWeeks = false;
  double otherWeeksDim = 0.75;
  CourseColorScheme scheme = CourseColorScheme.soft;
  double rowHeight = 0;
  double timeColWidth = 38;
  double dateRowHeight = 48;
  String backgroundImage = '';
  bool bgGradient = true;
  int? gradientEnd;
  bool compactHeader = false;
  bool todayLast = false;
  bool chalkCards = false;
  bool weekLabels = false;
  double bgGradientStrength = 0.78;
  String bgGradientStyle = 'vertical';
  double backgroundDim = 0.72;
  int? backgroundColor;
  int weekCount = kDefaultWeekCount;
  double gridLineWidth = 1.0;
  double gridLineDepth = 0.5;
  double blockRadius = 6;
  double blockPad = 3.0;
  double blockMargin = 1.8;
  double blockOpacity = 1.0;
  double blockBorderWidth = 0.8;
  bool blockBorderDashed = false;
  double blockDashDensity = 1.0;
  bool showTeacherOnCard = true;
  bool showClassroomOnCard = true;
  bool showNameOnCard = true;
  bool highlightToday = true;
  double cardFontScale = 1.0;
  int cardMaxLines = 2;
  String cardOverflow = 'ellipsis';
  List<String> cardFieldOrder = const ['name', 'classroom', 'teacher'];
  bool classroomFirstOnCard = false;
  bool hideSectionTime = false;
  bool hideDateRow = false;
  bool autoUpdateOnLaunch = false;

  double get activeTimeColWidth => hideSectionTime ? 0.0 : timeColWidth;

  /// 显示顺序与教务周分离。末列为今天时，今天以后的星期属于上一个教学周。
  int weekdayAt(int column, int today) =>
      todayLast ? (column + today) % 7 + 1 : column + 1;
  int columnOf(int weekday, int today) =>
      todayLast ? (weekday - today - 1) % 7 : weekday - 1;
  // 一周的最后几天会顺延到下一屏，不改变教务、提醒所使用的教学周数。
  int weekPageCount(int today) =>
      weekCount + (todayLast && today != DateTime.sunday ? 1 : 0);
  DateTime firstVisibleDay(DateTime start, int week, int today) => DateTime(
      start.year,
      start.month,
      start.day -
          start.weekday +
          1 +
          (week - 1) * 7 -
          (todayLast ? 7 - today : 0));

  int weekOfColumn(int week, int weekday, int today) =>
      todayLast && weekday > today ? week - 1 : week;

  void _read(Map<String, dynamic> s) {
    double d(Object? v, double fb) {
      final parsed = double.tryParse('$v');
      return parsed != null && parsed.isFinite ? parsed : fb;
    }

    showGridLines = s['showGridLines'] != false;
    showOtherWeeks = s['showOtherWeeks'] == true;
    otherWeeksDim = d(s['otherWeeksDim'], 0.75).clamp(0.45, 0.85);
    scheme = CourseColorScheme.parse(s['scheme']);
    rowHeight = d(s['rowHeight'], 0).clamp(0, 120);
    timeColWidth = d(s['timeColWidth'], 38).clamp(28, 72);
    dateRowHeight = d(s['dateRowHeight'], 48).clamp(36, 88);
    weekCount = d(s['weekCount'], kDefaultWeekCount.toDouble())
        .round()
        .clamp(CourseStorage.minWeekCount, CourseStorage.maxWeekCount);
    final end = s['gradientEnd'];
    gradientEnd = end is int && end >= 0 && end <= 0xFFFFFFFF ? end : null;
    compactHeader = s['compactHeader'] == true;
    todayLast = s['todayLast'] == true;
    chalkCards = s['chalkCards'] == true;
    weekLabels = s['weekLabels'] == true;
    backgroundImage = (s['backgroundImage'] ?? '').toString();
    final bgc = s['backgroundColor'];
    backgroundColor = bgc is num ? bgc.toInt() : null;
    backgroundDim = d(s['backgroundDim'], 0.72).clamp(0.0, 0.95);
    // 默认开启（用户反馈纯色太平，渐变观感更好）
    bgGradient = s['bgGradient'] != false;
    bgGradientStrength = d(s['bgGradientStrength'], 0.78).clamp(0.0, 1.0);
    bgGradientStyle = switch (s['bgGradientStyle']) {
      'diagonal' => 'diagonal',
      'glow' => 'glow',
      _ => 'vertical',
    };
    gridLineWidth = d(s['gridLineWidth'], 1.0).clamp(0.5, 2.5);
    gridLineDepth = d(s['gridLineDepth'], 0.5).clamp(0, 1);
    blockRadius = d(s['blockRadius'], 6).clamp(0, 24);
    blockPad = d(s['blockPad'], 3.0).clamp(0, 8);
    blockMargin = d(s['blockMargin'], 1.8).clamp(0, 6);
    blockOpacity = d(s['blockOpacity'], 1.0).clamp(0.35, 1);
    blockBorderWidth = d(s['blockBorderWidth'], 0.8).clamp(0, 2);
    blockBorderDashed = s['blockBorderDashed'] == true;
    blockDashDensity = d(s['blockDashDensity'], 1.0).clamp(0.5, 2);
    showTeacherOnCard = s['showTeacherOnCard'] != false;
    showClassroomOnCard = s['showClassroomOnCard'] != false;
    showNameOnCard = s['showNameOnCard'] != false;
    highlightToday = s['highlightToday'] != false;
    cardFontScale = d(s['cardFontScale'], 1.0).clamp(0.85, 1.3);
    cardMaxLines = (int.tryParse('${s['cardMaxLines']}') ?? 2).clamp(1, 3);
    final overflow = (s['cardOverflow'] ?? 'ellipsis').toString();
    cardOverflow =
        ['ellipsis', 'clip', 'fade'].contains(overflow) ? overflow : 'ellipsis';
    cardFieldOrder = CourseStorage.cardFieldOrder(s['cardFieldOrder']);
    classroomFirstOnCard = s['cardPriority'] == 'classroom';
    hideSectionTime = s['hideSectionTime'] == true;
    hideDateRow = s['hideDateRow'] == true;
    autoUpdateOnLaunch = s['autoUpdateOnLaunch'] != false;
  }
}
