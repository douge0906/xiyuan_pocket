<div align="center">

![掌上锡院 · 你的学期，一目了然。安卓内测界面预览](docs/preview/cover.png)

# 掌上锡院

无锡学院同学的校园助手，由个人开发者和社区维护，与学校无隶属关系。

[**下载 Android 稳定版**](https://wxxydouge.icu/pocket)　·　[iPhone 网页版](https://wxxydouge.icu/pocket/ios)　·　[更新记录](https://wxxydouge.icu/pocket#changelog)　·　[反馈](https://wxxydouge.icu/pocket#help)

[![CI](https://github.com/douge0906/xiyuan_pocket/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/douge0906/xiyuan_pocket/actions/workflows/ci.yml)
[![GPL v3](https://img.shields.io/badge/license-GPLv3-762090)](LICENSE)
![Android 5.0 及以上](https://img.shields.io/badge/Android-5.0%2B-32664e)
![Flutter](https://img.shields.io/badge/Flutter-3.29.3-1869ab)

</div>

## 今天要做什么？

| 场景 | 可以做的事 |
| --- | --- |
| 早上赶课 | 导入教务或班级课表，逐条核对实验课，在桌面小组件看下一节课 |
| 课间自习 | 按教学楼和节次找空教室，用校园地图找楼，查看教材和学业进度 |
| 准备考试 | 看考试时间、成绩和校历，设置待办、重复提醒与倒数日 |
| 回到宿舍 | 查一卡通消费和电费，查看校园消息，使用图书馆云打印 |
| 和同学分享 | 导出课表方案，提交有权分享的资料，举报错误或侵权内容 |

Android 下载为 arm64。网页版独立更新，功能可能不同。安装前核对来源和版本，遇到签名冲突请先停止安装、保留旧数据并反馈。换机或清除数据前先导出课表，确认文件能打开。

## 四套界面 · 开发版预览

以下为测试环境渲染的示例课表。点击图片看大图，可下载的功能以[稳定版说明](https://wxxydouge.icu/pocket#changelog)为准。

| 默认经典 | Native 原生 | Stompbox Gig | Even Keel |
| :---: | :---: | :---: | :---: |
| ![经典](docs/preview/sky-classic-day.png) | ![原生](docs/preview/sky-native-day.png) | ![Stompbox](docs/preview/sky-stompbox-gig-day.png) | ![Even Keel](docs/preview/sky-even-keel-day.png) |

<details><summary>查看夜间模式</summary>

| 默认经典 | Native 原生 | Stompbox Gig | Even Keel |
| :---: | :---: | :---: | :---: |
| ![经典夜间](docs/preview/sky-classic-night.png) | ![原生夜间](docs/preview/sky-native-night.png) | ![Stompbox 夜间](docs/preview/sky-stompbox-gig-night.png) | ![Even Keel 夜间](docs/preview/sky-even-keel-night.png) |

</details>

## 使用前了解数据去向

- Android 客户端直接向学校系统提交登录凭据。项目维护者不需要你的密码、验证码或登录 Cookie。
- Web/PWA 临时版通过控制端代理统一认证，学号和密码会提交给控制端，控制端在内存中持有登录票据和学校会话。使用前请阅读隐私政策中的网页版说明。
- 课程、成绩、余额和待办等可在本机缓存。设备登记、账号代号、更新和资源额度等会使用项目服务。上传课表、提交反馈、云打印和截图识别会发送所选内容。
- 清除本机数据不会同时清除已分享内容和服务器记录。可从应用设置的意见反馈或官网反馈申请查询、更正或删除。请勿把个人资料贴进公开 Issue。

[分支内隐私政策](assets/legal/privacy_policy.md) · [信息与权限清单](assets/legal/data_and_permissions.md) · [隐私修订、用户协议、投稿与举报讨论稿](docs/review/README.md)

## 参与项目

[开发路线](docs/ROADMAP.md) · [贡献指南](CONTRIBUTING.md) · [架构说明](docs/ARCHITECTURE.md) · [问题与建议](https://github.com/douge0906/xiyuan_pocket/issues/new/choose) · [安全问题](SECURITY.md)

本仓库为 Flutter 客户端。使用 Flutter 3.29.3、Dart 3.7.2、JDK 21 和 Android SDK 35。在项目目录执行以下命令。

```bash
flutter pub get
flutter analyze lib test
flutter test
flutter run
```

## 致谢与许可

感谢大盐泡的功能建议与授权、初橙对校园网充值的建议与代码支持，以及提供设计、反馈和测试的同学。[第三方组件与素材](docs/CREDITS.md)

代码采用 [GNU GPL v3](LICENSE)。请同时阅读许可文件末尾关于应用名称、图标和包名的说明。学校资料及用户投稿有各自的权利归属。

[苏ICP备2026052960号-1](https://beian.miit.gov.cn/)
