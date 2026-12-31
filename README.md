# 大模型聚合（SwiftUI 原生 iOS）

液态玻璃质感的大模型聚合聊天客户端：八家 AI Q 版动态背景、填中转站地址+密钥实时读取模型、双格式聊天、历史对话抽屉、班马楷体全局字体。桌面图标为 GLM 嘎啦嘛大头。原生端没有网页版右上角的手机端预览图标，右上角只有设置。网页版 Space 保留不动，这是原生端工程。

## 素材本地化

全部素材均随 App 本地打包、离线可用，不在线加载：八家 AI 形象在 `Assets.xcassets/*.imageset`（本地 PNG，代码用 `Image(family.assetName)` 读取），桌面图标在 `AppIcon.appiconset`，班马楷体在 `Fonts/W5.ttf` 并经 Info.plist `UIAppFonts` 注册。工程无 AsyncImage、无远程图片/字体 URL、无 On-Demand Resources；联网仅用于用户填写的中转站 API（读模型与聊天）。

## 打开与编译

1. 解压后用 Xcode 15+（推荐 16）打开 `LLMAggregator.xcodeproj`。
2. 选中工程 → `LLMAggregator` Target → **Signing & Capabilities**：选自己的 Team（免费 Apple ID 也行）；如 Bundle Identifier 冲突，包名已设为 `llm.aggregator`（与大模型后台 `LLMAggregator.ADMIN` 分开，可同时安装）。
3. 选模拟器或真机，⌘R 运行。部署目标 iOS 17.0。已开启 ProMotion 高刷（Info.plist `CADisableMinimumFrameDurationOnPhone = true`），支持 120Hz 的 iPhone 上滚动与动画按 120Hz 渲染。

> 本工程在 Linux 环境编写，未能用 Xcode 实机编译验证；如遇报错把报错发回来即可修。

## 使用

- 右上角设置：填接口地址（如 `https://uuapi.io/v1`，只填域名 `uuapi.io` 也行，粘完整路径会自动整理）+ API 密钥，填好**自动实时读取** `/v1/models` 并选中第一个模型；「测试连接」就是重新拉模型列表，不消耗对话额度。
- 模型条点开选模型，名字完整换行显示；按模型名自动匹配八家形象与背景配色。
- 八家切换按钮常显，不填 API 也能点选换形象；填了 API 后点哪家自动切到那家的模型。
- 左上角展开历史对话抽屉：新建、切换、删除，记录保存在本机 Documents，重启不丢。
- 聊天先走 OpenAI 兼容 `/v1/chat/completions`，失败自动换 Anthropic 原生 `/v1/messages`，两个都失败会显示真实报错。

## 安全

- API 密钥只存本机 **Keychain**（`KeychainStore.swift`），代码里没有任何密钥；地址与历史记录存本机。
- 原生 URLSession 直连中转站，没有网页沙盒/CORS 限制，不需要服务端转发。
- Info.plist 开了 `NSAllowsArbitraryLoads` 以兼容 http 中转站；只用 https 中转站的话可以关掉。

## 结构

```
LLMAggregator.xcodeproj/        Xcode 工程（含共享 Scheme）
LLMAggregator/
  LLMAggregatorApp.swift        入口 + 字体注册兜底
  ContentView.swift             主界面/动态背景/历史抽屉/模型选择/设置（液态玻璃）
  ChatStore.swift               状态、历史持久化、自动读模型、发送
  APIClient.swift               /v1/models + 双格式聊天
  KeychainStore.swift           密钥 Keychain 存取
  Models.swift                  八家 AI 定义、对话/消息模型、班马楷体
  Assets.xcassets/              八家 Q 版形象 PNG + AppIcon + AccentColor
  Fonts/W5.ttf                  字魂班马楷体 W5（Info.plist UIAppFonts 注册）
  Info.plist
```

选中反馈（历史对话/模型/八家按钮）只用家族色高亮底色+柔和阴影，无描边边框。
