### 更新说明 (v1.6.1)

- **遥测开关默认关闭**：`/api/config/basic` 解析与 `TelemetryReporter` 默认将 `analyticsEnabled` 置为 `false`，仅在服务端明确启用时上报统计事件，避免未开启遥测或初始化前产生无效请求。
