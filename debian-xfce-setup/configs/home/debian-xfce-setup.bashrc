# Shell customizations managed by DE_Setup.
# Module 05 inlines this file into ~/.bashrc between the
# "# >>> debian-xfce-setup >>>" / "# <<< debian-xfce-setup <<<" markers
# (everything lives in .bashrc; no separate rc directory on the target).

alias s='sudo'
alias upd='sudo apt update'
alias lupgrd='sudo apt list --upgradable'
alias upgr='sudo aptitude upgrade'

alias fstab='sudo nano /etc/fstab'
alias rb='sudo reboot'
alias inst='sudo aptitude install'
alias list='sudo apt list'
alias grb='sudo nano /etc/default/grub'
alias grbcfg='sudo cat /boot/grub/grub.cfg'
alias updgrb='sudo update-grub'

# OpenCode
alias oc='opencode'
alias ocupgr='opencode upgrade'

case ":$PATH:" in
  *":$HOME/.opencode/bin:"*) ;;
  *) PATH="$HOME/.opencode/bin:$PATH" ;;
esac
export PATH

# OpenCode Claude-Code compatibility: do not read ~/.claude prompts/skills.
# Uncomment OPENCODE_DISABLE_CLAUDE_CODE=1 to disable all .claude reads.
export OPENCODE_DISABLE_CLAUDE_CODE_PROMPT=1
export OPENCODE_DISABLE_CLAUDE_CODE_SKILLS=1

# Hetzner / WireGuard convenience variables.
export HETZNER_USER="zheka"
export HETZNER_AM5_IP="138.201.82.251"
export HETZNER_VM_IP="88.198.151.101"

export WG_SERVER_PUB="mUH1G3p6raagRmnvmDvx/V7+aYTX43njMcFzc+P2fTA="
export WG_DESK_PUB="vs9HaRuk3azBPpXP1PIQRko+KYPPQLFEHpQVOeUnR1A="

# Clean-up (from AM5 .bashrc): aged backups/apt cache/logs + journal vacuum.
# The log find is restricted to files/symlinks so aged directories do not
# make it exit nonzero (which previously skipped the trailing `clear`).
alias vaclogs='sudo journalctl --vacuum-size=200M'
alias clean='sudo find /var/backups -atime +50 -mtime +31 -delete && sudo find /var/cache/apt -name "*.deb" -mtime +10 -delete && sudo find /var/log -mindepth 1 \( -type f -o -type l \) -atime +45 -mtime +31 -delete && sudo journalctl --vacuum-size=200M; clear'

# Python / uv helpers (from AM5 .bashrc; uv may not be installed yet).
alias py='python3 '
alias pipb='pip install'
alias pipsrc='pip install --no-binary :all:'
alias ext="uv pip install --no-build-isolation -e ."
alias gccinst="CC=gcc CXX=g++ uv pip install --no-build-isolation -e ."
alias uvupd="uv self update && uv lock --upgrade"

# Git checkpoint (from AM5 .bashrc).
alias gsv='git add -A && git commit -m "checkpoint $(date "+%Y-%m-%d %H:%M")"'

# Serena MCP via uvx (from AM5 .bashrc; requires uv).
alias serena="uvx --from git+https://github.com/oraios/serena serena"
alias serena_mcp="uvx --from git+https://github.com/oraios/serena serena start-mcp-server"
alias serena_ide="uvx --from git+https://github.com/oraios/serena serena start-mcp-server --context ide-assistant --mode editing"
alias serena_agent="uvx --from git+https://github.com/oraios/serena serena start-mcp-server --context agent"
