#!/bin/sh
#====================================================#
# x-ui panel installer (self-contained, a131878/cns) #
#====================================================#

XUI_DIR="${x_ui_dir:-/usr/local/x-ui}"
XUI_PORT="${x_ui_port:-54321}"
RELEASE='https://cdn.gh-proxy.org/https://github.com/a131878/cns/releases/download/xray'

Error() {
	echo "\033[41;37m$1\033[0m"
	exit 1
}

dl() {
	if command -v curl >/dev/null 2>&1; then
		curl -fkL --retry 3 --connect-timeout 20 -o "$1" "$2" || return 1
	elif command -v wget >/dev/null 2>&1; then
		wget --no-check-certificate -O "$1" "$2" || return 1
	else
		return 1
	fi
}

GetAbi() {
	case "$(uname -m)" in
		x86_64|amd64) arch='amd64' ;;
		aarch64|arm64) arch='arm64' ;;
		armv7l|armv6l|arm) arch='arm' ;;
		*) Error "x-ui 仅提供 amd64 / arm64 / arm(32位) 版本，当前架构 $(uname -m) 不支持" ;;
	esac
}

Install() {
	GetAbi
	# Alpine(musl)：amd64/arm64 包为 glibc 动态链接需 gcompat；arm(32位)静态版仅需 tzdata
	if [ -f /etc/alpine-release ]; then
		if [ "$arch" = 'amd64' ] || [ "$arch" = 'arm64' ]; then
			apk add --no-cache gcompat tzdata >/dev/null 2>&1
		else
			apk add --no-cache tzdata >/dev/null 2>&1
		fi
	elif command -v systemctl >/dev/null 2>&1; then
		command -v tzdata >/dev/null 2>&1 || true
	fi

	tmp=$(mktemp -d) || Error '无法创建临时目录'
	echo "下载 x-ui-linux-${arch}.tar.gz (架构: ${arch}) ..."
	dl "$tmp/x-ui.tar.gz" "$RELEASE/x-ui-linux-${arch}.tar.gz" || Error 'x-ui 下载失败'
	tar -xzf "$tmp/x-ui.tar.gz" -C "$tmp" || Error 'x-ui 解压失败'

	mkdir -p "$XUI_DIR" || Error '创建安装目录失败'
	cp -rf "$tmp/x-ui/." "$XUI_DIR/" || Error '复制文件失败'
	chmod +x "$XUI_DIR/x-ui" "$XUI_DIR/x-ui.sh" "$XUI_DIR/bin/"* 2>/dev/null
	rm -rf "$tmp"

	# 设置面板端口（数据库位于 /etc/x-ui/x-ui.db）
	"$XUI_DIR/x-ui" setting -port "$XUI_PORT" >/dev/null 2>&1

	# 服务化：systemd / OpenRC / 无 init 兜底
	if command -v systemctl >/dev/null 2>&1 && [ -d /lib/systemd/system ]; then
		sed "s~/usr/local/x-ui/~$XUI_DIR/~g" "$XUI_DIR/x-ui.service" > /lib/systemd/system/x-ui.service
		systemctl daemon-reload >/dev/null 2>&1
		systemctl enable x-ui >/dev/null 2>&1
		systemctl restart x-ui >/dev/null 2>&1
		ln -sf "$XUI_DIR/x-ui.sh" /usr/bin/x-ui 2>/dev/null
	elif command -v rc-update >/dev/null 2>&1; then
		cat > /etc/init.d/x-ui <<EOF
#!/sbin/openrc-run
name="x-ui"
description="x-ui panel"
command="$XUI_DIR/x-ui"
directory="$XUI_DIR"
command_background="yes"
pidfile="/run/x-ui.pid"
depend() { need net; }
EOF
		chmod +x /etc/init.d/x-ui
		rc-update add x-ui default >/dev/null 2>&1
		rc-service x-ui restart >/dev/null 2>&1
	else
		(cd "$XUI_DIR" && nohup ./x-ui >/dev/null 2>&1 &)
	fi

	sleep 2
	ip=$(hostname -I 2>/dev/null | awk '{print $1}')
	[ -n "$ip" ] || ip='设备IP'
	echo 'x-ui install success.'
	echo "  面板地址: http://$ip:$XUI_PORT"
	echo '  默认账号: admin   默认密码: admin'
	echo "  配置文件: $XUI_DIR (数据库 /etc/x-ui/x-ui.db)"
}

Uninstall() {
	if [ -f /lib/systemd/system/x-ui.service ]; then
		systemctl stop x-ui >/dev/null 2>&1
		systemctl disable x-ui >/dev/null 2>&1
		rm -f /lib/systemd/system/x-ui.service
		systemctl daemon-reload >/dev/null 2>&1
	fi
	if [ -f /etc/init.d/x-ui ]; then
		rc-service x-ui stop >/dev/null 2>&1
		rc-update del x-ui default >/dev/null 2>&1
		rm -f /etc/init.d/x-ui
	fi
	rm -f /usr/bin/x-ui
	[ -f "$XUI_DIR/run.pid" ] && kill "$(cat "$XUI_DIR/run.pid")" 2>/dev/null
	pkill -f "[${XUI_DIR%${XUI_DIR#?}}]${XUI_DIR#?}/x-ui" 2>/dev/null || true
	rm -rf "$XUI_DIR"
	echo 'x-ui uninstall success.'
}

case "$1" in
	uninstall) Uninstall ;;
	*) Install ;;
esac
