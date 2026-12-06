# tdengine-gorm

TDengine 的 GORM 方言适配器，支持普通 GORM 查询/写入，以及超级表、子表、时间窗口、填充和 SLIMIT 等 TDengine 专用能力。

[English documentation](./README.en.md)

## 特性

- 实现 `gorm.Dialector`，可直接传给 `gorm.Open`。
- 基于 `github.com/maczh/td-go/driver` 的 taosadapter WebSocket SQL 接口。
- 支持 `CREATE STABLE`、`USING`、`WINDOW`、`FILL`、`SLIMIT`。
- 自动关闭 GORM 默认事务、嵌套事务和外键迁移约束。

## 兼容性

| 组件 | 版本 |
| --- | --- |
| Go | 1.22+ |
| GORM | v1.31.2 |
| td-go | v1.0.0 |
| TDengine 3.3.x | 已验证 |
| TDengine 3.4.x | 已验证 |

TDengine 2.6 的 WebSocket SQL 路径是 `/rest/ws`，而 `td-go/driver v1.0.0` 固定使用 `/ws`，当前 `database/sql` 驱动不能直接连接 TDengine 2.6。需要等待 td-go 提供可配置 WebSocket 路径，或使用专用 2.6 driver。

## 安装

```bash
go get github.com/thinkgos/tdengine-gorm
```

## 连接

```go
package main

import (
    "log"
    tdengine "github.com/thinkgos/tdengine-gorm"
    "gorm.io/gorm"
)

func main() {
    db, err := gorm.Open(&tdengine.Dialect{
        DSN: "root:taosdata@ws(127.0.0.1:6041)/gorm_test",
    }, &gorm.Config{})
    if err != nil {
        log.Fatal(err)
    }
    _ = db
}
```

默认驱动名为 `tdengine`：

```go
tdengine.DefaultDriverName
```

也可以传入已有的 `gorm.ConnPool`：`gorm.Open(&tdengine.Dialect{Conn: pool}, config)`。

### DSN 格式

```text
[user[:password]@]ws(host:port[,host:port])/database[?parameter=value]
```

示例：

```text
root:taosdata@ws(127.0.0.1:6041)/gorm_test
root:taosdata@ws(adapter-1:6041,adapter-2:6041)/gorm_test
root:taosdata@wss(tdengine.example.com:6041)/gorm_test?skipVerify=true
```

当前 td-go 支持用户、密码、数据库、超时、TLS、重连和 token 等参数。旧 driver-go 的 `loc`、`enableCompression`、`chanLength`、`serverVersion` 参数不支持；时区请使用 `timezone`。

## 基本 CRUD

```go
type Reading struct {
    TS    time.Time `gorm:"column:ts"`
    Value int64     `gorm:"column:value"`
}
func (Reading) TableName() string { return "reading" }

err := db.Create(&Reading{TS: time.Now(), Value: 42}).Error

var reading Reading
err = db.Where("ts = ?", ts).First(&reading).Error

var result []map[string]any
err = db.Table("reading").
    Select("avg(value) AS value").
    Where("ts >= ? AND ts < ?", start, end).
    Find(&result).Error
```

TDengine 不支持传统事务回滚。本方言拒绝 `SavePoint` 和 `RollbackTo`，并关闭 GORM 默认事务包装。

## 创建超级表和子表

```go
import "github.com/thinkgos/tdengine-gorm/clause/create"

stable := create.NewSTableBuilder("stb_reading").
    IfNotExists().
    Columns(
        &create.Column{Name: "ts", Type: create.Timestamp},
        &create.Column{Name: "value", Type: create.Double},
    ).
    TagColumns(
        &create.Column{Name: "device", Type: create.Binary, Length: 64},
    ).Build()

err := db.Table(stable.TableName()).
    Clauses(create.NewCreateTable(stable)).
    Create(map[string]any{}).Error
```

创建子表：

```go
table := create.NewCTableBuilder("reading_device_1").
    IfNotExists().
    BuildWithSTable("stb_reading", map[string]any{"device": "device-1"})

err := db.Clauses(create.NewCreateTable(table)).
    Create(map[string]any{}).Error
```

插入时自动使用超级表创建子表：

```go
import "github.com/thinkgos/tdengine-gorm/clause/using"

err := db.Table("reading_device_2").
    Clauses(using.SetUsing("stb_reading", map[string]any{"device": "device-2"})).
    Create(map[string]any{"ts": time.Now(), "value": 12.5}).Error
```

## 时间窗口和填充

```go
import (
    "time"
    "github.com/thinkgos/tdengine-gorm/clause/fill"
    "github.com/thinkgos/tdengine-gorm/clause/window"
)

interval, err := window.NewDuration(time.Minute)
if err != nil { return err }

err = db.Table("reading_device_1").
    Select("avg(value) AS value").
    Where("ts >= ? AND ts <= ?", start, end).
    Clauses(window.SetInterval(*interval), fill.Fill{Type: fill.FillNull}).
    Find(&result).Error
```

也可以使用 `window.ParseDuration("5m")`。支持单位：`u` 微秒、`a` 毫秒、`s` 秒、`m` 分钟、`h` 小时、`d` 天、`w` 周、`n` 月、`y` 年。填充类型包括 `FillNone`、`FillValue`、`FillPrev`、`FillNull`、`FillLinear`、`FillNext`。

## SLIMIT

```go
import "github.com/thinkgos/tdengine-gorm/clause/slimit"

err := db.Table("stb_reading").
    Clauses(slimit.SLimit{Limit: 10, Offset: 20}).
    Find(&result).Error
```

## 数据类型映射

| GORM 类型 | TDengine 类型 |
| --- | --- |
| `bool` | `BOOL` |
| 整数 | `TINYINT`、`SMALLINT`、`INT`、`BIGINT` |
| `float32` | `FLOAT` |
| `float64` | `DOUBLE` |
| `string` | `NCHAR(size)` |
| `time.Time` | `TIMESTAMP` |
| `[]byte` | `BINARY(size)` |

## 限制

不支持 `AutoMigrate`、表结构变更、删除表/列/索引/约束、事务回滚、`SavePoint` 和 `RollbackTo`。请使用 TDengine 原生 DDL 或 `clause/create`。

## 示例和测试

```bash
go run ./example
TDENGINE_DSN='root:taosdata@ws(127.0.0.1:6141)/' go run ./example

go test ./clause/... ./utils/...
TDENGINE_TEST_DSN='root:taosdata@ws(127.0.0.1:6141)/' go test ./...
TDENGINE_TEST_DSN='root:taosdata@ws(127.0.0.1:6241)/' go test ./...
```

## 许可证

参见 [LICENSE](./LICENSE)。
