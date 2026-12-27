/// 我的 / 登录 / 邀请 / 反馈 / 法律文档的中文→英文文案。
const Map<String, String> enUser = {
  // ---- 我的 / 登录（user_page.dart, user_cards.dart） ----
  '掌上锡院': 'XiYuan Pocket',
  '统一身份认证': 'Unified Authentication',
  '学号': 'Student ID',
  '请输入学号': 'Enter your student ID',
  '密码': 'Password',
  '请输入密码': 'Enter your password',
  '显示密码': 'Show password',
  '隐藏密码': 'Hide password',
  '登录': 'Sign In',
  '请填写学号与密码': 'Enter your student ID and password',
  '新生需要进行统一认证登录账户激活 点击跳转':
      'New students: activate your CAS account · Tap to open',
  '友情提醒': 'Friendly Reminder',
  '系统使用学校统一认证登录。忘记密码或账号还没激活，点下面那行「新生需要进行统一认证登录账户激活」，去统一认证页面处理完再回来登录。':
      'This app signs in with the school CAS. If you forgot your password or your account is not activated, tap the line below "New students: activate your CAS account", finish it on the CAS page, then come back to sign in.',
  '连续 3 次登录失败': '3 Failed Sign-ins in a Row',
  '可能是密码错误、验证码识别失败，或账号已被临时锁定。\n建议先用浏览器打开统一认证页面确认能否登录；如果那边也提示错误，请等 10-15 分钟再试。':
      'The password may be wrong, the captcha may have failed, or the account may be temporarily locked.\nTry opening the CAS page in a browser first; if that fails too, wait 10-15 minutes and retry.',
  '稍后再试': 'Try Later',
  '连接诊断': 'Connection Diagnostics',
  '打开统一认证页面': 'Open CAS Page',
  '登录页通、验证码接口不通 → 多半是学校对接口做了限制；\n两者都不通 → 网络或校园网限制。':
      'CAS page OK but captcha API failing → probably a school-side restriction;\nboth failing → network or campus network restriction.',
  '知道了': 'Got It',
  '已退出登录，本地数据已清空': 'Signed out. Local data cleared.',
  '已退出登录，本机课表、待办和成绩仍保留':
      'Signed out. Timetable, tasks and grades kept on this device.',
  '我的信息': 'My Info',
  '显示个人信息': 'Show personal details',
  '隐藏个人信息': 'Hide personal details',
  '导航': 'Navigation',
  '极简模式': 'Minimal Mode',
  '桌面小组件': 'Home Widgets',
  '邀请同学': 'Invite Classmates',
  '关于': 'About',
  '版本号': 'Version',
  '交流群': 'Group Chat',
  '本应用由个人开发维护，与无锡学院官方无关。':
      'This app is developed and maintained by an individual and is not affiliated with Wuxi University.',
  '再看一遍快速开始': 'View Quick Start Again',
  '设置': 'Settings',
  '已添加': 'Added',
  '未添加': 'Not added',
  '姓名': 'Name',
  '未填写': 'Not set',
  '宿舍': 'Dorm',
  '已记录 {name}': 'Recorded {name}',
  '{name} 电费余额 ¥{amount}': '{name} · Electricity balance ¥{amount}',
  '已记录 {name}（余额稍后自动获取）':
      'Recorded {name} (balance will load shortly)',
  '已记录 {name}，电费：{reason}': 'Recorded {name} · Electricity: {reason}',
  '已切换到 {name}': 'Switched to {name}',
  '{n} 门课': '{n} courses',
  '网络异常': 'Network error',

  // ---- 邀请（invite_page.dart, invite_perks_page.dart） ----
  '邀请新同学': 'Invite New Classmates',
  '把课表工具分享给同班同学，填码立即生效':
      'Share the timetable tool with classmates; a code takes effect instantly.',
  '每成功邀请 1 人，资源中心每日下载额度 +10 次':
      'Each successful invite adds 10 daily downloads in the resource center.',
  '邀请信息暂时加载失败，下拉刷新重试': 'Couldn\'t load invite info. Pull down to retry.',
  '复制': 'Copy',
  '复制链接': 'Copy Link',
  '分享': 'Share',
  '邀请码': 'Invite code',
  '邀请文案': 'Invite message',
  '{label}已复制': '{label} copied',
  '复制失败，请长按文本手动复制':
      'Copy failed. Long-press the text to copy it manually.',
  '我在用「掌上锡院」查课表、空教室和成绩，充值一卡通，一起来使用吧！：':
      'I\'m using XiYuan Pocket for my timetable, free classrooms and grades, plus campus card top-ups. Join me!:',
  '邀请码：{code}': 'Invite code: {code}',
  '查看全部福利': 'View All Perks',
  '已邀请': 'Invited',
  '已激活': 'Activated',
  '邀请记录': 'Invite History',
  '还没有邀请记录，分享你的邀请码给同学吧':
      'No invites yet. Share your code with classmates.',
  '待激活': 'Pending',
  '已失效': 'Expired',
  '已撤销': 'Revoked',
  '我有邀请码': 'I Have an Invite Code',
  '填写同学发来的 8 位邀请码，立即激活生效':
      'Enter the 8-digit code from a classmate to activate it instantly.',
  '输入 8 位邀请码': 'Enter 8-digit invite code',
  '立即激活': 'Activate Now',
  '邀请码填写后立即生效并计入邀请；只算注册 3 天内、且不在同一台手机上的新同学；邀请记录仅以脱敏标签展示。':
      'Codes take effect and count immediately; only new users registered within 3 days and on a different phone count; invite history shows masked labels only.',
  '邀请活动暂未开放': 'Invites Are Not Open Yet',
  '暂时连不上邀请服务': 'Can\'t Reach the Invite Service',
  '可以先把邀请码填在下方，活动开放后会按规则生效':
      'You can enter your code below; it will apply once the activity opens.',
  '请检查网络后点「重试」；也可以先填写邀请码，恢复后自动生效':
      'Check your network and tap "Retry"; you can also enter your code now and it will apply once the service is back.',
  '重试': 'Retry',
  '邀请福利': 'Invite Perks',
  '返回': 'Back',
  '拉新不是任务，是顺手': 'Inviting isn\'t a chore, it\'s a favor',
  '下面的规则全部由服务端下发，改规则不用重新装 App。':
      'All rules below are delivered by the server, so changes need no reinstall.',
  '怎么领取': 'How to Claim',
  '额度类福利自动到账，不用找谁；QQ SVIP 与网课代做需要人工处理，在「设置 → 意见反馈」留言即可。':
      'Quota perks arrive automatically. QQ SVIP and course help are handled manually — leave a note in Settings → Feedback.',
  '额度类福利自动到账；QQ SVIP 与网课代做请通过 {contact} 联系开发者。':
      'Quota perks arrive automatically; for QQ SVIP and course help, contact the developer at {contact}.',

  // ---- 登录同步进度（login_sync_dialog.dart） ----
  '登录成功': 'Signed In',
  '都放好了，可以开始用了': 'All set. You\'re ready to go.',
  '正在把课表、成绩、一卡通放到手机上':
      'Setting up timetable, grades and campus card on your phone',
  '等待中': 'Waiting',
  '{action}中…': '{action}…',
  '好了': 'Done',
  '跳过': 'Skipped',
  '完成': 'Done',
  '让它在后台继续': 'Continue in Background',

  // ---- 意见反馈（feedback_dialog.dart） ----
  '意见反馈': 'Feedback',
  '遇到什么问题，或希望增加什么功能？':
      'What went wrong, or what feature would you like?',
  '联系方式（选填，便于回复）': 'Contact (optional, for a reply)',
  '取消': 'Cancel',
  '提交': 'Submit',
  '请先写点内容': 'Please write something first',
  '提交失败，请检查网络后重试': 'Submit failed. Check your network and retry.',
  '反馈已提交，谢谢': 'Feedback submitted. Thanks!',

  // ---- 宿舍弹窗（dorm_dialog.dart） ----
  '关闭': 'Close',
  '宿舍楼': 'Dorm Building',
  '加载中…': 'Loading…',
  '搜索或选择宿舍楼': 'Search or pick a dorm building',
  '{name}（暂未开通）': '{name} (not available)',
  '宿舍号': 'Room Number',
  '例如 408': 'e.g. 408',
  '确定': 'Confirm',
};
