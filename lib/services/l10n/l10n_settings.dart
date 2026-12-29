/// 服务页与各设置页的中文→英文文案。
const Map<String, String> enSettings = {
  '轻盈紫': 'Airy Violet',
  '搜索设置': 'Search settings',
  '未找到相关设置': 'No matching settings',
  '查看全部设置': 'Show all settings',
  '找到 {n} 项': 'Results · {n}',
  '锡小鹿提醒': 'Deer reminders',
  '数据同步': 'Data sync',
  '应用背景 · 主题色与手绘背景': 'App background · Colors and patterns',
  '日间背景': 'Light mode background',
  '夜间背景': 'Dark mode background',
  '界面风格 · 外观与深色模式': 'Theme · Appearance and dark mode',
  '课表背景 · 课程样式': 'Timetable · Background and class cards',
  '首页 · 布局管理': 'Home · Manage layout',
  '上课提醒 · 课程通知': 'Class reminders · Notifications',
  '待办提醒 · 默认时间': 'Task reminders · Default time',
  '成绩更新提醒': 'Grade alerts',
  '考试提醒 · 倒计时': 'Exam reminders · Countdown',
  '学习通作业提醒': 'Chaoxing assignment reminders',
  '电费提醒 · 一卡通余额': 'Electricity and campus card alerts',
  '锡小鹿提醒 · 消息免打扰': 'Deer reminders · Do Not Disturb',
  '消息设置 · 订阅与关键词': 'Messages · Subscriptions and keywords',
  '数据同步 · 自动更新与重试': 'Data sync · Auto-update and retries',
  '使用技巧': 'App tips',
  '本机数据与备份': 'Local data and backups',
  '五子棋 · 游戏反馈': 'Gomoku · Sound and haptics',
  '斗地主 · 游戏反馈': 'Dou Dizhu · Sound and haptics',
  '调课方式': 'Rescheduling method',
  '通用设置': 'General settings',
  '字号与文字大小': 'Font and text size',
  '清理缓存与本机数据': 'Clear cache and local data',
  '导航栏与布局管理': 'Navigation bar and layout',
  '阅读与栏目': 'Reading and channels',
  '联系我们': 'Contact us',
  '检查更新': 'Check for updates',
  '选择默认经典后，可在此试用轻盈紫。': 'Select Classic to try Airy Violet here.',
  '试用': 'Preview',
  '关闭可恢复原来的主题色和背景色。': 'Turn off to restore your theme and background colors.',
  '试试柔和的紫色和新卡片，课表保留原样。':
      'Try softer purples and new cards. Your timetable stays the same.',
  // ---------------- 服务页 ----------------
  '服务': 'Services',
  '服务管理': 'Manage Services',
  '切换至功能分类': 'Switch to categories',
  '切换至竖向列表': 'Switch to list',
  '刷新一卡通余额': 'Refresh campus card balance',
  '点击查看详情页': 'View details',
  '填写宿舍号': 'Set your dorm',
  '我的收藏': 'My Favorites',
  '{n} 项服务': '{n} services',
  '{n} 项收藏': '{n} favorites',
  '搜索服务': 'Search services',
  '清除搜索': 'Clear search',
  '最近使用': 'Recently Used',
  '{n} 个结果': '{n} results',
  '没有找到「{q}」': 'No results for "{q}"',
  '试试服务名里的关键词，比如「成绩」「电费」「课表」。':
      'Try a keyword from the service name, e.g. "grades", "electricity", "timetable".',
  '所有服务已隐藏': 'All services are hidden',
  '点右上角设置图标可重新开启': 'Tap the settings icon at the top right to re-enable them',
  '去设置': 'Open Settings',

  // ---------------- 设置首页 ----------------
  '清理临时预览和图片缓存。已下载的资料、账号和课表会保留。':
      'Clear temporary previews and cached images. Downloads, your account and your timetable will be kept.',
  '退出后，本机课表、待办、成绩和外观设置会保留。':
      'Your local timetable, tasks, grades and appearance settings will be kept when you sign out.',
  '基础设置': 'Basics',
  '点按切换到{level}': 'Tap to switch to {level}',
  '布局管理': 'Manage layout',
  '夜间模式跟随系统': 'Follow system appearance',
  '日间模式': 'Day mode',
  '夜间模式': 'Night mode',
  '页面布局': 'Page layout',
  '显示与交互': 'Display and interaction',
  '外观与字体': 'Appearance and fonts',
  '模式选择': 'Mode',
  '普通模式': 'Normal mode',
  '桌面与小组件': 'Home screen & widgets',
  '弱': 'Weak',
  '中': 'Medium',
  '开': 'On',
  '关': 'Off',
  '此设备不支持振动': 'Vibration is unavailable on this device',
  '隐私与协议': 'Privacy and terms',
  '帮助与关于': 'Help and about',
  '主题与背景': 'Theme and background',
  '个人信息收集清单': 'Personal Information Collected',
  '确定要退出登录吗？\n\n只退出账号：本机的课表、待办、成绩和外观设置都会保留。如果你想连本机数据一起清掉，请用上面的「清除所有数据与登录状态」。':
      'Log out?\n\nLogging out only: your timetable, tasks, grades and appearance settings stay on this device. To also erase local data, use "Clear All Data & Sign Out" above.',
  '当前没有可清理的缓存。\n\n清理只影响预览过的资源文件与图片，不会动你下载保存的资料，也不会影响账号和课表。':
      'There is no cache to clear right now.\n\nClearing only removes previewed assets and images; it never touches files you downloaded, your account or your timetable.',
  '将释放约 {size}。\n\n清理只影响预览过的资源文件与图片，不会动你下载保存的资料，也不会影响账号和课表。':
      'About {size} will be freed.\n\nClearing only removes previewed assets and images; it never touches files you downloaded, your account or your timetable.',
  '已释放 {size}': 'Freed {size}',
  '缓存已清理': 'Cache cleared',
  '备案号 {n}，可在工信部网站查询':
      'ICP filing no. {n} · check it on the MIIT website',
  '联系邮箱暂未开通，可先在「意见反馈」里留言':
      'The contact email is not available yet; leave a note under "Feedback" for now',
  '掌上锡院投诉反馈': 'XiYuan Pocket complaint feedback',
  '无法打开邮件应用，请手动发送至 {email}':
      'Could not open the mail app; please send it manually to {email}',
  '将删除本机保存的账号、课表、成绩、待办、设置等全部数据，并退出登录。\n\n此操作无法撤销，确定继续吗？':
      'This deletes all data stored on this device (account, timetable, grades, tasks, settings) and signs you out.\n\nThis cannot be undone. Continue?',

  // ---------------- 外观与个性化 ----------------
  '系统默认': 'System default',
  '英文翻译目前只覆盖底部导航和设置页，课表、成绩、消息、弹窗等页面仍会显示中文。\n\n我们会在后续版本补全；如果你只是临时想试，可以随时切回中文。':
      'English currently covers only the bottom navigation and settings pages; timetable, grades, messages, dialogs and other pages still show Chinese.\n\nWe will fill in the rest in later versions; if you just want to try it, you can switch back to Chinese anytime.',
  '仍要切换': 'Switch anyway',
  '高等数学': 'Advanced Mathematics',
  '周一 08:00 · 教 3-201': 'Mon 08:00 · Teach. Bldg. 3-201',
  '辅助文字：考试还有 5 天': 'Secondary text: exam in 5 days',
  '手绘背景': 'Hand-drawn Background',
  '给整个 App 铺一层淡淡的纸纹。选定后一直生效，直到你换别的背景色。':
      'Adds a faint paper texture to the whole app. Once picked it stays until you choose another background color.',
  '无': 'None',
  '恢复默认外观': 'Restore Default Appearance',
  '明暗模式、主题色、背景色、手绘背景与圆角都会回到默认值。课表、待办等数据不受影响。':
      'Theme mode, accent color, background color, hand-drawn background and corner radius all return to defaults. Timetable, tasks and other data are unaffected.',
  '恢复': 'Restore',
  '已恢复默认外观': 'Default appearance restored',
  '文字': 'Text',
  '主题色': 'Accent Color',
  '直角': 'Square',
  '圆润': 'Rounded',
  '只影响使用主题圆角的组件；个别页面里写死的圆角不会跟随。':
      'Only affects components that use the theme corner radius; hard-coded radii on some pages will not follow.',
  '自定义主题色': 'Custom Accent Color',
  '藤紫': 'Lilac',
  '色彩浓度': 'Intensity',

  // ---------------- 通用设置 ----------------
  '触感与动效': 'Haptics & Motion',
  '播放': 'Play',

  // ---------------- 底部导航 / 首页个性化 ----------------
  '底部导航': 'Bottom Navigation',
  '预设': 'Presets',
  '首页个性化': 'Home Layout',
  '信息栏': 'Info Bar',
  '周次选择栏': 'Week Selector',
  '今日待办小卡片': "Today's Tasks Card",
  '待办事项': 'Task List',

  // ---------------- 服务管理 ----------------
  '关闭开关后，该服务会从服务页隐藏（功能与数据都保留，随时可再打开）。点左侧星标可以把它钉在服务页最上面。':
      'Turning a switch off hides that service from the Services page (features and data are kept; you can re-enable it anytime). Tap the star on the left to pin it to the top.',
  '当前显示 {v} / {m} 个服务': 'Showing {v} / {m} services',
  '手动排序': 'Manual order',
  '长按右侧手柄拖动，放到你顺手的位置':
      'Drag the handle on the right to where you like it',
  '按使用次数': 'By usage',
  '最近用得多的排前面；收藏永远在最上面':
      'Most used first; favorites always stay on top',
  '按用途分组': 'Group by Purpose',
  '打开后服务页分成教务与成绩 / 课程与学习 / 资料与工具 / 校园与生活四块':
      'When on, the Services page splits into Academics & Grades / Courses & Study / Reference & Tools / Campus & Life',
  '取消收藏': 'Unfavorite',
  '收藏': 'Favorite',
  '显示中 · {group}': 'Shown · {group}',
  '已隐藏': 'Hidden',

  // ---------------- 通知与提醒 ----------------
  '课程提醒已关闭，已清除全部已排提醒':
      'Class reminders turned off; all scheduled reminders cleared',
  '未获得通知权限，课程提醒没有开启。请在系统「通知管理」里允许本应用通知后重试':
      'Notification permission not granted, so class reminders stayed off. Allow notifications for this app in the system "Notification management" and try again',
  '课程提醒已开启：提前 {n} 分钟': 'Class reminders on: {n} min ahead',
  '待办提醒已开启': 'Task reminders on',
  '待办提醒已关闭，已清除待办提醒':
      'Task reminders off; task reminders cleared',
  '通知权限已开启': 'Notification permission granted',
  '未获得通知权限，请在系统「通知管理」里手动开启':
      'Notification permission not granted; turn it on manually in the system "Notification management"',
  '请在打开的页面里允许「闹钟和提醒」；部分手机在 应用信息 → 权限 里':
      'Allow "Alarms & reminders" on the page that opens; on some phones it is under App info → Permissions',
  '在「上课提醒」分类里打开「振动」；不同系统位置略有差异':
      'Turn on "Vibration" in the "Class reminders" category; the location differs slightly by system',
  '在应用信息里允许「自启动」并允许后台运行；再把省电策略设为「无限制」':
      'In App info, allow "Auto-start" and background running; then set the power-saving policy to "Unrestricted"',
  '在系统页面里选择「不受限制」后返回，状态会自动刷新':
      'Choose "Unrestricted" on the system page and come back; the status refreshes automatically',
  '已重排：课程 {c} 条 · 待办 {t} 条，失败 {f} 条':
      'Rescheduled: {c} classes · {t} tasks, {f} failed',
  '已重排：课程 {c} 条 · 待办 {t} 条': 'Rescheduled: {c} classes · {t} tasks',
  '通知与提醒': 'Notifications & Reminders',
  '提醒': 'Reminders',
  '后台与权限': 'Background & Permissions',
  '发送测试提醒': 'Send Test Reminder',
  '重新排程全部提醒': 'Reschedule All Reminders',
  '待办提醒已关闭，新建待办不会响铃；重新开启后会自动补排。':
      'Task reminders are off, so new tasks will not ring; turning it back on reschedules them automatically.',
  '课程提醒已关闭，打开后按课表自动预排未来 7 天。':
      'Class reminders are off; when turned on, the next 7 days are scheduled from your timetable.',
  '未来 7 天没有待提醒的课（都已过提醒时间）。':
      'No classes to remind in the next 7 days (all reminder times have passed).',
  '未来 7 天已排 {n} 条 · 下一条 {next}':
      '{n} scheduled in the next 7 days · next {next}',
  '今天': 'Today',
  '{m}月{d}日': '{m}/{d}',
  '开启课程提醒': 'Class Reminders',
  '开启待办提醒': 'Task Reminders',
  '提前提醒时间': 'Remind Ahead',
  '{n} 分钟': '{n} min',
  '安卓通知岛': 'Android Live Update',
  '仅安卓': 'Android only',
  '需 Android 16': 'Needs Android 16',
  '通知权限': 'Notification Permission',
  '已授权': 'Granted',
  '未授权': 'Not Granted',
  '精确闹钟': 'Exact Alarms',
  '通知振动': 'Notification Vibration',
  '去开启': 'Turn On',
  '已开启': 'On',
  '已关闭': 'Off',
  '后台运行与自启动': 'Background & Auto-start',
  '已设置': 'Set',
  '忽略电池优化': 'Ignore Battery Optimisation',
  '已忽略': 'Ignored',
  '受限': 'Restricted',
  '已确认': 'Confirmed',
  '待确认': 'To Confirm',
  '提醒自检': 'Reminder Diagnostics',
  '队列 {n} 条': '{n} queued',
  '读不到': 'Unreadable',
  '未排入': 'Not Queued',
  '系统队列里已排入 {n} 条定时提醒':
      '{n} timed reminders are queued in the system',
  '队列里没有定时提醒，点下方「重新排程全部提醒」':
      'No timed reminders in the queue; tap "Reschedule All Reminders" below',
  '请输入 1 ~ 180 之间的分钟数':
      'Enter a number of minutes between 1 and 180',
  '提前多久提醒': 'Remind How Early',
  '自定义（1 ~ 180）': 'Custom (1–180)',
  '分钟': 'min',
  '取消': 'Cancel',
  '确定': 'OK',

  // ---------------- 新功能叠层卡片 ----------------
  '不启用': 'Skip',
  '先放着': 'Keep for later',
  '启用': 'Enable',
  '加到服务页': 'Add to Services',
  '一键加入全部（{n}）': 'Enable All ({n})',
  '也可以直接把卡片往左 / 往右滑':
      'You can also swipe the card left or right',
  '新功能': 'New',
  '向左滑动启用 · 向右滑动不启用':
      'Swipe left to enable · swipe right to skip',
  '按学期查成绩，查看每门课的学分和绩点。':
      'Check grades, credits and GPA by term.',
  '查看考试时间、考场和倒计时，也能自己添加或修改考试安排。':
      'Check exam dates and rooms. Add or edit exams.',
  '选好时间和教学楼，看看哪些教室可以自习。':
      'Find a free room by time and building.',
  '对照培养方案，看看已修多少学分、还缺哪些课。':
      'Track credits and courses you still need.',
  '给课程排序，生成评价，核对后再提交。':
      'Rank courses and review ratings before submitting.',
  '按课程查找资料，下载到手机，或分享自己的文件。':
      'Find, download and share course files.',
  '查看教学周和假期，点日期就能添加当天的待办。':
      'Check term dates or tap a day to add a task.',
  '按学期查看每门课用哪本教材。':
      'See which books you need each term.',
  '搜索教学楼、宿舍和食堂，选择起终点查看校内步行路线。不开定位也能手动选点。':
      'Find campus buildings and plan a walk. Pick points manually without sharing your location.',
  '查阅校规和办事指南，用关键词找到相关条款。':
      'Search campus rules and student guides.',
  '记下课堂要点，插入图片，再按课程整理笔记。':
      'Take notes, add photos and link courses.',
  '把学习通作业同步到待办，考试同步到考试安排。':
      'Sync assignments and exams from Chaoxing.',
  '上传要打印的文件，查看图书馆的打印记录和扫描件。':
      'Upload files and check prints and scans.',
  '和电脑或同学下棋，结束后可以逐手复盘。':
      'Play a bot or a friend and review each move.',
  '和电脑练习出牌，或邀请同学一起玩。':
      'Play against bots or join friends.',
  '打开无锡学院校长信箱，在线提交建议、咨询与投诉。':
      "Open Wuxi University's President's Mailbox to send suggestions, questions and complaints.",
  '查看学校菜鸟驿站的待取包裹与取件码，到站亮身份码。':
      'Check Cainiao station parcels and pickup codes, and show your ID code on arrival.',
  '未区分必修': 'Required/elective not distinguished',
  '教务暂未返回该板块的课程明细':
      'The academic system has not returned course details for this section',
  '信箱页面加载失败': 'Failed to load the mailbox page',
  '在浏览器中打开': 'Open in browser',
  '重新打开信箱首页': 'Reopen mailbox home',
  '网页响应异常。若已提交留言，请先核实结果，避免重复提交。':
      'The page did not respond. If you sent a message, check its status before submitting again.',
  '检查网络后重试': 'Check your connection and try again',
  '请在手机 App 中打开校长信箱':
      'Please open the mailbox in the mobile app',
  '校长信箱': "President's Mailbox",
  '图书馆那台打印机，手机上就能传文件、看扫描件。':
      'The printer in the library: send files and view scans right from your phone.',
  '把学习通的作业和考试拉进来，别漏交。':
      'Pull your Chaoxing assignments and exams in so nothing is missed.',
  '同学的课表可以直接导入，不用一门门加。':
      "You can import a classmate's timetable instead of adding courses one by one.",
  '联网后可以用。': 'Available when online.',
  '不需要联网。': 'Works offline.',
  '共 {n} 个': '{n} in total',
};
