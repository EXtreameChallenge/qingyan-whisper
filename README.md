<div align="center">

# 轻言 Whisper

**让通知自己开口说话。**

鸿蒙原生「通知第二大脑」：不拦截、不打扰，自动听通知 → 过滤噪音 → 提炼重点 → 变成待办。

[![HarmonyOS](https://img.shields.io/badge/HarmonyOS-7%20%7C%20API%2026-1f6feb?style=flat-square)](https://developer.huawei.com/consumer/cn/)
[![ArkTS](https://img.shields.io/badge/ArkTS-ArkUI%20V2-00b4d8?style=flat-square)](https://developer.huawei.com/consumer/cn/arkts/)
[![Stage Model](https://img.shields.io/badge/Stage%20Model-AbilityKit-6a4c93?style=flat-square)](#-架构)
[![Version](https://img.shields.io/badge/version-1.11.3-success?style=flat-square)](#-版本状态)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue?style=flat-square)](./LICENSE)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen?style=flat-square)](#-参与贡献)

[产品理念](#-为什么做轻言) · [功能亮点](#-功能亮点) · [架构](#-架构) · [快速开始](#-快速开始) · [路线图](#-路线图) · [诚实边界](#-诚实边界)

</div>

---

## 📱 界面速览

<div align="center">

| 首页 · AI 简报总览 | 事项 · 待办列表 | 洞察 · 统计 |
|:---:|:---:|:---:|
| <img src="screenshots/01-首页-AI简报总览.jpeg" width="230" /> | <img src="screenshots/02-事项-待办列表.jpeg" width="230" /> | <img src="screenshots/03-洞察-统计页.jpeg" width="230" /> |

| AI 助理 · 对话 | 桌面服务卡片 |
|:---:|:---:|
| <img src="screenshots/04-AI助理-对话页.jpeg" width="230" /> | <img src="screenshots/05-桌面双卡片.jpeg" width="230" /> |

</div>

---

## 💡 为什么做轻言

群消息一天几百条，真正需要你处理的可能只有三条：**有人 @ 了你、有人让你明天之前交东西、有条通知必须今天看**。

翻聊天记录找这三条，代价是十几分钟和一整天的注意力碎片。

轻言不改别人的应用、不拦截通知，只在**通知落地的那一刻**做一件事：读懂它，把噪音扔掉，把重点留下来。

```
监听系统通知 → 噪音过滤 → 语义提炼 → 归类（@我 / 待办 / 重要）→ 待办闭环 → 主动提醒
```

---

## ✨ 功能亮点

| 能力 | 说明 |
|---|---|
| 🔔 **通知自动分拣** | 基于 `NotificationListener` 读取通知，按 @我 / 待办事项 / 重要通知三类归档，闲聊噪音不进主视图 |
| 🧠 **双层语义提炼** | 端侧规则引擎兜底（离线可用），可选接入 OpenAI 兼容端点做更强语义抽取，端点与 Key 由用户自填、只存本机 |
| ✅ **待办闭环** | 一键回跳原会话、标记完成、查看历史流水；待办不再是「记在脑子里」 |
| 📊 **情报洞察** | 最活跃会话 / 最活跃成员排行、时段分布，看清自己的注意力被谁占用 |
| 🖥️ **桌面服务卡片** | 2×2、双卡片形态，把今日情报钉在桌面 |
| 🌙 **安静时段 & 深色模式** | 自定义免打扰时段，完整适配系统深浅色 |
| 🔒 **本地应用锁** | 口令以 salt + SHA-256 摘要存储，不存明文；隐私与安全中心统一收口 |
| 🪶 **纯单机上架版** | 发布版不含 INTERNET 权限，运行期不主动联网，数据默认不出设备 |

---

## 🏗 架构

```mermaid
flowchart LR
    A[系统通知] --> B[NotificationSubscriberExtAbility]
    B --> C{噪音过滤<br/>RuleClassifier}
    C -->|噪音| X[丢弃]
    C -->|有效| D[语义提炼<br/>AIExtractService / OnDeviceNlpService]
    D --> E[(RelationalStore<br/>本地数据库)]
    E --> F[首页 · 简报总览]
    E --> G[事项 · 待办闭环]
    E --> H[洞察 · 统计]
    E --> I[服务卡片 FormAbility]
    D -. 可选 .-> J[OpenAI 兼容端点]
```

**分层**：`pages`（页面）→ `services`（监听 / 摘要 / 简报 / 账号 / 应用锁）→ `ai`（规则引擎 + 提炼）→ `database`（Helper / Dao）→ `models`，跨端状态由 `ContinuationStateService` 承载，服务卡片走独立 `FormAbility`。

---

## 🚀 快速开始

**环境**

- [DevEco Studio](https://developer.huawei.com/consumer/cn/deveco-studio/)（配套 HarmonyOS 7 / API 26 SDK）
- ohpm（DevEco Studio 自带）

**四步跑起来**

```bash
git clone https://github.com/EXtreameChallenge/qingyan-whisper.git
cd qingyan-whisper
ohpm install
```

1. 复制脱敏模板：`build-profile.json5.example` → `build-profile.json5`，填入**你自己的**调试签名信息（真机运行需要；该文件已被 `.gitignore` 屏蔽）。
2. DevEco Studio 打开工程根目录 → `Build → Build Hap(s)`；命令行构建为 `hvigorw assembleHap`（若本机未生成 hvigor wrapper，直接用 IDE 构建）。
3. 安装到模拟器 / 真机，首次启动按引导授予**通知使用权**（设置 → 通知 → 通知使用权 → 轻言）。
4. 想用 AI 提炼：进入「我的 → AI 引擎」，填自己的兼容端点与 Key；不填则走端侧规则引擎，功能完整可用。

> 仓库不含任何发布签名证书、密钥库（`.p12/.cer/.p7b`）或 Profile。要上架请按华为官方文档在本机生成并自行保管签名材料。

---

## 📂 项目结构

```
qingyan-whisper/
├── AppScope/                       # 应用级配置（bundleName / 版本 / 图标）
├── entry/src/main/ets/
│   ├── entryability/                # 入口 Ability
│   ├── extensionability/            # 通知订阅扩展 Ability
│   ├── formability/ + widget/       # 服务卡片
│   ├── pages/                       # 首页 / 事项 / 洞察 / AI 助理 / 我的 / 登录
│   ├── services/                    # 监听、摘要、简报、设置、账号、应用锁
│   ├── ai/                          # 规则引擎 + 语义提炼
│   ├── database/                    # RelationalStore Helper / Dao
│   ├── components/ · models/        # 组件与数据模型
│   └── constants/ · utils/          # 设计令牌与工具
├── entry/src/main/resources/        # base / dark / rawfile（内嵌思源宋体）
├── docs/                            # 产品定义、需求规格、设计契约、路线图
├── screenshots/                     # README 截图
├── build-profile.json5.example      # 签名配置脱敏模板
└── LICENSE
```

---

## 🗺 路线图

| 阶段 | 内容 | 状态 |
|---|---|---|
| v1.11.3 | 纯单机化改造：移除 INTERNET 权限、精简权限集、本地应用锁与隐私中心 | ✅ 已提交应用市场审核 |
| 下一步 | 通知使用权引导自动跳转、首次配置向导优化 | 🚧 进行中 |
| 计划中 | 端侧语义能力增强（实体 / 时间抽取）、平板与 PC 布局适配 | 📋 规划 |
| 计划中 | 跨端接续完善、华为账号端到端登录 | 📋 规划 |
| 长期 | 可插拔的本地模型推理、可导出/可迁移的本地知识库 | 🌱 构想 |

> 路线图是方向不是承诺；欢迎在 Issues 里投票决定优先级。

---

## 🔐 隐私与数据

- 情报、待办、通知内容全部存在本机 `RelationalStore`，**默认不上传**。
- AI 端点与 API Key 仅保存在本机 Preferences，**不入源码、不随仓库发布**。
- 仓库经过敏感信息清理：不含签名口令、密钥、证书、个人联系方式与学籍信息。
- 二次分发请同时遵守华为应用市场与所选 AI 服务商的条款。

---

## ⚠️ 诚实边界

工程事实，先说清楚，比事后解释便宜：

- 发布版**移除了 INTERNET 权限**，运行期不主动联网；AI 能力需自行配置兼容端点后才可用，否则只有端侧规则引擎。
- 华为账号登录用的 `client_id` 是测试占位值，端到端登录**尚未验证**；真实登录需在 AppGallery Connect 建应用、填真实 App ID 并配置签名指纹。
- 通知监听效果受系统授权状态、目标应用通知设置与文案格式影响，不同机型可能不同。
- AI 生成内容由所选模型产出，本项目不对其准确性、完整性作保证。

---

## 🤝 参与贡献

Issue 与 PR 都欢迎。提交前请确认：**没有夹带签名材料、访问令牌、个人隐私数据或本机绝对路径**。提交贡献即表示同意以 Apache-2.0 发布。

## 📄 许可证

[Apache License 2.0](./LICENSE) © 2026 轻言 Whisper Contributors。内嵌思源宋体遵循 SIL OFL 1.1（见 `entry/src/main/resources/rawfile/OFL-LICENSE.txt`）。

<div align="center"><sub>如果这个项目让你少翻了几次聊天记录，点个 ⭐ 是最好的鼓励。</sub></div>
