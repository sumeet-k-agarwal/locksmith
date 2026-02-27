#!/bin/bash

# Locksmith — macOS menu bar credential monitor (SwiftBar plugin)
# https://github.com/sumeet-k-agarwal/locksmith

# <swiftbar.hideAbout>true</swiftbar.hideAbout>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <swiftbar.hideSwiftBar>true</swiftbar.hideSwiftBar>

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"

# Import full PATH and env vars from user's login shell (zsh)
eval "$(/bin/zsh -lic 'echo "export PATH=\"$PATH\""; env' 2>/dev/null | grep -E '^(export PATH=|AWS_|GCP_|GOOGLE_|CLOUDSDK_|GITHUB_|AXIOM_|NOTION_)' | sed 's/^\([A-Z_]*=\)/export \1/')"

ICON_DIR="$HOME/.config/locksmith/icons"
CONFIG_FILE="$HOME/.config/locksmith/config"
PLUGIN_PATH="${SWIFTBAR_PLUGIN_PATH:-$HOME/Library/Application Support/SwiftBar/Plugins/locksmith.1h.sh}"

ALL_SERVICES="aws gcp github axiom workos slack linear notion gmail"

# --- Config ---

init_config() {
    if [ ! -f "$CONFIG_FILE" ]; then
        mkdir -p "$(dirname "$CONFIG_FILE")"
        for svc in $ALL_SERVICES; do
            echo "$svc=1"
        done > "$CONFIG_FILE"
    fi
}

is_enabled() {
    grep -q "^$1=1$" "$CONFIG_FILE" 2>/dev/null
}

toggle_service() {
    local svc="$1"
    if is_enabled "$svc"; then
        sed -i '' "s/^${svc}=1$/${svc}=0/" "$CONFIG_FILE"
    else
        if grep -q "^${svc}=" "$CONFIG_FILE" 2>/dev/null; then
            sed -i '' "s/^${svc}=0$/${svc}=1/" "$CONFIG_FILE"
        else
            echo "${svc}=1" >> "$CONFIG_FILE"
        fi
    fi
}

if [ "$1" = "toggle" ] && [ -n "$2" ]; then
    init_config
    toggle_service "$2"
    exit 0
fi

init_config

icon_b64() {
    local icon_file="$ICON_DIR/$1.png"
    if [ -f "$icon_file" ]; then
        base64 -i "$icon_file" 2>/dev/null
    fi
}

# --- Check functions ---

