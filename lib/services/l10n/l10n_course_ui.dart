/// 课表设置与课表组件的补充文案。
const Map<String, String> enCourseUi = {
  '选择外观': 'Choose appearance',
  '日常': 'Everyday',
  '易读': 'Easy to read',
  '应用外观': 'Apply appearance',
  '仅用于这份课表': 'Only for this timetable',
  '本表改为跟随全局外观': 'This timetable will follow the global style',
  '设为全局外观': 'Set as global appearance',
  '取消预览': 'Cancel preview',
  '正在应用…': 'Applying…',
  '已应用课表外观': 'Timetable appearance applied',
  '请先应用或取消外观预览': 'Apply or cancel the preview first',
  '独立外观': 'Custom appearance',
  '周视图': 'Week view',
  '单张卡片': 'Single card',
  '网格与日期': 'Grid & dates',
  '配色与背景': 'Colors & backdrop',
  '配色和背景': 'Colors and backdrop',
  '课程配色': 'Course colors',
  '收起预览': 'Collapse preview',
  '展开预览': 'Expand preview',

  // ---- 通用按钮 / 标签 ----
  '取消': 'Cancel',
  '确定': 'OK',
  '关闭': 'Close',
  '保存': 'Save',
  '删除': 'Delete',
  '恢复': 'Restore',
  '恢复默认': 'Reset',
  '完成': 'Done',

  // ---- 课表设置页：外观方案 ----
  '保存外观方案': 'Save Appearance Style',
  '方案名称': 'Style Name',
  '我的方案 {n}': 'My Style {n}',
  '已套用{name}': 'Applied {name}',
  '已保存外观方案「{name}」': 'Saved appearance style "{name}"',
  '已删除「{name}」': 'Deleted "{name}"',
  '我的外观方案': 'My Appearance Styles',
  '保存当前外观': 'Save Current Appearance',
  '还没有保存的方案': 'No saved styles yet',
  '我的课表': 'My Timetable',
  '此时段没有课程': 'No classes in this period',
  '当前课表外观': 'Current Timetable Appearance',
  '跟随全局外观': 'Use Default Appearance',
  '应用外观方案': 'Apply Appearance Style',
  '应用当前配色的默认布局': 'Apply Default Layout for These Colors',
  '绑定课表外观': 'Set Timetable Appearance',
  '配色 · {name}': 'Colors · {name}',
  '网格线 · 隐藏': 'Grid Lines · Hidden',
  '网格线 · 显示': 'Grid Lines · Visible',
  '日期栏 · {n} dp': 'Date Header · {n} dp',
  '同时应用背景': 'Apply Background Too',
  '默认背景': 'Default Background',
  '空间不足时优先显示': 'Keep Visible When Space Is Limited',
  '恢复本组默认设置': 'Reset This Group',
  '恢复当前范围的课表外观。': 'Reset the appearance for the current scope.',
  '只恢复这一组的外观设置。': 'Reset the appearance settings in this group.',
  '管理方案': 'Manage Style',
  '重命名方案': 'Rename Style',
  '另存为': 'Save As',
  '已有同名方案，请使用其他名称': 'This style name is already in use.',
  '覆盖同名方案': 'Replace Existing Style',
  '将用当前外观替换「{name}」。': 'Replace "{name}" with the current appearance.',
  '覆盖': 'Replace',
  '删除外观方案': 'Delete Appearance Style',
  '删除「{name}」后，使用它的课表会恢复全局外观。':
      'Timetables using "{name}" will revert to the default appearance.',
  '保存失败，请重试': 'Unable to save. Try again.',

  // ---- 课表设置页：导出 / 导入 ----
  '已准备 {n} 份课表，选择保存位置':
      'Prepared {n} timetable(s). Choose where to save.',
  '已准备外观方案（{n} 项设置），选择保存位置':
      'Prepared appearance style ({n} settings). Choose where to save.',
  '已准备外观方案，选择保存位置':
      'Prepared appearance style. Choose where to save.',
  '已准备整体方案（{n} 份课表 + 外观），选择保存位置':
      'Prepared full bundle ({n} timetable(s) + appearance). Choose where to save.',
  '导出失败：{e}': 'Export failed: {e}',
  '已导入外观设置': 'Imported appearance settings',
  '已导入 {n} 份课表与外观设置':
      'Imported {n} timetable(s) and appearance settings',
  '已导入 {n} 份课表（文件里没有外观设置）':
      'Imported {n} timetable(s) (no appearance settings in the file)',
  '导入失败，请确认文件来自掌上锡院':
      'Import failed. Make sure the file comes from XiYuan Pocket.',

  // ---- 课表设置页：背景图 ----
  '背景图已设置，上方预览可见':
      'Background image set. Check the preview above.',
  '设置失败，请重试': 'Setup failed. Please try again.',
  '已清除背景图': 'Background image cleared',
  '课表背景色': 'Timetable Background',
  '已设背景图，选色会清掉图片':
      'A background image is set; choosing a color clears it',
  '背景图深浅': 'Background Image Intensity',
  '课表背景图': 'Timetable Background Image',
  '清除背景图': 'Clear Background Image',
  '选择图片': 'Choose Image',

  // ---- 课表设置页：AppBar / 导出菜单 ----
  '课表设置': 'Timetable Settings',
  '上传至班级课表': 'Upload to Class Timetable',
  '导出方案': 'Export',
  '导出课程方案': 'Export Timetable',
  '导出个性化外观方案': 'Export Appearance Style',
  '导出课表整体方案': 'Export Full Bundle',

  // ---- 课表设置页：网格与布局 ----
  '课程表网格调节': 'Timetable Grid',
  '显示网格线': 'Show Grid Lines',
  '网格线粗细': 'Grid Line Width',
  '网格线深浅': 'Grid Line Depth',
  '显示非本周课程': 'Show Other Weeks',
  '非本周课程淡化': 'Other-Weeks Fade',
  '已忽略的冲突课程': 'Ignored Conflicting Courses',
  '{n} 门': '{n} courses',
  '隐藏节次时间': 'Hide Period Times',
  '课表布局': 'Timetable Layout',
  '课节高度': 'Row Height',
  '自动': 'Auto',
  '时间列宽度': 'Time Column Width',
  '日期栏高度': 'Date Row Height',
  '日期与今天': 'Dates and Today',
  '背景图可见度': 'Background Image Visibility',
  '显示周数': 'Week Count',
  '{n} 周': '{n} weeks',

  // ---- 课表设置页：课程块 / 边框 ----
  '课程块': 'Course Blocks',
  '色彩方案': 'Color Scheme',
  '圆角': 'Corner Radius',
  '内边距': 'Padding',
  '块间距': 'Block Spacing',
  '不透明度': 'Opacity',
  '边框与虚线': 'Border & Dashes',
  '边框粗细': 'Border Width',
  '无': 'None',
  '虚线边框': 'Dashed Border',
  '虚线密度': 'Dash Density',

  // ---- 课表设置页：课程卡内容 ----
  '课程卡内容': 'Course Card Content',
  '显示课程名': 'Show Course Name',
  '显示任课老师': 'Show Teacher',
  '显示教室': 'Show Classroom',
  '课程卡字号': 'Card Font Size',
  '课程名最大行数': 'Max Name Lines',
  '1 行': '1 line',
  '2 行': '2 lines',
  '3 行': '3 lines',
  '超出宽度时': 'When Text Overflows',
  '省略号': 'Ellipsis',
  '直接裁剪': 'Clip',
  '渐隐': 'Fade',
  '内容顺序': 'Content Order',
  '拖动排序': 'Drag to reorder',
  '课程名': 'Course Name',
  '任课老师': 'Teacher',
  '教室': 'Classroom',

  // ---- 课表设置页：界面显示 / 课程管理 ----
  '界面显示': 'Interface',
  '隐藏日期': 'Hide Dates',
  '高亮今天列': 'Highlight Today',
  '进入 App 自动更新课表': 'Refresh Timetable on Launch',
  '课程管理': 'Course Management',
  '添加课程': 'Add Course',
  '调整上课时间': 'Edit Class Times',
  '同步今日课程到待办': 'Sync Today to To-dos',
  '清空全部课程': 'Clear All Courses',
  '完整方案（课表 + 外观）': 'Full Bundle (Timetable + Appearance)',
  '导出课表': 'Export Timetable',
  '仅导出外观': 'Export Appearance Only',
  '导入方案': 'Import Bundle',
  '恢复默认设置': 'Reset to Defaults',
  '已恢复默认设置': 'Defaults restored',

  // ---- 课表设置页：分享提示 / 预览 / 分栏 ----
  '这里能把课表分享出去': 'Share Your Timetable Here',
  '导出成方案发给同学，对方在「导入课表 → 掌上锡院专属方案」里选一下就能用；上传到班级课表还能让同班同学搜到。':
      'Export a bundle and send it to classmates: they can import it from "Import Timetable → XiYuan Pocket Bundle". Uploading to the class timetable also lets classmates search for it.',
  '已提交，审核通过后其他同学就能搜到':
      'Submitted. Classmates can find it after review.',
  '课程预览': 'Timetable Preview',
  '布局与网格': 'Layout & Grid',
  '背景与日期': 'Background & Dates',
  '课程卡': 'Course Card',
  '数据与同步': 'Data & Sync',
  '高级': 'Advanced',

  // ---- 课表设置页：恢复冲突课程 ----
  '没有已忽略的课程': 'No ignored courses',
  '全部恢复': 'Restore All',

  // ---- 已忽略课程签名还原 ----
  '每天': 'Every day',
  '工作日': 'Weekdays',
  '周{n}': 'Day {n}',
  '（{t}）': ' ({t})',
  '{name}{teacher} · {wd} 第{start}-{end}节':
      '{name}{teacher} · {wd} Period {start}-{end}',

  // ---- 日期选择器 ----
  '{y} 年 {m} 月 {d} 日': '{m}/{d}/{y}',
  '{y} 年 {m} 月': '{m}/{y}',
  '上个月': 'Previous month',
  '下个月': 'Next month',
  '今天': 'Today',
  '一': 'Mon',
  '二': 'Tue',
  '三': 'Wed',
  '四': 'Thu',
  '五': 'Fri',
  '六': 'Sat',
  '日': 'Sun',

  // ---- 时间选择器 ----
  '选择时间': 'Select Time',
  '小时': 'Hours',
  '分钟': 'Minutes',

  // ---- 学期选择器 ----
  '选择学期': 'Select Semester',

  // ---- 课表表头 ----
  '周一': 'Mon',
  '周二': 'Tue',
  '周三': 'Wed',
  '周四': 'Thu',
  '周五': 'Fri',
  '周六': 'Sat',
  '周日': 'Sun',
  '第{n}周': 'Week {n}',
  '选择周数': 'Select Week',
  '点击「调整」可修改开学日期，周次随之变化':
      'Tap "Adjust" to change the semester start date; weeks update accordingly',
  '开学日期（第 1 周周一）': 'Semester Start (Monday of Week 1)',
  '选择开学日期（用于计算教学周）':
      'Select semester start date (used to calculate teaching weeks)',
  '调整': 'Adjust',
  '本周': 'This week',
  '将把课表的外观与显示设置恢复为默认值（网格线、颜色、圆角、背景图等）。\n课程内容不受影响。': 'This will restore the timetable appearance and display settings to their defaults (grid lines, colors, corner radius, background image, etc.).\nCourse data is not affected.',
};
