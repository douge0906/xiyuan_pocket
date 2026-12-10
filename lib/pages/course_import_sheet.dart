part of 'course_table_home_page.dart';

/// 课表导入的方式（用户点了右上角「导入」之后选）。
enum _ImportAction {
  /// 教工/学生统一认证 → 教务系统拉课表（= 原来的「刷新」）。
  campus,

  /// 从官网导出的 PDF 课表里解析。
  pdf,

  /// 从实验管理系统一键导入实验课（[sygl.cwxu.edu.cn]）。
  lab,

  /// 从截图/照片里本地 OCR 识别课程（T3）。
  image,

  /// 清空当前这份课表的全部课程（导入前的「归零」）。
  clearCurrent,

  /// 导入掌上锡院自己导出的方案文件（课表 / 外观 / 两者）。
  /// 选中后还会再问一次「导入哪一部分」，见 [_BundleImportKind]。
  bundle,

  /// 去「锡院在线课表」按班级检索同学们上传、审核通过的课表。
  ///
  /// 这一项**只跳转，不搬数据** —— 真正写库发生在那边选定版本点「导入」之后。
  /// 放在这里的原因：用户想换一份课表时，手只会伸到「导入」这个按钮上。
  timetable,
}

/// 「导入掌上锡院专属方案」之后的三选。
///
/// 三种文件在磁盘上都是同一套 JSON（schema 不同），用户不需要先判断文件里
/// 装的是什么 —— 他想只要课表就选课表，只要配色就选外观。分开的另一个原因：
/// [_BundleImportKind.all] 走 `importBundle()` 会连课表一起写进去，
/// 而「只想换个配色」的人绝不该被顺手覆盖课表。
enum _BundleImportKind {
  /// 只导课表（`CourseTransferService.importTables`）。
  tables,

  /// 只导外观（`CourseTransferService.importAppearance`），不碰课表。
  appearance,

  /// 课表 + 外观一起导（`CourseTransferService.importBundle`）。
  all,
}

/// 用户在某次导入面板里做出的选择。
class _ImportChoice {
  const _ImportChoice(this.action, {this.courses, this.title});

  final _ImportAction action;

  /// 只对 [pdf] 有效：解析出来的课程。
  final List<Course>? courses;

  /// 只对 [pdf] 有效：页面上的「XXX课表」，用来当默认表名。
  final String? title;
}

/// 「导入课表」面板。
///
/// 为什么要把刷新按钮换成导入按钮：原来右上角只有一个刷新图标，
/// 用户以为它是「重新读一下」，实际上它会**真的去教务抓一遍并合并**。
/// 而且抓取只有一种方式，PDF 课表（教务处网页上直接下载的那种）完全进不来。
///
/// 现在点一下先问「用哪种方式」，PDF 那条例还顺手把文件解析掉再返回。
class _CourseImportSheet extends StatefulWidget {
  const _CourseImportSheet({required this.tableName, required this.courseCount});

  /// 当前这份课表的名字与课程数 —— 用于「清空当前课表」那行的说明。
  final String tableName;
  final int courseCount;

  @override
  State<_CourseImportSheet> createState() => _CourseImportSheetState();
}

class _CourseImportSheetState extends State<_CourseImportSheet> {
  bool _parsingPdf = false;

