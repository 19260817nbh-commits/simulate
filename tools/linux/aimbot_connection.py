#!/usr/bin/env python3
"""Build the program selected in the simulator's connection settings."""
import argparse
import json
import os
from pathlib import Path
import shlex
import signal
import subprocess
import time

ROOT = Path(__file__).resolve().parents[3]
DEFAULTS = {
    'project_dir': 'JNU_vision_26_OrinNX',
    'program': 'build_sim/sim_mpc',
    'config': 'configs/sim.yaml',
    'build_command': 'bash "$AIMBOT_BUILD_SCRIPT"',
    'debug_draw': False,
}


def resolve(value, base):
    if not value:
        return None
    result = Path(value).expanduser()
    return (result if result.is_absolute() else base / result).resolve()


def load(path):
    settings = dict(DEFAULTS)
    if path.exists():
        value = json.loads(path.read_text())
        if not isinstance(value, dict):
            raise ValueError('连接配置必须是 JSON 对象。')
        settings.update(value)
    for key in ['project_dir', 'program', 'config', 'build_command']:
        if not isinstance(settings[key], str):
            raise ValueError('连接配置字段必须是文本：' + key)
    if not isinstance(settings['debug_draw'], bool):
        raise ValueError('debug_draw 必须是 true 或 false')
    repo = resolve(settings['project_dir'].strip(), ROOT)
    if repo is None or not repo.is_dir():
        raise ValueError('代码目录不存在：' + str(repo))
    program = resolve(settings['program'].strip(), repo)
    config = resolve(settings['config'].strip(), repo)
    if program is None:
        raise ValueError('请选择要连接的程序。')
    if config is not None and not config.is_file():
        raise ValueError('配置文件不存在：' + str(config))
    return settings, repo, program, config


def validate_program(program):
    if not program.is_file():
        raise ValueError('程序不存在：' + str(program))
    if program.suffix != '.py' and not os.access(program, os.X_OK):
        raise ValueError('程序没有执行权限；请执行 chmod +x ' + shlex.quote(str(program)))


def publish(path, status):
    if path is None:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix('.tmp')
    temporary.write_text(json.dumps(status, ensure_ascii=False, indent=2) + '\n')
    temporary.replace(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--settings', type=Path, default=Path(os.environ.get('AIMBOT_SETTINGS', ROOT / 'aimbot_connection.json')))
    parser.add_argument('--status-file', type=Path)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    status = {'phase': 'building', 'pid': os.getpid()}
    child = None
    cancelled = False

    def stop(*_):
        nonlocal cancelled
        cancelled = True

    for sig in [signal.SIGINT, signal.SIGTERM]:
        signal.signal(sig, stop)
    try:
        settings, repo, program, config = load(args.settings)
        print('代码目录：', repo, '\n连接程序：', program, '\n视觉配置：', config or '(none)', flush=True)
        if not args.check and settings['build_command'].strip():
            status.update(log_path=str(args.status_file.with_suffix('.log')) if args.status_file else '')
            publish(args.status_file, status)
            env = os.environ.copy()
            env.update(SIM_ROOT=str(ROOT), JNU_REPO=str(repo))
            script = 'source ' + shlex.quote(str(Path(__file__).with_name('env.sh'))) + '\n' + settings['build_command']
            log = args.status_file.with_suffix('.log').open('w') if args.status_file else None
            try:
                child = subprocess.Popen(['bash', '-e', '-o', 'pipefail', '-c', script], cwd=repo, env=env,
                                         stdout=log, stderr=subprocess.STDOUT if log else None,
                                         start_new_session=True)
                while child.poll() is None:
                    if cancelled:
                        os.killpg(child.pid, signal.SIGTERM)
                        try:
                            child.wait(timeout=3)
                        except subprocess.TimeoutExpired:
                            os.killpg(child.pid, signal.SIGKILL)
                            child.wait()
                        raise ValueError('已取消构建。')
                    time.sleep(0.1)
                if child.returncode:
                    raise ValueError('构建失败，退出码：' + str(child.returncode))
            finally:
                if log:
                    log.close()
        if cancelled:
            raise ValueError('已取消构建。')
        validate_program(program)
        status.update(phase='done', message='程序已就绪。')
        print('程序已就绪。', flush=True)
        publish(args.status_file, status)
        return 0
    except Exception as error:
        status.update(phase='failed', message=str(error))
        publish(args.status_file, status)
        print(str(error), flush=True)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
