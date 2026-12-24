<div align="center">

<img src="docs/assets/hero-banner.svg" alt="音轨工坊 AudioWorkbench" width="100%" />

<br />
<br />

<img src="docs/assets/app-icon.svg" alt="音轨工坊图标" width="76" height="76" />

# 音轨工坊 · AudioWorkbench

**专为安卓打造的纯原生离线多轨音频编辑器**  
录音、导入音频与视频提取人声落在同一条时间轴上，支持波形置灰裁剪、单轨独立调音、智能人声融合动态闪避，以及 MP3 改名一键分享。

<p>
  <a href="https://github.com/bloodkilory/audiomix/releases/latest">
    <img src="https://img.shields.io/badge/Release-v1.4.0-FF3D8B?style=for-the-badge" alt="Release v1.4.0" />
  </a>
  <img src="https://img.shields.io/badge/Android-8.0%2B%20(API%2026)-0F1B3D?style=for-the-badge&logo=android&logoColor=white" alt="Android 8.0+" />
  <img src="https://img.shields.io/badge/Java%2017-Zero%20UI%20Deps-16244D?style=for-the-badge" alt="Pure Java Zero UI Deps" />
  <img src="https://img.shields.io/badge/APK-~670%20KB-253768?style=for-the-badge" alt="APK ~670 KB" />
  <img src="https://img.shields.io/badge/100%25-Offline%20Local-1C4D7A?style=for-the-badge" alt="100% Offline Local" />
</p>

<p>
  <a href="https://github.com/bloodkilory/audiomix/releases/download/v1.4.0/AudioWorkbench-v1.4.0-debug.apk"><strong>⬇️ 下载最新版 APK（v1.4.0）</strong></a>
  &nbsp;·&nbsp;
  <a href="#-真机界面预览">真机界面预览</a>
  &nbsp;·&nbsp;
  <a href="#-核心功能">核心功能</a>
  &nbsp;·&nbsp;
  <a href="#-手势与操作速查">手势速查</a>
  &nbsp;·&nbsp;
  <a href="#-本地构建">本地构建</a>
</p>

</div>

---

## 📱 真机界面预览

> 以下均为真机运行实拍截图（仅对示例轨道中的个人号码做脱敏处理）。

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/main-workspace.png" alt="主工作台与多轨波形" width="270" />
      <br />
      <strong>主工作台与多轨编辑</strong>
      <br />
      <sub>深海蓝粉工作台 · 顶部智能融合条 · 60fps 棱镜流光播放键</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/export-sheet.png" alt="自定义文件名导出面板" width="270" />
      <br />
      <strong>自定义文件名导出 MP3</strong>
      <br />
      <sub>自由改名 · 自动保留 <code>.mp3</code> 后缀 · 支持全部或所选音轨</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/system-share.png" alt="一键拉起系统分享面板" width="270" />
      <br />
      <strong>一键拉起系统分享</strong>
      <br />
      <sub>安全只读 <code>ShareProvider</code> · 带自定义文件名直发微信 / QQ / 互传</sub>
    </td>
  </tr>
</table>

---

## ✨ 核心功能

### 🎛️ 多轨波形时间轴 & 置灰可逆裁剪
- **多源同轴混编**：支持实时麦克风录音、导入常见音频文件，以及直接从本地视频中提取音轨（统一解码重采样为 `44.1 kHz / 16-bit 立体声 PCM`）。
- **所见即所得置灰裁剪**：拖动音轨左右编辑把柄时，波形锚定在原素材坐标上不抖动，**待裁切区与可恢复区完整置灰可见**，并在波形上方实时高亮显示起止时间与保留时长（不被手指遮挡）。
- **防误操作保护**：单轨或铺满整条轨道时自动锁定主体不可左右误移；短轨移位严格约束在有效轨道区内不溢出；内置 `100 ms` 最小裁剪时长保护与 Android 全面屏左右边缘手势避让。
- **完全非破坏性**：所有裁剪均只修改起止范围，原始素材完整保留在本地工程中，随时可拉回或重调。

### ✨ 顶部「智能融合」：突出人声，动态压低背景音乐
- **三层本地离线识别**：在后台线程自动结合「录音来源」「音轨名称关键词（人声 / 旁白 / 通话 / 伴奏 / BGM 等）」与「PCM 声学特征（立体声宽度、160Hz–3600Hz 语音频段占比、词句停顿调制）」区分「人声」与「背景音乐」。
- **角色透明可控**：点顶部「智能融合」右侧胶囊可一键开关，点整条打开配置面板，查看每条音轨的识别依据并随时切换「自动 / 人声 / 背景音乐」。
- **实时动态侧链闪避 DSP**（试听与 MP3 导出同步生效）：
  - **人声总线**：`85 Hz` 一阶高通滤波去除低频轰鸣 + `2.8 kHz (+2.8 dB)` 清晰度提升 + 温和自动电平均衡；
  - **背景乐总线**：`2.4 kHz (-3.0 dB)` 中频让位 + 实时侧链包络闪避（说话时平滑压低约 `-10 dB`，`140 ms` 词间保持避免抽吸感，停顿时 `260 ms` 平滑回升）。

