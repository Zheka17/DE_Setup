#!/usr/bin/env bash
# Read-only SSH key diagnostic. Run as root on AM5/VM:
#   ssh -t zheka@138.201.82.251 'sudo bash -s' < diag-ssh.sh
set -u

HOME_DIR="$(getent passwd zheka | cut -d: -f6)"
KEY="$HOME_DIR/.ssh/authorized_keys"

echo "=== identity ==="
id
getent passwd zheka
echo "HOME=$HOME_DIR"

echo "=== permissions ==="
ls -ld "$HOME_DIR" "$HOME_DIR/.ssh" "$KEY" 2>&1
stat -c '%A %U:%G %n' "$HOME_DIR" "$HOME_DIR/.ssh" "$KEY" 2>&1

echo "=== authorized_keys ==="
if [[ -f "$KEY" ]]; then
  wc -l "$KEY"
  tail -5 "$KEY"
  ssh-keygen -lf "$KEY" 2>&1
else
  echo "missing: $KEY"
fi

echo "=== effective sshd config ==="
sshd -T 2>&1 | grep -Ei \
  'authorizedkeysfile|authorizedkeyscommand|pubkeyauthentication|strictmodes|allowusers|authenticationmethods|pubkeyaccepted|passwordauthentication'
echo "=== effective sshd config for zheka ==="
sshd -T -C "user=zheka,host=$(hostname),addr=127.0.0.1" 2>&1 | grep -Ei \
  'authorizedkeysfile|authorizedkeyscommand|pubkeyauthentication|strictmodes|allowusers|authenticationmethods|pubkeyaccepted|passwordauthentication'

echo "=== sshd config files ==="
grep -RniE \
  '^[[:space:]]*(AuthorizedKeysFile|AuthorizedKeysCommand|PubkeyAuthentication|StrictModes|AllowUsers|AuthenticationMethods|PubkeyAccepted|PasswordAuthentication)' \
  /etc/ssh/sshd_config /etc/ssh/sshd_config.d 2>/dev/null || true

echo "=== auth log ==="
if [[ -f /var/log/auth.log ]]; then
  tail -40 /var/log/auth.log
else
  journalctl -u ssh --no-pager -n 40 2>&1 || true
fi
