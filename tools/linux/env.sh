#!/usr/bin/env bash
# Resolve dependencies relative to this workspace, with system installs as fallback.
AIMBOT_HELPER_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SIM_PROJECT_DIR=${SIM_PROJECT_DIR:-$(cd -- "$AIMBOT_HELPER_DIR/../.." && pwd)}
SIM_ROOT=${SIM_ROOT:-$(dirname "$SIM_PROJECT_DIR")}
export AIMBOT_BUILD_SCRIPT="$AIMBOT_HELPER_DIR/build_sim.sh"
export SIM_PROJECT_DIR
JNU_REPO=${JNU_REPO:-$SIM_ROOT/JNU_vision_26_OrinNX}
SIM_DEPS=${SIM_DEPS:-$SIM_ROOT/.deps}
if [[ -z "${CUDA_HOME:-}" ]]; then
  if [[ -x "$SIM_DEPS/usr/local/cuda-12.8/bin/nvcc" ]]; then
    CUDA_HOME="$SIM_DEPS/usr/local/cuda-12.8"
  else
    CUDA_HOME=/usr/local/cuda-12.8
  fi
fi
CUDACXX=${CUDACXX:-$CUDA_HOME/bin/nvcc}
GODOT_BIN=${GODOT_BIN:-$SIM_PROJECT_DIR/.tools/godot}
if [[ -z "${OpenVINO_DIR:-}" ]]; then
  if [[ -f "$SIM_DEPS/openvino/runtime/cmake/OpenVINOConfig.cmake" ]]; then
    OpenVINO_DIR="$SIM_DEPS/openvino/runtime/cmake"
  else
    OpenVINO_DIR=/opt/intel/openvino_2024.6.0/runtime/cmake
  fi
fi
export SIM_ROOT JNU_REPO SIM_DEPS CUDA_HOME CUDACXX GODOT_BIN OpenVINO_DIR
export CUDAToolkit_ROOT="$CUDA_HOME"
export PATH="$CUDA_HOME/bin:$PATH"
export LD_LIBRARY_PATH="$SIM_DEPS/usr/lib/x86_64-linux-gnu:$CUDA_HOME/lib64:$SIM_DEPS/openvino/runtime/lib/intel64:$SIM_DEPS/openvino/runtime/3rdparty/tbb/lib:/opt/tensorrt/lib:/opt/intel/openvino_2024.6.0/runtime/lib/intel64:/opt/intel/openvino_2024.6.0/runtime/3rdparty/tbb/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
