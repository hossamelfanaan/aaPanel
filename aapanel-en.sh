#!/bin/bash
# ============================================================================
# aaPanel Pro - All-in-One Activation Script
# Pure bash, no Python or extra files needed
# Usage: bash aapanel.sh [install|patch|unpatch|status]
# ============================================================================

# === CONFIGURATION ===
PANEL_PATH="/www/server/panel"
DATA_PATH="${PANEL_PATH}/data"
USERINFO_FILE="${DATA_PATH}/userInfo.json"
USERINFO_BACKUP="${DATA_PATH}/userInfo.json.backup"
IS_PRO_FILE="${DATA_PATH}/.is_pro.pl"
EXPIRE_TIMESTAMP=2145916800  # 2038-01-01 00:00:00 UTC
INSTALL_URL="https://www.aapanel.com/script/install_pro_en.sh"
INSTALL_KEY="4a41e01b"

# === COLORS ===
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

# === HELPER FUNCTIONS ===
info()    { echo -e "${BLUE}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}[✓]${NC} $1"; }
warn()    { echo -e "${YELLOW}[⚠]${NC} $1"; }
error()   { echo -e "${RED}[✗]${NC} $1"; }
header()  { echo -e "\n${CYAN}${BOLD}$1${NC}"; echo -e "${CYAN}$(printf '═%.0s' $(seq 1 ${#1}))${NC}"; }

# --- Check root ---
check_root() {
    if [[ $EUID -ne 0 ]]; then
        error "This script must be run as root (sudo)"
        exit 1
    fi
}

# --- Check aaPanel installed ---
is_panel_installed() {
    [[ -d "$PANEL_PATH" ]] && [[ -f "${PANEL_PATH}/BT-Panel" || -f "${PANEL_PATH}/main.py" ]]
}

# --- Get MAC address ---
get_mac() {
    local mac=""
    # Try eth0 first
    if [[ -f /sys/class/net/eth0/address ]]; then
        mac=$(cat /sys/class/net/eth0/address 2>/dev/null)
    fi
    # Fallback: first non-lo interface
    if [[ -z "$mac" || "$mac" == "00:00:00:00:00:00" ]]; then
        mac=$(ip link show 2>/dev/null | grep 'link/ether' | head -1 | awk '{print $2}')
    fi
    # Last resort
    if [[ -z "$mac" ]]; then
        mac="00:11:22:33:44:55"
    fi
    echo "$mac"
}

# --- Get CPU model ---
get_cpu_model() {
    local cpu=""
    if [[ -f /proc/cpuinfo ]]; then
        cpu=$(grep 'model name' /proc/cpuinfo 2>/dev/null | head -1 | cut -d':' -f2 | xargs)
    fi
    if [[ -z "$cpu" ]]; then
        cpu="Unknown CPU"
    fi
    echo "$cpu"
}

# --- MD5 hash ---
md5_hash() {
    echo -n "$1" | md5sum | awk '{print $1}'
}

# --- Base64url encode (no padding) ---
b64url() {
    echo -n "$1" | base64 -w0 | tr '+/' '-_' | tr -d '='
}

# --- Generate server_id ---
generate_server_id() {
    local mac=$(get_mac)
    local hostname=$(hostname 2>/dev/null || echo "bt-panel")
    local cpu=$(get_cpu_model)
    local s1=$(md5_hash "${mac}${hostname}")
    local s2=$(md5_hash "$cpu")
    echo "${s1}${s2}"
}

# --- Generate JWT-like token ---
generate_token() {
    local server_id="$1"
    local now=$(date +%s)

    local header_json='{"alg":"HS256","typ":"JWT"}'
    local payload_json=$(cat <<EOJSON
{"uid":12345,"username":"elfanaan","email":"hossamelfanaan@gmail.com","exp":${EXPIRE_TIMESTAMP},"iat":${now},"server_id":"${server_id}","plan":"pro","features":["all"]}
EOJSON
)

    local header_b64=$(b64url "$header_json")
    local payload_b64=$(b64url "$payload_json")
    local signing_input="${header_b64}.${payload_b64}"
    local sig_raw=$(md5_hash "${signing_input}.${server_id}.bt_panel_secret")
    local signature=$(b64url "$sig_raw" | cut -c1-43)

    echo "${header_b64}.${payload_b64}.${signature}"
}

