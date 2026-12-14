---
name: xiyuan-release
description: 仅用于核对或执行掌上锡院 Android 正式发布。测试打包、普通推送及网站部署不触发发版。
---

先区分只读核查与执行发布。核查可以检查候选提交、包名、版本、证书、SHA-256 和验收证据。执行时按工作区 AGENTS.md R2、R3、R10、R13、R16 和同级 xiyuan_ops/FLOW.md 的发版轮操作。

缺少明确发布授权或同一候选包的真机验收确认时，保留测试包状态，不传 --device-ok，不上传、切清单或触发 Release。候选包变更需重验。缺少维护工具时只做可独立完成的核对。

依据 releases/DEVICE_CHECK.md 与 releases/RECORD.md 对照已验收文件、下载文件和升级路径。遇到包哈希、签名、版本或环境不符时暂停切换并保留回退点。分别说明实际部署渠道、验证结果和待验事项。合并、标签、网站、H5 和控制台部署另核授权。

<!-- xiyuan-generated sha256=6a3014fc49c7e007f64530feaac005c023171653018977c32099d7ee9ec046fc -->