  Future<void> _pickPdf() async {
    if (_parsingPdf) return;
    setState(() => _parsingPdf = true);
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
        // PDF 要整包解析，必须把字节读进来。
        withData: true,
      );
      final file = picked?.files.firstOrNull;
      final bytes = file?.bytes;
      if (bytes == null || bytes.isEmpty) {
        // 用户取消 / 读取失败都不弹错误，静默回到面板。
        if (mounted) setState(() => _parsingPdf = false);
        return;
      }
      final result = CoursePdfParser.parse(bytes);
      if (!mounted) return;
      if (result.courses.isEmpty) {
        setState(() => _parsingPdf = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(S.tr('这份 PDF 里没解析出课程，可能不是教务系统导出的课表')),
        ));
        return;
      }
      Navigator.of(context).pop(
        _ImportChoice(_ImportAction.pdf,
            courses: result.courses, title: result.title),
      );
    } on PdfUnsupportedException catch (e) {
      if (!mounted) return;
      setState(() => _parsingPdf = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } on PdfParseException catch (e) {
      if (!mounted) return;
      setState(() => _parsingPdf = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _parsingPdf = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                S.trArgs('读取 PDF 失败：{e}', {'e': e}))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : context.textPrimary;
    final sub = isDark ? Colors.grey.shade400 : const Color(0xFF6B7280);

    Widget row({
      required IconData icon,
      required String title,
      String? hint,
      required VoidCallback? onTap,
      bool danger = false,
      bool primary = false,
    }) {
      final color = danger
          ? const Color(0xFFE24B4A)
          : primary
              ? Colors.white
              : AppTheme.primaryColor;
      final titleColor = primary ? Colors.white : fg;
      final hintColor = primary
          ? Colors.white.withValues(alpha: 0.72)
          : context.textTertiary;
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: primary
                ? AppTheme.primaryColor
                : isDark
                    ? const Color(0xFF2A2A2A)
                    : Colors.white,
            border: Border.all(
                color: primary
                    ? AppTheme.primaryColor
                    : isDark
                        ? Colors.grey.shade700
                        : const Color(0xFFE5E7EB)),
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          ),
          child: Row(children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: AppTheme.fontBody,
                          fontWeight:
                              primary ? FontWeight.w600 : FontWeight.w400,
                          color: titleColor)),
                  if (hint != null) ...[
                    const SizedBox(height: 2),
                    Text(hint,
                        style: TextStyle(
                            fontSize: AppTheme.fontCaption,
                            height: 1.3,
                            color: hintColor)),
                  ],
                ],
              ),
            ),
            if (onTap != null && !danger)
              Icon(Icons.chevron_right_rounded,
                  size: 18,
                  color: primary
                      ? Colors.white70
                      : isDark
                          ? Colors.grey.shade600
                          : sub),
          ]),
        ),
      );
    }

    Widget sectionLabel(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 6),
          child: Text(text,
              style: TextStyle(
                  fontSize: AppTheme.fontCaption,
                  fontWeight: FontWeight.w600,
                  color: sub)),
        );

    return AlertDialog(
      backgroundColor: context.cardColor,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        side: BorderSide(
            color: isDark ? Colors.grey.shade800 : const Color(0xFFE5E7EB)),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
      actionsPadding: const EdgeInsets.fromLTRB(12, 0, 16, 10),
      title: Row(children: [
        Expanded(
          child: Text(S.tr('导入课表'),
              style: TextStyle(
                  fontSize: AppTheme.fontHeading,
                  fontWeight: FontWeight.w600)),
        ),
        IconButton(
          tooltip: S.tr('关闭'),
          icon: Icon(Icons.close_rounded, size: 20, color: context.textTertiary),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ]),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 2026-12-08：按「最常用 / 从文件 / 更多」分组并给每项一行
            // 适用场景。以前七项平铺、长得一模一样，新用户不知道点哪个。
            sectionLabel(S.tr('最常用')),
            row(
              icon: Icons.cloud_sync_rounded,
              title: S.tr('从教务系统导入'),
              hint: S.tr('用统一认证账号直接拉取，最省事'),
              primary: true,
              onTap: () =>
                  Navigator.of(context).pop(const _ImportChoice(_ImportAction.campus)),
            ),
            sectionLabel(S.tr('从文件导入')),
            row(
              icon: Icons.picture_as_pdf_rounded,
              title: _parsingPdf
                  ? S.tr('正在解析 PDF…')
                  : S.tr('从 PDF 课表导入'),
              hint: S.tr('教务处网页导出的 PDF 课表'),
              onTap: _parsingPdf ? null : _pickPdf,
            ),
            row(
              icon: Icons.image_search_rounded,
              title: S.tr('从图片识别导入'),
              hint: S.tr('课表截图或照片'),
              onTap: () =>
                  Navigator.of(context).pop(const _ImportChoice(_ImportAction.image)),
            ),
            row(
              icon: Icons.inventory_2_outlined,
              title: S.tr('导入掌上锡院专属方案'),
              hint: S.tr('之前从本 App 导出的课表 / 外观文件'),
              onTap: () => Navigator.of(context)
                  .pop(const _ImportChoice(_ImportAction.bundle)),
            ),
            sectionLabel(S.tr('更多方式')),
            // 🔴 「导入实验课」依赖实验管理系统接口，Web 上必然被守卫拒绝
            //    （CampusException: 网页版暂不支持该功能，请使用安卓 App），
            //    所以 Web 下整个入口不显示。
            //    ⚠️ 图片识别导入 / PDF 课表导入在 Web 上是可用的，别一起藏掉。
            if (!kIsWeb)
              row(
                icon: Icons.science_rounded,
                title: S.tr('导入实验课'),
                hint: S.tr('实验管理系统里的实验课'),
                onTap: () => Navigator.of(context)
                    .pop(const _ImportChoice(_ImportAction.lab)),
              ),
            row(
              icon: Icons.school_rounded,
              title: S.tr('锡院在线课表'),
              hint: S.tr('按班级检索同学上传、审核通过的课表'),
              onTap: () => Navigator.of(context)
                  .pop(const _ImportChoice(_ImportAction.timetable)),
            ),
            const SizedBox(height: 4),
            row(
              icon: Icons.delete_outline_rounded,
              title: widget.courseCount == 0
                  ? S.tr('清空当前课表')
                  : S.trArgs(
                      '清空当前课表（{n} 门）', {'n': widget.courseCount}),
              onTap: widget.courseCount == 0
                  ? null
                  : () => Navigator.of(context)
                      .pop(const _ImportChoice(_ImportAction.clearCurrent)),
              danger: true,
            ),
          ],
        ),
      ),
    );
  }
}