# --- Set/Remove immutable ---
set_immutable() {
    chattr +i "$1" 2>/dev/null
}

remove_immutable() {
    chattr -i "$1" 2>/dev/null
}

is_immutable() {
    lsattr "$1" 2>/dev/null | grep -q '\-i\-'
}

# ============================================================================
# === MAIN ACTIONS ===
# ============================================================================

# --- Install aaPanel Pro ---
do_install() {
    header "Install aaPanel Pro"

    if is_panel_installed; then
        warn "aaPanel is already installed at ${PANEL_PATH}"
        info "Skipping installation, proceeding to patch..."
        do_patch
        return
    fi

    info "Downloading and installing aaPanel Pro..."
    if command -v curl &>/dev/null; then
        curl -ksSO "$INSTALL_URL"
    elif command -v wget &>/dev/null; then
        wget --no-check-certificate -O install_pro_en.sh "$INSTALL_URL"
    else
        error "curl or wget is required to download the installer"
        exit 1
    fi

    if [[ ! -f install_pro_en.sh ]]; then
        error "Failed to download the installer script"
        exit 1
    fi

    bash install_pro_en.sh "$INSTALL_KEY"
    local rc=$?

    # Cleanup
    rm -f install_pro_en.sh

    if [[ $rc -ne 0 ]]; then
        error "aaPanel installation failed (exit code: $rc)"
        exit 1
    fi

    success "aaPanel Pro installed successfully"
    info "Proceeding to patch..."
    do_patch
}

# --- Patch license ---
do_patch() {
    header "Patch aaPanel Pro License"

    if ! is_panel_installed; then
        error "aaPanel is not installed at ${PANEL_PATH}"
        error "Run: bash $0 install"
        exit 1
    fi

    local mac=$(get_mac)
    local server_id=$(generate_server_id)
    local token=$(generate_token "$server_id")
    local now=$(date +%s)
    local mac_md5=$(md5_hash "$mac")
    local access_key=$(md5_hash "access_${server_id}" | cut -c1-32)
    local secret_key=$(md5_hash "secret_${server_id}" | cut -c1-32)

    info "MAC Address: ${mac}"
    info "Server ID:   ${server_id:0:16}..."
    info "Expire:      2038-01-01 (timestamp: ${EXPIRE_TIMESTAMP})"

    # --- Step 1: Backup existing userInfo ---
    mkdir -p "$DATA_PATH"
    if [[ -f "$USERINFO_FILE" ]] && [[ ! -f "$USERINFO_BACKUP" ]]; then
        remove_immutable "$USERINFO_FILE"
        cp -a "$USERINFO_FILE" "$USERINFO_BACKUP"
        success "Backed up original userInfo.json"
    fi

    # --- Step 2: Create userInfo.json ---
    # Remove immutable if already set (re-patching)
    [[ -f "$USERINFO_FILE" ]] && remove_immutable "$USERINFO_FILE"

    cat > "$USERINFO_FILE" <<EOJSON
{
  "id": 12345,
  "uid": 12345,
  "username": "elfanaan",
  "email": "hossamelfanaan@gmail.com",
  "phone": "",
  "avatar": "",
  "token": "${token}",
  "server_id": "${server_id}",
  "access_key": "${access_key}",
  "secret_key": "${secret_key}",
  "login_time": ${now},
  "expire_time": ${EXPIRE_TIMESTAMP},
  "plan": "pro",
  "permissions": [
    "all"
  ],
  "is_mock": true
}
EOJSON

    set_immutable "$USERINFO_FILE"
    success "Created userInfo.json (immutable)"

    # --- Step 3: Create .is_pro.pl ---
    [[ -f "$IS_PRO_FILE" ]] && remove_immutable "$IS_PRO_FILE"
    echo -n "True" > "$IS_PRO_FILE"
    set_immutable "$IS_PRO_FILE"
    success "Created .is_pro.pl = True (immutable)"

    # --- Step 4: Create bmac cache files ---
    local cache_file="/tmp/bmac_${mac_md5}"
    local cache_time="/tmp/bmac_${mac_md5}.time"

    [[ -f "$cache_file" ]] && remove_immutable "$cache_file"
    [[ -f "$cache_time" ]] && remove_immutable "$cache_time"

    echo -n "$EXPIRE_TIMESTAMP" > "$cache_file"
    echo -n "$now" > "$cache_time"

    set_immutable "$cache_file"
    set_immutable "$cache_time"
    success "Created bmac cache files (immutable)"

    # --- Step 5: Ensure data directory permissions ---
    chmod 755 "$DATA_PATH"

    # --- Step 6: Restart panel ---
    header "Restarting aaPanel"
    if command -v bt &>/dev/null; then
        bt restart
        success "aaPanel restarted"
    elif [[ -f /etc/init.d/bt ]]; then
        /etc/init.d/bt restart
        success "aaPanel restarted"
    else
        warn "Restart command not found. Please restart manually: bt restart"
    fi

    echo ""
    echo -e "${GREEN}${BOLD}══════════════════════════════════════════${NC}"
    echo -e "${GREEN}${BOLD}  ✅ PATCH SUCCEEDED!                    ${NC}"
    echo -e "${GREEN}${BOLD}  Plan: PRO | Expire: 2038-01-01         ${NC}"
    echo -e "${GREEN}${BOLD}══════════════════════════════════════════${NC}"
    echo ""
}