check_aws() {
    local output
    output=$(aws sts get-caller-identity 2>&1)
    if [ $? -eq 0 ]; then
        local account remaining
        account=$(echo "$output" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('Account','?'))" 2>/dev/null)
        remaining=$(python3 -c "
import json,glob,os
from datetime import datetime,timezone
best=-1
for f in glob.glob(os.path.expanduser('~/.aws/sso/cache/*.json')):
    try:
        d=json.load(open(f))
        exp=d.get('expiresAt','')
        if not exp: continue
        e=datetime.fromisoformat(exp.replace('Z','+00:00'))
        r=(e-datetime.now(timezone.utc)).total_seconds()/3600
        if r>best: best=r
    except: pass
if best>0:
    if best>1: print(f'({best:.0f}h remaining)')
    else: print(f'({best*60:.0f}m remaining)')
" 2>/dev/null)
        echo "ok|Account $account ${remaining}"
    else
        if echo "$output" | grep -qi "expired\|refresh failed"; then
            echo "expired|Token expired — run aws sso login"
        elif echo "$output" | grep -qi "credential\|unable to locate"; then
            echo "missing|No credentials configured"
        else
            echo "error|${output:0:80}"
        fi
    fi
}

check_gcp() {
    local account token
    account=$(gcloud config get-value account 2>/dev/null)
    token=$(gcloud auth print-access-token 2>&1)
    if [ $? -eq 0 ] && [ ${#token} -gt 20 ]; then
        echo "ok|$account"
    else
        echo "expired|Not authenticated — run gcloud auth login"
    fi
}

check_github() {
    local output
    output=$(gh auth status 2>&1)
    if [ $? -eq 0 ]; then
        local user expiry
        user=$(echo "$output" | grep -o 'account [^ ]*' | head -1 | awk '{print $2}')
        expiry=$(echo "$output" | grep -oi 'expir[^ ]*' | head -1)
        if [ -n "$expiry" ]; then
            echo "ok|$user ($expiry)"
        else
            echo "ok|$user"
        fi
    else
        if echo "$output" | grep -qi "not logged"; then
            echo "expired|Not logged in — run gh auth login"
        else
            echo "error|${output:0:80}"
        fi
    fi
}

check_axiom() {
    local token org http_code
    token=$(grep 'token' ~/.axiom.toml 2>/dev/null | head -1 | awk -F'"' '{print $2}')
    org=$(grep 'org_id' ~/.axiom.toml 2>/dev/null | head -1 | awk -F'"' '{print $2}')
    if [ -z "$token" ]; then
        echo "missing|No config — run axiom auth login"
        return
    fi
    http_code=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 \
        -H "Authorization: Bearer $token" -H "X-Axiom-Org-Id: $org" \
        "https://api.axiom.co/v1/datasets" 2>/dev/null)
    if [ "$http_code" = "200" ]; then echo "ok|$org"
    elif [ "$http_code" = "401" ] || [ "$http_code" = "403" ]; then echo "expired|Token invalid — run axiom auth login"
    elif [ "$http_code" = "000" ]; then echo "error|Network timeout"
    else echo "error|HTTP $http_code"; fi
}

check_workos() {
    local auth_file="$HOME/.factory/auth.encrypted"
    if [ ! -f "$auth_file" ]; then
        echo "missing|No auth file found"
        return
    fi
    local result
    result=$(python3 -c "
import base64,json,time,sys
try:
    with open('$auth_file','r') as f: auth=json.load(f)
    t=auth.get('access_token',''); parts=t.split('.')
    if len(parts)!=3: print('error|Invalid token'); sys.exit(0)
    p=parts[1]+'='*(4-len(parts[1])%4)
    payload=json.loads(base64.b64decode(p))
    r=payload.get('exp',0)-time.time(); e=payload.get('email','?')
    if r>60: print(f'ok|{e} ({r/3600:.0f}h remaining)')
    else: print('expired|Token expired')
except Exception as ex: print(f'error|{str(ex)[:60]}')
" 2>/dev/null)
    if [ -n "$result" ]; then echo "$result"
    else echo "error|Failed to check token"; fi
}

check_slack() {
    if pgrep -x Slack >/dev/null 2>&1; then
        local ws
        ws=$(python3 -c "
import json,os
f=os.path.expanduser('~/Library/Application Support/Slack/storage/root-state.json')
if os.path.exists(f):
    d=json.load(open(f))
    ws=d.get('workspaces',{})
    names=[v.get('name','') for v in ws.values() if isinstance(v,dict) and v.get('name')]
    print(', '.join(names) if names else 'connected')
else:
    print('connected')
" 2>/dev/null)
        echo "ok|${ws:-connected}"
    else
        echo "warn|Not running"
    fi
}

check_linear() {
    if pgrep -x Linear >/dev/null 2>&1; then
        local ws
        ws=$(python3 -c "
import json,os
f=os.path.expanduser('~/Library/Application Support/Linear/sentry/scope_v3.json')
if os.path.exists(f):
    d=json.load(open(f))
    scope=d.get('scope',{})
    bcs=scope.get('breadcrumbs',[])
    for bc in bcs:
        url=bc.get('data',{}).get('url','')
        if 'linear.app/' in url:
            parts=url.split('linear.app/')[1].split('/')
            if parts[0]: print(parts[0]); break
" 2>/dev/null)
        echo "ok|${ws:-connected}"
    else
        echo "warn|Not running"
    fi
}

check_notion() {
    if pgrep -x Notion >/dev/null 2>&1; then
        echo "ok|connected"
    else
        echo "warn|Not running"
    fi
}

check_gmail() {
    if pgrep -x Mail >/dev/null 2>&1; then
        local account
        account=$(osascript -e 'tell application "Mail" to get email addresses of accounts' 2>/dev/null | head -1)
        echo "ok|${account:-connected}"
    else
        echo "warn|Not running"
    fi
}

# --- Display name / fix command lookup ---

display_name() {
    case "$1" in
        aws) echo "AWS";; gcp) echo "GCP";; github) echo "GitHub";;
        axiom) echo "Axiom";; workos) echo "WorkOS";; slack) echo "Slack";;
        linear) echo "Linear";; notion) echo "Notion";; gmail) echo "Gmail";;
    esac
}

