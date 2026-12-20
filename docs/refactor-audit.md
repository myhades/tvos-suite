# 启动器模块边界

| 职责 | 入口 | 约束 |
|---|---|---|
| 前台与覆盖窗口 | [OverlayCoordinator.qml](../app/platform/webos/OverlayCoordinator.qml) | 主窗口收到焦点后核对实际前台卡片。应用交接结束时丢弃旧查询。 |
| 输入分发 | [InputRouter.qml](../app/home/InputRouter.qml) | 在同一处决定通知、屏保、画中画、控制中心及最近任务的按下与松开事件归属。 |
| 媒体和摄像头 | [MediaSession.qml](../app/home/MediaSession.qml)、[CameraSession.qml](../app/camera/CameraSession.qml) | 媒体命令跟随会话，摄像头解码器由单路、多路和画中画共用。 |
| 维护 | [MaintenanceController.qml](../app/settings/MaintenanceController.qml) | 负责维护请求、设备电源操作及重启超时。 |
| 桌面预览 | [PreviewAdapter.qml](../tools/preview/PreviewAdapter.qml) | 样例摄像头、图标刷新与隐私开关模拟仅在预览注入。 |
| 遥控器 | [RemoteInput.qml](../app/home/RemoteInput.qml)、[remote.py](../app/platform/webos/shell/remote.py) | 仅显式开启后接管。预览和实机共享配置格式。 |
| 后台事件 | [Home Core](../app/platform/webos/shell/home.py)、[Shell](../app/platform/webos/shell/service.py) | Home Core 负责接管和预热。Shell 负责窗口采样、屏保和交互。两者使用[共用订阅管理](../app/platform/webos/luna.py)。 |
| 服务与更新 | [部署清单](../tools/device/lifecycle.py)、[维护调度](../app/platform/webos/maintenance/scheduler.py) | 常驻服务按清单生成启动脚本。夜间检查和待机安装独立于主页选择。 |
| 本地接口 | [launcher_service.py](../app/platform/webos/launcher_service.py) | 首帧确认和维护不依赖 HA 初始化。HA 负责配对、实体和通知，发现与摄像头由各自模块负责。 |
| 屏保硬解 | [webos_plane.py](../app/screensaver/snoopy/webos_plane.py) | 共享显示时钟、视频窗口、首帧与退场采样。各场景负责编排和辅助图层。 |
| AirPlay | [airplay_state.py](../app/platform/webos/maintenance/airplay_state.py) | 设置与音频服务共用安装状态。完整组件通过组件管理器安装，调试时可单独替换已托管组件的适配器。 |

## 回归检查

- 新装和重置后检查两个按键接管、音量条和指针设置。已有用户选择应保留。
- 分别验证 HA 未配对、无法初始化及正常连接时的本地接口。
- 检查外部应用、控制中心及屏保交接时的焦点和首帧。实机验收需覆盖 LG 视频层与遥控器输入。
- 检查完整运行包及后台服务目录都包含新增模块。
