#!/usr/bin/env bash

export BIN_DIR=/usr/local/bin

if [ -f "/root/.env" ]; then
  set -a
  source "/root/.env"
  set +a
fi

install_svd() {
  info "install svd"
  if ! have svd; then
    download_bin $BIN_DIR/svd
  fi
  local svd_conf=/usr/local/etc/svd/svd.conf
  mkdir -p $(dirname $svd_conf)
  cat >$svd_conf <<'EOF'
[inet_http_server]
port=127.0.0.1:9001
[supervisorctl]
serverurl=http://127.0.0.1:9001
[supervisord]
logfile=/root/log/svd.log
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
user=root:root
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
  # svd -c $svd_conf -d
  nohup svd -c $svd_conf >/dev/null 2>&1 &
  sleep 3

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
  svd ctl reload || true
  svd ctl start $name || true
}
add_srv "$@"
EOF
  chmod +x $BIN_DIR/add_srv
}
install_mux() {
  info "install mux"
  if is_app_exists mux; then
    return 0
  fi
  if ! have mux; then
    download_bin $BIN_DIR/mux
    apti libwrap0 libconfig11
  fi
  add_srv mux "$BIN_DIR/mux -f -p 0.0.0.0:$CT_PORT -p [::]:$CT_PORT --ssh 127.0.0.1:$CT_DBM_PORT --http 127.0.0.1:$CT_HTTP_PORT --anyprot 127.0.0.1:$CT_DEFAULT_PORT"
}
install_dbm() {
  info "install dbm"
  if is_app_exists dbm; then
    return 0
  fi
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
  if is_app_exists tyd; then
    return 0
  fi
  if ! have tyd; then
    download_bin $BIN_DIR/tyd
  fi
  # add_srv tyd "$BIN_DIR/tyd -p $CT_HTTP_PORT -W -c $CT_TYD_AUTH /bin/bash"
  $BIN_DIR/tyd -p $CT_HTTP_PORT -W -c $CT_TYD_AUTH /bin/bash
}
install_httpbin() {
  info "install httpbin"
  if is_app_exists httpbin; then
    return 0
  fi
  cat >$BIN_DIR/httpbin.py <<'EOF'
#!/usr/bin/env python3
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
  # add_srv httpbin "/root/.venv/bin/python3 -u $BIN_DIR/httpbin.py $CT_HTTP_PORT" /root true
  /root/.venv/bin/python3 -u $BIN_DIR/httpbin.py $CT_HTTP_PORT
}
install_kma() {
  info "install kma"
  if is_app_exists kma; then
    return 0
  fi
  if ! have kma; then
    download_bin $BIN_DIR/kma
  fi
  eval "CT_KMA_CM=\"$CT_KMA_CM\""
  add_srv kma "$CT_KMA_CM"
}
install_java() {
  info "install java"
  export JAVA_HOME=/usr/lib/jvm/java-25-openjdk-amd64
  if have java; then
    return 0
  fi
  install_pkg openjdk-25-jre-headless ca-certificates-java
  dpkg-reconfigure ca-certificates-java
}
install_player() {
  info "install player"
  if is_app_exists player; then
    return 0
  fi
  cat >$BIN_DIR/player.py <<'EOF'
import asyncio, random, sys
from minecraft.networking.connection import Connection
async def play(host, port, name, playTime):
    conn = Connection(host, port, username=name)
    try:
        print(f'play start, {host=}, {port=}, {name=}, {playTime=}s')
        conn.connect()
        await asyncio.sleep(playTime)
        print(f'play finish, {host=}, {port=}, {name=}, {playTime=}s')
    except Exception as e:  # noqa: BLE001
        print(f'connect fail, {host=}, {port=}, {name=}, {e=}')
    finally:
        try:
            conn.disconnect()
        except Exception as e:  # noqa: BLE001
            print(f'disconnect fail, {host=}, {port=}, {name=}, {e=}')
async def player(host, port, name, fixed=False):
    while True:
        if fixed or random.choice([True, False]):
            playTime = random.randint(60 * 60, 6 * 60 * 60)
            await play(host, port, name, playTime)
            await asyncio.sleep(60)
        else:
            await asyncio.sleep(6 * 60 * 60)
async def main(host, port):
    print(f'main start, {host=}, {port=}')
    names = ['Ethan', 'Olivia', 'Lucas', 'Sophia']
    tasks = [asyncio.create_task(player(host, port, 'King', True))]
    tasks.extend([asyncio.create_task(player(host, port, name)) for name in names])
    await asyncio.gather(*tasks, return_exceptions=True)
if __name__ == '__main__':
    host, port = sys.argv[1], int(sys.argv[2])
    try:
        asyncio.run(main(host, port))
    except KeyboardInterrupt:
        pass
EOF
  pip install --no-input --quiet pycraft-minecraft
  add_srv player "/root/.venv/bin/python3 -u $BIN_DIR/player.py $CT_SERVER_IP $CT_PORT"
}

run_ct_script() {
  set -euxo pipefail
  info "run ct script"

  install_svd

  install_uv

  if is_on CT_KMA; then
    install_kma
  fi
}
run_ct() {
  set -euxo pipefail
  info "run ct"

  install_svd

  install_mux
  install_dbm

  install_uv

  if is_on CT_KMA; then
    install_kma
  fi

  if ! is_empty CT_COMMAND; then
    eval "$CT_COMMAND"
    return $?
  fi

  if [ "$CT_MODE" = "jar" ]; then
    install_java
    nohup bash -i -c 'sleep 60; install_player' &
    sed -i "s/=$CT_PORT$/=$CT_DEFAULT_PORT/" /root/.host/server.properties
    mv -f /root/.host/.cache/server.old /root/.host/server.jar
    java -Xms128M -Xmx1024M -jar /root/.host/server.jar
    return $?
  fi

  if is_on CT_TYD; then
    install_tyd
  else
    install_httpbin
  fi
}

if [ "$CT_MODE" = "script" ]; then
  run_ct_script
else
  run_ct
fi
