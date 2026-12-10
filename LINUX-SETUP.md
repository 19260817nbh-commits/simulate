# Ubuntu 安装与排错

## 系统依赖

Ubuntu 22.04 / 24.04 x86_64，NVIDIA GPU 和兼容驱动。系统开发包需要管理员权限：

```bash
sudo apt-get update
sudo apt-get install -y \
  build-essential cmake pkg-config curl ca-certificates python3-apt python3-venv \
  libopencv-dev libeigen3-dev libfmt-dev libspdlog-dev \
  libyaml-cpp-dev libusb-1.0-0-dev nlohmann-json3-dev
```

## 本地运行依赖

在 `~/sim_ws/rm_aim_sim` 执行：

```bash
/usr/bin/python3 tools/linux/install_gpu_deps.py
python3 tools/setup_godot.py
./run.sh --headless --editor --import --quit
FIRE=0 bash ./run_ubuntu.sh
```

CUDA、TensorRT 和 OpenVINO 解压到工作区 `.deps`，Godot 在本仓库 `.tools/godot`。
本地安装不修改系统显卡驱动，下载解压需要至少 8 GiB 空间。
这些目录运行时需要保留。编译和运行不需要 sudo。

## 排错

| 现象                     | 处理                                                  |
| ------------------------ | ----------------------------------------------------- |
| `run: command not found` | 用 `bash ./run_ubuntu.sh` 执行脚本                    |
| 找不到 nvcc              | 恢复 `.deps`；自定义安装可设置 CUDA_HOME              |
| 找不到 Makefile          | 上次 CMake 未完成，修复依赖后直接重试启动脚本         |
| 找不到 Godot             | 运行安装脚本，或设置 GODOT_BIN 为可执行文件的绝对路径 |
| ROS2 not found           | 仿真不需要 ROS2，可继续                               |
| 找不到共享库             | 手动启动客户端前加载 `tools/linux/env.sh`             |
| 通道占用                 | 关闭该通道旧客户端或旧仿真，不删除活动锁              |
| 程序退出                 | 查看 `/tmp/sim_mpc_default.log` 与界面构建日志        |

设置、启动和射击控制见 [README](README.md)。
