# 首批行情字段字典

状态：供结构审阅；未执行迁移。以 `db/migrations/0001_market_data.sql` 为准。

所有 `id` 为数据库生成 BIGINT；时间为 TIMESTAMPTZ，交易日期为 DATE。七个 raw 数值保留来源单位与 NULL，不做质量修复。JSONB 保留业务结构和值，不保留文本格式。认证材料禁止进入任何 JSON 或错误文本。

## instrument

| 字段 | SQL 类型与约束 |
| --- | --- |
| `id` | `BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY` |
| `exchange` | `TEXT` |
| `asset_type` | `TEXT` |
| `currency` | `TEXT` |
| `display_name` | `TEXT` |
| `created_at` | `TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()` |
## instrument_source_code

| 字段 | SQL 类型与约束 |
| --- | --- |
| `id` | `BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY` |
| `instrument_id` | `BIGINT NOT NULL REFERENCES market_data.instrument(id) ON DELETE RESTRICT` |
| `provider` | `TEXT NOT NULL CHECK (btrim(provider) <> '')` |
| `source_code` | `TEXT NOT NULL CHECK (btrim(source_code) <> '')` |
| `valid_from` | `DATE` |
| `valid_to` | `DATE` |
## ingestion_run

| 字段 | SQL 类型与约束 |
| --- | --- |
| `id` | `BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY` |
| `started_at` | `TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()` |
| `finished_at` | `TIMESTAMPTZ` |
| `status` | `TEXT NOT NULL DEFAULT 'running'` |
| `requested_scope` | `JSONB NOT NULL CHECK (jsonb_typeof(requested_scope) = 'object')` |
| `error_summary` | `TEXT` |
## market_response

| 字段 | SQL 类型与约束 |
| --- | --- |
| `id` | `BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY` |
| `run_id` | `BIGINT NOT NULL REFERENCES market_data.ingestion_run(id) ON DELETE RESTRICT` |
| `request_ordinal` | `INTEGER NOT NULL CHECK (request_ordinal > 0)` |
| `endpoint` | `TEXT NOT NULL CHECK (btrim(endpoint) <> '')` |
| `request_parameters` | `JSONB NOT NULL CHECK (jsonb_typeof(request_parameters) = 'object')` |
| `started_at` | `TIMESTAMPTZ NOT NULL` |
| `retrieved_at` | `TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()` |
| `http_status` | `INTEGER CHECK (http_status BETWEEN 100 AND 599)` |
| `provider_code` | `TEXT` |
| `payload` | `JSONB` |
| `error_message` | `TEXT` |
| `response_hash` | `TEXT NOT NULL` |
## daily_bar_version

| 字段 | SQL 类型与约束 |
| --- | --- |
| `id` | `BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY` |
| `instrument_id` | `BIGINT NOT NULL REFERENCES market_data.instrument(id) ON DELETE RESTRICT` |
| `trade_date` | `DATE NOT NULL` |
| `provider` | `TEXT NOT NULL CHECK (btrim(provider) <> '')` |
| `source_endpoint` | `TEXT NOT NULL CHECK (btrim(source_endpoint) <> '')` |
| `series_parameters` | `JSONB NOT NULL CHECK (jsonb_typeof(series_parameters) = 'object')` |
| `source_units` | `JSONB NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(source_units) = 'object')` |
| `series_hash` | `TEXT NOT NULL` |
| `pre_close_raw` | `NUMERIC` |
| `open_raw` | `NUMERIC` |
| `high_raw` | `NUMERIC` |
| `low_raw` | `NUMERIC` |
| `close_raw` | `NUMERIC` |
| `volume_raw` | `NUMERIC` |
| `amt_raw` | `NUMERIC` |
| `processing_version` | `TEXT NOT NULL CHECK (btrim(processing_version) <> '')` |
| `content_hash` | `TEXT NOT NULL` |
| `created_at` | `TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()` |
| `source_published_at` | `TIMESTAMPTZ` |
## response_bar_link

| 字段 | SQL 类型与约束 |
| --- | --- |
| `response_id` | `BIGINT NOT NULL REFERENCES market_data.market_response(id) ON DELETE RESTRICT` |
| `bar_version_id` | `BIGINT NOT NULL REFERENCES market_data.daily_bar_version(id) ON DELETE RESTRICT` |
| `source_locator` | `TEXT NOT NULL CHECK (btrim(source_locator) <> '')` |
## quality_issue

