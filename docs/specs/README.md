# 实施规格索引

已按六个业务方向及项目分层架构发布独立 GitHub Issues，均标记 ready-for-agent。GitHub Issue 是后续任务跟踪入口，本目录保留发布内容的本地副本；修改规格时需同步对应 Issue。

| 方向 | GitHub spec | 本地副本 | 前置依赖 |
| --- | --- | --- | --- |
| 行情接入、本地版本数据库与备份 | [#2](https://github.com/PiaJiaBia/Risk-Management/issues/2) | [规格](01-market-data.md) | 无 |
| 自选池、模拟账户与历史逐日回放 | [#3](https://github.com/PiaJiaBia/Risk-Management/issues/3) | [规格](02-simulation-replay.md) | [#2](https://github.com/PiaJiaBia/Risk-Management/issues/2) |
| 风险计算与假设组合风险序列 | [#4](https://github.com/PiaJiaBia/Risk-Management/issues/4) | [规格](03-risk-calculation.md) | [#2](https://github.com/PiaJiaBia/Risk-Management/issues/2)、[#3](https://github.com/PiaJiaBia/Risk-Management/issues/3) |
| 基于 ARIMA＋GARCH 的风险指标时序预测 | [#5](https://github.com/PiaJiaBia/Risk-Management/issues/5) | [规格](04-risk-forecast.md) | [#4](https://github.com/PiaJiaBia/Risk-Management/issues/4) |
| 风险阈值监控、当前告警与预测预警 | [#6](https://github.com/PiaJiaBia/Risk-Management/issues/6) | [规格](05-risk-monitoring.md) | [#4](https://github.com/PiaJiaBia/Risk-Management/issues/4)、[#5](https://github.com/PiaJiaBia/Risk-Management/issues/5) |
| 风险调整方案、同口径比较与处理跟踪 | [#7](https://github.com/PiaJiaBia/Risk-Management/issues/7) | [规格](06-risk-treatment.md) | [#3](https://github.com/PiaJiaBia/Risk-Management/issues/3)、[#4](https://github.com/PiaJiaBia/Risk-Management/issues/4)、[#6](https://github.com/PiaJiaBia/Risk-Management/issues/6) |
| 按技术层组织的四层架构与项目文件布局 | [#8](https://github.com/PiaJiaBia/Risk-Management/issues/8) | [规格](07-layered-architecture.md) | 无；作为共同组织基线，不修改既有业务依赖 |

已有 [工作台界面 spec #1](https://github.com/PiaJiaBia/Risk-Management/issues/1) 独立保留，六个业务方向共同遵循，不重复发布或改写。

架构 spec #8 记录已确认的分层、目录、任务与测试布局。本轮仅发布规格并同步文档，尚未创建应用骨架或迁移代码；具体框架、事务方案与算法方法仍在对应功能实施前审阅。

## 接手顺序与当前状态

先推进行情与本地数据库，再对接模拟账户/历史回放、风险计算、指标预测、监控与处理。依赖是完整集成的前提，接口和测试准备可并行开展；本轮未新增实现工作。

- 已有架构、术语及 ADR；同花顺 THS_HD 与新版 HTTP 完成有限样本验证。
- 首批九张表及来源数值保存方案已确认。现有 DDL 和 SQL 测试仍是未完成、未通过执行验证的草稿；字段字典、迁移说明及验证尚未交付。
- 正式本地 PostgreSQL 未部署，本轮没有正式建库、迁移或行情导入，也未提交或推送仓库改动。
- 数据质量问题按用户要求后置，不再阻塞建表；不能据此把未知单位当成已规范化。
- 风险算法、ARIMA/GARCH 细节、成交及成本等未决规则沿用用户监督流程，ready-for-agent 不代表这些方法已被批准。
- 接手 implement 时先核对现有草稿和实际仓库状态，不将本文的未完成工作标成已完成；遵循“定义与样本确认后实现”的约定。

