# 四端业务契约 v1.1

本目录的 JSON 是 Android、iOS、macOS、Web 测试共同读取的合成数据，不含真实账户或凭证。各端保留原生实现和独立构建，不增加跨端运行时依赖。此契约不改变 SyncV4 4.0.0。

## 额度

币种去首尾空格并大写，空值仍为空；展示时标明未设置币种。共享池由地区（去首尾空格）、既有银行规范化名称、币种组成。池内取最大，独立额度累加，储蓄卡排除。银行名称为空不能确认同一银行，按独立条目计入，不能静默合并。负值或非有限数不计入；每个独立金额/共享池按两位小数四舍五入再汇总，不暗示汇率换算。所有汇总入口必须使用同一规则。

## 日期

当前免息天数表示今天消费至对应还款日的公历日差，不是长期固定的最长免息期。账单日和还款日要求 1–31；当月不存在的日期截到月末。是否进入下期账单与当月实际账单日比较；还款日号小于等于配置账单日号则进入账单月份的下一月。储蓄卡/缺失或非法配置返回 -1，并在排序中放到最后。日期按设备本地公历日期计算，天数不受夏令时多/少一小时影响。两台设备位于不同日期时结果可以相差一天。

## 同步与可选扩展字段（SyncV4 4.0.0 向后兼容）

保留稳定卡 ID、ISO 时间和原毫秒精度。按时间、同刻删除优先、mutationId 字典序依次决胜。不按相同卡号合并不同 ID。共享样例同时检查输入反转、幂等、序列化后往返。

以下卡片与图片字段均采用“默认值省略”规则，使未启用新特性的记录与历史 SyncV4 JSON 字节等价，旧版本客户端亦可通过未知字段透传无损保留：
- `isFavorite`（布尔）：卡片收藏状态，仅在 `true` 时写入 JSON，`false` 省略。
- `sortOrder`（整数，可空）：用户手动拖拽/调整后的卡片排序序号（`0, 1, 2, ...`），`null` 时省略。在界面切换排序模式属于纯本机展示偏好（不改 `SharedCard`、不更新 `lastModifyTime`）；仅当用户显式调整卡片手动顺序时才写入 `sortOrder` 并进入正常同步变更。
- `createdAt`（毫秒时间戳，可空）：卡片创建时间，仅在新建/扫描创建卡片时写入当前毫秒时间戳；`null` 或 `<= 0` 时省略，历史卡片迁移时不回填当前时间，编辑已有卡片时保持原值不变。
- `isInitialScan`（布尔）：扫描捕获直接保存的“初始扫描”状态，仅在 `true` 时写入 JSON，`false` 省略；当用户补全必填信息并保存完整卡片后自动清除为 `false`（省略）。
- `cardImages[].side`（字符串，可空）：卡面正反面归属，仅取 `"front"`（正面）或 `"back"`（背面），空值或其他值省略；单张卡片最多关联一张 `"front"` 与一张 `"back"` 图片。

筛选、当前选中的排序模式、视图布局（如移动端堆叠卡包/平铺/列表切换）、启动提醒弹窗等本机展示偏好不进入 `SharedCard`、不更新 `lastModifyTime`。

## 运行

Web：在 apps/web 执行 pnpm test:run。Android：在 apps/android 执行 bash gradlew :app:testDebugUnitTest。Apple：先在各自目录 xcodegen generate，再执行对应 scheme 的 xcodebuild test。测试目标打包本目录 fixtures 原文件；不维护四份不同期望值。

## 搜索、分组和排序

搜索字段为银行、别名、规范化卡号、等级、币种、地区、权益、备注、额度、类别；原有卡组织搜索保留（支持中英文卡组织关键词）；当 `isInitialScan == true` 时搜索索引额外包含 `"初始扫描 initial scan"`。大小写和首尾空白不影响匹配，卡号容忍空格及短横线；仅分隔符不匹配任何卡片。不索引 CVV、图片或同步凭证。

所有字符串比较与平局决胜均使用确定性的 UTF-16 码元字典序（不使用受系统区域设置影响的本地化排序），且所有排序最终以稳定卡 ID（`id`）码元升序决胜：
- `manual`（各端默认排序）：`sortOrder != null` 排在 `sortOrder == null` 之前；均有 `sortOrder` 时按 `sortOrder` 升序；`sortOrder` 相等或均为空时依次按 `country.trim()`、`bank.trim()`、`alias.trim()`、`id` 码元升序。
- `addedTime` / `added-asc`（添加时间）：有效添加时间 `addedAt = (createdAt != null && createdAt > 0) ? createdAt : lastModifyTime`；`addedTime` 按 `addedAt` 降序，`added-asc` 按 `addedAt` 升序，平局按 `id` 升序。
- `country-asc`（国家/地区）：取 `country.trim()`，空字符串始终排在最后；非空值依次按 `country.trim()`、`bank.trim()`、`alias.trim()`、`id` 码元升序。
- `fee-desc` / `fee-asc`（年费金额）：有效年费在 `cardCategory == "debit"` 或 `isQualified == "3"`（终免）时计为 `0`，其余取有限正数 `annualFee`（空值、零、负数或非有限数计为 `0`）；分别按降序/升序排列，平局按 `id` 升序。
- `expiry-asc` / `expiry-desc`（过期时间）：去首尾空白后匹配 `^(\d{1,2})\s*/\s*(\d{2}|\d{4})$`（两位年份加 `2000`）或 `^(\d{4})-(\d{1,2})(?:-\d{1,2})?$`，当 `1 <= month <= 12` 时换算为 `year * 12 + month`，缺失或非法格式在升序与降序中均排在最后；有效值分别按升序（最早到期优先）/降序排列，平局按 `id` 升序。
- `limit-desc` / `limit-asc`、`interest-desc` / `interest-asc`、`modifyTime`：保持既有规则不变（储蓄卡信用额度按 `0` 计，未知免息期 `-1` 始终排在最后）。

各端使用同一份 search/sorting 样例，保留已存分组/排序键。

## 年费、图片、未知字段与会话往返

- `annual-fees.json`：首次将年费状态切为已达标（`"1"`）时，下次收取日期顺延一年；终免（`"3"`）不计算年费提醒。
- `card-images.json`：单卡最多 20 张图片，常规导入原始上限 10 MB、存储上限 2 MB、长边压缩至 1600px、JPEG 质量 0.84；扫描自动保存低清卡面图遵循 `scanLimits`（长边 720px、JPEG 质量 0.68、存储上限 256 KB、标准卡面裁切宽高比 `1.586`），正反面标记遵循 `sides`（`["front", "back"]`）；展示兼容带/不带 `data:` 前缀的 Base64。
- `unknown-fields.json`：卡片与图片对象均保留未知未来字段并过滤瞬态 UI 键（如 `showCVV`、`_` 前缀键）。
- `session-roundtrip.json`：跨端共享合成账本，验证锁定/离线恢复不丢失卡片、手动排序序号、创建时间、初始扫描状态、图片正反面标记、未知字段、删除墓碑及待上传状态。
- `branding.json` 与 `branding-manifest.json`：验证卡组织识别、银行名规范化与离线品牌资源四端零漂移。