| 字段 | SQL 类型与约束 |
| --- | --- |
| `id` | `BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY` |
| `response_id` | `BIGINT REFERENCES market_data.market_response(id) ON DELETE RESTRICT` |
| `bar_version_id` | `BIGINT REFERENCES market_data.daily_bar_version(id) ON DELETE RESTRICT` |
| `issue_type` | `TEXT NOT NULL CHECK (btrim(issue_type) <> '')` |
| `status` | `TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'resolved', 'dismissed'))` |
| `details` | `JSONB NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(details) = 'object')` |
| `recorded_at` | `TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()` |
## dataset_snapshot

| 字段 | SQL 类型与约束 |
| --- | --- |
| `id` | `BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY` |
| `created_at` | `TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()` |
| `selection_policy` | `JSONB NOT NULL CHECK (jsonb_typeof(selection_policy) = 'object')` |
| `scope` | `JSONB NOT NULL CHECK (jsonb_typeof(scope) = 'object')` |
| `status` | `TEXT NOT NULL DEFAULT 'building' CHECK (status IN ('building', 'sealed'))` |
| `sealed_at` | `TIMESTAMPTZ` |
| `notes` | `TEXT` |
## snapshot_bar

| 字段 | SQL 类型与约束 |
| --- | --- |
| `snapshot_id` | `BIGINT NOT NULL REFERENCES market_data.dataset_snapshot(id) ON DELETE RESTRICT` |
| `instrument_id` | `BIGINT NOT NULL` |
| `trade_date` | `DATE NOT NULL` |
| `bar_version_id` | `BIGINT NOT NULL` |

## 字段含义与关联

- instrument：内部证券身份；exchange、asset_type、currency、display_name 未确认时留空。
- instrument_source_code：provider 与 source_code 唯一映射到 instrument_id；valid_from/to 是已知有效期，不表示已具备历史证券状态。
- ingestion_run：requested_scope 保存范围；started_at/finished_at 是运行时点；status 为 running/succeeded/partial/failed；error_summary 是脱敏失败摘要。running 要求 finished_at 为空，终态要求 finished_at 非空且不早于 started_at，更新状态时须一起设置完成时间。
- market_response：run_id 与 request_ordinal 唯一标识一次尝试；endpoint、request_parameters 保存非敏感请求；started_at/retrieved_at 是请求和取得时点；http_status/provider_code 是传输与业务状态；payload 为业务响应，失败无响应时允许 NULL，但必须有 error_message；response_hash 由数据库生成。
- daily_bar_version：instrument_id/trade_date 定位事实；provider/source_endpoint 标识协议；series_parameters 明确序列口径；source_units 缺键表示未知；processing_version 标识整理逻辑；source_published_at 仅存供应商可用性证据。created_at 不能代替发布时间。pre_close/open/high/low/close/volume/amt 分别映射到同名 raw 列，前收盘不能由前一行推算。
- response_bar_link：response_id、bar_version_id、source_locator 联合主键；locator 定位原响应内的行。新版本必须在同一事务内具备至少一条观察关联。
- quality_issue：至少关联一个响应或版本；issue_type/details 记录人工未决问题；status 默认 open，可转 resolved/dismissed；recorded_at 为记录时点。
- dataset_snapshot：selection_policy 为选择策略，scope 为请求范围，notes 记录限制；status 从 building 转 sealed，sealed_at 由数据库记录。封存不是完整性或质量认证。
- snapshot_bar：snapshot_id/instrument_id/trade_date 唯一；复合外键确保版本与证券、日期一致。

## 约束与候选实现取舍

版本唯一键包含证券、日期、供应商、协议、series_hash、processing_version、content_hash。数据库计算 SHA-256；数值去除无意义尾零，内容包含七个数值、单位和发布时间。调用方须统一默认和显式参数的语义表达；当前 JSON 参数的不同表示可能产生不同口径哈希。哈希碰撞风险未采用额外内容比较处理。

响应、版本、观察只追加；快照封存后不能更新、删除或增减成员，禁止 TRUNCATE。成员写入锁住快照父行，与封存串行化。引用使用 RESTRICT；数据库所有者仍可绕过或移除约束，应用部署应使用非所有者角色。

补充结构规则：来源代码 valid_from 与 valid_to 均已知时须按时间排序；响应 retrieved_at 不早于 started_at。response_hash、series_hash、content_hash 均由 INSERT 触发器填充，调用方可以省略。唯一约束本身不会自动复用已有版本：调用方需处理冲突，查询已有版本并新增自己的观察记录。
