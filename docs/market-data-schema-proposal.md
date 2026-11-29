# 首批建表提案

日期：2026-11-29。状态：Q42–Q45 已全部确认，首批九表、来源数值类型、结构约束及交付顺序成立。具体 DDL 和 SQL 测试草稿已编写但未完成执行验证；字段字典与迁移说明未完成，正式迁移未执行。后续工作转入 [行情与本地数据库 spec](https://github.com/PiaJiaBia/Risk-Management/issues/2)，由后续 implement 承接。

本提案落实 [逻辑设计](market-data-database.md)，以已取回的 THS_HD 样本为首批对象。全部逻辑表仍是目标范围；这里讨论分批落地顺序。

## Q42：首批范围

已确认先建设 9 张表，形成来源请求、日线版本和固定快照的存储链路：

| 表 | 字段候选 | 用途 |
| --- | --- | --- |
| `instrument` | `id`, `exchange`, `asset_type`, `currency`, `display_name`, `created_at` | 内部证券身份；没有证据的属性允许未知 |
| `instrument_source_code` | `id`, `instrument_id`, `provider`, `source_code`, `valid_from`, `valid_to` | 同花顺代码与内部证券关联；未知的历史有效期留空 |
| `ingestion_run` | `id`, `started_at`, `finished_at`, `status`, `requested_scope`, `error_summary` | 一次采集及其请求范围、进度和结果 |
| `market_response` | `id`, `run_id`, `request_ordinal`, `endpoint`, `request_parameters`, `started_at`, `retrieved_at`, `http_status`, `provider_code`, `payload`, `response_hash` | 一次实际请求尝试的非敏感参数和原始业务响应；重试分别保存 |
| `daily_bar_version` | 见 Q43 | 证券、日期、来源和口径下的行情版本 |
| `response_bar_link` | `response_id`, `bar_version_id`, `source_locator` | 保留每次实际观察与行位置；同一行情版本可有多个来源观察 |
| `quality_issue` | `id`, `response_id`, `bar_version_id`, `issue_type`, `status`, `details`, `recorded_at` | 手工记录未决问题，不实现自动质量判定 |
| `dataset_snapshot` | `id`, `created_at`, `selection_policy`, `scope`, `status`, `notes` | 固定某次数据输入；此阶段仅能表达日线快照 |
| `snapshot_bar` | `snapshot_id`, `instrument_id`, `trade_date`, `bar_version_id` | 固定选定的日线版本 |

交易日历、证券状态、复权因子、公司行为及其快照关联作为下一批表，逐类确认后添加。首批日线快照不能冒充包含完整交易约束和公司行为的数据快照；运行所需数据类型尚未具备时要体现该范围限制。

## Q43：日线列与数值类型

已确认初版保存供应商返回值，不进行质量修复或猜测缩放：

| 列 | 建议类型/规则 |
| --- | --- |
| `id`, `instrument_id` | `BIGINT` 主键/外键，主键由数据库自动生成 |
| `trade_date` | `DATE`；不能识别日期的记录仍在原始响应中保留，不伪造日期 |
| `provider`, `source_endpoint` | `TEXT`，明确来源及协议版本 |
| `series_parameters`, `source_units` | `JSONB`；记录实际默认/显式口径，未知单位保留未知 |
| `series_hash` | `TEXT`，区分频率、复权等会改变序列语义的口径 |
| `pre_close_raw`, `open_raw`, `high_raw`, `low_raw`, `close_raw` | `NUMERIC`，允许空，不声明固定小数位 |
| `volume_raw`, `amt_raw` | `NUMERIC`，允许空，不预设整数或实施单位转换 |
| `processing_version`, `content_hash` | `TEXT`，区分解析版本和内容 |
| `created_at` | `TIMESTAMPTZ`，记录本系统生成版本的时间 |
| `source_published_at` | `TIMESTAMPTZ`，未知时为空，不由抓取时间替代 |

`*_raw` 表示按来源单位保存的数值投影，不承诺原始文本字节格式。完整原始业务响应保留在 `market_response`；JSON 数字解析应保留十进制数值，避免先转二进制浮点再声称精确还原。

最终以元、股等单位表达的规范化数值后续作为新处理版本或独立派生结构加入，不能静默改变现有 `_raw` 列含义。

## Q44：结构约束与质量规则分开

已确认先实现主外键、必要身份字段、来源记录关联及去重约束；价格范围、跳变、量额关系等质量规则后续再实现。

- 事实版本去重覆盖证券、日期、来源协议、序列口径、处理版本及内容。同日内容不同可以共存；不能仅按证券和日期覆盖。
- 相同内容再次取得时复用事实版本，增加来源观察记录。
- 数据快照同一证券和日期最多选择一条所需口径的日线版本，关联必须与被引用行的证券和日期一致。
- 快照完成后其版本选择不可修改；具体事务和不可变性实现随 DDL 一起审阅。
- 缺值保留为 `NULL`；无法解析为相应数值类型时保留原始响应及问题，不用零值替代。
- `quality_issue` 可以记录“单位未核实”等待办，不将尚未检查的数据标记为合格。
- 来源、版本和快照之间采用限制性删除关系，避免删除证据时级联破坏已有快照。

具体唯一索引与事务定义在上述语义确认后形成 DDL，质量问题不作为建表前置条件。

## Q45：交付顺序

已确认先产出可审阅的 PostgreSQL DDL、字段字典和迁移说明；用户确认后再安装/启动本地数据库并执行迁移。随后先导入已保存的 241 条日线样本验证来源关联与版本去重，质量处理、完整历史采集及风险算法按各自阶段继续。当前按用户新指令停留在 spec 交付，不继续完成实现草稿。

这将建表结构审阅和真实数据库变更分成可检查的步骤，不要求先解决量额单位等已明确延期的问题。
