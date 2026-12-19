# EasyAuction 对外 API

无限服和正式服的第三方插件都可以通过全局表 `EasyAuctionAPI` 接入。可在自己的插件 `.toc` 声明 `## OptionalDeps: EasyAuction`。调用使用点号，先检查 `IsReady()`，并通过方法是否存在判断旧版本的能力。当前 `EasyAuctionAPI.version` 为 `1`。价格以铜计，时间戳和时长以秒计。

行情方法只读，可在拍卖行关闭时调用。返回的行情和购物清单数据是独立快照。购物清单的修改方法会写入当前市场的清单。

## 行情记录

- `GetLatest(item) → quote, errorCode` 返回最近一次有效报价的 `key`、`itemKey`、`name`、`price`、`quantity`、`updated`、`source`。
- `GetHistory(item[, days]) → history, errorCode` 返回最近 1–30 天的小时价格统计，默认 30 天。`points` 按时间升序排列，含 `time`、`price`、`min`、`max`、`average`、`count`、`quantity`。
- `GetRecord(item) → record, errorCode` 返回上述报价字段，以及 `min`、`market`、`rivalMin`、`ownMin`、`seen`、`scans`、`bookStatus`、`bookQuantity`、`bookUpdated`、`bookComplete`。仅有空簿观测的记录也可返回，此时 `price` 和 `updated` 可缺省。

`price`、`quantity` 和 `updated` 对应最近一次有效报价。`seen` 是最近观测时间，包括空簿，`scans` 是累计观测次数。完整簿的 `min` 是观测到的原始最低价，摘要的 `min` 来自报价。`market` 是行情估计值，通常由 EMA 更新，旧存档可能以历史最低价初始化。仅在可识别挂单归属时提供 `rivalMin`、`ownMin`。

报价缓存按市场管理。最近一次有效报价早于 30 天的小时历史窗口后，未被购物清单、锁定项或旧身份修复引用的行情可被回收。`GetLatest`、`GetRecord` 和 `GetHistory` 对已回收的身份返回 `no-data`。重复扫描确认空簿不会延长早期有效报价的保留期。当前市场达到 65,536 条价格记录时，新身份的数据可能暂时不予收录。

| `bookStatus` | 含义 |
| --- | --- |
| `fresh` | 已保存挂单汇总。`bookUpdated` 是该次观测时间。 |
| `empty` | 当次观测没有有效一口价挂单。`bookQuantity` 为 0，历史报价仍可保留。 |
| `summary` | 单个报价摘要，`bookComplete` 为 `false`。 |
| `legacy` | 旧记录，挂单覆盖情况未知。 |

`bookComplete == true` 表示这条记录来自无跳过项的全量扫描，包括扫描确认的空簿。`false` 表示摘要或来自有跳过项的扫描。`nil` 表示覆盖情况未记录，包括旧存档和单物品查询。`bookQuantity` 是该次观测的总挂单件数，可能包含自有挂单。使用时同时检查覆盖情况和 `bookUpdated`。

```lua
local api = _G.EasyAuctionAPI
if api and api.IsReady() then
    local record = api.GetRecord and api.GetRecord(2770)
    if record then
        local estimate = record.market or record.price
        local observedSupply = record.bookComplete == true and record.bookQuantity or nil
        -- Use estimate and observedSupply with record.seen and record.bookUpdated.
    end
end
```

## 商品采购深度

`GetDepth(item[, limit]) → depth, errorCode` 读取最近一次已提交全量扫描中的可拆分商品价档。它使用会话内缓存，扫描处理中或扫描取消后仍可读到前一次已提交的快照。界面重载、重新登录或市场重新绑定后，需要新的扫描结果。

| 返回字段 | 含义 |
| --- | --- |
| `key`、`itemKey` | 查询商品的完整物品键 |
| `levels` | `{单价, 可购数量}` 的数组。相同价格合并，按单价升序排列。 |
| `totalQuantity` | 扫描中识别出的所有价档的可购总量，包含未返回的档位。 |
| `coveredQuantity` | 本次返回档位的可购数量之和。 |
| `observedAt` | 获取该次快照的扫描启动时间。 |
| `complete` | 扫描覆盖完整且商品挂单的购买资格可判定时为 `true`。覆盖不完整时，结果只能反映已确认的可购挂单。 |
| `truncated` | 有已识别的可购价档超出返回上限时为 `true`。 |