# --- Unpatch / Restore ---
do_unpatch() {
    header "Unpatch - Restore Original"

    if ! is_panel_installed; then
        error "aaPanel is not installed"
        exit 1
    fi

    # Restore userInfo.json
    if [[ -f "$USERINFO_FILE" ]]; then
        remove_immutable "$USERINFO_FILE"
        if [[ -f "$USERINFO_BACKUP" ]]; then
            cp -a "$USERINFO_BACKUP" "$USERINFO_FILE"
            success "Restored userInfo.json from backup"
        else
            rm -f "$USERINFO_FILE"
            success "Removed mock userInfo.json"
        fi
    fi

    # Remove .is_pro.pl
    if [[ -f "$IS_PRO_FILE" ]]; then
        remove_immutable "$IS_PRO_FILE"
        rm -f "$IS_PRO_FILE"
        success "Removed .is_pro.pl"
    fi

    # Remove bmac cache files
    local mac=$(get_mac)
    local mac_md5=$(md5_hash "$mac")
    local cache_file="/tmp/bmac_${mac_md5}"
    local cache_time="/tmp/bmac_${mac_md5}.time"

    for f in "$cache_file" "$cache_time"; do
        if [[ -f "$f" ]]; then
            remove_immutable "$f"
            rm -f "$f"
            success "Removed cache: $f"
        fi
    done

    # Remove plugin cache if exists
    local plugin_cache="${DATA_PATH}/plugin_bin.pl"
    if [[ -f "$plugin_cache" ]]; then
        rm -f "$plugin_cache" 2>/dev/null
        success "Removed plugin cache"
    fi

    # Restart panel
    if command -v bt &>/dev/null; then
        bt restart
        success "aaPanel restarted"
    elif [[ -f /etc/init.d/bt ]]; then
        /etc/init.d/bt restart
        success "aaPanel restarted"
    fi

    echo ""
    success "Patch removed and original state restored!"
    echo ""
}

