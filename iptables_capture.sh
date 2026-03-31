#!/system/bin/sh

# ==========================================
# Android 单应用抓包助手 (iptables + NFLOG)
# 支持可选DNS捕获
# ==========================================

# 配置参数
MARK_ID="0x1234"
NFLOG_GROUP="1"
CAPTURE_DNS="false"

# 检查 Root 权限
if [ "$(id -u)" != "0" ]; then
    echo "❌ 错误: 需要 Root 权限运行。"
    echo "请使用: su -c 'sh $0 ...'"
    exit 1
fi

# 帮助信息
show_help() {
    echo "用法:"
    echo "  sh $0 start <包名> [--dns|-d]   # 开始抓取指定 App"
    echo "                                  # --dns 或 -d 启用DNS捕获"
    echo "  sh $0 stop                      # 停止抓取并清理规则"
    echo ""
    echo "示例:"
    echo "  sh $0 start com.example.app       # 仅捕获应用流量"
    echo "  sh $0 start com.example.app -d  # 同时捕获DNS流量"
    echo "  sh $0 start com.example.app --dns"
}

# 清理规则函数
clean_rules() {
    echo "🧹正在清理旧规则..."
    
    # 清理 IPv4
    iptables -t mangle -F
    
    # 清理 IPv6 (防止漏掉 v6 流量)
    ip6tables -t mangle -F 2>/dev/null
    
    echo "✅ 规则已清理。"
}

# 应用DNS捕获规则
apply_dns_rules() {
    echo "🔌 添加 DNS/DoT 捕获规则..."
    
    # [IPv4 DNS Out] 抓取发往 53/853 的包
    iptables -t mangle -A OUTPUT -p udp --dport 53 -j NFLOG --nflog-group "$NFLOG_GROUP"
    iptables -t mangle -A OUTPUT -p tcp --dport 53 -j NFLOG --nflog-group "$NFLOG_GROUP"
    iptables -t mangle -A OUTPUT -p tcp --dport 853 -j NFLOG --nflog-group "$NFLOG_GROUP"

    # [IPv4 DNS In] 抓取来自 53/853 的包
    iptables -t mangle -A PREROUTING -p udp --sport 53 -j NFLOG --nflog-group "$NFLOG_GROUP"
    iptables -t mangle -A PREROUTING -p tcp --sport 53 -j NFLOG --nflog-group "$NFLOG_GROUP"
    iptables -t mangle -A PREROUTING -p tcp --sport 853 -j NFLOG --nflog-group "$NFLOG_GROUP"

    # [IPv6 DNS] (同理)
    if [ -f "/system/bin/ip6tables" ]; then
        ip6tables -t mangle -A OUTPUT -p udp --dport 53 -j NFLOG --nflog-group "$NFLOG_GROUP"
        ip6tables -t mangle -A OUTPUT -p tcp --dport 53 -j NFLOG --nflog-group "$NFLOG_GROUP"
        ip6tables -t mangle -A PREROUTING -p udp --sport 53 -j NFLOG --nflog-group "$NFLOG_GROUP"
        ip6tables -t mangle -A PREROUTING -p tcp --sport 53 -j NFLOG --nflog-group "$NFLOG_GROUP"
        echo "✅ IPv6 DNS 规则已应用"
    fi
    
    echo "✅ IPv4 DNS 规则已应用"
}

# 开始抓包函数
start_capture() {
    PKG_NAME=$1
    if [ -z "$PKG_NAME" ]; then
        echo "❌ 错误: 未指定包名"
        show_help
        exit 1
    fi

    echo "🔍 正在查找包名: $PKG_NAME"
    
    # 获取 UID (适配不同 Android 版本)
    UID_INFO=$(dumpsys package "$PKG_NAME" | grep -m 1 "userId=")
    
    if [ -z "$UID_INFO" ]; then
        # 备用方法，部分系统使用 appId
        UID_INFO=$(dumpsys package "$PKG_NAME" | grep -m 1 "appId=")
        if [ -z "$UID_INFO" ]; then
            echo "❌ 错误: 找不到应用 '$PKG_NAME'，请检查已安装且包名正确。"
            exit 1
        fi
    fi

    # 提取纯数字 UID
    TARGET_UID=$(echo "$UID_INFO" | tr -dc '0-9')
    echo "🎯 目标 App UID: $TARGET_UID"

    # 显示DNS捕获状态
    if [ "$CAPTURE_DNS" = "true" ]; then
        echo "📋 DNS捕获: 已启用"
    else
        echo "📋 DNS捕获: 已禁用 (使用 --dns 或 -d 参数启用)"
    fi

    # 先清理旧规则
    clean_rules

    echo "🚀 正在应用 iptables 规则 (IPv4 + IPv6)..."

    # ================= IPv4 规则 =================
    # 1. 出站建立连接标记 (只记录，不改包)
    iptables -t mangle -A OUTPUT -m owner --uid-owner "$TARGET_UID" -j CONNMARK --set-mark "$MARK_ID"
    
    # 2. 抓取出站流量 (排除回环)
    iptables -t mangle -A OUTPUT -m owner --uid-owner "$TARGET_UID" ! -d 127.0.0.0/8 -j NFLOG --nflog-group "$NFLOG_GROUP"
    
    # 3. 抓取入站流量 (匹配连接标记 + 排除回环)
    iptables -t mangle -A PREROUTING -m connmark --mark "$MARK_ID" ! -s 127.0.0.0/8 -j NFLOG --nflog-group "$NFLOG_GROUP"


    # ================= IPv6 规则 (可选但推荐) =================
    if [ -f "/system/bin/ip6tables" ]; then
        ip6tables -t mangle -A OUTPUT -m owner --uid-owner "$TARGET_UID" -j CONNMARK --set-mark "$MARK_ID"
        ip6tables -t mangle -A OUTPUT -m owner --uid-owner "$TARGET_UID" ! -d ::1/128 -j NFLOG --nflog-group "$NFLOG_GROUP"
        ip6tables -t mangle -A PREROUTING -m connmark --mark "$MARK_ID" ! -s ::1/128 -j NFLOG --nflog-group "$NFLOG_GROUP"
        echo "✅ IPv6 规则已应用"
    fi

    # ================= DNS 规则 (可选) =================
    if [ "$CAPTURE_DNS" = "true" ]; then
        apply_dns_rules
    fi

    echo "✅ IPv4 规则已应用"
    echo "--------------------------------------------------------"
    echo "🎉 手机端准备就绪！"
    echo "请在【电脑端 CMD】执行以下命令开始抓取："
    echo ""
    echo "adb exec-out \"su -c 'tcpdump -i nflog:$NFLOG_GROUP -U -w - 2>/dev/null'\" | \"C:\\Program Files\\Wireshark\\Wireshark.exe\" -k -i -"
    echo ""
    echo "(注意: 如果你在 Mac/Linux，请把 Wireshark 路径改为 'wireshark')"
    echo "--------------------------------------------------------"
}

# 解析参数
PKG_NAME=""
COMMAND=""

while [ $# -gt 0 ]; do
    case "$1" in
        start)
            COMMAND="start"
            shift
            if [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; then
                PKG_NAME="$1"
                shift
            fi
            ;;
        stop)
            COMMAND="stop"
            shift
            ;;
        --dns|-d)
            CAPTURE_DNS="true"
            shift
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            echo "❌ 未知参数: $1"
            show_help
            exit 1
            ;;
    esac
done

# 主逻辑
case "$COMMAND" in
    start)
        start_capture "$PKG_NAME"
        ;;
    stop)
        clean_rules
        ;;
    *)
        show_help
        ;;
esac
