/// 引导页（欢迎 / 功能 / 模式 / 风格 / 语言 / 权限 / 隐私）的中文→英文文案。
///
/// key 是界面上的中文原文，value 是英文译文；中文模式下不会用到这张表。
const Map<String, String> enOnboarding = {
  '液态玻璃': 'Liquid Glass',
  '液态铬': 'Liquid Chrome',
  '玻璃与铬 · 两种材质': 'Glass or Chrome',
  '清透折射 · 悬浮底栏': 'Refraction · Floating dock',
  '更新公告': 'What’s new',
  '点选预览七套风格。Native 可选液态玻璃或液态铬，之后也能在「设置 → 界面与显示」切换。': 'Preview seven styles. Native offers Liquid Glass and Liquid Chrome. Change them later in Settings → Interface & Display.',
  '选一种界面风格': 'Choose a style',
  '点选即可预览，之后可在「设置 → 界面与显示」中更改。': 'Tap to preview. Change it later in Settings → Interface & Display.',
  '切回默认经典，可继续使用自定义配色、手绘背景和圆角。': 'Switch to Classic to use your custom colors, paper texture and corners.',
  '界面风格、明暗模式、配色、手绘背景和圆角将恢复默认。课表和待办不受影响。': 'Reset style, theme, colors, paper texture and corners? Your timetable and tasks will stay unchanged.',
  '纯白留白 · 细描边 · 自由配色': 'Clean lines · Custom colors',
  '液态铬按钮 · 磨砂玻璃板': 'Liquid chrome · Frosted glass',
  '粗陶釉滴 · 凹印圆章': 'Pottery glaze · Clay stamp',
  '纸拼票根 · 打孔撕线': 'Paper tickets · Perforations',
  '丁香便当 · 粗框硬影': 'Lilac tiles · Solid shadows',
  '侧边磁吸灵动条': 'Edge island',
  '底部导航栏': 'Bottom navigation',
  '导航栏形态': 'Navigation style',
  '右边缘按住上下滑动可磁吸切页，向左拉出可展开完整快捷列表，轻点右缘也可保持展开。': 'Hold and slide up or down on the right edge to switch tabs. Pull left for the full list, or tap to keep it open.',
  '使用当前 UI 风格专属底部导航栏。': 'Use the bottom bar for the selected style.',
  '滑动调相': 'Slide',
  '液态玻璃 · 折射高光': 'Glass · Refraction',
  '报刊海报 · 粗黑硬影': 'Poster · Bold shadows',
  '扎染拼接 · 鲜艳撞色': 'Tie-dye · Vibrant colors',

  // ---- 顶栏 / 底栏 ----
  '跳过': 'Skip',
  '上一步': 'Back',
  '开始设置': 'Get started',
  '继续': 'Continue',
  '就这个': 'Keep this',
  '同意并去登录': 'Agree and sign in',

  // ---- 欢迎 ----
  '欢迎使用掌上锡院': 'Welcome to XiYuan Pocket',
  '课表、消息、服务，一处搞定':
      'Timetable, messages and services, all in one place',
  '课程表': 'Timetable',
  '今天上什么，一眼看到': 'Today\'s classes at a glance',
  '消息': 'Messages',
  '教务通知、校园要闻，不用一个个翻网站':
      'Academic notices and campus news, without checking each site',
  '服务': 'Services',
  '成绩、空教室、云打印、校车':
      'Grades, empty classrooms, cloud printing, campus bus',

  // ---- 模式 ----
  '你习惯哪种？': 'Which layout do you prefer?',
  '以后在「我的 → 极简模式」里随时能改':
      'You can change this anytime in "Me → Minimal mode"',
  '以后在「我的 → 极简模式」或「设置 → 界面与显示」里随时能改':
      'Change anytime in "Me → Minimal mode" or "Settings → Interface & Display"',
  '默认模式': 'Default mode',
  '五个入口都在 · 推荐': 'All five tabs · Recommended',
  '极简模式': 'Minimal mode',
  '只留课表和我的': 'Timetable and Me only',
  '经典底栏 · 随风格变化': 'Classic dock · Matches style',
  '右缘滑切 · 不占底部': 'Slide right edge · Full screen',

  // ---- 语言 ----
  '用什么语言？': 'Which language?',
  '之后可以在「设置 → 外观与个性化」里改':
      'You can change this later in "Settings → Appearance"',
  '默认': 'Default',
  'Beta · 部分页面仍是中文': 'Beta · Some pages are still in Chinese',

  // ---- 可选权限 ----
  '按需开启权限': 'Optional permissions',
  '这些选项都可以跳过，之后需要时再开启。': 'Skip any option and enable it later.',
  '位置信息': 'Location',
  '导航时使用精确位置': 'Precise location for routes',
  '点此开启系统定位': 'Turn on location',
  '点此允许精确位置': 'Allow precise location',
  '点此前往设置授权': 'Allow in Settings',
  '暂不可用，可手动选点': 'Pick a point manually',
  '未开启，可稍后设置': 'Off · Set up later',
  '点按时轻微振动': 'Vibrate on tap',
  '课程、待办与成绩提醒': 'Classes, tasks and grades',
  '校园导航需要精确位置，也可手动选点': 'Navigation needs precise location. You can also select a point manually.',
  '定位权限已关闭，可手动选点': 'Location is off. Select a point manually.',
  '去设置': 'Settings',
  '通知': 'Notifications',
  '上课提醒、待办和成绩变动': 'Class reminders, tasks and grade changes',
  '正在申请…': 'Requesting…',
  '允许通知': 'Allow notifications',
  '通知已开启': 'Notifications are on',
  '没开也没关系，之后可以在「设置 → 通知提醒」里开':
      'No worries, you can turn it on later in "Settings → Notifications"',
  '现在不想开也可以直接点「继续」。':
      'You can also just tap "Continue" if you prefer not to.',

  // ---- 隐私同意 ----
  '最后一步': 'Last step',
  '看清这三件事就可以用了': 'Three things to know before you start',
  '账号密码只发给学校，不经过开发者':
      'Your credentials go only to the university, never to the developer',
  '课表、成绩这些数据都存在你的手机上':
      'Timetable, grades and other data stay on your phone',
  '图片识别课表会上传一次图片，用完即删':
      'Photo timetable recognition uploads the image once, then deletes it',
  '我已阅读并同意': 'I have read and agree to',
  '《隐私政策》': 'Privacy Policy',
  '隐私政策': 'Privacy Policy',
  '《用户协议》': 'Terms of Use',
  '用户协议': 'Terms of Use',

  // ---- 完成提示 ----
  '都准备好了': 'You\'re all set',
  '马上带你去登录': 'Taking you to sign in',

  // ---- 五大 Tab 介绍 ----
  '首页': 'Home',
  '今天有什么，先看这里': 'What\'s on today, right here',
  '教务、校园要闻、图书馆': 'Academic office, campus news, library',
  '课表': 'Timetable',
  '按周看，考试和成绩也在': 'Week by week, exams and grades included',
  '十几个校园服务，收藏常用的': 'A dozen campus services, pin your favourites',
  '我的': 'Me',
  '账号、外观、小组件': 'Account, appearance, widgets',
  '拖动换位置，点标签收起': 'Drag to reorder, tap a tab to hide it',
  '完成': 'Done',
  '调整': 'Adjust',
  '五大功能，统一锡院': 'Five features, one XiYuan',
  '掌上锡院功能速览与个性化调整':
      'A quick tour of XiYuan Pocket, and a few personal touches',
  '以后在「设置 → 外观 → 底部导航」里还能改':
      'You can still change this in "Settings → Appearance → Bottom navigation"',

  // ---- 首页示意 ----
  '第 12 周 · 周二': 'Week 12 · Tue',
  '今天 4 节': '4 classes today',
  '高等数学（下）': 'Advanced Mathematics (II)',
  '思贤楼 A203 · 王老师': 'Sixian Bldg A203 · Mr. Wang',
  '大学物理实验': 'University Physics Lab',
  '实验楼 305 · 李老师': 'Lab Bldg 305 · Mr. Li',
  '数字电路': 'Digital Circuits',
  '思贤楼 B108 · 周老师': 'Sixian Bldg B108 · Mr. Zhou',
  '还有 1 节：19:00 自习': '1 more: self-study at 19:00',

  // ---- 消息示意 ----
  '教务处': 'Academic Affairs Office',
  '关于 2026-2027 第一学期期末考试安排的通知':
      'Notice: final exam schedule for semester 1, 2026-2027',
  '校园要闻': 'Campus News',
  '图书馆延长开放时间，考试周通宵自习室开放':
      'Library extends hours; all-night study rooms open during exam week',
  '图书馆': 'Library',
  '你借的三本书将在 3 天后到期': 'Your three borrowed books are due in 3 days',
  '今天收到 3 条': '3 received today',
  '来自 11 个栏目': 'From 11 channels',

  // ---- 课表示意 ----
  '周一': 'Mon',
  '周二': 'Tue',
  '周三': 'Wed',
  '周四': 'Thu',
  '周五': 'Fri',
  '高数': 'Calculus',
  '电路': 'Circuits',
  '英语': 'English',
  '大物': 'Physics',
  '实验楼': 'Lab Bldg',
  '体育': 'PE',
  '田径场': 'Track field',
  '第 12 周': 'Week 12',
  '周二 · 今天 4 节': 'Tue · 4 classes today',
  '点格子看这周的课；考试和成绩也在这页下面':
      'Tap a cell for this week\'s classes; exams and grades are below too',

  // ---- 服务示意 ----
  '常用的可以收藏，就会一直排在最前面':
      'Pin the ones you use and they stay on top',
  '空教室': 'Empty rooms',
  '云打印': 'Cloud printing',
  '成绩': 'Grades',
  '教材': 'Textbooks',
  '一卡通': 'Campus card',
  '资源': 'Resources',
  '考试': 'Exams',
  '电费': 'Electricity',
  '更多': 'More',

  // ---- 我的示意 ----
  '2023 级 · 电气工程': 'Class of 2023 · Electrical Engineering',
  '登录后显示你的名字': 'Your name shows after sign-in',
  '账号与登录': 'Account & sign-in',
  '外观：配色、背景、圆角': 'Appearance: colours, background, corners',
  '桌面小组件': 'Home screen widgets',
  '页面设置：显隐与顺序': 'Pages: visibility and order',
};