fix_cmd() {
    case "$1" in
        aws) echo "aws sso login";; gcp) echo "gcloud auth login";;
        github) echo "gh auth login";; axiom) echo "axiom auth login";;
        workos) echo "echo 'Re-authenticate via your app'";; slack) echo "open -a Slack";;
        linear) echo "open -a Linear";; notion) echo "open -a Notion";;
        gmail) echo "open -a Mail";;
    esac
}

is_cred_service() {
    case "$1" in aws|gcp|github|axiom|workos) return 0;; *) return 1;; esac
}

# --- Run checks and render ---

issues=0
items=""
first=true

for svc in $ALL_SERVICES; do
    is_enabled "$svc" || continue

    result=$(check_${svc})
    status="${result%%|*}"
    detail="${result#*|}"
    name=$(display_name "$svc")
    fix=$(fix_cmd "$svc")
    padded=$(printf "%-8s" "$name")
    icon=$(icon_b64 "$svc")

    case "$status" in
        ok)      si="✅" ;;
        warn)    si="🟡" ;;
        expired) si="🔴" ;;
        missing) si="🔴" ;;
        *)       si="⚠️" ;;
    esac

    if is_cred_service "$svc" && [ "$status" != "ok" ]; then
        issues=$((issues + 1))
    fi

    if [ "$first" = true ]; then first=false; else items="${items}
---"; fi

    items="${items}
${si} ${padded} — ${detail} | image=${icon} width=18 height=18 font=Menlo size=13"

    if [ "$status" != "ok" ] && [ -n "$fix" ]; then
        script="/tmp/locksmith-fix-${name}.command"
        cat > "$script" <<FIXEOF
#!/bin/bash
export PATH="/opt/homebrew/bin:/usr/local/bin:\$PATH"
$fix
"$HOME/Library/Application Support/SwiftBar/Plugins/locksmith.1h.sh"
osascript -e 'tell app "Terminal" to close front window' 2>/dev/null &
exit 0
FIXEOF
        chmod +x "$script"
        opener="/tmp/locksmith-open-${name}.sh"
        echo "#!/bin/bash" > "$opener"
        echo "open \"$script\"" >> "$opener"
        chmod +x "$opener"
        items="${items}
--🔄 Fix: ${fix} | bash=${opener} terminal=false refresh=true"
    fi

    items="${items}
--🔃 Recheck ${name} | refresh=true"
done

# --- Output ---

if [ "$issues" -eq 0 ]; then
    echo "🔑"
else
    echo "🔑 $issues | color=red"
fi

echo "---"
echo "$items"

echo "---"
echo "⚙️  Settings"
for svc in $ALL_SERVICES; do
    name=$(display_name "$svc")
    if is_enabled "$svc"; then
        echo "--✓ $name | bash=$PLUGIN_PATH param1=toggle param2=$svc terminal=false refresh=true"
    else
        echo "--   $name | bash=$PLUGIN_PATH param1=toggle param2=$svc terminal=false refresh=true"
    fi
done

echo "---"
echo "Refresh All | refresh=true"
echo "Last checked: $(date '+%H:%M') | size=11"
