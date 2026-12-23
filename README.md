# GeminiLite (iPhone X · iOS 14.0+ · TrollStore)

专为 **iPhone X（iOS 14.4.2，TrollStore 巨魔安装）** 打造的轻量级纯原生 Gemini 多模态客户端，重点强化**多图识图问答**与**一键拍照翻译**体验。

## 一、架构与兼容性特性

- **纯原生零依赖**：100% `Swift 5 + UIKit` 纯代码编写，无 SwiftUI、无 Storyboard、无 `SceneDelegate`，不依赖任何 CocoaPods / SPM 第三方库。
- **严格兼容 iOS 14.0**：
  - `IPHONEOS_DEPLOYMENT_TARGET = 14.0`。
  - 流式网络层基于传统 `URLSessionDataDelegate` 按字节 `0x0A` 换行缓冲解析 SSE，彻底杜绝跨 chunk 断包与中文 UTF-8 多字节截断乱码（未使用 `URLSession.bytes(for:)`）。
  - 严格规避 `UIButton.Configuration`、`sectionHeaderTopPadding`、`UISheetPresentationController`、`keyboardLayoutGuide` 等 iOS 15+ API。
  - `Info.plist` 内置空 `UILaunchScreen` 字典，完美激活 iPhone X（375×812）刘海屏与底部 Home Indicator 安全区全屏渲染。
- **核心功能**：
  - **一键拍照翻译**：点击顶部导航栏相机图标直接唤起后置相机，拍完点“使用照片”即自动去 EXIF 旋转、等比压缩并携带“拍照翻译提示词”流式输出译文。
  - **多模态识图（1～4 张图）**：支持拍照、相册多选（`PHPickerViewController`）及剪贴板粘贴图片；未填文字直接发送图片时自动套用拍照翻译提示词。
  - **精准图像预处理（`ImageProcessor`）**：采用 `UIGraphicsImageRenderer`（强制 `scale = 1.0`）重绘消除相机 EXIF 旋转问题，最长边限制 `1600px`，`0.75` JPEG 压缩。
  - **轻量化分离存储**：图片以独立 JPEG 存于 `Documents/ChatImages/`，会话 JSON 仅记录图片文件名，支持多轮追问自动读取历史图片，左滑删除会话时同步清理对应图片文件。
  - **气泡交互**：流式打字机实时刷新、长按气泡一键复制文本、点击气泡内圆角缩略图全屏双指/双击缩放预览。

## 二、目录结构

```text
.
├── .github/workflows/build-ipa.yml         # GitHub Actions 无签名真机编译与 IPA 打包工作流
├── project.yml                             # XcodeGen 工程定义文件
├── README.md                               # 说明文档
└── GeminiLite/
    ├── Info.plist                          # 权限声明、ATS、空 UILaunchScreen 全屏配置
    ├── Assets.xcassets/                    # AppIcon 与 AccentColor 资源
    ├── App/
    │   └── AppDelegate.swift               # 传统 UIWindow 纯代码启动入口
    ├── Models/
    │   ├── AppSettings.swift               # UserDefaults 配置管理
    │   └── ChatModels.swift                # 会话与消息数据模型
    ├── Services/
    │   ├── ImageProcessor.swift            # UIGraphicsImageRenderer 去 EXIF 旋转与缩放压缩
    │   ├── ChatStorage.swift               # 会话 JSON 与 ChatImages 独立图片存储及联动清理
    │   └── GeminiStreamClient.swift        # URLSessionDataDelegate 字节级 SSE 流式客户端
    ├── Views/
    │   ├── MessageBubbleCell.swift         # 消息气泡 Cell（动态行高、圆角缩略图网格、长按复制）
    │   ├── ChatInputBarView.swift          # 底部安全区输入栏与待发图片预览条
    │   └── ToastView.swift                 # 顶部轻量提示条
    └── Controllers/
        ├── ChatViewController.swift        # 主聊天页与一键拍照翻译工作流
        ├── ImagePreviewViewController.swift# 全屏图片双指缩放预览页
        ├── SessionListViewController.swift # 历史会话列表（新建、切换、左滑删除）
        └── SettingsViewController.swift    # 设置页（Base URL、API Key 显隐、模型快捷标签、提示词、温度）
```

## 三、GitHub Actions 云端编译 IPA 步骤

1. 在 GitHub 新建仓库，将当前工作区全部文件推送上去：
   ```bash
   git init
   git add .
   git commit -m "Initial commit: GeminiLite for iOS 14"
   git branch -M main
   git remote add origin <你的仓库地址>
   git push -u origin main
   ```
2. 推送后会自动触发 **Build Unsigned IPA (iOS 14 TrollStore)** 工作流（也可在 GitHub 仓库的 **Actions** 页手动点击 `Run workflow`）。
3. 编译完成后，在本次 Action 运行详情页底部的 **Artifacts** 下载 `Gemini_iOS14` 压缩包，解压得到 `Gemini_iOS14.ipa`。

## 四、TrollStore 安装与使用指南

1. 将 `Gemini_iOS14.ipa` 通过 AirDrop、文件 App 或 Safari 发送到已安装 **TrollStore** 的 iPhone X（iOS 14.4.2），选择**用 TrollStore 打开并安装**。
2. 首次打开应用，点击右上角 **设置（齿轮图标）**：
   - **Base URL**：默认已填 `https://generativelanguage.googleapis.com/v1beta/openai/chat/completions`（支持任意 OpenAI 兼容网关）。
   - **API Key**：填入你在 Google AI Studio 申请的 API Key（支持明文/密文切换查看，仅保存在本机）。
   - **Model ID**：默认 `gemini-2.5-flash`，可点击下方快捷标签一键切换或自由输入最新模型名。
   - 点击右上角 **保存** 后即可开始对话或点击顶部相机按钮体验**一键拍照翻译**。
