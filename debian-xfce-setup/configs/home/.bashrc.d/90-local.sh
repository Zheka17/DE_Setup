# Shell customizations managed by DE_Setup.
# Sourced from ~/.bashrc by the block installed by module 05.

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
