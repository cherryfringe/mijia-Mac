# 米家云端控制原型

这是 macOS 控制原型，当前只走米家云端，面向二维码登录后的米家账号设备：

- 不进行局域网发现，不读取本地 IP，不读取或保存设备 token；
- 登录成功后，主设备栏只显示当前米家账号返回的设备，名称直接保留账号名称；
- 登录成功后会自动逐台确认状态；设备栏直接显示“连接检查中”“在线”“无 MIoT 实例”或“云端失败”，不需要先点进某台设备才能知道结果；
- 对有型号的设备，按云端返回的型号读取公开 MIoT-Spec-V2 实例，动态决定真实的属性 `siid/piid`、值域和动作 `aiid`；
- 空调伴侣、插座、灯具和 Wi-Fi 音箱优先通过通用 MIoT 适配层读取状态和控制，控制命令仍经米家云端 `/app/v2/miotspec/prop/get`、`prop/set` 或 `action` 执行；
- MCN02 仍保留已核对的专用值域测试，避免模式、温度、风速之间发生字段串用；
- App 内置 released MIoT 型号目录，登录后优先从本地目录分析型号和属性；型号库由 script/update_miot_catalog.py 从官方实例清单更新，在线元数据仅作为回退；
- 型号分析会优先命中已核对的完整公开 MIoT URN（包括产品版本后缀），再使用通用候选规则；找不到该型号的公开 MIoT 实例，或云端属性/动作未公开时，设备仍可显示，但不会发送旧的本地、猜测或未经核对的命令；这类设备后续只能通过真实可用的本地 token、厂商专用云端接口，或 Home Assistant/Matter/HomeKit 等桥接方式另行适配；
- 刷新由用户手动触发，暂不启用 10 秒自动刷新；
- WidgetKit 小组件留到下一阶段。

### 更新内置 MIoT 型号库

型号库是公开的设备功能定义，不包含任何米家账号、密码、token 或设备状态。需要更新时运行：

    python3 script/update_miot_catalog.py

生成的 Resources/miot-catalog.json.zlib 会在构建时随 App 一起打包。App 会优先使用本地目录；本地目录没有该型号时，才尝试在线读取公开 MIoT 实例。

## 运行

```sh
./script/build_and_run.sh --verify
# 构建并安装到 /Applications，同时把旧版本移入废纸篓
./script/build_and_run.sh --install
```

登录窗口使用二维码免密方式：在 macOS 窗口显示二维码后，用米家 App 扫描并确认。二维码会话只保存在本次运行内，不写入账号密码；退出或重启后需要重新扫码登录。密码登录和本地 token 导入入口已停用，避免再次进入不稳定的旧链路。

### 没有 MIoT 实例的设备

米家账号能返回设备，不代表米家开放了该型号的 MIoT-Spec-V2 定义。当前版本会先检查已核对的公开型号映射，例如 `mijia.light.group3`、`miaomiaoce.sensor_ht.t1` 和 `yeelink.light.mbulb3`，并按真实的 `siid/piid`、值域读取状态；只有仍然找不到公开定义，或云端属性/动作未公开时，设备才会保留在账号设备栏中并标记为“无 MIoT 实例”。应用不会猜测 `siid/piid` 或动作接口；这类设备后续只能通过真实可用的本地 token、厂商专用云端接口，或 Home Assistant/Matter/HomeKit 等桥接方式另行适配。红外遥控器卡片本身也不等于一个可由本应用直接控制的红外网关。

在没有 Apple Team ID 的本地 ad-hoc 构建中，macOS 不会授权 App Group；构建脚本会自动让主应用和 Widget 使用 `~/Library/Application Support/MijiaLocal/widget-state.json`，文件只保存显示状态。若要使用正式 App Group，可在有 Apple 签名身份时设置 `MIJIA_TEAM_ID` 和 `MIJIA_CODESIGN_IDENTITY` 后重新安装。
