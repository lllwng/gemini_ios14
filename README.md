# GeminiLite (iPhone X · iOS 14.0+ · TrollStore)

专为 **iPhone X（iOS 14.4.2，TrollStore 巨魔安装）** 打造的轻量级纯原生 Gemini 多模态客户端，重点强化**多图识图问答**与**一键拍照翻译**体验。

## 一、架构与核心特性

- **零硬编码模型 · 接口实时自动抓取**：
  - 不内置任何容易过期的死板预设模型列表。
  - 配置 API Key 后自动请求接口（针对 Gemini 官方接口自动探测 `/v1beta/models?pageSize=1000` 并精准筛选支持 `generateContent` 的生成式模型，同时兼容任意 OpenAI 网关的 `/models` 接口），自动按最新版本号降序排列并启用最新可用模型。
  - 点击聊天页**顶部模型名称**或设置页按钮，随时弹出支持关键词搜索与一键刷新的实时模型选择器。
- **纯原生零依赖 & 严格兼容 iOS 14.0**：
  - 100% `Swift 5 + UIKit` 纯代码编写，无 SwiftUI、无 Storyboard、无 `SceneDelegate`，无第三方库。
  - `IPHONEOS_DEPLOYMENT_TARGET = 14.0`。
  - 流式网络层基于传统 `URLSessionDataDelegate` 按字节 `0x0A` 换行缓冲解析 SSE，彻底杜绝跨 chunk 断包与中文 UTF-8 多字节截断乱码（未使用 `URLSession.bytes(for:)`）。
  - 严格规避 `UIButton.Configuration`、`sectionHeaderTopPadding`、`UISheetPresentationController`、`keyboardLayoutGuide` 等 iOS 15+ API。
  - `Info.plist` 内置空 `UILaunchScreen` 字典，适配 iPhone X（375×812）刘海屏与底部 Home Indicator 安全区。
- **多模态识图与一键拍照翻译**：
  - **一键拍照翻译**：点击顶部导航栏相机图标直接唤起后置相机，拍完点“使用照片”即自动去 EXIF 旋转、等比压缩并携带“拍照翻译提示词”流式输出译文。
  - **多图附带（1～4 张）**：支持拍照、相册多选（`PHPickerViewController`）及剪贴板粘贴图片；未填文字直接发送图片时自动套用拍照翻译提示词。
  - **精准图像预处理（`ImageProcessor`）**：采用 `UIGraphicsImageRenderer`（强制 `scale = 1.0`）重绘消除相机 EXIF 旋转问题，最长边限制 `1600px`，`0.75` JPEG 压缩。
  - **轻量化分离存储**：图片以独立 JPEG 存于 `Documents/ChatImages/`，会话 JSON 仅记录图片文件名，支持多轮追问自动读取历史图片，左滑删除会话时同步清理对应图片文件。

## 二、目录结构

```text
.
├── .github/workflows/build-ipa.yml          # GitHub Actions 无签名真机编译与 IPA 打包工作流
├── project.yml                              # XcodeGen 工程定义文件
├── README.md                                # 说明文档
└── GeminiLite/
    ├── Info.plist                           # 权限声明、ATS、空 UILaunchScreen 全屏配置
    ├── Assets.xcassets/                     # AppIcon 与 AccentColor 资源
    ├── App/
    │   └── AppDelegate.swift                # 传统 UIWindow 纯代码启动入口
    ├── Models/
    │   ├── AppSettings.swift                # UserDefaults 配置与动态抓取模型缓存
    │   └── ChatModels.swift                 # 会话与消息数据模型
    ├── Services/
    │   ├── ImageProcessor.swift             # UIGraphicsImageRenderer 去 EXIF 旋转与缩放压缩
    │   ├── ChatStorage.swift                # 会话 JSON 与 ChatImages 独立图片存储及联动清理
    │   ├── ModelService.swift               # 实时抓取接口可用模型与版本自动降序排序服务
    │   └── GeminiStreamClient.swift         # URLSessionDataDelegate 字节级 SSE 流式客户端
    ├── Views/
    │   ├── MessageBubbleCell.swift          # 消息气泡 Cell（动态行高、圆角缩略图网格、长按复制）
    │   ├── ChatInputBarView.swift           # 底部安全区输入栏与待发图片预览条
    │   └── ToastView.swift                  # 顶部轻量提示条
    └── Controllers/
        ├── ChatViewController.swift         # 主聊天页、一键拍照翻译与自动抓取模型引导
        ├── ModelPickerViewController.swift  # 实时模型搜索、筛选与刷新选择页
        ├── ImagePreviewViewController.swift # 全屏图片双指缩放预览页
        ├── SessionListViewController.swift  # 历史会话列表（新建、切换、左滑删除）
        └── SettingsViewController.swift     # 设置页（Base URL、API Key 显隐、实时抓取模型、提示词、温度）
```

## 三、云端编译与 TrollStore 覆盖升级

1. 提交并推送代码到 GitHub，自动触发 **Build Unsigned IPA (iOS 14 TrollStore)** 工作流：
   ```bash
   git add .
   git commit -m "feat: dynamic live model auto-discovery without hardcoded presets"
   git push
   ```
2. 在 GitHub **Actions** 构建产物下载 `Gemini_iOS14.ipa`，发送到 iPhone X 用 **TrollStore 直接覆盖安装**（版本号已升级至 `1.1.0`，原保存的 API Key 与聊天记录会自动保留，启动后自动抓取并切换至最新可用模型）。
