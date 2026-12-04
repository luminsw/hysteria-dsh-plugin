#!/bin/bash
# proxy — 一键开关 macOS 系统代理（Safari/其它 App 走 hysteria），以及直连/代理出口对比。
#
# 用法：
#   proxy on                开系统代理（HTTP/HTTPS 7890 + SOCKS5 1080；隧道没跑会先拉起）
#   proxy off               关系统代理（隧道保持运行）
#   proxy status            各网络服务代理状态 + 隧道 + 出口 IP
#   proxy test              对比直连与代理的出口 IP
#   proxy tunnel start|stop 只控制 hysteria 隧道
#
# 只改「当前有默认路由」的那个网络服务（Wi-Fi/Ethernet 切换后自动跟随），并自动加忽略
# 列表，避免把 127.0.0.1 / 局域网也塞进代理。改完立即生效，不需要 sudo。
#
# 安装（macOS）：
#   cp scripts/proxy-system.sh ~/.local/bin/proxy && chmod +x ~/.local/bin/proxy
# 之后任意终端可用 proxy on / off / status / test。
# 环境变量：HTTP_PORT（7890）、SOCKS_PORT（1080）、HYSTERIA_BIN、HYSTERIA_HOME 可覆盖。
set -u

HTTP_PORT=7890
SOCKS_PORT=1080
HYSTERIA_BIN="${HYSTERIA_BIN:-$HOME/homebrew/bin/hysteria}"
HYSTERIA_HOME="${HYSTERIA_HOME:-$HOME/.hysteria}"
BYPASS="127.0.0.1 localhost *.local 192.168.0.0/16 10.0.0.0/8 172.16.0.0/12"

die()  { printf '[proxy] %s\n' "$*" >&2; exit 1; }
info() { printf '[proxy] %s\n' "$*"; }

active_service() {
    local iface svc
    iface="$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')"
    [ -n "$iface" ] || return 1
    svc="$(networksetup -listnetworkserviceorder 2>/dev/null | awk -v dev="$iface" '
        /^\([0-9]+\) / { name=$0; sub(/^\([0-9]+\) /, "", name) }
        /Device: / { d=$0; sub(/.*Device: /, "", d); sub(/\)$/, "", d); if (d == dev) { print name; exit } }')"
    [ -n "$svc" ] || return 1
    printf '%s\n' "$svc"
}

tunnel_up() { lsof -nP -iTCP:"$HTTP_PORT" -sTCP:LISTEN >/dev/null 2>&1; }

start_tunnel() {
    tunnel_up && { info "隧道已在运行"; return 0; }
    [ -x "$HYSTERIA_BIN" ] || die "找不到 hysteria（${HYSTERIA_BIN}）；先 brew install hysteria"
    [ -f "$HYSTERIA_HOME/config.yaml" ] || die "缺少 $HYSTERIA_HOME/config.yaml"
    nohup "$HYSTERIA_BIN" client -c "$HYSTERIA_HOME/config.yaml" >> "$HYSTERIA_HOME/client.log" 2>&1 &
    local i=0
    while [ "$i" -lt 10 ]; do
        sleep 1
        if tunnel_up; then info "隧道已启动（pid $(pgrep -f '[h]ysteria client -c' | head -1)）"; return 0; fi
        i=$((i + 1))
    done
    die "隧道启动超时，见 $HYSTERIA_HOME/client.log"
}

stop_tunnel() {
    if ! tunnel_up; then info "隧道未运行"; return 0; fi
    pkill -f '[h]ysteria client -c' 2>/dev/null || true
    local i=0
    while [ "$i" -lt 5 ] && tunnel_up; do sleep 1; i=$((i + 1)); done
    if tunnel_up; then die "停止失败（端口 $HTTP_PORT 仍被占用）"; fi
    info "隧道已停止"
}

egress_ip() {
    local out
    if [ -n "${1:-}" ]; then
        out="$(curl -s -m 10 -x "$1" https://ifconfig.me 2>/dev/null | tr -d '\n')"
        [ -n "$out" ] || out="$(curl -s -m 10 -x "$1" https://api.ipify.org 2>/dev/null | tr -d '\n')"
    else
        out="$(curl -s -m 10 https://ifconfig.me 2>/dev/null | tr -d '\n')"
        [ -n "$out" ] || out="$(curl -s -m 10 https://api.ipify.org 2>/dev/null | tr -d '\n')"
    fi
    printf '%s' "${out:-?}"
}

