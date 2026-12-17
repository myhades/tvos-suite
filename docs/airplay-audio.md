# LG eARC 与 AirPlay 同播

目标是在保留 Sony 回音壁 eARC 输出的同时，将电视音频送到 HomePod，并让两边实际出声的时间与画面一致。

## 已确认

- LG C5 的 `luna://com.webos.service.audio/tv/getArcAvSyncTime` 接受空参数和可选的 `subscribe`。固件中有 `pipelineId`、`audioLatencyTime`、`videoLatencyTime` 和 `audioDelayValue`。电视待机、Sony 关闭时实际返回错误 19（`ArcAvSyncTime Values Not Received`）。需要在 eARC 活跃时读取，并用实测校验系统上报的含义。
- ALSA 的 LGSIC 卡提供 `MixerCapture`（当前为 `hw:1,2`）和 `SoundEngineCapture`（`hw:1,3`）。两者是候选采集点，启动器 PCM 测试结果见下文，其他输入源和直通待测。应按设备名定位，避免依赖卡号或误用麦克风设备。
- LG 用于数字音频的 `avSyncSpdif` 按输入源保存。固件描述范围为 −100 到 60，步长为 1，本机 PCM 实测每档约 5 ms，位于采集分流之后。音频服务的 `setOffsetDelay` 未发现明确的输出设备参数。
- Sony 官方支持在部分回音壁的 BRAVIA Connect 中手动控制 A/V Sync。若本机支持且能自动写入和恢复，优先在回音壁端延时，这样新增缓冲位于 PCM 分流之后。[Sony 说明](https://www.sony.com/electronics/support/articles/00249832)
- LG 固件有视频 scaler 的 `setFrameDelay`，需要验证对实际画面和各输入源的效果。`setVideoLatencyTime` 则把视频延迟报告给音频同步逻辑。用它同步时要留意系统对 eARC 的自动补偿，防止把延迟加两次。

## 计划

1. 在电视音频路径延时之前复制 PCM，保留采集时间戳；正常 eARC 继续输出。由 LG 本机进程直接发送给 HomePod，不经电脑或其他主机转发。
2. 用带闪白的脉冲音，在同一时间基准上记录 PCM、Sony 实际出声、HomePod 实际出声和电视画面。对 Sony 加一档延迟再测，验证采集没有等量后移，并确认 LG 会不会自动重新补偿。
3. 以三条链路中最迟的实际到达时间为目标，各自补差。单独试内置应用和 HDMI，以及 eARC 直通、PCM 和不同画面模式，确认可调范围。若画面追不上 AirPlay，保留音频同播作为独立能力，不能承诺全局口型同步。
4. 确认方案后再接控制中心的音频输出列表。只在桥接活动时应用额外延迟，会话结束或失败时恢复用户原值。

待机探测期间没有改动电视或回音壁设置。


## LG C5 直连验证（2026-12-15）

电视端运行 components/airplay/airplay.py，默认直接通过 mDNS 查找 RAOP 接收端，--list 只列出设备。airplay_tv.py 使用系统 python3 执行本机采集和音频选择请求，--data 指定状态与套接字目录。两个进程间通过本地管道通信，只有 LG 和接收端之间传输网络音频。安装组件后，电视唤醒时在后台发现设备，待机时停止。不增加开机服务。

C5 的系统 Python 3.12 是 32 位，内核支持 AArch64。实测发送端使用临时独立的 CPython 3.12.12 aarch64 GNU 运行时、libgcc_s.so.1、pyatv 0.18.0 和 srptools 1.0.1。由 /usr/lib64/ld-linux-aarch64.so.1 指定运行时库路径，未修改系统库。部署使用 /mnt/lg/appstore/tvos-suite-airplay，系统 Python 仅负责 ALSA 采集与本机控制。

- CEC 音量 30，系统主音量 92，实际最低非零档为 2。启动器经 PulseAudio 播放低电平短测试信号，系统静音前后 MixerCapture 均可读到信号。
- 必须请求 48 kHz 双声道 S32_LE，再转换为 S16_LE。请求 16 位时设备仍给出 32 位帧，产生两倍数据率。通过左声道单独输入验证，修正后 600 块间隔约 11.98 秒，每块 20 ms。
- 餐厅 HomePod 直连建流，切换本机静音与恢复时远端会话持续，取消后停止采集。测试发送前额外衰减 20 dB。未测实际扬声器出声时间、多个远端时钟同步或视频补偿。
- 亮屏、external_arc、启动器测试音期间 getArcAvSyncTime 仍返回错误 19。SoundEngineCapture 在待机时读取报 I/O 错误。未验证 HDMI 或媒体应用直通。

## 视频与延迟复测

LG 浏览器播放本地 12 秒 H.264/AAC 测试片，含间隔 1 秒的短噪声。首次出现 ADEC/VDEC 但 MixerCapture 为零、ARC 接口错误 19。再亮屏后多条新管线有数据，故需等有效报告并按 pipelineId 区分，不能把错误或上条管线残值当成当前延迟。

- 同一管线 avSyncSpdif 0 → 10 → 0 对应 audioDelayValue 43 → 93 → 43。另一条管线 0 → 30 → 0 对应 43 → 193 → 43。audioLatencyTime 为 −2，videoLatencyTime 为 91。每档增加 5 个报告单位，未做声学标定。
- 第二次调整时采集脉冲位置（毫秒）为 843、1846、2848、3851、4853、5856、6859、7840、8843、9846。未见同幅度延迟阶跃。仅适用于本次 PCM 路径。
- LG 直连 HomePod，实测读取接收端初始音量，测试前置 1%，回读 −29.7 dB，结束后 −22.5 dB（25%）。发送端默认时钟偏置 66150/44100 = 1.5 秒，不等于实测出声延迟。未实现自动同步。

## 现场校准

在开发电脑的仓库内运行以下命令。读取状态不会创建会话。切换偏置和缓冲后重新勾选接收端。ARC 步数对正在同播的会话生效，退出后恢复，默认 0。预设不会改变 ARC 步数。

```sh
python components/airplay/tune-lg.py
python components/airplay/tune-lg.py --preset live
python components/airplay/tune-lg.py --preset fast
python components/airplay/tune-lg.py --latency-ms 300 --buffer-ms 40
python components/airplay/tune-lg.py --arc-steps 10
python components/airplay/tune-lg.py --reset
```

| 预设 | 时钟偏置 ms | 首包缓冲目标 ms |
| --- | ---: | ---: |
| live（C5 自动补偿） | 110 | 40 |
| fast | 250 | 24 |
| normal（默认） | 350 | 40 |
| stable | 500 | 80 |
| original（旧偏置） | 1500 | 120 |

偏置范围 100–2000 ms。AirPlay 2 实时 PCM 的协商下限设为 4410/44100 秒，实际播放由接收端决定。首包缓冲可设 20–200 ms。逐个接收端查看 queued_ms、underflows 和 dropped_frames。发送端直接把 48 kHz PCM 重采样并转网络字节序。各接收端独立定时，未做跨设备时钟漂移校正。

1. 先用单独 HomePod 确认有声、无断续。缺帧计数增长先增加缓冲，接收端不出声改 stable 或 original。
2. 回音壁同播，在固定座位比较两声先后。回音壁先响时增加 ARC 步数，先每次 10 步，接近后每次 1 步。反向时先减 ARC，再增加 AirPlay 偏置。ARC 仅在同步开启、旁路关闭、当前输出为 ARC 时尝试写入，最多 60 步，最终值也限制为 60。检查实际读回。
3. 最后再比较画面。LG 的 requestVideoDelay 需要订阅并提供 mode=start。未采用全局 setFrameDelay。两路声音同步不代表口型同步。测试结束前停播，再恢复各端音量。

## 早期低电平声学试验

WoV PDM Mic 48 kHz 双声道采集，16 位结果接近零，32 位有连续数据。只在内存中计算匹配峰值，不保存录音。Sony 和餐厅 HomePod 测试音量均为 10，固定低电平，未因相关性不足而提音量。

Sony 单独播放时一侧通道两组平均峰都在采集开始后约 912 ms，包含测试等待时间，不能用作设备延迟。双路和 HomePod 单独测试均未确认可靠的第二路声学到达时间。350/40 ms 和 1500/120 ms 两组发送均观察到六个输入脉冲，欠载分别为 4 和 1（包括起播阶段），未丢帧。未调整补偿。下一步优先在听音位置用外部麦克风交叉验证，并分开统计预热及稳态欠载。

## C5 与餐厅 HomePod 实测

用 live 预设开启自动补偿，其余预设保留手动控制。标定使用机身 WoV PDM Mic，16 kHz、双声道、S24_LE、每周期 256 帧、缓冲 8192 帧。正常同播不使用麦克风。用六个间隔不等的扫频脉冲取得 HomePod 独播模板，再从同播录音估计两路到达时间。内置扬声器靠近麦克风，分析时先减去它的独播模板。

- 取 AirPlay 2 SETUP 返回的 arrivalToRenderLatencyMs，本机为 87 ms。此项只覆盖接收端的一部分延迟。每个接收端对最近 240 包的队列深度取中位数，变化至少 8 ms 才更新。
- 接收端 87 ms、稳定队列 75 ms、发送时钟偏置 110 ms 时，回音壁增加 105 ms，电视扬声器增加 245 ms。另加接收端报告与队列各自相对基准的差值。每档约 5 ms，最高 60 档。只对当前输出加延时，切换输出、关闭本地同播或断开后恢复。手动指定的非零 arc_steps 优先。
- 只有 live 参数且收到有效报告才自动补偿。其他机型尚未做声学标定。多接收端采用有报告者中的最大估计值，各接收端仍有独立时钟。支持的视频输出会跟随实际音频补偿。

## C5 视频补偿

airplay_video.py 与 airplay_tv.py、airplay_timing.py 一起部署。只支持能确认归属的单路 Starfish 主画面 VDEC 输出，包括 Kodi 应用内的 Starfish 渲染器。通过 LG 的 VO 时间偏移控制调整当前视频实例，读取 /proc/lxvo 的原值，使用短时设备句柄完成写入。无对应接口、多个输出、HDMI 和不能确认归属的播放器跳过。播放器重设为原值时最多重试三次，遇到其他偏移值就停止干预。退出同播时只恢复本次控制的偏移。

本地同播使用实际增加的音频档数乘以 5 ms。只播 AirPlay 时保留原本的输出路径作为估计基准。运行 python components/airplay/tune-lg.py 可查看请求的补偿量和当前 VO 偏移。不要把 VO 原有的 400 ms 算作新增延迟。

LG 浏览器 30 fps H.264 静音测试片，比较主视频 PTS 与单调时钟的变化。内置扬声器同播目标 230 ms，稳定后测得 230.1 ms。回音壁同播目标 75 ms，测得 70–73.5 ms。仅 HomePod 目标 100 ms，测得 98.5 ms。重新启用回音壁目标 100 ms，测得 96 ms。断开后偏移回到 400 ms，实测相对基线 −1.5 ms。恢复时视频需追赶时间线，两次测试分别跳过 7 帧和 3 帧。这些测量只覆盖呈现时间戳，没有测量面板发光到实际出声的绝对差值。

### Kodi 21.90.902

在 C5 上通过 Kodi 本机 JSON-RPC 播放临时 HTTP 测试片（1080p、23.976 fps、H.264/AAC）。Kodi 的 Player.SetAudioDelay 虽可回读 ±250 ms，混音输出脉冲与视频 PTS 的间距并未跟随变化，已恢复原值。改为验证应用 ID、kodi-webos 进程和视频输出设备号，支持 Kodi 沙盒内的 VO。

同播新增偏移 210 ms 时实测画面后移 205 ms，Sony ARC 新增 80 ms 时实测 80–82 ms。切换至 100 ms 后实测约 81–84 ms，差约半帧。断开后分别跳过 6 帧和 2 帧。未验证 PKC、音频直通或受保护内容。

### Netflix 2.0.4

C5 实测 Netflix 的独立 VO，1080p、23.976 fps。按应用标识、进程名、设备路径和设备号识别。此实例的原始偏移为 100 ms。电视静音，以 HomePod 前次测量参数运行两轮补偿，未转发节目音频。目标增加 110 和 245 ms 时，驱动偏移分别为 210 和 345 ms，PTS 相对单调时钟的变化范围为 87–141 和 207–247 ms。每次恢复到 100 ms 时跳过 6 帧。只验证呈现时间线，未测此内容的实际声画差。

## 2026-12-15 · C5 连续播放与输出切换

启动器运行时在后台发现 RAOP 设备。只缓存发现结果，选择接收端后才启动 MixerCapture。系统屏保允许继续同播和重连，电视待机时结束发送。最近诊断记录位于电视的 `/tmp/tvos-suite-app-frames/airplay.log`，只记时序、输出及队列指标，不含录音。

Spotify 在这台 C5 上占用前台 PCMMC 混音端口。播放期间即使 avSyncSpeaker 或 avSyncSpdif 成功回读，实际 DSP 延迟仍可能为零。仅在前台资源集合恰为 PCMMC 时，从 DSP1 的输出连接图匹配唯一的扬声器或 ARC 控制器，用其 delay 属性应用补偿。读取原始延迟，只恢复本次控制过且仍匹配的值。不得持久化或跨切换复用 DSP 实例编号。含视频的管线沿用设置和 VO 路径。

实机验证过同播中加入和移除餐厅 HomePod、关闭与恢复本地输出、扬声器与 Sony 回音壁互切。补偿从当前接收端的报告和队列估算，DSP 回读只说明输出延迟已经写入，并不能证明听音位置同步。MixerCapture 在一轮约 101 秒测试中平均交付约 47500 帧/秒，标称为 48000 帧/秒。发送端根据消费时的队列中位数微调重采样比，避免持续亏空。不能把该次测得的采集速率硬编码为其他设备的默认值。
