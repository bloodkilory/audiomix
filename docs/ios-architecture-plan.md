# AudioWorkbench iOS / iPadOS 架构设计、付费策略与测试方案

## 1. 产品定位与核心标识
- **应用名称（英文主名）**：`AudioWorkbench: Track Mixer`（桌面图标显示名 `AudioWorkbench` / 繁中 `音軌工坊` / 简中 `音轨工坊`）
- **Bundle ID**：`com.xtt.audioworkbench`
- **内购商品 ID**：`com.xtt.audioworkbench.pro`（非消耗型一次性买断，定价 **USD $2.99**）
- **发行区域**：App Store 全球除中国大陆外全部 **174 个国家与地区**（排除 `CHN`）
- **隐私与支持页**：`https://bloodkilory.github.io/audiomix/` 与 `https://bloodkilory.github.io/audiomix/privacy.html`（100% 本地离线处理，无追踪、无服务器上传、无广告）
- **技术栈**：纯原生 **Swift + SwiftUI + AVFoundation + Accelerate/CoreAudio + StoreKit 2**，支持 iOS 18.0+ / iPadOS 18.0+（在 iOS 26+ 自动启用 Apple HIG Liquid Glass 控制层与 Scroll Edge Effects，iOS 18–25 自动回退原生材质），零第三方依赖。

---

## 2. 免费功能 vs Pro（$2.99 一次性买断）权益边界

| 功能模块 | 免费版（Free） | AudioWorkbench Pro（$2.99 终身买断） |
| --- | --- | --- |
| 麦克风实时录音（带实时电平与计时） | 无限制 | 无限制 |
| 导入本地音频 & 从视频提取音轨（文件 + 相册） | 无限制 | 无限制 |
| 波形时间轴编辑（点按选区、拖动移位、拖两端置灰非破坏裁剪） | 支持（最多同时混编 **2 条音轨**） | **无限多轨混编（3+ 轨）** |
| 片头 / 片尾静音调节 & 工程时间线实时试听 | 完整支持 | 完整支持 |
| 音轨重命名与删除 | 完整支持 | 完整支持 |
| **智能融合（Smart Blend）**（本地三层人声/背景识别 + 实时动态侧链闪避 `-10 dB` + 人声/伴奏 EQ + 角色手动切换） | 可查看介绍，点击启用引导解锁 Pro | **完整解锁（试听与导出同步生效）** |
| **精确剪辑与单轨独立调音**（`0%–200%` / `+6 dB` 滑块、100% 磁吸、单轨静音、毫秒级裁剪/静音输入、单轨试听） | 引导解锁 Pro | **完整解锁** |
| **音频导出与一键分享**（自定义文件名 + 分享面板 + 保存到「文件」） | **M4A (AAC 256 kbps)**，导出全部音轨 | **M4A + 无损 WAV (16-bit) + 无损 FLAC**，支持**仅导出所选音轨** |

---

## 3. 核心模块架构

- **Models**（纯值类型，零 UI/系统框架耦合，便于 100% 单元测试）：
  - `Track`：不可变音轨结构（`44.1 kHz / 16-bit 立体声 PCM`，与安卓版数学公式 100% 对齐，含 `gainFor`、`timecode`、`seconds`、`parseFrames`）。
  - `TimelineMix`：混音任务描述（参与混音的音轨、全局片头帧数、工程总帧数、是否启用 Smart Blend）。
  - `TrackEditMath`：帧级钳位、100ms 最小裁剪保护、短轨防越界拖移、铺满锁定算法。
- **Engine**（原生音频与 DSP 管线）：
  - `SmartBlend`：麦克风来源 + 多语种关键词 + 12 切片步进 PCM 声学特征分析（立体声侧边比、160–3600Hz 语音频段能量比、词间停顿比），配 `HighPass(85Hz)`、`PeakingEq(2800Hz/+2.8dB & 2400Hz/-3.0dB)` 与 `softLimit` 软限幅器。
  - `PcmMixer`：浮点多轨混音器 + Smart Blend 侧链闪避（`10ms/45ms` 包络、`140ms` 词间保持、`22ms/260ms` 闪避起落），实时试听与导出共用同一管线确保听感完全一致。
  - `MediaImporter`：基于 `AVAssetReader` + `AVAudioConverter` 统一解码任意音频/视频音轨至 `44.1 kHz / 立体声 / 16-bit PCM` 并同步生成波形峰值数组；无音轨视频清晰报错。
  - `AudioRecorderService`：基于 `AVAudioSession` + `AVAudioRecorder`，按需申请麦克风权限，实时电平采样，中断保护与极短录音拦截。
  - `PreviewPlayer`：基于 `AVAudioEngine` + `AVAudioSourceNode` 零拷贝流式拉取 `PcmMixer`，精确回读帧位置、无缝 Seek 与打断恢复。
  - `AudioExporter`：原生 CoreAudio / `ExtAudioFile` 编码 **M4A (AAC 256k)**、**WAV (16-bit PCM)** 与 **FLAC (16-bit Lossless)**，自动安全清洗文件名、临时缓存定时清理。
  - `ProjectStore`：原子写 `tracks.json` 与 `audio/<uuid>.pcm`，损坏自动容错与孤立文件清理。
- **Store**：
  - `ProEntitlementManager`：StoreKit 2 购买、实时 `Transaction.updates` 监听、本地价格获取、`AppStore.sync()` 恢复购买与权益校验。
  - `ProjectViewModel`：统一协调异步任务、互斥状态锁、播控、录制、导入导出与免费/Pro 权限检查。
- **DesignSystem & Views**：
  - 严格落地 `/Users/xtt/IdeaProjects/audiomix/docs/apple-hig-layout-guide.md`：Liquid Glass 仅用于悬浮控制栏与工具栏、内容层实体深海蓝/纸白自适应卡片、4 种 Size Class 自适应、Dynamic Type `ViewThatFits` 自动重排、连续曲率同心圆角、RTL 兼容。

---

## 4. 穷举测试与上架质量把关矩阵

1. **核心数学与音频引擎单测（`AudioWorkbenchTests`）**：覆盖 `Track` / `TrackEditMath` / `SmartBlend` / `PcmMixer` / `MediaImporter` / `AudioExporter`（真编码 + 真解码复核 M4A/WAV/FLAC）/ `ProjectStore` / `ProEntitlementManager`（`SKTestSession` 真沙盒购买、取消、恢复、退款撤销）。
2. **全流程 UI 与交互自动化测试（`AudioWorkbenchUITests`）**：覆盖空态、多轨导入/选择/全选、片头片尾静音步进极限、波形拖移与两端置灰裁剪手势、播控与滑尺跳转、重命名非法校验与删除确认、Free 门控（第 3 轨/智能融合/精确剪辑/WAV/FLAC/选区导出）拉起购买页、Pro 解锁后全功能链路（Smart Blend 角色切换、精确剪辑滑块/磁吸/静音/复位/毫秒校验/试听/应用、多格式导出与文件名非法字符校验）。
3. **Apple HIG 布局多维视觉走查**：在 iPhone 17e（小屏竖/横）、iPhone 18 Pro Max（6.9" 竖/横）、iPad Pro 13-inch（分屏与宽屏）、浅色/深色模式、Dynamic Type `AX3` 与 RTL 伪本地化下逐张截屏肉眼验收。
