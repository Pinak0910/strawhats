#!/usr/bin/env bash
# One-command setup of the StrawHats crew on this machine.
#   git clone <your-strawhats-repo> ~/strawhats && ~/strawhats/install.sh
# Safe to re-run: it also updates an existing install.
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
BIN_DIR="${STRAWHATS_BIN_DIR:-$HOME/.local/bin}"

command -v claude >/dev/null || { echo "Claude Code CLI ('claude') is required: https://claude.com/claude-code" >&2; exit 1; }
command -v git >/dev/null || { echo "git is required" >&2; exit 1; }

chmod +x "$ROOT/bin/strawhats" "$ROOT/hooks/stop-guard.sh" "$ROOT/hooks/guard-git.sh" "$ROOT/install.sh"

# 1. record this clone as the crew home, and put the `strawhats` command on PATH
CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/strawhats"; mkdir -p "$CONF_DIR"; echo "$ROOT" > "$CONF_DIR/home"
mkdir -p "$BIN_DIR"
ln -sfn "$ROOT/bin/strawhats" "$BIN_DIR/strawhats"
case ":$PATH:" in *":$BIN_DIR:"*) ;; *) echo "NOTE: add $BIN_DIR to your PATH (e.g. in ~/.bashrc: export PATH=\"$BIN_DIR:\$PATH\")";; esac

# 2. /strawhats (kickoff chat) is a personal skill, so it has no plugin prefix
SKILLS_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills"; mkdir -p "$SKILLS_DIR"
ln -sfn "$ROOT/user-skills/strawhats" "$SKILLS_DIR/strawhats"

# 3. the plugin: this clone is the marketplace, installed at user scope (every project)
claude plugin validate "$ROOT" >/dev/null
if claude plugin marketplace list 2>/dev/null | grep -q 'strawhats'; then
  claude plugin marketplace update strawhats >/dev/null
else
  claude plugin marketplace add "$ROOT" >/dev/null
fi
if claude plugin list 2>/dev/null | grep -q 'strawhats@strawhats'; then
  claude plugin update strawhats@strawhats >/dev/null || true
else
  claude plugin install strawhats@strawhats --scope user >/dev/null
fi

echo "StrawHats installed."
echo "  In Claude Code (any project):  /strawhats   (talk it through with Luffy, then sail)"
echo "                                /strawhats:go \"<requirement>\""
echo "  From a terminal:               strawhats \"<requirement>\""
echo "  Check your setup:              strawhats doctor"
echo "After pulling crew updates, re-run this script (or /reload-plugins in open sessions)."
