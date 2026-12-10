/// 课表相关页面的中文→英文文案。
const Map<String, String> enCourse = {
  // course_table_welcome_sheet.dart
  '推荐蓝': 'Recommended blue',
  '浅绿': 'Light green',
  '浅杏': 'Light apricot',
  '淡紫': 'Lavender',
  '米黄': 'Cream',
  '中性灰': 'Neutral gray',
  '初次使用，换一个喜欢的背景色吧！':
      'First time here? Pick a background color you like!',
  '关闭': 'Close',
  '加入网格': 'Show grid',
  '时间列高亮': 'Highlight time column',
  '更多个性化设置，请前往设置页查看。': 'More options are in Settings.',

  // course_semester_dialog.dart
  '{m1}月{d1}日 - {m2}月{d2}日': '{m1}/{d1} - {m2}/{d2}',
  '选择本学期第 1 周的任意一天，会自动对到那一周的周一':
      'Pick any day in week 1 of this semester; it snaps to that week\'s Monday',
  '今天 = 第 {n} 周 · {wd}': 'Today = Week {n} · {wd}',
  '周一': 'Mon',
  '周二': 'Tue',
  '周三': 'Wed',
  '周四': 'Thu',
  '周五': 'Fri',
  '周六': 'Sat',
  '周日': 'Sun',
  '确认第 1 周': 'Confirm Week 1',
  '第 1 周：{range}': 'Week 1: {range}',
  '在日历里选第 1 周': 'Pick Week 1 in the calendar',
  '选这一周里的任意一天即可，会自动对到那一周的周一。':
      'Pick any day in that week; it snaps to that week\'s Monday.',
  '用默认值': 'Use default',
  '确定': 'OK',

  // course_lab_dialog.dart
  '班级 {name}': 'Class {name}',
  '班级未知': 'Class unknown',
  '{year}学年{term}': 'Academic year {year}{term}',
  '学年未知': 'Academic year unknown',
  '周{wd} 第{s}-{e}节': '{wd} Period {s}-{e}',
  '第{s}-{e}节': 'Period {s}-{e}',
  '全部周': 'Every week',
  '导入实验课': 'Import lab courses',
  '{p} / {a} 门 · {e} 条': '{p} / {a} courses · {e} entries',
  '实验课程': 'Lab courses',
  '全选': 'Select all',
  '清空': 'Clear',
  '取消': 'Cancel',
  '导入': 'Import',
  '教师：{names}': 'Teacher: {names}',
  '、': ', ',
  '教室未识别': 'Classroom not recognized',
  '只改这次实验的教室': 'Change classroom for this session only',
  '统一更改教室': 'Change classroom for all',
  '更改这次实验的教室': 'Change this session\'s classroom',
  '把「{from}」在 {count} 条实验里全部改成：':
      'Change "{from}" to the following in all {count} lab entries:',
  '把这次实验的教室「{from}」改成：':
      'Change this session\'s classroom from "{from}" to:',
  '未识别': 'Not recognized',
  '真实教室': 'Actual classroom',
  '例如：勤学楼 301': 'e.g. Qinxue Building 301',
  '保存': 'Save',

  // course_import_sheet.dart
  '这份 PDF 里没解析出课程，可能不是教务系统导出的课表':
      'No courses were parsed from this PDF; it may not be a timetable exported from the academic system',
  '读取 PDF 失败：{e}': 'Failed to read PDF: {e}',
  '导入课表': 'Import timetable',
  '最常用': 'Most used',
  '从教务系统导入': 'From the academic system',
  '用统一认证账号直接拉取，最省事':
      'Pull directly with your unified account; easiest option',
  '从文件导入': 'From a file',
  '正在解析 PDF…': 'Parsing PDF…',
  '从 PDF 课表导入': 'From a PDF timetable',
  '教务处网页导出的 PDF 课表':
      'PDF timetable exported from the academic office website',
  '从图片识别导入': 'From an image',
  '课表截图或照片': 'Timetable screenshot or photo',
  '导入掌上锡院专属方案': 'Import Xiyuan Pocket bundle',
  '之前从本 App 导出的课表 / 外观文件':
      'Timetable / appearance file exported earlier from this app',
  '更多方式': 'More options',
  '实验管理系统里的实验课': 'Lab courses from the lab management system',
  '锡院在线课表': 'Xiyuan online timetables',
  '按班级检索同学上传、审核通过的课表':
      'Search reviewed timetables uploaded by classmates, by class',
  '清空当前课表': 'Clear current timetable',
  '清空当前课表（{n} 门）': 'Clear current timetable ({n} courses)',
  '导入课程方案': 'Import timetable only',
  '只导入课表，不改当前外观':
      'Import only the timetable; keep current appearance',
  '导入个性化外观方案': 'Import appearance only',
  '只换配色与显示设置，不碰课表':
      'Change only colors and display settings; timetable untouched',
  '导入课表整体方案': 'Import timetable + appearance',
  '课表 + 外观一起导入': 'Import timetable and appearance together',

  // image_import_dialog.dart
  '节次未识别': 'Period not recognized',
  '周{wd} {slot}': '{wd} {slot}',
  '{slot}，星期未识别': '{slot}, weekday not recognized',
  '周次未识别': 'Weeks not recognized',
  '星期': 'Weekday',
  '节次': 'Period',
  '周次': 'Weeks',
  '需补全：{items}': 'To complete: {items}',
  '这门课还缺少{missing}，请先点「编辑」补全':
      'This course is missing {missing}; tap "Edit" to complete it first',
  '识别到的课程': 'Recognized courses',
  '{p} / {a} 门': '{p} / {a} courses',
  '勾选要添加的课程；{n} 个实验室已换成「楼栋+房号」，点「编辑」可改。':
      'Check the courses to add; {n} labs were converted to "building + room"; tap "Edit" to change.',
  '勾选要添加的课程；点「编辑」可修改识别结果。':
      'Check the courses to add; tap "Edit" to modify a result.',
  '识别结果有出错风险，请仔细校对后再勾选本班级的实验课。':
      'Recognition can be wrong; check carefully before selecting this class\'s lab courses.',
  '候选课程': 'Candidate courses',
  '全选可导入': 'Select all importable',
  '添加': 'Add',
  '班级：{name}': 'Class: {name}',
  '学年：{year}': 'Academic year: {year}',
  '教室：{room}': 'Classroom: {room}',
  '编辑': 'Edit',

  // course_form_sheet.dart
  '添加课程': 'Add course',
  '编辑课程': 'Edit course',
  '课程名称': 'Course name',
  '如：高等数学': 'e.g. Advanced Mathematics',
  '教师': 'Teacher',
  '选填': 'Optional',
  '教室': 'Classroom',
  '如：尚善楼 201': 'e.g. Shangshan Building 201',
  '节数：第 {s} 节 到 第 {e} 节': 'Periods: {s} to {e}',
  '从第几节开始': 'Start period',
  '到第几节结束': 'End period',
  '请选择上课周数': 'Select teaching weeks',
  '上课周数：{weeks}': 'Teaching weeks: {weeks}',
  '上课周数：{label}（1-16周）': 'Teaching weeks: {label} (weeks 1-16)',
  '单周': 'Odd weeks',
  '双周': 'Even weeks',
  '选择「单周」或「双周」时，默认覆盖 1-16 周，无需再选具体周数。':
      'With "Odd" or "Even" selected, weeks 1-16 are covered by default; no need to pick individual weeks.',
  '主题色': 'Theme color',
  '请填写课程名称': 'Please enter a course name',
  '请至少选择一周': 'Please select at least one week',
  '删除课程': 'Delete course',
  '确定要删除「{name}」吗？': 'Delete "{name}"?',
  '全部': 'All',
  '地点': 'Location',
  '班级': 'Class',
  '学年': 'Academic year',
  '删除': 'Delete',

  // course_table_home_page.dart
  '选中的实验课都已在课表里，无需重复导入':
      'The selected lab courses are already in your timetable; no need to import again',
  '已添加 {n} 门实验课': 'Added {n} lab courses',
  '已更新 {n} 门实验课的教室': 'Updated classrooms for {n} lab courses',
  '已清理 {n} 门已移除的实验课': 'Removed {n} lab courses that no longer exist',
  '{parts}，原有课程保留': '{parts}; existing courses kept',
  '导入成功': 'Import successful',
  '实验课程由实验室管理系统拉取，需手动校对准确性。':
      'Lab courses come from the lab management system; please check them for accuracy.',
  '知道了': 'Got it',
  '暂时读不到实验安排，请检查网络后重试；仍不行请重新登录':
      'Lab schedule is temporarily unavailable. Check your network and retry; if it still fails, sign in again',
  '当前环境暂不支持图片识别':
      'Image recognition is not available in this environment',
  '未从图片里识别出课程': 'No courses recognized in the image',
  '有 {n} 门课程缺少星期/节次/周次，请编辑补全后再导入':
      '{n} courses are missing weekday/period/weeks; edit them before importing',
  '已添加 {a} 门课程{u}，另有 {s} 门因时间不完整未导入；原有课程保留':
      'Added {a} courses{u}; {s} more were skipped for an incomplete schedule; existing courses kept',
  '已添加 {a} 门课程{u}，原有课程保留':
      'Added {a} courses{u}; existing courses kept',
  '、更新 {n} 门': ', updated {n}',
  '图片识别失败，请换一张更清晰的截图':
      'Image recognition failed; try a clearer screenshot',
  '（站点没有返回任何栏目）': '(The site returned no sections)',
  '没有读到实验安排': 'No lab schedule found',
  '实验管理系统登录成功，但没有解析出可排进课表的实验。':
      'Signed in to the lab management system, but no lab sessions could be parsed into the timetable.',
  '站点返回的栏目（用于排查，不影响你的课表）：':
      'Sections returned by the site (for troubleshooting; your timetable is unaffected):',
  '重试': 'Retry',
  '「{name}」的 {n} 门课程将被删除，无法恢复。':
      'The {n} courses in "{name}" will be deleted; this cannot be undone.',
  '已清空「{name}」': 'Cleared "{name}"',
  '时间冲突': 'Time conflict',
  '{n} 处': '{n} conflicts',
  '同一时段有多门课。点一门＝保留它并移除其余，什么都不点＝全部保留。':
      'Several courses share this time slot. Tap one to keep it and remove the rest; tap nothing to keep all.',
  '{g} 组冲突 · 共 {u} 门课程{del}': '{g} conflict groups · {u} courses{del}',
  ' · 将删除 {n} 门': ' · {n} will be deleted',
  '全部保留': 'Keep all',
  '本周优先（{n} 组）': 'This week first ({n} groups)',
  '本周优先': 'This week first',
  '确定 · 删除 {n} 门': 'OK · delete {n}',
  '已保留本次冲突的课程': 'Kept the courses in this conflict',
  '已删除 {n} 门冲突课程': 'Deleted {n} conflicting courses',
  '教务': 'Campus',
  '手动': 'Manual',
  '非本周': 'Not this week',
  '第 {i} 组 · {n} 门课': 'Group {i} · {n} courses',
  '都保留': 'Keep all',
  '已同步 {n} 门课程到待办': 'Synced {n} courses to your to-dos',
  '今日课程已在待办中': "Today's courses are already in your to-dos",
  '调整上课时间': 'Adjust class times',
  '修改每节课的开始 / 结束时间（如 08:00 / 09:40），将作用于整个课表。':
      'Edit the start / end time of each period (e.g. 08:00 / 09:40); applies to the whole timetable.',
  '第{label}节 开始': 'Period {label} start',
  '结束': 'End',
  '第{label}节': 'Period {label}',
  '{parts}的时间格式不对，请按 08:00 填写':
      'Invalid time format for {parts}; use HH:mm, e.g. 08:00',
  '上课时间已更新': 'Class times updated',
  '（等 {n} 处）': ' (and {n} more)',
  '「{a}」与「{b}」（{slot}）时间重叠{more}。\n仍然保存吗？':
      '"{a}" overlaps "{b}" ({slot}){more}.\nSave anyway?',
  '返回修改': 'Go back',
  '仍然保存': 'Save anyway',
  '每天': 'Every day',
  '工作日': 'Weekdays',
  '周{n}': 'Day {n}',
  '{wd} 第{s}-{e}节': '{wd}, periods {s}-{e}',
  '已删除「{name}」': 'Deleted "{name}"',
  '撤销': 'Undo',
  '导入一份新课表': 'Import a timetable',
  '{n} 门': '{n} courses',
  '重命名': 'Rename',
  '删除这份课表': 'Delete this timetable',
  '已切换到「{name}」': 'Switched to "{name}"',
  '重命名课表': 'Rename timetable',
  '例如 我的课表': 'e.g. My timetable',
  '已重命名为「{name}」': 'Renamed to "{name}"',
  '删除课表': 'Delete timetable',
  '「{name}」的课表将被删除，无法恢复。': '"{name}" will be deleted permanently.',
  '至少要保留一份课表': 'Keep at least one timetable',
  '已删除，已切换到「{name}」': 'Deleted; switched to "{name}"',
  '输入账密快速导入': 'Quick import with account',
  '跨专业自选（按班级）': 'Pick by class (cross-major)',
  '课表 {n}': 'Timetable {n}',
  '课表名字，例如：张同学的课表': "Timetable name, e.g. Zhang's timetable",
  '选择学年学期': 'Select academic year and term',
  '导入方式': 'Import method',
  '开始导入': 'Start import',
  '导入失败，请确认文件来自掌上锡院': 'Import failed; make sure the file comes from 掌上锡院',
  '该班级本学期没有已发布的课表数据':
      'No published timetable for this class this term',
  '已导入到「{name}」': 'Imported into "{name}"',
  '正在登录教务并抓取课表…':
      'Signing in to the campus system and fetching your timetable…',
  '首次登录会慢一些，请稍候': 'The first sign-in can be slow, please wait',
  '导入谁的课表': 'Whose timetable?',
  '对方的学号': 'Their student ID',
  '对方统一认证密码': 'Their unified-auth password',
  '清空全部课程': 'Clear all courses',
  '将删除所有自主添加与导入的课程，确定继续？':
      'This deletes every manually added and imported course. Continue?',
  '可以导入更多课程': 'More ways to import',
  '教务系统、PDF 课表、实验课都能导进来；同学的课表也能从「锡院在线课表」直接导入。':
      'Campus system, PDF timetables and lab sessions can all be imported; a classmate\'s timetable can be imported directly from 锡院在线课表.',
  '今日 {n} 门': '{n} today',
  '上课提醒': 'Class reminders',
  '课表设置': 'Timetable settings',
  '正在识别课表，请不要离开':
      'Recognizing your timetable, please stay on this screen',
  '已导入 {n} 份课表': 'Imported {n} timetables',
  '已导入外观设置（{n} 项）': 'Imported appearance settings ({n} items)',
  '已导入外观设置': 'Imported appearance settings',
  '已导入 {n} 份课表与外观设置':
      'Imported {n} timetables and appearance settings',
  '已导入 {n} 份课表（文件里没有外观设置）':
      'Imported {n} timetables (no appearance settings in the file)',
  '导入 PDF 课表': 'Import PDF timetable',
  '解析到 {n} 门课，将写入「{name}」。':
      'Parsed {n} courses; they will be written to "{name}".',
  '解析到 {n} 门课。\n「{name}」当前的 {m} 门课会被替换掉。':
      'Parsed {n} courses.\nThe {m} courses in "{name}" will be replaced.',
  '已从 PDF 导入 {n} 门课': 'Imported {n} courses from the PDF',
  '导入失败：{e}': 'Import failed: {e}',
  '选中的课程都已在课表里，无需重复导入':
      'All selected courses are already in your timetable; nothing to import again',
};
