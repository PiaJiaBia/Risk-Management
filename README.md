# Risk Management

个人 A 股模拟持仓风险管理系统：风险计算、风险指标预测、风险监控与调整方案管理。

当前处于架构设计阶段，尚无可运行的业务应用。已确认采用同花顺 iFinD HTTP 数据接入、本地 PostgreSQL、Python 后端与浏览器界面。

- [架构与实施约定](docs/architecture.md)：已确认范围、模块职责、数据流、执行流程及待定事项。
- [领域术语](GLOSSARY.md)：模拟交易、风险指标、预测与方案的统一定义。
- [行情数据合同](docs/market-data-contract.md)：已确认的采集范围、原始记录与质量要求。
- [行情数据库设计](docs/market-data-database.md)：已确认的表组织与版本策略，以及待审阅的列定义和约束。
- [首批建表方案](docs/market-data-schema-proposal.md)：九张表、来源数值类型及结构约束已确认；DDL 草稿待验证和审阅。
- [行情验证计划](docs/market-data-validation.md)：真实样本核验及后续数据库验收清单。
- [iFinD 首轮实测](docs/ifind-validation-2026-11-29.md)：默认参数、241 条日线、HTTP 请求及待核实事项。
- [决策：风险指标预测](docs/adr/0001-forecast-risk-indicators.md)。
- [决策：统一交易日执行流程](docs/adr/0002-shared-trading-day-workflow.md)。
- [实施规格索引](docs/specs/README.md)：六个方向的 GitHub specs、依赖关系及 implement 接手状态。

具体风险计算方法、模型参数、验证标准和算法代码由用户逐项审阅后实施；架构确认不等于算法实现授权。
