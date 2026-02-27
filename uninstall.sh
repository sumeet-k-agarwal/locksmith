#!/bin/bash
set -e

echo "Uninstalling Locksmith..."

rm -f "$HOME/Library/Application Support/SwiftBar/Plugins/locksmith.1h.sh"
rm -rf "$HOME/.config/locksmith"
rm -f /tmp/locksmith-fix-*.sh

echo "✅ Locksmith removed."
echo "   SwiftBar was not removed. Uninstall it separately if needed."