/// 「导入掌上锡院专属方案」的三选面板。
///
/// 居中盒子（用户 m06905 第 2 条：「居中新盒子」），样式与导入面板一致：
/// 白底 + 1px 细边框 + 圆角 + 右上角 ×。
class _BundleImportSheet extends StatelessWidget {
  const _BundleImportSheet();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : context.textPrimary;
    final sub = isDark ? Colors.grey.shade400 : const Color(0xFF6B7280);

    Widget row({
      required IconData icon,
      required String title,
      required String hint,
      required _BundleImportKind kind,
    }) {
      return InkWell(
        onTap: () => Navigator.of(context).pop(kind),
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF2A2A2A) : Colors.white,
            border: Border.all(
                color: isDark ? Colors.grey.shade700 : const Color(0xFFE5E7EB)),
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          ),
          child: Row(children: [
            Icon(icon, size: 17, color: AppTheme.primaryColor),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title,
                      style: TextStyle(fontSize: AppTheme.fontBody, color: fg)),
                  const SizedBox(height: 2),
                  Text(hint,
                      style: TextStyle(fontSize: AppTheme.fontSmall, color: sub)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded,
                size: 18, color: isDark ? Colors.grey.shade600 : sub),
          ]),
        ),
      );
    }

    return AlertDialog(
      backgroundColor: context.cardColor,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        side: BorderSide(
            color: isDark ? Colors.grey.shade800 : const Color(0xFFE5E7EB)),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 8, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
      actionsPadding: const EdgeInsets.fromLTRB(12, 0, 16, 10),
      title: Row(children: [
        Expanded(
          child: Text(S.tr('导入掌上锡院专属方案'),
              style: TextStyle(
                  fontSize: AppTheme.fontHeading, fontWeight: FontWeight.w600)),
        ),
        IconButton(
          tooltip: S.tr('关闭'),
          icon: Icon(Icons.close_rounded, size: 20, color: context.textTertiary),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ]),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row(
              icon: Icons.table_chart_rounded,
              title: S.tr('导入课程方案'),
              hint: S.tr('只导入课表，不改当前外观'),
              kind: _BundleImportKind.tables,
            ),
            row(
              icon: Icons.palette_outlined,
              title: S.tr('导入个性化外观方案'),
              hint: S.tr('只换配色与显示设置，不碰课表'),
              kind: _BundleImportKind.appearance,
            ),
            row(
              icon: Icons.inventory_2_outlined,
              title: S.tr('导入课表整体方案'),
              hint: S.tr('课表 + 外观一起导入'),
              kind: _BundleImportKind.all,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(S.tr('取消'), style: TextStyle(color: Colors.grey)),
        ),
      ],
    );
  }
}
