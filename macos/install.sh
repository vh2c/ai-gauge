#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

echo "=========================================================="
echo " ⚡ AI Gauge - Smart AI Quota Monitor (macOS)"
echo " Developed by VH2C • https://vh2c.com.br"
echo "=========================================================="
echo ""

# ----------------------------------------------------
# 1. SCAN DE APLICATIVOS DE IA INSTALADOS
# ----------------------------------------------------
echo "🔍 Scanning for AI apps and sessions on this computer..."

CONFIG_DIR="${HOME}/.config/UniversalAIQuota"
CONFIG_FILE="${CONFIG_DIR}/config.json"
mkdir -p "${CONFIG_DIR}"

HAS_ANTIGRAVITY=false
HAS_CLAUDE=false
HAS_CHATGPT=false
HAS_CURSOR=false
HAS_COPILOT=false
HAS_GEMINI=false

# Antigravity (App, process, or local config)
if pgrep -i Antigravity >/dev/null 2>&1 || [ -d "/Applications/Antigravity.app" ] || [ -d "$HOME/.gemini/antigravity" ]; then
    HAS_ANTIGRAVITY=true
fi

# Claude (Keychain session, ~/.claude, /Applications/Claude.app, or claude CLI)
if /usr/bin/security find-generic-password -a "$USER" -s "Claude Code-credentials" >/dev/null 2>&1 || [ -d "$HOME/.claude" ] || [ -d "/Applications/Claude.app" ] || command -v claude >/dev/null 2>&1; then
    HAS_CLAUDE=true
fi

# ChatGPT (Desktop ~/.codex/auth.json, Keychain, or /Applications/ChatGPT.app)
if [ -f "$HOME/.codex/auth.json" ] || /usr/bin/security find-generic-password -a "$USER" -s "ChatGPT-credentials" >/dev/null 2>&1 || [ -d "/Applications/ChatGPT.app" ]; then
    HAS_CHATGPT=true
fi

# Cursor (App, support directory, or running process)
if [ -d "/Applications/Cursor.app" ] || [ -d "$HOME/Library/Application Support/Cursor" ] || pgrep -i Cursor >/dev/null 2>&1; then
    HAS_CURSOR=true
fi

# GitHub Copilot (Visual Studio Code or Copilot storage)
if [ -d "/Applications/Visual Studio Code.app" ] || [ -d "$HOME/Library/Application Support/Code/User/globalStorage/github.copilot-chat" ] || command -v gh >/dev/null 2>&1; then
    HAS_COPILOT=true
fi

# Gemini (API Key configured in environment or existing config)
if [ -n "$GEMINI_API_KEY" ]; then
    HAS_GEMINI=true
elif [ -f "$CONFIG_FILE" ] && grep -A 3 '"gemini"' "$CONFIG_FILE" 2>/dev/null | grep -q '"api_key": "[^"]\+'; then
    HAS_GEMINI=true
fi

echo "  [1] ⚡ Antigravity:       $([ "$HAS_ANTIGRAVITY" = true ] && echo "✓ Detected on this Mac" || echo "○ Not detected (optional)")"
echo "  [2] 🟣 Claude (Pro/Code): $([ "$HAS_CLAUDE" = true ] && echo "✓ Session / Token detected" || echo "○ Not detected (optional)")"
echo "  [3] 🟢 ChatGPT (Desktop): $([ "$HAS_CHATGPT" = true ] && echo "✓ Desktop Session / Codex detected" || echo "○ Not detected (optional)")"
echo "  [4] 🔮 Cursor (IDE):      $([ "$HAS_CURSOR" = true ] && echo "✓ Detected on this Mac" || echo "○ Not detected (optional)")"
echo "  [5] 🔴 Copilot (VS Code): $([ "$HAS_COPILOT" = true ] && echo "✓ Detected on this Mac (VS Code)" || echo "○ Not detected (optional)")"
echo "  [6] 🔷 Gemini (Studio):   $([ "$HAS_GEMINI" = true ] && echo "✓ Key configured" || echo "○ API key (optional)")"
echo ""

# ----------------------------------------------------
# 2. PERGUNTA INICIAL AO USUÁRIO
# ----------------------------------------------------
ENABLE_ANTI=true
ENABLE_CLAUDE=$HAS_CLAUDE
ENABLE_CHATGPT=$HAS_CHATGPT
ENABLE_CURSOR=$HAS_CURSOR
ENABLE_COPILOT=$HAS_COPILOT
ENABLE_GEMINI=$HAS_GEMINI

