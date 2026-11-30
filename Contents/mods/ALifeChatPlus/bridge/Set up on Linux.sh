#!/usr/bin/env bash
# A-Life NPC Overhaul - AI helper setup for LINUX. Run once:   bash "Set up on Linux.sh"
# Makes the helper start when you log in (~/.config/autostart) and starts it now. Everything else (Ollama, a model,
# Player2, a cloud AI, speech to text, NPC voices) is set up in game: A-Life window > AI tab.
# Run it again any time to restart the helper.   Turn the AI off:  bash "Set up on Linux.sh" --stop   (back on: --on)
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
py="$(command -v python3 || command -v python)"
if [ -z "$py" ] || ! "$py" -c "import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)" 2>/dev/null; then
  echo "Python 3.8 or newer is needed (every desktop Linux has it). Install python3 with your package manager, then run this again."
  exit 1
fi
case "$1" in
  --stop) exec "$py" -I "$here/alifeai_helper.py" --stop ;;
  --on) exec "$py" -I "$here/alifeai_helper.py" --on ;;
esac
"$py" -I "$here/alifeai_helper.py" --setup || exit 1
echo
echo "Done. Start Project Zomboid and open the AI tab. Helper log: ~/Zomboid/Lua/alifeai_helper_log.txt"