# --- Status check ---
do_status() {
    header "aaPanel License Status"

    # Check panel installed
    if is_panel_installed; then
        success "aaPanel: INSTALLED (${PANEL_PATH})"
    else
        error "aaPanel: NOT INSTALLED"
        return
    fi

    echo ""

    # Check userInfo.json
    if [[ -f "$USERINFO_FILE" ]]; then
        local plan=$(grep -o '"plan"[[:space:]]*:[[:space:]]*"[^"]*"' "$USERINFO_FILE" | head -1 | cut -d'"' -f4)
        local user=$(grep -o '"username"[[:space:]]*:[[:space:]]*"[^"]*"' "$USERINFO_FILE" | head -1 | cut -d'"' -f4)
        local is_mock=$(grep -o '"is_mock"[[:space:]]*:[[:space:]]*true' "$USERINFO_FILE")
        local expire_ts=$(grep -o '"expire_time"[[:space:]]*:[[:space:]]*[0-9]*' "$USERINFO_FILE" | head -1 | grep -o '[0-9]*$')

        if [[ -n "$is_mock" ]]; then
            success "userInfo.json: MOCK ACTIVE"
        else
            info "userInfo.json: ORIGINAL"
        fi
        info "  User: ${user:-N/A}"
        info "  Plan: ${plan:-N/A}"
        if [[ -n "$expire_ts" ]]; then
            local expire_date=$(date -d "@${expire_ts}" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo "timestamp: $expire_ts")
            info "  Expire: ${expire_date}"
        fi

        # Check protection
        if lsattr "$USERINFO_FILE" 2>/dev/null | grep -q 'i'; then
            success "  Protection: IMMUTABLE"
        else
            local mode=$(stat -c '%a' "$USERINFO_FILE" 2>/dev/null)
            if [[ "$mode" == "444" ]]; then
                success "  Protection: READONLY"
            else
                warn "  Protection: WRITABLE (mode: ${mode})"
            fi
        fi
    else
        error "userInfo.json: NOT FOUND"
    fi

    echo ""

    # Check .is_pro.pl
    if [[ -f "$IS_PRO_FILE" ]]; then
        local content=$(cat "$IS_PRO_FILE" 2>/dev/null)
        if [[ "$content" == "True" ]]; then
            success ".is_pro.pl: TRUE"
        else
            warn ".is_pro.pl: ${content}"
        fi
    else
        error ".is_pro.pl: NOT FOUND"
    fi

    echo ""

    # Check bmac cache
    local mac=$(get_mac)
    local mac_md5=$(md5_hash "$mac")
    local cache_file="/tmp/bmac_${mac_md5}"

    if [[ -f "$cache_file" ]]; then
        local pro_expire=$(cat "$cache_file" 2>/dev/null)
        local now=$(date +%s)
        if [[ "$pro_expire" -gt "$now" ]] 2>/dev/null; then
            local expire_date=$(date -d "@${pro_expire}" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo "timestamp: $pro_expire")
            success "License Cache: PRO ACTIVE (expires: ${expire_date})"
            if lsattr "$cache_file" 2>/dev/null | grep -q 'i'; then
                success "  Protection: IMMUTABLE"
            else
                warn "  Protection: WRITABLE"
            fi
        else
            error "License Cache: EXPIRED"
        fi
    else
        error "License Cache: NOT FOUND"
    fi

    echo ""

    # Check backup
    if [[ -f "$USERINFO_BACKUP" ]]; then
        success "Backup: EXISTS (${USERINFO_BACKUP})"
    else
        info "Backup: NONE"
    fi

    echo ""
}

# === MAIN MENU ===
show_help() {
    echo -e "${CYAN}${BOLD}"
    echo "╔══════════════════════════════════════════════╗"
    echo "║   aaPanel Pro - All-in-One Activation Tool   ║"
    echo "╚══════════════════════════════════════════════╝"
    echo -e "${NC}"
    echo "Usage: bash $0 [command]"
    echo ""
    echo "Commands:"
    echo "  install     Install aaPanel Pro + auto patch"
    echo "  patch       Patch license only (already installed)"
    echo "  unpatch     Remove patch, restore original state"
    echo "  status      Check current status"
    echo "  help        Show this help"
    echo ""
    echo "If no command is given:"
    echo "  - aaPanel not installed → auto install + patch"
    echo "  - aaPanel installed     → auto patch"
    echo ""
}

main() {
    check_root

    case "${1:-auto}" in
        install)
            do_install
            ;;
        patch)
            do_patch
            ;;
        unpatch)
            do_unpatch
            ;;
        status)
            do_status
            ;;
        help|--help|-h)
            show_help
            ;;
        auto)
            if is_panel_installed; then
                info "aaPanel is installed → proceeding to patch..."
                do_patch
            else
                info "aaPanel is not installed → proceeding to install + patch..."
                do_install
            fi
            ;;
        *)
            error "Invalid command: $1"
            show_help
            exit 1
            ;;
    esac
}

main "$@"