if [ -t 0 ] && { [ ! -f "$CONFIG_FILE" ] || [[ "$*" == *"--setup"* ]]; }; then
    echo "📋 Which quotas do you want to monitor in AI Gauge?"
    echo "   Press ENTER to monitor everything detected [Recommended],"
    echo "   or type the numbers you want, separated by commas (e.g. 1,2,3):"
    read -r -p "   Your choice [Default: Detected]: " USER_CHOICE
    
    if [ -n "$USER_CHOICE" ]; then
        ENABLE_ANTI=false
        ENABLE_CLAUDE=false
        ENABLE_CHATGPT=false
        ENABLE_CURSOR=false
        ENABLE_COPILOT=false
        ENABLE_GEMINI=false
        [[ "$USER_CHOICE" =~ 1 ]] && ENABLE_ANTI=true
        [[ "$USER_CHOICE" =~ 2 ]] && ENABLE_CLAUDE=true
        [[ "$USER_CHOICE" =~ 3 ]] && ENABLE_CHATGPT=true
        [[ "$USER_CHOICE" =~ 4 ]] && ENABLE_CURSOR=true
        [[ "$USER_CHOICE" =~ 5 ]] && ENABLE_COPILOT=true
        [[ "$USER_CHOICE" =~ 6 ]] && ENABLE_GEMINI=true
    fi
    echo ""
    echo "💡 Note: You can add or remove items at any time later in the app's Settings (⌘,)."
    echo ""
fi

# Gravar config inicial caso não exista ou se solicitado
if [ ! -f "$CONFIG_FILE" ] || [[ "$*" == *"--setup"* ]]; then
    python3 -c "
import json, os
true, false = True, False
p = '$CONFIG_FILE'
cfg = {
    'providers': {
        'antigravity': {'enabled': $ENABLE_ANTI},
        'claude_pro': {'enabled': $ENABLE_CLAUDE},
        'chatgpt_subscription': {'enabled': $ENABLE_CHATGPT},
        'cursor': {'enabled': $ENABLE_CURSOR},
        'github_copilot': {'enabled': $ENABLE_COPILOT},
        'gemini': {'enabled': $ENABLE_GEMINI, 'api_key': os.environ.get('GEMINI_API_KEY', '')},
        'openai': {'enabled': False, 'api_key': ''},
        'anthropic': {'enabled': False, 'api_key': ''}
    },
    'refresh_interval_seconds': 30,
    'hidden_hud_gauges': [],
    'launch_at_login': True,
    'onboarding_completed': True
}
os.makedirs(os.path.dirname(p), exist_ok=True)
with open(p, 'w') as f:
    json.dump(cfg, f, indent=2)
print('✅ Initial configuration saved to ~/.config/UniversalAIQuota/config.json!')
"
fi

# ----------------------------------------------------
# 3. COMPILAÇÃO E INSTALAÇÃO
# ----------------------------------------------------
echo "⚡ Building AI Gauge for macOS..."
"${SCRIPT_DIR}/build.sh"

echo "📲 Installing to /Applications..."
rm -rf "/Applications/Gemini Gauge.app" 2>/dev/null || true
rm -rf "/Applications/AI Gauge.app" 2>/dev/null || true
cp -R "${SCRIPT_DIR}/AI Gauge.app" /Applications/

# Clear quarantine bit
xattr -cr "/Applications/AI Gauge.app" 2>/dev/null || true

# Configure LaunchAgent (default: open at login, unless user explicitly disabled it)
LAUNCH_AGENT_DIR="${HOME}/Library/LaunchAgents"
LAUNCH_AGENT_PLIST="${LAUNCH_AGENT_DIR}/br.com.vh2c.ai-gauge.plist"
SHOULD_AUTOSTART="$(python3 -c "import json, os; p='$CONFIG_FILE'; print('false' if os.path.exists(p) and json.load(open(p)).get('launch_at_login') is False else 'true')" 2>/dev/null || echo true)"
if [ "$SHOULD_AUTOSTART" = "true" ]; then
    mkdir -p "${LAUNCH_AGENT_DIR}"
    cat << 'PLIST_EOF' > "${LAUNCH_AGENT_PLIST}"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>br.com.vh2c.ai-gauge</string>
    <key>ProgramArguments</key>
    <array>
        <string>/usr/bin/open</string>
        <string>/Applications/AI Gauge.app</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
</dict>
</plist>
PLIST_EOF
fi

# Package ZIP for Downloads and Releases
mkdir -p "${REPO_DIR}/dist" "${HOME}/Downloads"
(cd "${SCRIPT_DIR}" && zip -r -y "${REPO_DIR}/dist/AI-Gauge-macOS-vh2c.zip" "AI Gauge.app")
cp "${REPO_DIR}/dist/AI-Gauge-macOS-vh2c.zip" "${HOME}/Downloads/"

echo ""
echo "=========================================================="
echo " 🎉 AI Gauge installed and pre-configured successfully!"
echo " 📍 App: /Applications/AI Gauge.app"
echo " 📦 ZIP archive copied to: ~/Downloads/AI-Gauge-macOS-vh2c.zip"
echo " 💡 Tip: You can open it with 'open \"/Applications/AI Gauge.app\"'"
echo "    and manage quotas at any time in Preferences (⌘,)."
echo "=========================================================="