### 🔊 单轨独立调音 & 柔和防削波限幅
- 在「精确剪辑」面板内提供 `0%`–`200%` 单轨音量滑块，实时显示百分比与 dB 读数（最高 `+6.0 dB` 增益）。
- 支持点击喇叭图标一键静音/恢复、`100%` 附近磁吸手感与一键复位，以及面板内直接试听。
- 混音管线采用浮点混音并内置柔和防削波限幅器（`softLimit`），增益放大或多轨叠加不会产生生硬数字破音；非 `100%` 音轨在主界面标题栏自动高亮显示音量徽标。

### 📤 自定义文件名导出 MP3 & 一键分享
- 使用 LAME 3.100 编码导出立体声 `44.1 kHz` 可变码率（VBR）MP3，完整保留工程总时长、片头/片尾静音、各轨位置、音量与智能融合效果。
- 导出前可直接修改文件名（自动清洗非法字符与重复 `.mp3` 后缀），自由选择「全部音轨」或「所选音轨」。
- 提供**「导出并分享」**（编码完成后自动通过只读 `ShareProvider` 拉起系统分享面板，正确透传中文文件名与大小）与**「保存到本地」**双路径。

### 🎨 纯原生极简工艺
- **深海蓝粉暗色工作台**：采用 `#0B132B` / `#0F1B3D` 深海蓝层次、`#FFFFFF` 纯白高反差信息与 `#FF3D8B` 亮粉点睛色，配套 60fps 旋转白芯棱镜流光播放键与统一圆角几何线条图标。
- **极致轻量与隐私**：零 AndroidX / 零外部 UI 框架依赖，整个 APK 仅约 **670 KB**；无网络权限，所有录音、工程与导出处理 100% 在本机完成。

---

## 👆 手势与操作速查

| 操作对象 | 手势 / 入口 | 效果 |
| --- | --- | --- |
| 音轨卡片 / 波形区 | **点按** | 加入或移出播放与导出选区 |
| 音轨波形主体 | **左右拖动** | 调整短轨在时间轴上的起始位置（铺满时自动锁定） |
| 音轨两端把柄 | **左右拖动** | 非破坏性裁剪或拉回原素材，待裁切区实时置灰预览 |
| 音轨卡片 / 右上角 `⋮` | **长按** 或点 **「精确剪辑」** | 精确输入截取/静音秒数、调节单轨 `0%`–`200%` 音量、单轨试听或删除 |
| 顶部「智能融合」条 | **点右侧胶囊** / **点整条** | 一键开关智能融合 / 打开角色分配面板切换人声与背景 |
| 顶部「导出 MP3」 | **点按** | 修改文件名、选择导出范围，直接「导出并分享」或「保存到本地」 |

---

## 🧱 音频处理管线与代码结构

```mermaid
flowchart LR
    A["麦克风录音 / 音频 / 视频"] --> B["MediaImport + PcmWriter\n44.1kHz Stereo PCM + 峰值缓存"]
    B --> C["ProjectStore\n原子化 tracks.json 本地工程"]
    C --> D["SmartBlend\n声学特征分析 & 人声/背景识别"]
    C --> E["PcmMixer\n浮点单轨音量 + 侧链闪避 + EQ + 软限幅"]
    D --> E
    E --> F["PreviewPlayer\nAudioTrack 实时混音试听"]
    E --> G["Mp3Export (LAME 3.100)\n本地保存 / ShareProvider 一键分享"]
```

| 模块 | 核心文件 | 职责说明 |
| --- | --- | --- |
| 界面与主题 | `MainActivity.java` `Ui.java` `EditorPage.java` `FitRow.java` | 深海蓝粉设计系统、自绘矢量图标集、自适应吸顶布局 |
| 波形与动效 | `WaveformView.java` `TrackEditMath.java` `ProjectRuler.java` `PlaybackRim.java` `TimeTicks.java` | 锚定防抖波形绘制、置灰裁剪预览、轨道钳位算法、60fps 流光播放键 |
| 编辑与配置弹层 | `EditSheet.java` `SmartBlendSheet.java` | 精确时间/音量调节面板、智能融合开关与角色分配面板 |
| 工程与存储 | `Track.java` `TimelineMix.java` `EditorProject.java` `ProjectStore.java` | 不可变音轨模型、后台异步任务与 `AtomicFile` 持久化 |
| 音频与 DSP 引擎 | `MediaImport.java` `Mp4AudioEdit.java` `PcmWriter.java` `SmartBlend.java` `PcmMixer.java` `PreviewPlayer.java` | 解码重采样、MP4 EditList 修正、声学分类、动态闪避与实时试听 |
| 导出与分享 | `Mp3Export.java` `ShareProvider.java` | LAME VBR MP3 编码、文件名安全清洗、防路径穿越只读分享通道 |

---

## 🛠 本地构建

### 直接安装

前往 [Releases 页面](https://github.com/bloodkilory/audiomix/releases/latest) 下载最新 `AudioWorkbench-v1.4.0-debug.apk` 安装到 Android 8.0 及以上手机即可使用。

### 从源码构建

环境要求：**JDK 17** 与 **Android SDK（API 35 / 36）**。

```bash
git clone https://github.com/bloodkilory/audiomix.git
cd audiomix
./gradlew :app:assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

支持 ARM64（`arm64-v8a`）与 x86-64（`x86_64`）设备。麦克风权限仅在点击「开始录音」时按需申请。

---

## 📄 第三方组件与致谢

- MP3 编码使用 [LAME 3.100](https://lame.sourceforge.io/) 与 [Android LAME JNI 1.0.9](https://gitlab.com/axet/android-lame)，相关许可证文本已随应用打包至 `app/src/main/assets/licenses/`。