`limit` 默认 20，须为正整数，每种商品最多保留并返回最低的 200 档。价档来自可购的一口价挂单，按扫描中的卖家标识排除当前角色的挂单，也排除已售和归属无法确认的挂单。实际可购低价会保留在价档中。仅竞价条目与一口价深度无关，其他无法处理的扫描条目可能影响覆盖状态。缓存仅适用于识别为可拆分商品的完整键。对曾识别过的商品，完整扫描确认没有可购挂单时返回零库存。缺少相应快照时返回 `no-data`。

每个深度快照最多保存 8,192 个商品身份和 4 MiB 的紧凑价档数据。容量不足时，缺少缓存的商品返回 `no-data`。零库存仍需要完整扫描的确认。

计算买足 `wanted` 件所需的铜币时，先检查 `complete` 和 `observedAt`。如果来源完整，`wanted > totalQuantity` 表示该次扫描的库存不足。若 `coveredQuantity < wanted <= totalQuantity`，库存足够但返回的价档不足以算出总价。请求档数低于 200 时可以提高 `limit`，否则这份快照只能用于判断库存。

```lua
local function CostToBuy(item, wanted)
    local api = _G.EasyAuctionAPI
    if not (api and api.GetDepth and api.IsReady()) then return nil, "depth-unavailable" end
    local depth, reason = api.GetDepth(item, 200)
    if not depth then return nil, reason end
    if not depth.complete then return nil, "incomplete-depth" end
    if wanted > depth.totalQuantity then return nil, "insufficient-stock" end
    if wanted > depth.coveredQuantity then return nil, "truncated-depth" end

    local copper = 0
    for _, level in ipairs(depth.levels) do
        local take = math.min(wanted, level[2])
        copper, wanted = copper + take * level[1], wanted - take
        if wanted == 0 then break end
    end
    return copper, depth.observedAt
end
```

示例中的 `depth-unavailable`、`incomplete-depth`、`insufficient-stock` 和 `truncated-depth` 是调用方状态。给用户展示报价时，可用返回的 `observedAt` 判断是否需要更新。

## 市场和辅助查询

- `GetMarketInfo() → info, errorCode` 返回 `scope`、`updatedAt`、`scanObservedAt`、`fullScanAt`、`exhaustive`、`itemCount`、`revision`。`scope` 是当前绑定的市场键。`updatedAt` 是最近行情观测或全扫快照的时间。`scanObservedAt` 是最近一次提交的全扫的观测时间（扫描启动时刻），旧存档也可能有值。`fullScanAt` 是该扫描的完成时间，尚无完成时间记录时省略。`exhaustive` 仅在此次扫描有完成时间且 `skipped == 0` 时为 `true`。当前扫描把仅竞价挂单计入跳过项。
- `GetRevision() → revision, errorCode` 返回当前会话内单调不减的行情修订号。适合定期比较是否变化，并在变化后取行情快照。重载后重新取值。
- `ResolveItemKey(itemID) → itemKey, errorCode` 在当前市场选择最近更新的变体。按报价时间 `updated` 比较，空簿等无报价的记录回退到 `seen`，两者均缺失时按 `0` 比较。同秒时取字典序最小的完整键。返回的 `itemKey` 可传给其他行情接口。
- `GetSettings() → settings, errorCode` 返回 `{auctionCut, staleAfterSeconds}`。手续费率用小数表示，例如 `0.05` 代表 5%。
- `GetAge(item) → seconds, errorCode` 返回距最近观测的秒数，包括空簿。`IsStale(item) → boolean, errorCode` 在没有有效观测或观测年龄超过 `staleAfterSeconds` 时返回 `true`。

`item` 支持数字、四段键字符串 `"itemID:itemLevel:itemSuffix:battlePetSpeciesID"`，以及包含 `itemID` 的表。数字查询对应 `itemID:0:0:0`，表中另外三项默认为零。变体查询可先调用 `ResolveItemKey` 获取完整键。

## 购物清单

```lua
local function SaveMaterials()
    local api = _G.EasyAuctionAPI
    if not (api and api.GetShoppingLists and api.IsReady()) then
        return nil, "not-ready"
    end

    local listName = "MyAddon · 材料"
    local lists, err = api.GetShoppingLists()
    if not lists then return nil, err end
    local id
    for _, list in ipairs(lists) do
        if list.name == listName and not list.temporary then
            id = list.id
            break
        end
    end
    if not id then
        id, err = api.CreateShoppingList(listName)
        if not id then return nil, err end
    end

    return api.SetShoppingListItem(id, 2770, 20, 15000, "铜矿石")
end
```

