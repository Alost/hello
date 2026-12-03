#!/usr/bin/env bash

if [ -n "${BASH_SOURCE[0]:-}" ] && [ "${BASH_SOURCE[0]}" != "$0" ]; then
  from_source=1
else
  from_source=0
fi
is_direct_exec() {
  [ "${from_source:-0}" -eq 0 ]
}

if is_direct_exec; then
  set -euxo pipefail
fi

have() { command -v "$1" >/dev/null 2>&1; }
download() {
  local url="$1"
  if have curl; then
    curl -fsSL --retry 2 --connect-timeout 10 "$url" || return 1
  elif have wget; then
    wget -q --tries=2 --connect-timeout=10 --read-timeout=0 -O - "$url" || return 1
  elif have python3 || have python; then
    pybin=$(command -v python3 || command -v python)
    "$pybin" - "$url" <<'PY' || return 1
import sys, urllib.request, shutil
with urllib.request.urlopen(sys.argv[1]) as r:
    shutil.copyfileobj(r, sys.stdout.buffer)
PY
  elif have node; then
    node -e '
const url=process.argv[1];
const {Readable}=require("stream");
const {pipeline}=require("stream/promises");
fetch(url)
  .then(r=>{if(!r.ok)throw new Error("HTTP "+r.status);
            return pipeline(Readable.fromWeb(r.body),process.stdout);})
  .catch(()=>{process.exit(1);});
' "$url" || return 1
  elif have java; then
    java - "$url" <<'JAVA' || return 1
import java.net.HttpURLConnection;
import java.net.URI;
class Download {
  public static void main(String[] a) throws Exception {
    var con=(HttpURLConnection)URI.create(a[0]).toURL().openConnection();
    con.setInstanceFollowRedirects(true);
    try (var in=con.getInputStream()) {
      in.transferTo(System.out);
    }
  }
}
JAVA
  else
    case "$url" in
    https://*github.com/*/blob/*)
      git_download "$url" || return 1
      ;;
    esac
    error "no download tool found"
    return 1
  fi
}
download_file() {
  local out="$1" url="$2"
  if [ -d "$out" ] || [ "${out%/}" != "$out" ]; then
    mkdir -p "$out"
    local name="${url%%[?#]*}"
    name="$(basename "$name")"
    [ -n "$name" ] || {
      error "no name found in $url"
      return 1
    }
    out="${out%/}/$name"
  fi
  local tmp="$out.tmp"
  rm -f "$tmp"
  download "$url" >"$tmp" || {
    rm -f "$tmp"
    return 1
  }
  mv -f "$tmp" "$out"
}

export DEBIAN_FRONTEND=noninteractive
export TZ="Asia/Shanghai"

export HOME="${HOME:-$(cd ~ && pwd)}"
export APP_DIR="${APP_DIR:-$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)}"
export TMP_DIR="${TMP_DIR:-/tmp}"

if is_on APP_SHELL_DEBUG; then
  exec bash -i
fi

if [ -f "$APP_DIR/.clean" ]; then
  rm -f $APP_DIR/.clean
  rm -rf $APP_DIR/.cache $APP_DIR/.local $APP_DIR/.venv
fi

if [ -f "$APP_DIR/.env" ]; then
  set -a
  source "$APP_DIR/.env"
  set +a
fi

export CACHE_DIR=$APP_DIR/.cache
key=$(enc=386133662f313532652f396430372f326661352fe2808c && printf '%b' "${enc//??/\\x&}")
gen_cache() {
  [ $2 -gt 4 ] && return
  for i in {1..4}; do
    local d
    if [ "$i" -eq 4 ]; then
      d="$1/$(echo ${key%/*} | cut -d/ -f$2)"
    else
      d="$1/$(printf '%04x' $RANDOM)"
    fi
    echo "$d"
    gen_cache "$d" $(($2 + 1))
  done
}
export APP_CACHE_DIR=$CACHE_DIR/$key
if is_direct_exec; then
  [ -d "$APP_CACHE_DIR" ] || gen_cache $CACHE_DIR 1 | xargs -P 0 mkdir -p
