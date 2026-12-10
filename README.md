# RoboMaster Aim Lab

RoboMaster 自瞄仿真：相机图像、云台控制、目标运动与命中统计。可在现有界面中选择、构建和连接自己的视觉程序。

## Ubuntu 启动

推荐目录结构：

```text
~/sim_ws/
├── rm_aim_sim/                 # 本仓库 simulate
├── JNU_vision_26_OrinNX/       # 配套视觉仓库 shark
├── .deps/                     # 本机依赖，不提交 Git
└── aimbot_connection.json      # 界面保存的本机连接设置
```

首次下载：

```bash
mkdir -p ~/sim_ws
cd ~/sim_ws
git clone https://github.com/19260817nbh-commits/simulate.git rm_aim_sim
git clone https://github.com/19260817nbh-commits/shark.git JNU_vision_26_OrinNX
```

依赖准备见 [Ubuntu 安装与排错](LINUX-SETUP.md)。在本仓库目录启动：

```bash
cd ~/sim_ws/rm_aim_sim
FIRE=0 bash ./run_ubuntu.sh  # 检测、跟踪与瞄准，初始关闭自动发射
```

需要算法自动发射时，将 `FIRE=0` 改为 `FIRE=1`。脚本会配置 CMake 并增量编译所选程序。

## 连接自己的代码

在右侧 **连接设置** 中选择代码目录、启动程序和配置文件，点击 **保存并连接**。
需要编译时点击 **构建并连接**；构建命令、检测窗口及日志在 **构建与调试** 中。
设置保存到工作区的 `aimbot_connection.json`，下次启动自动读取。模板见 [连接配置示例](aimbot_connection.example.json)。

代码目录的相对路径以工作区为基准；程序和配置的相对路径以代码目录为基准。
程序须实现 `rm_aim_sim/2` 接口，并支持配置路径、`--channel` 和 `--no-fire`。
硬件专用 main 需要先添加仿真适配；Python 客户端可选择 `.py` 文件。

## 窗口控制

| 控制         | 作用                                             |
| ------------ | ------------------------------------------------ |
| 左侧训练设置 | 选择目标、阵营、距离、旋转、平移、装甲姿态与血量 |
| 连接程序     | 启动或停止所选视觉客户端                         |
| 瞄准跟随     | 开关外部程序对云台的控制                         |
| 手动发射     | 按住 Space 或右侧“按住发射”射击，松开停火        |
| 自动发射     | 根据跟踪状态和瞄准误差自动开火                   |
| 持续连发     | 在有效目标和瞄准控制下持续射击                   |
| 高级控制     | 调整自动开火允许的误差门限，默认 1.5°            |
| P / R / V    | 暂停、重置目标与统计、切换视角                   |

F 跟踪用于本地内置辅助；Space 发射也可在外部自瞄连接后使用，云台继续由视觉程序瞄准。
停止整套程序：启动终端按 **Ctrl+C** 或关闭仿真窗口。

## 独立调试

只启动图形仿真并打开 IPC：

```bash
bash ./run.sh -- --remote
```

另一个终端运行已编译的视觉程序：

```bash
cd ~/sim_ws/rm_aim_sim
source tools/linux/env.sh
cd ../JNU_vision_26_OrinNX
./build_sim/sim_mpc configs/sim.yaml --no-fire --debug-draw
```

同通道只运行一个视觉客户端；手动启动时关闭界面的“连接程序”。
`--debug-draw` 只打开检测角点窗口，不代表禁射。界面发射模式可在运行中覆盖初始设置。
UI 启动的客户端日志在 `/tmp/sim_mpc_<channel>.log`，默认通道为 `default`。

## 验证与边界

```bash
./run.sh --headless --script res://tests/run_tests.gd
./run.sh --headless --script res://tests/rotation_function_tests.gd
python3 tools/linux/tests/test_aimbot_connection.py
```

图形闭环测试 `tests/aimbot_connection_ui.gd` 需要图形会话、已编译的视觉程序和测试配置。
相机图像仅在图形模式提供；`--headless` 适合核心逻辑测试。
共享内存接口仅支持 Linux 同机同用户。仿真命中率不等于实车性能。

许可证：[MIT](LICENSE)；素材来源与授权见 [第三方声明](THIRD_PARTY_NOTICES.md)。
