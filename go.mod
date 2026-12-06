module github.com/thinkgos/tdengine-gorm/v3

go 1.22

replace github.com/maczh/td-go/v3 v3.0.0 => ../td-go

require gorm.io/gorm v1.31.2

require (
	github.com/gorilla/websocket v1.5.3 // indirect
	github.com/jinzhu/inflection v1.0.0 // indirect
	github.com/jinzhu/now v1.1.5 // indirect
	github.com/maczh/td-go/v3 v3.0.0
	github.com/pierrec/lz4/v4 v4.1.34 // indirect
	golang.org/x/text v0.20.0 // indirect
)
