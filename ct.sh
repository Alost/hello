#!/usr/bin/env bash

export DEBIAN_FRONTEND=noninteractive
export TZ="Asia/Shanghai"

export BIN_DIR=/usr/local/bin
export SVD_CONF=/usr/local/etc/svd/svd.conf

install_svd() {
  info "install svd"
  if ! have svd; then
    download_bin $BIN_DIR/svd
  fi
  mkdir -p $(dirname $SVD_CONF) /root/log
  cat >$SVD_CONF <<'EOF'
[inet_http_server]
port=127.0.0.1:9001
[supervisorctl]
serverurl=http://127.0.0.1:9001
[supervisord]
logfile=/dev/stdout,/root/log/svd.log
logfileMaxbytes=10MB
logfileBackups=10
loglevel=info
logfile_timestamp_suffix=false
pidfile=/usr/local/bin/svd.pid
[include]
files=/usr/local/etc/svd/conf.d/*.conf
[program-default]
environment=TZ="Asia/Shanghai",LANG="C.UTF-8",LC_ALL="C.UTF-8"
process_name=%(program_name)s
numprocs=1
user=root
autostart=true
autorestart=true
startretries=1000
stopasgroup=true
killasgroup=true
stopwaitsecs=10
redirect_stderr=true
stdout_logfile=/root/log/%(program_name)s.log
stdout_logfile_maxbytes=10MB
stdout_logfile_backups=10
stdout_logfile_timestamp_suffix=false
EOF
  cat >$BIN_DIR/add_srv <<'EOF'
#!/usr/bin/env bash
add_srv() {
  local name="$1" cmd="$2" workdir="${3:-/root}" stdout="${4:-false}"
  if [ -z "$name" ] || [ -z "$cmd" ]; then
    echo "usage: add_srv <name> <cmd> [workdir] [stdout]" >&2
    return 1
  fi
  echo "add srv: name=$name, cmd=$cmd, workdir=$workdir, stdout=$stdout"
  local conf_dir=/usr/local/etc/svd/conf.d
  mkdir -p $conf_dir
  cat >$conf_dir/$name.conf <<CONF
[program:$name]
command=$cmd
directory=$workdir
CONF
  if [ "$stdout" = "true" ]; then
    cat >>$conf_dir/$name.conf <<CONF
stdout_logfile=/dev/stdout,/root/log/%(program_name)s.log
CONF
  fi
  svd ctl update || true
}
add_srv "$@"
EOF
  chmod +x $BIN_DIR/add_srv
}
install_mux() {
  info "install mux"
  if ! have mux; then
    download_bin $BIN_DIR/mux
    apti libwrap0 libconfig11
  fi
  add_srv mux "$BIN_DIR/mux -f -p 0.0.0.0:$CT_PORT -p [::]:$CT_PORT --ssh 127.0.0.1:$CT_DBM_PORT --http 127.0.0.1:$CT_HTTP_PORT --anyprot 127.0.0.1:$CT_DEFAULT_PORT"
}
install_dbm() {
  info "install dbm"
  if ! have dbm; then
    download_bin $BIN_DIR/dbm
  fi
  [ -z "$CT_DBM_PWD" ] || printf 'root:%s\n' "$CT_DBM_PWD" | chpasswd
  PUBKEY='ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQC3XJGLkzeHo0OKEZl7USi7ao5Sk0KH8gXxF9uDizJrj5Hd6Q5WmsaQhdJjmtKlt9/AUjvpaRZNHejcwssr0srW0KL/ZkBrJlqfIuwIp5aKj9SEohsQ2jApBqDjwOYfSAhJuqKXuiW5g9qIxpDZNhLk9uLtRkQvSwQR66pArzuvz1h+5xF1aW9ZDjkXCv/RdqJQRFeqwLxjgDyH9Tl/iu4RolAQtwTVrqiNG6MECSA/sElfXUGy8Te6TJAgsTp6HR8GyYqOlP/DhU3yjmCSH5XVmbPr8keCkPQ8MaPBU4KWhEX2Wqc96GMLSeguyqcZOx+CsyiPkCvZFY1xs2fMjkkdJtcZ/mf5ETjc+3Ss7d7kwjIo0Ajpb5uyLh+ZR+iylSdgJXwAmtm8WpZuBHjbbWKK2VfzpNhzvuGgSWkIs0ZvX1E6Tsn3ng/o496VQ3XLJWkbpJsFY+b2w7xArwJjpucP8z0Y0lU3MqCo3y6rDvtkWpZmZL0r5pReNo5WSN3VKhTtuQOvOARnIeEx8a4Dp9G1wQX60gYzPlIM2d6wi4DAyLKt+AXpJyHA6MyoA+tuYZcQuryMTfnojtn0/TAYagDlk2XdQRlLeI7/RUlFmrLFdnBtWrUGUK/OcJjnaiwGewu8Oa4ELlkONqvjF6o3CflZsugXNEHD0uHj78wd9CrgkQ=='
  mkdir -p ~/.ssh && printf '%s\n' "$PUBKEY" >~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys
  mkdir -p /etc/dropbear
  add_srv dbm "$BIN_DIR/dbm dropbear -F -R -p $CT_DBM_PORT"
}
install_tyd() {
  info "install tyd"
  if ! have tyd; then
    download_bin $BIN_DIR/tyd
  fi
  add_srv tyd "$BIN_DIR/tyd -p $CT_HTTP_PORT -W -c $CT_TYD_AUTH /bin/bash"
}
install_httpbin() {
  info "install httpbin"
  cat >$BIN_DIR/httpbin.py <<'EOF'
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.end_headers()
        self.wfile.write(f"{self.command} {self.path}\n{self.headers}".encode("utf-8"))
port = int(sys.argv[1])
HTTPServer(("0.0.0.0", port), Handler).serve_forever()
EOF
  add_srv httpbin "/root/.venv/bin/python3 -u $BIN_DIR/httpbin.py $CT_HTTP_PORT" /root true
}
install_kma() {
  info "install kma"
  if ! have kma; then
    download_bin $BIN_DIR/kma
  fi
  eval "CT_KMA_CM=\"$CT_KMA_CM\""
  add_srv kma "$CT_KMA_CM"
}

run_ct() {
  set -euxo pipefail
  info "run ct"

  install_svd

  install_mux
  install_dbm

  install_uv

  if is_on CT_TYD; then
    install_tyd
  else
    install_httpbin
  fi

  if is_on CT_KMA; then
    install_kma
  fi

  if ! is_on CT_SVD_DAEMON; then
    svd -c $SVD_CONF
  else
    svd -c $SVD_CONF -d
    eval "$CT_SVD_DAEMON_COMMAND"
  fi
}

run_ct
