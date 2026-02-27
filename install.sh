#!/bin/bash
set -e

echo "🔑 Installing Locksmith..."

# Check for SwiftBar
if [ ! -d "/Applications/SwiftBar.app" ]; then
    echo "SwiftBar not found. Installing via Homebrew..."
    if ! command -v brew &>/dev/null; then
        echo "Error: Homebrew is required. Install from https://brew.sh"
        exit 1
    fi
    brew install --cask swiftbar
fi

PLUGIN_DIR="$HOME/Library/Application Support/SwiftBar/Plugins"
ICON_DIR="$HOME/.config/locksmith/icons"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

mkdir -p "$PLUGIN_DIR"
mkdir -p "$ICON_DIR"

# Copy plugin
cp "$SCRIPT_DIR/locksmith.1h.sh" "$PLUGIN_DIR/locksmith.1h.sh"
chmod +x "$PLUGIN_DIR/locksmith.1h.sh"

# Copy icons if available
if [ -d "$SCRIPT_DIR/icons" ]; then
    cp "$SCRIPT_DIR/icons/"*.png "$ICON_DIR/" 2>/dev/null || true
    echo "  Icons installed to $ICON_DIR"
fi

# Create default config (all services enabled)
CONFIG="$HOME/.config/locksmith/config"
if [ ! -f "$CONFIG" ]; then
    cat > "$CONFIG" <<EOF
aws=1
gcp=1
github=1
axiom=1
workos=1
slack=1
linear=1
notion=1
gmail=1
EOF
    echo "  Default config created at $CONFIG"
    echo "  Edit this file to enable/disable services (1=on, 0=off)"
fi

echo ""
echo "✅ Locksmith installed!"
echo ""
echo "   Plugin: $PLUGIN_DIR/locksmith.1h.sh"
echo "   Config: $CONFIG"
echo "   Icons:  $ICON_DIR"
echo ""
echo "   Open SwiftBar and set the plugin directory to:"
echo "   $PLUGIN_DIR"
echo ""
echo "   You should see 🔑 in your menu bar."