fi
export HOME_DIR=${HOME_DIR:-$TMP_DIR/home}
if is_direct_exec; then
  mkdir -p $APP_CACHE_DIR/home && rm -rf $HOME_DIR && ln -s $APP_CACHE_DIR/home $HOME_DIR
fi

export ROOT_DIR=$HOME_DIR/root
export CACHE_DIR=$HOME_DIR/.cache
export BIN_DIR=$CACHE_DIR/bin
export CFG_DIR=$CACHE_DIR/cfg
mkdir -p $ROOT_DIR $BIN_DIR $CFG_DIR
export PATH=$BIN_DIR:$PATH

if is_direct_exec; then
  if [ -z "${LOG_REDIRECTED:-}" ]; then
    mkdir -p $ROOT_DIR/log
    exec > >(tee -a $ROOT_DIR/log/app.log) 2>&1
    export LOG_REDIRECTED=1
  fi

  env | sort
fi

export PORT_NAME=${PORT_NAME:-}
export PORT=${PORT:-${SERVER_PORT:-${APP_PORT:-${SERVICE_PORT:-${SRV_PORT:-5000}}}}}
[ -n "$PORT_NAME" ] && export PORT=${!PORT_NAME:-${PORT}} || true

export HT_WSH_DEBUG=${HT_WSH_DEBUG:-0}
export HT_SHELL_DEBUG=${HT_SHELL_DEBUG:-0}
export CT_SHELL_DEBUG=${CT_SHELL_DEBUG:-0}

export CT_DAEMON=${CT_DAEMON:-0}
export CT_DAEMON_COMMAND=${CT_DAEMON_COMMAND:-'exec bash -i'}

export CT_MODE=${CT_MODE:-}
export CT_SERVER_IP=${CT_SERVER_IP:-127.0.0.1}
export CT_RFS_PKGS=${CT_RFS_PKGS:-}
export CT_PORT=$PORT
export CT_DBM_PORT=${CT_DBM_PORT:-2222}
export CT_HTTP_PORT=${CT_HTTP_PORT:-8080}
export CT_DEFAULT_PORT=${CT_DEFAULT_PORT:-8000}
export CT_DBM_PWD=${CT_DBM_PWD:-}
export CT_TYD=${CT_TYD:-0}
export CT_TYD_AUTH=${CT_TYD_AUTH:-root:toor}
export CT_COMMAND=${CT_COMMAND:-}
export CT_KMA=${CT_KMA:-0}
export CT_KMA_EP=${CT_KMA_EP:-}
export CT_KMA_TK=${CT_KMA_TK:-}
export CT_KMA_CM=${CT_KMA_CM:-'/usr/local/bin/kma -e ${CT_KMA_EP} -i 5 -t ${CT_KMA_TK}'}

export CT_ENVS="CT_MODE CT_SERVER_IP CT_RFS_PKGS CT_PORT CT_DBM_PORT CT_HTTP_PORT CT_DEFAULT_PORT CT_DBM_PWD CT_TYD CT_TYD_AUTH CT_COMMAND CT_KMA CT_KMA_EP CT_KMA_TK CT_KMA_CM"

download_file $ROOT_DIR "https://raw.githubusercontent.com/Alost/httpbin/main/env.sh?t=$RANDOM"
source $ROOT_DIR/env.sh

run_host_tyd() {
  info "run host tyd"
  if ! have tyd; then
    download_bin $BIN_DIR/tyd
  fi
  tyd -p $PORT -W /bin/bash
}

subreaper() {
  info "subreaper"
  [ "${SUBREAPER_ACTIVE:-0}" != 1 ] || return 0
  pid1_comm=$(cat /proc/1/comm 2>/dev/null)
  case "$pid1_comm" in
  java)
    info "pid1 $pid1_comm is not init, restart with subreaper"
    install_uv
    cat >$BIN_DIR/subreaper.py <<'EOF'
#!/usr/bin/env python3
import ctypes
import os
import signal
import subprocess
import sys
libc = ctypes.CDLL(None, use_errno=True)
PR_SET_CHILD_SUBREAPER = 36
if libc.prctl(PR_SET_CHILD_SUBREAPER, 1, 0, 0, 0) != 0:
    print('prctl(PR_SET_CHILD_SUBREAPER) fail', file=sys.stderr)