### 购物清单方法

- `GetShoppingLists() → lists, errorCode` 返回按 ID 升序排列的数组。每张清单有 `id`、`name`、`temporary` 和 `items`。用 `pairs(list.items)` 遍历条目，索引是完整的物品键，例如 `"2770:0:0:0"`。条目含 `key`、`itemKey`、`name`、`quantity`、可选的 `maxUnitPrice`、`quantityMode`（`"target"` 代表补到目标库存，`"required"` 代表需要购买的数量）和 `includeInRestock`。每次调用都返回独立快照。
- `CreateShoppingList(name[, temporary]) → listID, errorCode` 创建清单，返回数字 ID。传 `true` 创建临时清单，例如 `api.CreateShoppingList("MyAddon · 本次采购", true)`。临时清单可正常读取和写入，重载界面或重新登录时会清除。省略参数或传 `false` 创建持久清单。名称会去除首尾空白，允许同名清单。清单 ID 只在当前市场内有效。
- `SetShoppingListItem(listID, item, quantity[, maxUnitPrice[, name]]) → true, errorCode` 加入或更新条目，`quantity` 是要设置的总量，传 `0` 移除条目。单价上限以铜计，省略时保留已有上限，传 `0` 清除。省略 `name` 时保留已有名称，新条目可由界面解析物品名称。写入后界面会刷新，可在拍卖行关闭时调用。
- `OpenShoppingList(listID) → true, errorCode` 在拍卖行窗口打开时切换到 EasyAuction 的购物页，并选中指定的临时或持久清单。创建清单并写入物品后，可把返回的 ID 传给这个方法。
- `DeleteTemporaryShoppingList(listID) → true, errorCode` 删除指定临时清单，拍卖行关闭时也可调用。删除当前选中的清单后，界面会选中剩余清单中 ID 最小的一张。清单全部删除时显示空状态。

`item` 可用数字物品 ID、`"itemID:itemLevel:itemSuffix:battlePetSpeciesID"` 格式的字符串，或带这些字段的表。表中的 `itemID` 必填，其余字段默认 `0`。带词缀、装等或宠物品种的条目应传完整物品键。购物清单中包含临时和系统生成的清单，系统清单可能随其来源重新生成。

## 销售账本

`EasyAuctionAPI.GetSalesLedger()` 返回 `{sourceLedgerID, records, observedAt}`。存档和专业引擎尚未绑定时返回 `nil, "not-ready"`。查询可在拍卖行关闭时执行，每次返回与源存档隔离的快照，首次读取会为旧销售记录补齐持久标识。

`sourceLedgerID` 标识当前销售数据库实例，`records` 为保留的销售事实数组，`observedAt` 为本次导出的服务器时间。以 `sourceLedgerID` 与记录的 `transactionID` 共同识别一笔成交。两者在重载后保持稳定，源数据库重置会创建新的实例标识。邮件重复读取和字段补全沿用原成交标识，同价同物的多封成交邮件可分别保留。

记录含 `transactionID`、`character`、`name`、`source`、`itemID`、`itemKey`、`quantity`、`at`、`gross`、`net`、`amount`、`cut`、`deposit`、`house`，以及 `quantityEstimated`、`timeEstimated`、`estimated` 标记。未知字段为 `nil`。仅一个已观察挂单与发票匹配时可带 `auctionID`，调用方仍需确认销售属于自己的策略或持仓。该账本包含当前源数据库保留的所有角色销售，调用方应按 `character` 过滤。

金额以铜币计。`net` 为成交额减手续费，`amount` 可含返还押金，邮件金额也可能是推算值。旧记录中尚未由发票核实的 `gross` 不对外作为成交额。销售时间、物品和数量可能由邮件或挂单推断，标记应随下游记录保留。数据来自已观察邮箱与原有销售历史，各保留最近 2000 条；导出时间不代表邮箱完整覆盖或金币已领取。

## 数据存储格式

### 持久化存档

行情、扫描元数据、购物清单和设置保存在账号级 Lua SavedVariables `EasyAuctionDB12` 中。磁盘文件位于 `<客户端目录>/WTF/Account/<账号目录>/SavedVariables/EasyAuction.lua`。`scope` 由地区编号、服务器名和阵营拼成，格式为 `region:realm:faction`，无限服追加 `:1.60.1`。当前绑定的市场键可通过 `GetMarketInfo().scope` 取得。

