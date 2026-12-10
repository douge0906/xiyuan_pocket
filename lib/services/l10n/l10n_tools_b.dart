/// 打印 / 资源 / 教材等第二批功能页的文案。
const Map<String, String> enToolsB = {
  // ---- 图书馆云打印 ----
  '图书馆云打印': 'Library Cloud Print',
  '在网页打开': 'Open in Browser',
  '没能打开浏览器，请稍后重试': 'Couldn\'t open the browser. Please try again later.',
  '登录一次图书馆云打印': 'Sign in to Library Cloud Print',
  '登录后可以上传文件打印、查看打印任务、看扫描件和消费记录。':
      'After signing in you can upload files to print, check print jobs, view scans and see your spending records.',
  '用统一认证登录': 'Sign in with CAS',
  '用你登录掌上锡院的统一认证账号，不用另外注册。不在校园网时会自动走学校的 WebVPN。':
      'Use the same CAS account you use for XiYuan Pocket — no separate registration. Off campus it goes through the school WebVPN automatically.',
  '换一个账号': 'Switch Account',
  '再输一次统一认证密码': 'Enter your CAS password again',
  '统一认证密码': 'CAS password',
  'App 里没有保存密码（「我的 → 登录」里的「记住密码」没开）。这一次需要手动输入，之后 40 分钟内不用再输。':
      'No saved password in the app ("Remember password" is off under Me → Sign in). Enter it once here; you won\'t need it again for 40 minutes.',
  '登录': 'Sign In',
  '登录状态已失效，请重新登录。': 'Your session has expired. Please sign in again.',
  '登录状态已失效，请重新授权': 'Your session has expired. Please sign in again.',
  '正在登录…': 'Signing in…',
  '正在登录中{dots}': 'Signing in{dots}',
  '校外会经学校 WebVPN，可能要多等一会儿':
      'Off campus it goes through the school WebVPN, so it may take a little longer.',
  '云打印': 'Cloud Print',
  '打印文档': 'Print Documents',
  '扫描文档': 'Scan Documents',
  '使用记录': 'Usage Records',
  '关闭': 'Close',
  '取消': 'Cancel',
  '更多': 'More',
  '读不到打印任务，请稍后重试。':
      'Couldn\'t load print jobs. Please try again later.',
  '从云打印删除': 'Delete from Cloud Print',
  '「{name}」会从这个账号里删掉，删了要重新上传。':
      '"{name}" will be deleted from this account; you\'ll need to upload it again afterwards.',
  '删除': 'Delete',
  '删除失败，请稍后重试。': 'Delete failed. Please try again later.',
  '已删除': 'Deleted',
  '打不开预览，请稍后再试。':
      'Couldn\'t open the preview. Please try again later.',
  '这份文件没有预览图，请直接去打印机上看。':
      'This file has no preview image. Please check it at the printer.',
  '登录后才能看到自己的打印任务。': 'Sign in to see your print jobs.',
  '没有待打印的文件': 'No files waiting to print',
  '在「云打印」里上传的文件会出现在这里，打完就自动消失。':
      'Files uploaded under "Cloud Print" appear here and disappear once printed.',
  '这些文件已经传到云打印，到打印机旁的终端刷卡就能打。打完会自动从这里消失。':
      'These files are already in Cloud Print. Swipe your card at the terminal next to the printer to print them; they disappear from here afterwards.',
  '预览第一页': 'Preview first page',
  '{fee} 元': '{fee} CNY',
  '打印记录': 'Print Records',
  '扫描记录': 'Scan Records',
  '复印记录': 'Copy Records',
  '读不到使用记录，请稍后重试。':
      'Couldn\'t load usage records. Please try again later.',
  '登录后才能看到自己的消费记录。': 'Sign in to see your spending records.',
  '最近 30 天': 'Last 30 days',
  '全部时间': 'All time',
  '这段时间没有记录': 'No records in this period',
  '换成「全部时间」看看，或者换个类型。': 'Try "All time" or another type.',
  '本页 {n} 条 · 合计 {money} 元':
      '{n} items on this page · {money} CNY total',
  '第 {page} / {total} 页': 'Page {page} of {total}',
  '加载更多': 'Load More',
  '{pages} 页 · {settle}': '{pages} pages · {settle}',
  '正在下载': 'Downloading',
  '取消下载': 'Cancel download',
  '正在连接…': 'Connecting…',
  '提交时间': 'Submitted',
  '文件大小': 'File size',
  '文件类型': 'File type',
  '其它': 'Other',
  '状态': 'Status',
  '已过期，不可下载': 'Expired, download unavailable',
  '未下载': 'Not downloaded',
  '已下载到本机': 'Saved on this device',
  '该文件已过期，不可下载。需要的话请重新去打印店扫一份。':
      'This file has expired and can\'t be downloaded. If you need it, have it scanned again at the print shop.',
  '保存到手机': 'Save to Phone',
  '重新保存': 'Save Again',
  '分享': 'Share',
  '从账号删除': 'Delete from Account',
  '删除本机文件（不影响账号里的）':
      'Delete local file (keeps the one in your account)',
  '下载后可以直接在 App 里看': 'Download it to view it right here in the app',
  '这种格式 App 里看不了，用「分享」发给别的应用打开':
      'The app can\'t display this format. Use "Share" to open it in another app.',
  '未知': 'Unknown',
  '读取扫描件列表失败': 'Failed to load scan list',
  '该文件已过期，不可下载':
      'This file has expired and can\'t be downloaded',
  '已保存到本机': 'Saved to this device',
  '下载失败：{error}': 'Download failed: {error}',
  '本机文件不在了，请重新下载':
      'The local file is gone. Please download it again.',
  '删除这份扫描件？': 'Delete this scan?',
  '会从图书馆云打印的账号里删掉，删了就找不回来。本机已下载的文件不受影响。':
      'It will be deleted from your Library Cloud Print account and can\'t be recovered. Files already downloaded to this device are unaffected.',
  '删除失败，请稍后重试': 'Delete failed. Please try again later.',
  '已删除本机文件': 'Local file deleted',
  '登录后才能看到自己的扫描件。': 'Sign in to see your scans.',
  '暂无扫描件': 'No scans yet',
  '打印店代扫上传的文件会出现在这里':
      'Files scanned and uploaded by the print shop appear here',
  '共 {n} 份': '{n} in total',
  '{n} 份已过期': '{n} expired',
  '已过期': 'Expired',
  '已下载': 'Downloaded',
  '下载并打开': 'Download & Open',
  '时间未知': 'Time unknown',
  '读不到这个文件，换一个试试': 'Couldn\'t read this file. Try another one.',
  '无法打开文件选择器': 'Couldn\'t open the file picker',
  '不指定': 'Default',
  '单面': 'Single-sided',
  '双面短边': 'Double-sided (short edge)',
  '双面长边': 'Double-sided (long edge)',
  '正在上传到图书馆云打印，请不要离开':
      'Uploading to Library Cloud Print. Please stay on this screen.',
  '上传没有成功，请稍后再试。': 'Upload failed. Please try again later.',
  'PDF 上传超时了。图书馆这台服务器转 PDF 经常卡住，建议先把 PDF 转成图片再传。':
      'The PDF upload timed out. This library server often gets stuck converting PDFs; try converting the PDF to images first.',
  '上传超时了，请检查网络后重试。':
      'The upload timed out. Check your network and try again.',
  '这个文件没能传上去，换一个再试。':
      'This file couldn\'t be uploaded. Try another one.',
  '已上传到云打印': 'Uploaded to Cloud Print',
  '下一步去打印机旁的终端刷卡打印。文件会留在云打印账号里，在「打印文档」也能看到。':
      'Next, swipe your card at the terminal next to the printer. The file stays in your Cloud Print account and also appears under "Print Documents".',
  '预计费用 {fee}': 'Estimated cost {fee}',
  '知道了': 'Got it',
  '正在上传…': 'Uploading…',
  '上传到云打印': 'Upload to Cloud Print',
  '纸型和单双面有些文档不支持，实际以打印机为准。上传后到打印机旁刷卡就能打。':
      'Some documents don\'t support the selected paper size or duplex mode; the printer settings win. After uploading, swipe your card at the printer to print.',
  '选一个文件，传到图书馆的打印机':
      'Pick a file to send to the library printer',
  '支持 PDF、Word、Excel、PPT、TXT 和图片。传好后去打印机旁的终端刷卡打印。':
      'Supports PDF, Word, Excel, PPT, TXT and images. After uploading, swipe your card at the terminal next to the printer.',
  '选择文件': 'Choose File',
  '图片': 'Image',
  '文档': 'Document',
  '换一个': 'Change',
  '颜色': 'Color',
  '纸张': 'Paper',
  '单双面': 'Duplex',
  '份数': 'Copies',
  '{n} 份': '{n} copies',
  '减少': 'Decrease',
  '增加': 'Increase',
  '彩色': 'Color',
  '黑白': 'Black & white',
  '{color} · {paper} · {duplex} · {copies} 份':
      '{color} · {paper} · {duplex} · {copies} copies',
  'PDF 在图书馆这台服务器上经常传不上去，建议先在手机里转成图片。':
      'PDFs often fail to upload on this library server. Convert them to images on your phone first.',

  // ---- 资源中心 ----
  '还没有收录课程，去「我的教材」同步后再来看看':
      'No courses yet. Sync under "My Textbooks" and come back.',
  '已提交审核，通过后会出现在资源中心':
      'Submitted for review. It will appear in the Resource Center once approved.',
  '资源中心': 'Resource Center',
  '我的下载': 'My Downloads',
  '我的上传': 'My Uploads',
  '上传资源': 'Upload Resource',
  '搜索课程': 'Search courses',
  '重新登记没成功，检查下网络再试。':
      'Re-registration failed. Check your network and try again.',
  '暂无本地缓存': 'No local cache',
  '上次同步 {time}': 'Last synced {time}',
  '重新登记': 'Re-register',
  '重试': 'Retry',
  '最近': 'Recent',
  '课程名': 'Course name',
  '暂时无法加载资源列表': 'Couldn\'t load the resource list right now',
  '还没有收录课程': 'No courses yet',
  '去「我的教材」同步一次，回来就能看到这门课的资料':
      'Sync once under "My Textbooks" and this course\'s materials will show up here',
  '重新加载': 'Reload',
  '没有找到相关课程': 'No matching course',
  '试试换一个关键词，或清掉上面的筛选条件':
      'Try another keyword, or clear the filters above',
  '全部': 'All',
  '有资源': 'Has resources',
  '教材 {n}': 'Textbooks {n}',
  '教材': 'Textbook',
  '试卷 {n}': 'Exams {n}',
  '答案 {n}': 'Answers {n}',
  '暂无更新': 'No updates',
  '{n} 分钟前': '{n} min ago',
  '{n} 小时前': '{n} h ago',
  '{n} 天前': '{n} d ago',
  '暂不支持在线预览': 'Online preview isn\'t supported',
  '旧版 .doc 文件需要下载后用 Word / WPS 打开。':
      'Old .doc files must be downloaded and opened with Word / WPS.',
  '下载': 'Download',
  '已保存到：{path}': 'Saved to: {path}',
  '这个文件已经下载过了': 'This file was already downloaded',
  '本机已保存，可以直接打开，不用再下一遍。':
      'Already saved on this device. Open it directly instead of downloading again.',
  '重新下载': 'Download Again',
  '直接打开': 'Open Directly',
  '用其他应用打开本地文件': 'Open Local File in Another App',
  '打开失败：{error}': 'Couldn\'t open: {error}',
  '上一个文件还在处理，请等它完成':
      'The previous file is still processing. Please wait for it to finish.',
  '正在保存': 'Saving',
  '正在打开': 'Opening',
  '正在取消…': 'Cancelling…',
  '教材：{book}': 'Textbook: {book}',
  '今日下载剩余 {remaining}/{limit} 次（基础 {base} 次/天{bonus}）':
      '{remaining}/{limit} downloads left today (base {base}/day{bonus})',
  '，已邀 {n} 人 +{bonus} 次': ', {n} invited +{bonus}',
  '，邀请 1 人 +{bonus} 次': ', 1 invite +{bonus}',
  '一区 · 教材 PDF': 'Section 1 · Textbook PDFs',
  '暂无教材 PDF': 'No textbook PDFs',
  '二区 · 试卷': 'Section 2 · Exams',
  '检索试卷（按文件名 / 年份）': 'Search exams (file name / year)',
  '暂无试卷': 'No exams',
  '未关联答案': 'Unlinked answers',
  '没有匹配「{q}」的试卷': 'No exam matches "{q}"',
  '反馈：{reason}': 'Feedback: {reason}',
  '补充说明（可选）': 'Details (optional)',
  '例如：打开后是空白页、答案与试卷不对应':
      'e.g. blank page after opening, answers don\'t match the exam',
  '提交反馈': 'Submit Feedback',
  '反馈已提交，管理员会尽快处理':
      'Feedback submitted. An admin will handle it soon.',
  '答案': 'Answer',
  '下载 {n}': '{n} downloads',
  '贡献者：{name}': 'Contributor: {name}',
  '反馈问题': 'Report a Problem',
  '文件失效 / 打不开': 'File broken / won\'t open',
  '内容与课程不符': 'Content doesn\'t match the course',
  '重复资源': 'Duplicate resource',
  '侵权 / 不宜内容': 'Infringing / inappropriate',
  '其他问题': 'Other issue',
  '保存到本机': 'Save to Device',
  '资源问题': 'Resource issue',

  // ---- 资源预览 / 查看器 ----
  '刷新预览': 'Refresh preview',
  '文档正文为空': 'The document is empty',
  '文档较长，只展示前 20 万字符；完整内容请下载后查看。':
      'This document is long; only the first 200,000 characters are shown. Download it to see the full content.',
  '下载后用 Word 打开': 'Download and open with Word',
  'PDF 打开失败，请改用下载后查看':
      'Couldn\'t open the PDF. Download it instead.',
  '正在打开 PDF…': 'Opening PDF…',
  '当前平台不支持 App 内 PDF 阅读，请使用下载功能':
      'This platform can\'t display PDFs in the app. Use download instead.',

  // ---- 上传资源 ----
  '选择教材': 'Choose textbook',
  '搜索课程或教材': 'Search courses or textbooks',
  '没有匹配的课程': 'No matching course',
  '请先选择教材': 'Choose a textbook first',
  '请选择试卷文件': 'Choose exam files',
  '请选择教材 PDF': 'Choose a textbook PDF',
  '总大小 {size}，超过 80MB 上限':
      'Total size {size} exceeds the 80 MB limit',
  '选择上传区域': 'Upload area',
  '教材 PDF': 'Textbook PDF',
  '仅 PDF，可多选，单个 ≤ 80MB': 'PDF only, multiple allowed, ≤ 80 MB each',
  '试卷': 'Exam',
  'PDF / DOC / DOCX，可多选，必选': 'PDF / DOC / DOCX, multiple allowed, required',
  '答案（可选）': 'Answers (optional)',
  '随这份试卷一起提交，PDF / DOC / DOCX':
      'Submitted together with the exam, PDF / DOC / DOCX',
  '已选 {count} 个文件 · 共 {size} / 80MB':
      '{count} files selected · {size} / 80 MB total',
  '正在上传 第 {current} / {total} 个 · {percent}%':
      'Uploading file {current} / {total} · {percent}%',
  '正在取消上传…': 'Cancelling upload…',
  '取消上传': 'Cancel Upload',
  '重试上传': 'Retry Upload',
  '署名': 'Credit name',
  '例：小姜（留空则不显示贡献者）':
      'e.g. Xiao Jiang (leave empty to hide the contributor)',
  '会随资源展示，下次上传自动带出':
      'Shown with your resources; filled in automatically next time',
  '备注': 'Note',
  '给审核人员看的备注': 'Note for the reviewer',
  '提交审核': 'Submit for Review',
  '提交审核（{n} 个文件）': 'Submit for Review ({n} files)',
  '正在加载教材…': 'Loading textbooks…',
  '请选择教材': 'Choose a textbook',
  '选择{title}': 'Choose {title}',
  '继续添加{title}': 'Add more {title}',
  '移除文件': 'Remove file',

  // ---- 我的下载 / 我的上传 ----
  '这条旧下载缺少文件编号，请到资源中心重新下载':
      'This older download has no file ID. Download it again from the Resource Center.',
  '已重新下载': 'Downloaded again',
  '删除本地文件？': 'Delete local file?',
  '删除失败：{error}': 'Delete failed: {error}',
  '已删除本地文件': 'Local file deleted',
  '刷新': 'Refresh',
  '还没有下载到本机的资源': 'Nothing downloaded to this device yet',
  '分享 / 用其他应用打开': 'Share / Open in Another App',
  '删除本地文件': 'Delete Local File',
  '无法连接资源服务：可能无网络或尚未登录':
      'Can\'t reach the resource service: no network or not signed in',
  '{course}：{status}': '{course}: {status}',
  '资源': 'Resource',
  '审核结果更新\n{messages}': 'Review status updated\n{messages}',
  '还没有上传记录': 'No uploads yet',
  '备注：{note}': 'Note: {note}',
  '{reason}：{note}': '{reason}: {note}',
  '下架原因': 'Removal reason',
  '拒绝原因': 'Rejection reason',
  '已通过': 'Approved',
  '已拒绝': 'Rejected',
  '已下架': 'Removed',
  '待审核': 'Pending review',
  '试卷 + 答案': 'Exams + Answers',
  '贡献数': 'Contributions',
  '下载量': 'Downloads',

  // ---- 我的教材 ----
  '{xnm} 学年': 'AY {xnm}',
  '本学期暂无教材信息': 'No textbook info for this semester',
  '查询失败，请稍后重试': 'Query failed. Please try again later.',
  '教务系统暂时无法访问，已显示上次缓存的教材信息':
      'The academic system is unreachable; showing the last cached textbook info',
  '我的教材': 'My Textbooks',
  '刷新教材': 'Refresh textbooks',
  '正在获取教材信息，已等待 {n} 秒': 'Loading textbook info, {n} s elapsed',
  '重新获取': 'Fetch Again',
  '缓存': 'Cached',
  '缓存 {m}/{d}': 'Cached {m}/{d}',
  '未知课程': 'Unknown course',
  '暂无教材': 'No textbooks',
  '点右上角刷新获取本学期教材':
      'Tap refresh in the top right to load this semester\'s textbooks',
  '{semester} 暂无教材预订信息': 'No textbook orders for {semester}',
};
