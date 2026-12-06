# tdengine-gorm

A TDengine dialect for [GORM](https://gorm.io/), supporting normal GORM queries and writes plus super tables, child tables, time windows, fill modes, and SLIMIT.

[中文文档](./README.md)

## Features

- Implements `gorm.Dialector` for `gorm.Open`.
- Uses `github.com/maczh/td-go/driver` and the taosadapter WebSocket SQL interface.
- Provides `CREATE STABLE`, `USING`, `WINDOW`, `FILL`, and `SLIMIT`.
- Disables GORM default/nested transactions and foreign-key migration behavior.

## Compatibility

| Component | Version |
| --- | --- |
| Go | 1.22+ |
| GORM | v1.31.2 |
| td-go | v1.0.0 |
| TDengine 3.3.x | Verified |
| TDengine 3.4.x | Verified |

TDengine 2.6 exposes SQL WebSocket at `/rest/ws`, while `td-go/driver v1.0.0` uses `/ws`. The current `database/sql` driver therefore cannot connect directly to TDengine 2.6. This requires a configurable WebSocket path in td-go or a dedicated 2.6 driver.

## Installation

```bash
go get github.com/thinkgos/tdengine-gorm
```

## Connecting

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

The default driver name is `tdengine`:

```go
tdengine.DefaultDriverName
```

An existing `gorm.ConnPool` can be supplied with `Dialect.Conn`.

### DSN format

```text
[user[:password]@]ws(host:port[,host:port])/database[?parameter=value]
```

Examples:

```text
root:taosdata@ws(127.0.0.1:6041)/gorm_test
root:taosdata@ws(adapter-1:6041,adapter-2:6041)/gorm_test
root:taosdata@wss(tdengine.example.com:6041)/gorm_test?skipVerify=true
```

td-go supports user, password, database, timeout, TLS, reconnect, and token parameters. The legacy driver-go parameters `loc`, `enableCompression`, `chanLength`, and `serverVersion` are not supported; use `timezone` for timezone configuration.

## Basic CRUD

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

TDengine does not provide traditional transaction rollback. This dialect rejects `SavePoint` and `RollbackTo` and disables GORM's default transaction wrapper.

## Super tables and child tables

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

Create a child table:

```go
table := create.NewCTableBuilder("reading_device_1").
    IfNotExists().
    BuildWithSTable("stb_reading", map[string]any{"device": "device-1"})

err := db.Clauses(create.NewCreateTable(table)).
    Create(map[string]any{}).Error
```

Create a child table while inserting:

```go
import "github.com/thinkgos/tdengine-gorm/clause/using"

err := db.Table("reading_device_2").
    Clauses(using.SetUsing("stb_reading", map[string]any{"device": "device-2"})).
    Create(map[string]any{"ts": time.Now(), "value": 12.5}).Error
```

## Windows and fill modes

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

Durations can also be parsed with `window.ParseDuration("5m")`. Units are `u` microseconds, `a` milliseconds, `s` seconds, `m` minutes, `h` hours, `d` days, `w` weeks, `n` months, and `y` years. Fill modes include `FillNone`, `FillValue`, `FillPrev`, `FillNull`, `FillLinear`, and `FillNext`.

## SLIMIT

```go
import "github.com/thinkgos/tdengine-gorm/clause/slimit"

err := db.Table("stb_reading").
    Clauses(slimit.SLimit{Limit: 10, Offset: 20}).
    Find(&result).Error
```

## Type mapping

| GORM type | TDengine type |
| --- | --- |
| `bool` | `BOOL` |
| integers | `TINYINT`, `SMALLINT`, `INT`, `BIGINT` |
| `float32` | `FLOAT` |
| `float64` | `DOUBLE` |
| `string` | `NCHAR(size)` |
| `time.Time` | `TIMESTAMP` |
| `[]byte` | `BINARY(size)` |

## Limitations

The dialect does not support `AutoMigrate`, schema changes, dropping tables/columns/indexes/constraints, transaction rollback, `SavePoint`, or `RollbackTo`. Use native TDengine DDL or `clause/create`.

## Example and tests

```bash
go run ./example
TDENGINE_DSN='root:taosdata@ws(127.0.0.1:6141)/' go run ./example

go test ./clause/... ./utils/...
TDENGINE_TEST_DSN='root:taosdata@ws(127.0.0.1:6141)/' go test ./...
TDENGINE_TEST_DSN='root:taosdata@ws(127.0.0.1:6241)/' go test ./...
```

## License

See [LICENSE](./LICENSE).