| 存档路径（相对于 `EasyAuctionDB12`） | 当前结构 |
| --- | --- |
| `version` | 存档结构版本，当前为 `1`。 |
| `scopes[scope].items[key]` | 以完整物品键字符串索引行情记录，例如 `2770:0:0:0`。新记录的 `key` 只保存为外层索引，旧记录可带有内层 `key`。两种记录都可读取，公开 API 从完整物品标识生成 `key`。记录包含物品身份 `itemKey`、最近报价、行情估计、库存汇总及历史。最近报价在存档里叫 `last`，API 对外返回为 `price`。库存汇总字段为 `bookStatus`、`bookQuantity`、`bookUpdated` 和可选的 `bookComplete`。 |
| `scopes[scope].lastFullScanAt`、`.lastFullScanFinishedAt`、`.lastFullScanExhaustive` | 最近一次已提交全扫的观测时间、完成时间和覆盖结果，分别对应 `scanObservedAt`、`fullScanAt` 和 `exhaustive`。旧存档可能只有观测时间。 |
| `scopes[scope].lists[listID]` | 以数字 ID 索引清单。清单含 `id`、`name`、`items` 和可选的 `temporary`。`items[key]` 以完整物品键索引条目，保存数量 `quantity`、可选的单价上限 `maxUnitPrice` 等。标记为 `temporary=true` 的清单会在存档重新加载时清除。 |
| `settings.professions` | `auctionCut` 和 `staleAfterSeconds` 等专业设置。两项未设置时，API 分别返回 `0.05` 和 `172800`。 |

物品记录的小时统计存放在 `h`，保留最近 720 小时窗口内有报价的小时。`history` 是另一组短期分析点，写入时保留最近 12 条。两端的字段语义相同，序列编码有所区别。

| 字段 | 无限服 | 正式服 |
| --- | --- | --- |
| `h` | 紧凑字符串，形如 `;小时编号,最低价,最高价,最后价,报价总和,报价次数,最后数量;`，多条记录以分号分隔。旧记录也可能沿用表格式。 | Lua 表，以小时编号为键，每条值按顺序保存 `{最低价, 最高价, 最后价, 报价总和, 报价次数, 最后数量}`。 |
| `history` | 紧凑字符串，形如 `时间戳,行情估计,数量;`。旧记录也可能沿用表格式。 | Lua 数组，每条形如 `{t=时间戳, m=行情估计, q=数量}`。 |

正式服的 API、行情界面和工具提示均支持读取 Lua 表和紧凑字符串。正式服的新记录使用表格式，已有序列按各自的格式更新。同一市场可以同时保存两种格式。

小时编号是 `math.floor(Unix 时间戳 / 3600)`。`GetHistory` 将 `h` 转成两端一致的 `points`，其中 `time` 是小时起点的 Unix 秒数。存档路径和编码用于说明当前实现，第三方接入以本文的公开 API 为准。

### 会话缓存

`GetDepth` 的可购价档保存在内存中，按完整商品键索引。每种商品的紧凑记录包含最低的 200 档以及所有已识别价档的总量和档数。调用时解码为公开的 `levels` 二元数组。关闭拍卖行后仍可读到该快照，界面重载、重新登录或重新绑定市场会清除它。行情修订号 `revision` 也是会话内的计数。

## 错误码

查询和清单方法失败时返回 `nil, errorCode`。

| 错误码 | 含义 |
| --- | --- |
| `not-ready` | 当前市场的数据尚未初始化或正在重置 |
| `invalid-name` | 名称参数须为非空白字符串 |
| `invalid-temporary` | 临时清单参数须为布尔值或省略 |
| `invalid-list-id` | 清单 ID 须为正整数 |
| `list-not-found` | 当前市场里找不到该清单 |
| `list-not-temporary` | 该清单是持久清单 |
| `invalid-item` | 物品标识无效 |
| `invalid-quantity` | 数量须为非负整数 |
| `invalid-max-unit-price` | 单价上限须为非负整数或省略 |
| `list-busy` | 整单或该条目的购买正在进行，可在交易结束后重试 |
| `write-failed` | 存储层无法应用该条目变更 |
| `auction-house-closed` | 当前拍卖行尚未打开 |
| `ui-unavailable` | 拍卖行窗口还未就绪或 EasyAuction 购物页暂不可用 |
| `no-data` | 没有该方法所需的行情观测或商品深度 |
| `invalid-days` | 历史查询天数须为 1–30 的整数 |
| `invalid-limit` | 深度查询档数须为正整数 |
