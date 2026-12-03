#!/usr/bin/env bash

info() {
  echo "[$(date '+%F %T')] $*"
}
error() {
  echo "[$(date '+%F %T')] $*" >&2
}

print_info() {
  info "--------------------print env begin--------------------"
  env | sort
  info "--------------------print env end--------------------"

  info "--------------------print info begin--------------------"
  id
  whoami
  uname -a
  arch
  dpkg --print-architecture
  cat /etc/os-release
  cat /proc/version
  uptime
  nproc
  free -h
  df -h
  lscpu
  cat /proc/meminfo
  cat /proc/cpuinfo
  systemd-detect-virt
  ps -p 1 -o comm=
  ps -p 1 -o args=
  cat /proc/1/comm
  cat /proc/1/cmdline | tr '\0' ' ' && echo
  cat /proc/1/cgroup
  cat /sys/fs/cgroup/cpu.max
  cat /sys/fs/cgroup/cpuset.cpus.effective
  cat /sys/fs/cgroup/cpu.stat
  cat /sys/fs/cgroup/memory.max
  cat /sys/fs/cgroup/memory.current
  cat /sys/fs/cgroup/memory.stat
  cat /sys/fs/cgroup/memory.events
  curl http://ip.cloudflare.nyc.mn?lang=zh-CN -4
  curl http://ip.cloudflare.nyc.mn?lang=zh-CN -6
  ss -tulnp
  cat /proc/self/status | grep CapEff
  ls -la /
  ls -la
  info "--------------------print info end--------------------"
}

have() { command -v "$1" >/dev/null 2>&1; }

is_on() {
  [ -n "${1:-}" ] || return 1
  [ -f "$1" ] && return 0
  local val="${!1:-${2:-}}"
  case "${val,,}" in
  true | 1 | yes | on | y) return 0 ;;
  *) return 1 ;;
  esac
}
is_empty() {
  [ -z "${!1:-}" ]
}
is_unset() {
  [ -z "${!1+x}" ]
}

install_pkg() {
  if ! env DEBIAN_FRONTEND=noninteractive \
    DEBCONF_NONINTERACTIVE_SEEN=true \
    NEEDRESTART_MODE=a \
    APT_LISTCHANGES_FRONTEND=none \
    APT_LISTBUGS_FRONTEND=none \
    UCF_FORCE_CONFFOLD=1 UCF_FORCE_CONFDEF=1 \
    apt-get install -y -qq \
    -o Dpkg::Options::="--force-confold" \
    -o Dpkg::Options::="--force-confdef" \
    "$@"; then
    echo "install pkg fail, try fix for: $*" >&2
    fix_pkg "$@"
  fi
}
fix_pkg() {
  local pkg
  for pkg in "$@"; do
    case "$pkg" in -*) continue ;; esac
    pkg="${pkg%%=*}"
    dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok" || continue
    [ -f "/var/lib/dpkg/info/$pkg.postinst" ] || continue
    printf '#!/bin/sh\nexit 0\n' >"/var/lib/dpkg/info/$pkg.postinst"
    chmod +x "/var/lib/dpkg/info/$pkg.postinst"
    dpkg --configure "$pkg"
  done
  dpkg --configure -a
}

git_download() {
  local url="$1"

  local repo="${url%%/blob/*}"
  local rest="${url#"$repo"/blob/}"
  local branch="${rest%%/*}"
  local path="${rest#*/}"

  local tmp
  tmp=$(mktemp -d) || return 1

  git clone -q --filter=blob:none --no-checkout --depth 1 -b "$branch" "$repo.git" "$tmp" &&
    git -C "$tmp" sparse-checkout set "$path" &&
    git -C "$tmp" checkout -q "$branch" || {
    rm -rf "$tmp"
    return 1
  }

  [ -e "$tmp/$path" ] || {
    rm -rf "$tmp"
    return 1
  }

  cat "$tmp/$path"
  local rc=$?
  rm -rf "$tmp"
  return $rc
}
git_download_file() {
  local url="$1" out="${2:-.}"

  local path="${url#*/blob/}"
  path="${path#*/}"

  if [ -d "$out" ] || [ "${out%/}" != "$out" ]; then
    mkdir -p "$out"
    out="${out%/}/$(basename "$path")"
  else
    mkdir -p "$(dirname "$out")"
  fi

  git_download "$url" >"$out"
}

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

apti() {
  export DEBIAN_FRONTEND=noninteractive && apt-get update -y && apt-get install -y -qq --no-install-recommends "$@"
}
aptf() {
  printf '#!/bin/sh\nexit 0\n' >/var/lib/dpkg/info/$1.postinst && dpkg --configure $1
}
aptif() {
  for pkg in "$@"; do
    apti $pkg || aptf $pkg
  done
}

install_uv() {
  info "install uv"
  if ! have uv; then
    download_bin $BIN_DIR/uv
  fi
  case "$(readlink -f "$(command -v python3)" 2>/dev/null)" in
  "$HOME/.venv/bin/"*) return 0 ;;
  esac
  uv python install 3.15 --default
  uv python update-shell || true
  export PATH=$HOME/.local/bin:$PATH
  cd ~
  uv venv --seed --clear
  cat >>~/.bashrc <<'EOF'
[ -f "$HOME/.venv/bin/activate" ] && source "$HOME/.venv/bin/activate"
EOF
  source ~/.bashrc
}
install_java() {
  info "install java"
  export JAVA_HOME=/usr/lib/jvm/java-25-openjdk-amd64
  if have java; then
    return 0
  fi
  install_pkg openjdk-25-jre-headless ca-certificates-java
  dpkg-reconfigure ca-certificates-java || true
}

svc() {
  local cmd="${1:-}"
  shift 1 || true
  case "$cmd" in
  add)
    add_srv "$@"
    ;;
  status | list | ls | "")
    svd ctl status "$@"
    ;;
  remove | delete | rm)
    svd ctl stop "$@"
    svd ctl remove "$@"
    for app in "$@"; do
      rm -f /usr/local/etc/svd/conf.d/$app.conf
    done
    svd ctl reload
    ;;
  update | reload)
    svd ctl reload
    ;;
  cat)
    local dir=/usr/local/etc/svd/conf.d
    if [[ $# -eq 0 ]]; then
      echo "# $dir"
      ls -lh $dir
      return
    fi
    for app in "$@"; do
      local f=$dir/$app.conf
      if [ -f $f ]; then
        echo "# $f" && cat "$f" && echo
      else
        echo "$f not exists"
      fi
    done
    ;;
  tail | log)
    svd ctl tail "$@"
    ;;
  *)
    svd ctl "$cmd" "$@"
    ;;
  esac
}
is_app_exists() { [ -n "$(svd ctl status "$1" 2>/dev/null)" ]; }
is_app_online() { svd ctl status "$1" 2>/dev/null | grep -q Running; }
is_app_offline() { svd ctl status "$1" 2>/dev/null | grep -q Stopped; }

download_bin() {
  local name=$(basename "$1")
  download_file "$1" "https://github.com/Alost/httpbin/releases/download/latest/$name-$(uname -m)" && chmod +x "$1"
}
download_src() {
  download "https://raw.githubusercontent.com/Alost/httpbin/main/$1?t=$RANDOM"
}
