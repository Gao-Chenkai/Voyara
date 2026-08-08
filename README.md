<p align="center">
  <img
    width="256"
    height="256"
    alt="Voyara App Icon"
    src="https://github.com/user-attachments/assets/103620d8-e8c6-4544-b032-578db336d681"
  />
</p>

<h1 align="center">
  <strong>✈️ Voyara</strong>
</h1>

<img width="1920" height="1080" alt="图片 001" src="https://github.com/user-attachments/assets/0bec6ca6-0d43-42b1-aa7c-c9dab83954ee" />

Voyara 是一款面向 iPhone 和 iPad 的旅行行程规划应用。它把目的地、逐日活动、地图路线和预算汇总放在同一个本地优先的工作区中，并提供可选的 OpenAI 兼容 BYOK（Bring Your Own Key）规划能力。

> 当前项目为开发中的原型，最低支持 iOS 17.6。

本 README 用于记录当前实现、运行方式与已知限制。

## 功能

- 创建旅程：通过 MapKit 搜索目的地，设定出行日期、预算、币种和备注；会按目的地本地时区自动创建逐日行程。
- 行程管理：添加、编辑、删除和拖动排序地点；每项可设置时间、预计时长、分类、交通方式和预计开销。
- 地图与路线：在地图上查看每日地点，使用步行、驾车或公交路线预览；可选地从当前位置开始第一段路线。
- 预算概览：汇总各日和整趟旅程中已填写的预计开销。
- AI 草案：在未配置服务商时使用确定性的本地演示规划；配置 BYOK 后，可生成整趟行程草案或优化某一天。每个建议会先经 MapKit 检索验证，只有确认后才写入行程。
- 中英文本地化与基础单元/UI 测试覆盖。

## 技术栈

- SwiftUI：自适应 iPhone / iPad 界面。
- SwiftData：在设备本地保存旅程、日期与活动图谱。
- MapKit + Core Location：地点搜索、路线计算与按需定位。
- Keychain：保存 API Key；服务商地址和模型名存于 `UserDefaults`。
- OpenAI-compatible Chat Completions：可配置任意兼容的 `base URL` 和模型。

## 运行

1. 使用 Xcode 26 或更新版本打开 [Voyara.xcodeproj](Voyara.xcodeproj)。
2. 选择 `Voyara` scheme，并选择 iOS 17.6 或更高版本的模拟器或真机。
3. 直接 Run。首次启动不需要 API Key。

命令行构建（不签名）：

```sh
xcodebuild \
  -project Voyara.xcodeproj \
  -scheme Voyara \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

运行测试：

```sh
xcodebuild \
  -project Voyara.xcodeproj \
  -scheme Voyara \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  test
```

测试命令中的模拟器名称应替换为本机已安装的 iOS Simulator 设备。

## 配置 BYOK

在应用的 **Settings → AI provider** 中填写：

- Base URL，例如 `https://api.openai.com/v1`
- Model，例如服务商支持的模型标识
- API Key

应用仅接受 HTTPS 地址；为支持本地开发，`http://localhost`、`127.0.0.1` 和 `::1` 例外。可先使用 **Test connection** 验证连通性。

## 隐私与数据边界

- 旅程、行程与预算数据由 SwiftData 保存在本机；项目未实现账号系统或跨设备同步。
- 定位只会在用户选择“从我的位置开始”后请求系统授权。
- API Key 存在系统 Keychain 中，不会写入项目文件或应用日志。
- 启用 BYOK 时，应用会将目的地、日期、预算、备注和已有活动作为规划上下文，通过 HTTPS 请求发送给你配置的服务商；请依据该服务商的隐私政策决定是否启用。
- AI 返回的是待确认的建议，不会自动修改行程；地点也需先由 MapKit 搜索解析。

## 当前限制

- 路线、地点搜索和 BYOK 请求依赖网络及相应服务的可用性。
- 预算是手动录入的预计金额，不是支付、汇率或账单系统。
- 本地演示规划仅用于体验和测试，不能替代真实行程信息或安全建议。
- 尚未包含共享协作、日历同步、离线地图、服务端备份或发布签名配置。

## 项目结构

```text
Voyara/
├── ContentView.swift          # 应用壳与导航编排
├── Domain/                    # SwiftData 模型、规划 DTO 与校验
├── Infrastructure/            # MapKit、定位、BYOK、OpenAI 与 Mock 服务
├── ViewModels/                # 页面状态、用例与持久化编排
├── Views/                     # SwiftUI 展示层与表单组件
└── Localizable.xcstrings
VoyaraTests/                   # 数据模型、服务与 ViewModel 测试
VoyaraUITests/                 # 启动、创建旅程和设置界面测试
```

## License

Apache-2.0 license