cmd_on() {
    local svc
    svc="$(active_service)" || die "未找到当前网络服务（没有默认路由？）"
    start_tunnel
    networksetup -setwebproxy "$svc" 127.0.0.1 "$HTTP_PORT" >/dev/null || die "设置 HTTP 代理失败（${svc}）"
    networksetup -setsecurewebproxy "$svc" 127.0.0.1 "$HTTP_PORT" >/dev/null || die "设置 HTTPS 代理失败（${svc}）"
    networksetup -setsocksfirewallproxy "$svc" 127.0.0.1 "$SOCKS_PORT" >/dev/null || die "设置 SOCKS 代理失败（${svc}）"
    # shellcheck disable=SC2086
    networksetup -setproxybypassdomains "$svc" $BYPASS >/dev/null 2>&1 || true
    info "系统代理已开（${svc}）：HTTP/HTTPS 127.0.0.1:${HTTP_PORT}，SOCKS5 127.0.0.1:${SOCKS_PORT}"
    info "出口 IP：$(egress_ip "http://127.0.0.1:$HTTP_PORT")（浏览器打开 ifconfig.me 应看到同一个）"
}

cmd_off() {
    local svc
    while IFS= read -r svc; do
        [ -n "$svc" ] || continue
        case "$svc" in *Bridge*|'*'*) continue ;; esac
        networksetup -setwebproxystate "$svc" off >/dev/null 2>&1 || true
        networksetup -setsecurewebproxystate "$svc" off >/dev/null 2>&1 || true
        networksetup -setsocksfirewallproxystate "$svc" off >/dev/null 2>&1 || true
    done <<EOF
$(networksetup -listallnetworkservices 2>/dev/null | tail -n +2)
EOF
    info "系统代理已关（隧道保持运行；要停隧道：proxy tunnel stop）"
}

cmd_status() {
    local svc ip w s k
    while IFS= read -r svc; do
        [ -n "$svc" ] || continue
        case "$svc" in *Bridge*|'*'*) continue ;; esac
        ip="$(networksetup -getinfo "$svc" 2>/dev/null | sed -n 's/^IP address: //p')"
        w="$(networksetup -getwebproxy "$svc" 2>/dev/null | awk -F': ' '/^Enabled/{print $2}')"
        s="$(networksetup -getsecurewebproxy "$svc" 2>/dev/null | awk -F': ' '/^Enabled/{print $2}')"
        k="$(networksetup -getsocksfirewallproxy "$svc" 2>/dev/null | awk -F': ' '/^Enabled/{print $2}')"
        printf '[proxy] %-10s IP=%-15s HTTP=%-3s HTTPS=%-3s SOCKS=%-3s\n' "$svc" "${ip:--}" "${w:--}" "${s:--}" "${k:--}"
    done <<EOF
$(networksetup -listallnetworkservices 2>/dev/null | tail -n +2)
EOF
    if tunnel_up; then
        info "隧道：运行中（HTTP ${HTTP_PORT} / SOCKS5 ${SOCKS_PORT}）"
        info "直连出口 $(egress_ip '')  →  代理出口 $(egress_ip "http://127.0.0.1:$HTTP_PORT")"
    else
        info "隧道：未运行（proxy on 会自动拉起）"
    fi
}

cmd_test() {
    tunnel_up || die "隧道未运行（先 proxy on，或 proxy tunnel start）"
    info "直连出口：$(egress_ip '')"
    info "代理出口：$(egress_ip "http://127.0.0.1:$HTTP_PORT")"
}

case "${1:-}" in
    on)     cmd_on ;;
    off)    cmd_off ;;
    status) cmd_status ;;
    test)   cmd_test ;;
    tunnel)
        case "${2:-}" in
            start) start_tunnel ;;
            stop)  stop_tunnel ;;
            *)     die "用法: proxy tunnel start|stop" ;;
        esac
        ;;
    help|-h|--help|"") sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//' ;;
    *) die "未知命令: $1（可用: on / off / status / test / tunnel start|stop）" ;;
esac
