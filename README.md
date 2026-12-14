# Sonora（声屿）

> 原生 SwiftUI 打造的 iOS AI 语音合成工作台（原名 Gemini TTS，自 `1.0.5` 起正式更名为 **Sonora**，面向多 TTS 模型扩展设计）。

紫色波形标识工作台，每种音色拥有对应的线条封面，在试听、生成结果和语音库中都能一眼认出同一个声音。当前已完整支持 Google Gemini TTS 全系列模型，未来计划陆续接入更多 TTS 引擎与语音模型。

- **Bundle ID**：`com.sonora.tts`
- **系统要求**：iOS 17.0+
- **开源协议**：[Apache License 2.0](LICENSE)
- **安装包下载**：前往 [GitHub Releases](https://github.com/MiQieR/Sonora-TTS-iOS/releases) 获取未签名（Unsigned）arm64 IPA

## 核心功能

- **长文本稳定合成**：支持几百至数千字长文本输入；超长文本自动按段落与自然句末标点智能分句，并在合成后将多段 PCM 无缝拼接为完整 24kHz WAV 音频。
- **即时播放与本地语音库**：生成后可直接播放、拖拽进度、调节倍速（0.75x–2.0x）、导出下载（支持 **WAV 无损** 与 **M4A 轻量 AAC**，可直接保存到「文件」App 或分享）。存入语音库后可在 App 内随时播放，并在播放页完整浏览、自动跟随高亮滚动与点击任意文段精准跳播。
- **30 种官方预设音色内置离线试听**：全部 30 种 Gemini 预构建音色官方试听音频（高质量 AAC M4A）已直接打包内置在 App 中，支持搜索、男/女声筛选与线条封面识别，离线零延迟试听且零 API 额度消耗；工作台「音色库」按最近使用顺序动态展示常用音色。
- **自定义语气样板与分类朗读标记**：使用 Gemini 3.8 系列模型时，可通过键盘上方工具栏或编辑器菜单，按 **6 大分类（停顿、呼吸、笑声、反应、哭吟、喊吼）** 快速插入 **37 种**中文标注的停顿、呼吸、笑声与情绪人声标记；语气框支持点选预设样板（可在设置中新增、编辑、排序与恢复默认）。
- **主题与外观切换**：内置「科技」与「森纸」两套视觉主题，并支持在设置中切换「系统自动 / 明亮 / 暗色」三种外观模式。
- **自动识别 / 手动指定语言**：默认自动识别输入文本语种（结合 Apple `NaturalLanguage` 实时显示当前语种），亦可手动切换 28 种常用语言与方言（普通话、台湾国语、粤语、英语、日语、韩语等）。
- **当前已接入的 TTS 模型（Gemini TTS）**：
  1. `gemini-3.8-flash-tts`（Gemini 3.8 Flash TTS）
  2. `gemini-3.8-flash-lite-tts`（Gemini 3.8 Flash-Lite TTS）
  3. `gemini-3.1-flash-tts-preview`（Gemini 3.1 Flash TTS Preview）
  4. `gemini-2.5-pro-preview-tts`（Gemini 2.5 Pro TTS，自动兼容 `gemini-2.5-pro-tts`）
  5. `gemini-2.5-flash-preview-tts`（Gemini 2.5 Flash TTS，自动兼容 `gemini-2.5-flash-tts`）
- **多 API Key 密钥池与自动故障转移**：密钥通过 iOS Keychain 加密存储，支持单条添加、批量导入（`API Key | 备注名`）、优先级排序、启用开关与免费连通性测试；任意 Key 遇到配额受限（429）、密钥无效或服务异常时自动顺延尝试下一个可用 Key。
- **数据备份、迁移与版本更新**：支持在设置中勾选导出「设置」「语音库」及可选的「API 密钥」为单个 ZIP 备份文件，并支持导入恢复（合并或覆盖）；「关于」页内置 GitHub 版本更新检查，最新版为测试版时同时提供正式版与最新测试版入口。

## 第一次使用

1. 在「工作台」输入或粘贴正文，也可在空白编辑器点「载入示例」；使用 Gemini 3.8 模型时可在键盘上方或编辑器菜单按分类插入朗读标记。在「合成设置」选择模型、语言、音色与语气；点音色旁的播放按钮只会试听，不会更改选择。工作台底部「音色库」显示最近使用的音色，点「全部 30 种」可搜索完整音色库。
2. 点「配置 API 密钥」进入设置，添加自己的密钥（弹窗附带 Google AI Studio 创建密钥指引）。批量导入时每行一条，支持直接填写密钥或 `API Key | 备注名`（也支持全角 `｜`），重复项会跳过。默认使用 Google 官方地址；自定义服务器必须使用 HTTPS，且会接收你的密钥和朗读文本。
3. 返回工作台点「生成语音」。默认自动保存；关闭自动保存后，仍可从生成结果试听、导出或手动保存。
4. 在「语音库」搜索、收藏或批量操作。更换筛选条件后，隐藏的记录不会被导出或删除。设置与播放器共享朗读倍速，倍速和原文字号都会保留到下次使用。

## 获取安装包（未签名 IPA）

可直接从 [GitHub Releases](https://github.com/MiQieR/Sonora-TTS-iOS/releases) 下载对应版本的 `Sonora-vX.Y.Z-unsigned.ipa`，通过 TrollStore、AltStore、SideStore、Sideloadly 等工具自签名或安装到 iPhone。

> 每次推送 `Sonora/Resources/Info.plist` 中的版本号更新时，GitHub Actions（`.github/workflows/release-ipa.yml`）会自动编译 arm64 Release 未签名 IPA 并发布对应的 GitHub Release。

## 本地构建与打包

要求：macOS + Xcode（iOS 17.0+ SDK）。

在 Xcode 中选择 `Sonora` scheme 和 iPhone 模拟器，按 `⌘U` 运行测试。调试构建沿用 Xcode 默认签名，以便读写钥匙串；只有下面的打包脚本禁用签名。真机安装时需要使用具备钥匙串访问权限的应用签名。

```bash
# 1. 重新生成 Xcode 工程（新增 Swift 文件时执行）
python3 scripts/generate_xcodeproj.py

# 2. 编译 arm64 Release 并打包未签名 IPA
./scripts/build_unsigned_ipa.sh
```

构建完成后，未签名安装包输出于：`dist/Sonora-unsigned.ipa`。
