# AudioWorkbench iOS/iPadOS — Apple HIG Layout 规范落地指南

> 依据 [Apple Human Interface Guidelines — Layout](https://developer.apple.com/design/human-interface-guidelines/layout)（2026-09-09 修订版）及全局沉淀 `/Users/xtt/.agents/skills/design-taste-library/references/apple-hig-layout.md`，制定 **音轨工坊（AudioWorkbench）iOS / iPadOS 版** 的布局、层级、材质、适配与上架前验收标准。

---

## 一、核心信息架构与视觉层级映射

按 HIG「重要程度优先 + 渐进式披露 + 控制/内容分层」原则，重构安卓单列长屏为原生 iOS / iPadOS 多态自适应工作台：

| 层级 | HIG 角色 | AudioWorkbench 具体模块 | 材质与视觉处理 |
| --- | --- | --- | --- |
| **顶层控制层** | Navigation / Toolbar（Liquid Glass 浮层） | 顶部导航栏：左/居中页面标题，右侧「导出」主操作与「Pro / 更多」菜单 | 原生 `NavigationStack` + Toolbar + Scroll Edge Effect，内容滚动至工具栏下方时自然虚化，无厚重实色顶栏块 |
| **底部悬浮主操作层** | Bottom Floating Controls（Liquid Glass 浮层） | 「开始录音 / 结束录音」「导入音视频」主操作条，录制时平滑切换红色实时计时胶囊 | `.safeAreaInset(edge: .bottom)` + Liquid Glass 胶囊分组（iOS 26+ 原生 `.glassEffect()`，旧版平滑回退超薄材质），保证拇指热区 ≥ `48 pt` 且严守 Home Indicator 安全区 |
| **核心内容层（主工作台）** | Content Layer（标准语义材质，禁止 Liquid Glass） | 1. 工程时间线播控卡（大号等宽时间码、工程总览波形滑尺、播放所选/停止）<br>2. 智能融合状态条（突出人声 · 自动压低背景乐，含角色统计与一键开关）<br>3. 片头/片尾静音微调卡<br>4. 多轨波形时间轴轨道区（可点按选区、可拖移位、拖两端置灰非破坏裁剪） | 使用克制的分层实体底面与精细描边区分模块，避免卡片套卡片；所有矩形圆角严格使用 `RoundedRectangle(cornerRadius:style: .continuous)` 与同心圆角关系 |
| **渐进披露层** | Scoped Sheets（中/大档位可拉弹层） | 1. **精确剪辑 Sheet**：单轨独立波形裁剪、0%–200% 单轨调音与静音、毫秒级起止与静音输入、单轨试听<br>2. **智能融合 Sheet**：主开关、识别依据（麦克风/关键词/声学特征）、手动切换自动/人声/背景<br>3. **导出与分享 Sheet**：格式选择、导出范围（全部/所选）、自定义文件名清洗、导出并分享 / 保存到「文件」<br>4. **AudioWorkbench Pro 解锁页**：清晰权益对比、StoreKit 2 实时价格（$2.99）、恢复购买 | iPhone 支持 `.presentationDetents([.medium, .large])` 与 `.presentationDragIndicator(.visible)`；iPad 遵循系统 Form/Page Sheet 规范；同一时间仅显示一个 Sheet |

---

## 二、Size Classes 四象限自适应方案

严格依据 `@Environment(\.horizontalSizeClass)` 与 `@Environment(\.verticalSizeClass)` 布局，不按设备类型写死：

1. **Compact Width × Regular Height（iPhone 竖屏 / iPad 窄分屏）**
   - 单列纵向滚动：顶部工程时间线卡 → 智能融合条 → 片头/片尾静音并排（大动态字体下自动 `VStack` 堆叠）→ 多轨波形区。
   - 底部悬浮 Liquid Glass 录音/导入双按钮条。
2. **Compact Width × Compact Height（小屏 iPhone 横屏）**
   - 紧凑播控条：时间码与播放按钮同排显示，片头/片尾与智能融合合并为横向可滚动紧凑工具条，把超过 60% 的垂直高度留给多轨波形编辑区。
3. **Regular Width × Compact Height（大屏 iPhone 横屏 / iPad 矮宽窗口）**
   - 左右分栏（约 36% / 64%）：左侧固定工程时间线播控 + 智能融合 + 片头/片尾静音，右侧独立滚动多轨波形时间轴。
4. **Regular Width × Regular Height（iPad 全屏 / 宽分屏）**
   - 双栏专业工作台：左侧控制面板（工程总控、智能融合、片头/片尾静音、选中音轨快捷信息），右侧宽幅多轨波形时间轴，充分利用宽屏精细拖动与裁剪精度，正文与表单区约束最大可读宽度。

---

## 三、Dynamic Type、RTL 与触控安全细则

- **Dynamic Type 全档位支持**：
  - 时间码与音量 dB 使用 `.font(.system(..., design: .monospaced)).monospacedDigit()`，且随 Dynamic Type 按上限比例缩放（`.dynamicTypeSize(...DynamicTypeSize.accessibility3)` 或合理换行堆叠，确保不裁切）。
  - 关键横向行（如片头/片尾静音卡、音轨标题与徽标行、Sheet 底部双按钮）使用 `ViewThatFits`：常规字号横排展示，辅助大字号自动转为纵排通栏按钮。
- **Safe Area 与手势防冲突**：
  - 波形轨道左右两端留足 `14 pt` 内边距，防止左侧裁剪把柄触发系统边缘右滑返回手势；
  - 所有点按控件命中区 `≥ 44×44 pt`，裁剪把柄额外扩展水平命中热区至 `36–44 pt`，拖动时附带 `UIImpactFeedbackGenerator` / `.sensoryFeedback` 触觉反馈（边界触达与 `100%` 音量磁吸点）。
- **RTL（从右到左）支持**：
  - 全项目使用 `.leading` / `.trailing` 与标准系统控件；时间轴与音频波形本身按音频专业惯例保持自左向右的时间流向（显式 `.environment(\.layoutDirection, .leftToRight)` 保护波形坐标，避免时间倒流），其余导航、标题、表单、按钮自动跟随系统语言方向。

---

## 四、上架前 HIG 布局与交互穷举验收矩阵

1. **多机型与多姿态**：iPhone 最小屏（iPhone 17e / SE 级）竖屏/横屏、iPhone 18 Pro Max 竖屏/横屏、iPad 11"/13" 竖屏/横屏。
2. **外观与辅助功能**：浅色模式 / 深色模式 / 高对比度 / 降低透明度（Liquid Glass 回退检查）/ Dynamic Type（Default、XXXL、AX3）/ RTL 伪本地化。
3. **全交互边界**：0 轨空态、1 轨、2 轨（免费上限边界）、3+ 轨（Pro 门控与解锁后）、超长中文/英文/德文轨名、极短音频（`< 200ms`）、极长静音（`> 60s`）、裁剪到 `100ms` 下限、拖移撞边界、精确剪辑非法字符与越界数字、麦克风权限拒绝与恢复、导入无音轨视频报错、后台打断播放/录音恢复、StoreKit 2 购买/取消/中断/恢复购买全状态。