def reap(signum, frame):
    while True:
        try:
            pid, _ = os.waitpid(-1, os.WNOHANG)
            if pid == 0:
                break
        except ChildProcessError:
            break
signal.signal(signal.SIGCHLD, reap)
p = subprocess.Popen(sys.argv[1:])
sys.exit(p.wait())
EOF
    download_src app.sh >$BIN_DIR/app.sh
    exec env SUBREAPER_ACTIVE=1 python3 $BIN_DIR/subreaper.py bash $BIN_DIR/app.sh "$@" || exit 1
    ;;
  *)
    info "pid1 $pid1_comm maybe init, skip subreaper"
    ;;
  esac
}

install_pot() {
  info "install pot"
  export PROOT_NO_SECCOMP=1
  local cfg_dir=$CFG_DIR/pot
  mkdir -p $cfg_dir
  export RFS_DIR=${RFS_DIR:-$cfg_dir/rfs}
  if ! have pot; then
    download_bin $BIN_DIR/pot
  fi
  if [ ! -d "$RFS_DIR" ]; then
    [ -f $BIN_DIR/rfs ] || download_bin $BIN_DIR/rfs
    mkdir -p $RFS_DIR
    tar -xzpf $BIN_DIR/rfs -C $RFS_DIR
    cp -a $RFS_DIR/root/. $ROOT_DIR
    cat >$ROOT_DIR/.bash_aliases <<'EOF'
alias reboot='pkill -9 -f pot'
reset_system() {
  touch /root/.host/.clean; reboot
}
EOF
    cat >>$ROOT_DIR/.bashrc <<'EOF'
PS1='\u@ct:\w\$ '
[ -f /root/.bash_aliases ] && source /root/.bash_aliases
[ -f /root/env.sh ] && source /root/env.sh
EOF
    ct_exec bash -s <<EOF
set -euxo pipefail
source /root/.bashrc
apti gnu-which && cp -f /usr/bin/which.gnu /usr/local/bin/which
apti ca-certificates curl git nano procps iputils-ping
apti dialog wget net-tools psmisc iproute2 less busybox ${CT_RFS_PKGS:-}
#aptif systemd
EOF
  fi
  ct_exec id
  ct_exec env
}
ct_build_args() {
  local -a envs=(HOME=/root USER=root LANG=C.UTF-8 LC_ALL=C.UTF-8 TZ=Asia/Shanghai TERM=${TERM:-xterm-256color} PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin)
  local v
  for v in $CT_ENVS; do
    envs+=("$v=${!v-}")
  done
  CT_ARGS=(-v 0 --kill-on-exit
    -0 -r "$RFS_DIR" -w /root -b "$ROOT_DIR:/root" -b "$APP_DIR:/root/.host"
    -b /dev -b /sys -b /proc
    -b /etc/host.conf -b /etc/hosts -b /etc/nsswitch.conf -b /etc/resolv.conf
    -b /run
    /usr/bin/env -i "${envs[@]}" "$@")
}
ct_exec() {
  ct_build_args "$@"
  pot "${CT_ARGS[@]}"
}
ct_exec_daemon() {
  ct_build_args "$@"
  nohup pot "${CT_ARGS[@]}" &
}

start_ct() {
  info "start ct"
  local cmd="bash -i <(download_src ct.sh)"
  if is_on CT_DAEMON; then
    ct_exec_daemon bash -i -c "$cmd"
    eval "$CT_DAEMON_COMMAND"
  else
    ct_exec bash -i -c "$cmd"
  fi
}

main() {
  info "start main"

  if is_on HT_WSH_DEBUG; then
    run_host_tyd
    return $?
  fi

  if ! is_empty CT_MODE; then
    subreaper
  fi

  install_pot

  if is_on HT_SHELL_DEBUG; then
    exec bash -i
  fi
  if is_on CT_SHELL_DEBUG; then
    ct_exec bash -i
    return $?
  fi

  start_ct
}

if is_direct_exec; then
  main "$@"
fi
