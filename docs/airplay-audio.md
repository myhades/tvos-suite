# LG eARC 与 AirPlay 同播

目标是在保留 Sony 回音壁 eARC 输出的同时，将电视音频送到 HomePod，并让两边实际出声的时间与画面一致。

## 已确认

- LG C5 的 `luna://com.webos.service.audio/tv/getArcAvSyncTime` 接受空参数和可选的 `subscribe`。固件中有 `pipelineId`、`audioLatencyTime`、`videoLatencyTime` 和 `audioDelayValue`。电视待机、Sony 关闭时实际返回错误 19（`ArcAvSyncTime Values Not Received`）。需要在 eARC 活跃时读取，并用实测校验系统上报的含义。
- ALSA 的 LGSIC 卡提供 `MixerCapture`（当前为 `hw:1,2`）和 `SoundEngineCapture`（`hw:1,3`）。两者是候选采集点，尚未验证在 eARC、直通和不同输入源下能获得什么信号。应按设备名定位，避免依赖卡号或误用麦克风设备。
- LG 用于数字音频的 `avSyncSpdif` 按输入源保存。固件描述范围为 −100 到 60，步长为 1，实际单位与作用位置未验证。音频服务的 `setOffsetDelay` 未发现明确的输出设备参数。
- Sony 官方支持在部分回音壁的 BRAVIA Connect 中手动控制 A/V Sync。若本机支持且能自动写入和恢复，优先在回音壁端延时，这样新增缓冲位于 PCM 分流之后。[Sony 说明](https://www.sony.com/electronics/support/articles/00249832)
- LG 固件有视频 scaler 的 `setFrameDelay`，需要验证对实际画面和各输入源的效果。`setVideoLatencyTime` 则把视频延迟报告给音频同步逻辑。用它同步时要留意系统对 eARC 的自动补偿，防止把延迟加两次。

## 计划

1. 在电视音频路径延时之前复制 PCM，保留采集时间戳；正常 eARC 继续输出。将 PCM 送到本地桥接进程，再按 AirPlay 会话时钟发送给 HomePod。
2. 用带闪白的脉冲音，在同一时间基准上记录 PCM、Sony 实际出声、HomePod 实际出声和电视画面。对 Sony 加一档延迟再测，验证采集没有等量后移，并确认 LG 会不会自动重新补偿。
3. 以三条链路中最迟的实际到达时间为目标，各自补差。单独试内置应用和 HDMI，以及 eARC 直通、PCM 和不同画面模式，确认可调范围。若画面追不上 AirPlay，保留音频同播作为独立能力，不能承诺全局口型同步。
4. 确认方案后再接控制中心的音频输出列表。只在桥接活动时应用额外延迟，会话结束或失败时恢复用户原值。

待机探测期间没有改动电视或回音壁设置。
