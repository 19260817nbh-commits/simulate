#!/usr/bin/env bash
# Reconfigure before incremental builds, including recovery from a failed configure.
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/env.sh"
REPO="$JNU_REPO"
BUILD_DIR="${BUILD_DIR:-$REPO/build_sim}"
[[ "$BUILD_DIR" = /* ]] || BUILD_DIR="$REPO/$BUILD_DIR"
[[ -f "$REPO/CMakeLists.txt" ]] || { echo "Repository missing: $REPO" >&2; exit 1; }
[[ -x "$CUDACXX" ]] || {
  echo "CUDA compiler missing: $CUDACXX" >&2
  echo "Install local dependencies: /usr/bin/python3 $SIM_ROOT/tools/linux/install_gpu_deps.py" >&2
  exit 1
}
CUDA_ARCHITECTURES="${CUDA_ARCHITECTURES:-$(nvidia-smi --query-gpu=compute_cap --format=csv,noheader 2>/dev/null | head -n 1 | tr -d '. ')}"
[[ "$CUDA_ARCHITECTURES" =~ ^[0-9]+$ ]] || { echo "Set CUDA_ARCHITECTURES for your GPU." >&2; exit 1; }
cmake -S "$REPO" -B "$BUILD_DIR"   -DCMAKE_BUILD_TYPE="${BUILD_TYPE:-Release}"   -DSIMULATION_ONLY=ON   -DCMAKE_EXPORT_COMPILE_COMMANDS=ON   -DCMAKE_CUDA_COMPILER="$CUDACXX"   -DCUDAToolkit_ROOT="$CUDA_HOME"   -DCMAKE_CUDA_ARCHITECTURES="$CUDA_ARCHITECTURES"   -DCUDA_INCLUDE_DIR="$CUDA_HOME/include"   -DCUDA_CUDART_LIBRARY="$CUDA_HOME/lib64/libcudart.so"   -DOpenVINO_DIR="$OpenVINO_DIR"   -DCMAKE_PREFIX_PATH="$SIM_DEPS/usr;$OpenVINO_DIR"   -DCMAKE_LIBRARY_PATH="$SIM_DEPS/usr/lib/x86_64-linux-gnu;/opt/tensorrt/lib"   -DCMAKE_INCLUDE_PATH="$SIM_DEPS/usr/include/x86_64-linux-gnu;$SIM_DEPS/usr/include;/opt/tensorrt/include"
cmake --build "$BUILD_DIR" --target sim_mpc -j"${BUILD_JOBS:-2}"
printf '\nBuilt: %s/sim_mpc\n' "$BUILD_DIR"
