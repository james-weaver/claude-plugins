# Vibecheck: shared helpers, sourced by hook.sh, score.sh, try.sh and status.sh.
#
# Locks are flock(2) locks on plain files ($state.busy, $state.lock, errors.log.lock),
# taken through perl because macOS has no flock command. The kernel drops a lock
# when the last process holding it exits, however it exits (SIGKILL, crash,
# reboot), so a lock can never be left stale and nothing ever has to delete one.

# flock_fd <fd> [wait_seconds]: lock the file open on <fd> in this shell.
# 0 (the default) means don't wait. Returns 1 if the lock is held elsewhere.
# The lock belongs to the open file, so it stays held after perl exits, for as
# long as this shell (or any child that inherited <fd>) keeps the fd open.
flock_fd() {
  perl -MFcntl=:flock -e '
    open(my $f, ">&=", $ARGV[0]) or exit 2;
    if ($ARGV[1] > 0) {
      local $SIG{ALRM} = sub { exit 1 }; alarm $ARGV[1];
      flock($f, LOCK_EX) or exit 1;
    } else {
      flock($f, LOCK_EX | LOCK_NB) or exit 1;
    }' "$1" "${2:-0}"
}

# is_locked <file>: true if another process holds a lock on <file>. Read-only.
is_locked() {
  [ -f "$1" ] || return 1
  ! perl -MFcntl=:flock -e 'open(my $f, "<", $ARGV[0]) or exit 0; flock($f, LOCK_EX | LOCK_NB) or exit 1' "$1"
}

# Versions before this one used empty directories as markers; remove any left over.
clear_legacy_marker() { [ -d "$1" ] && rmdir "$1" 2>/dev/null; return 0; }

# update_state <state> <jq args...>: apply a jq program to the state file
# atomically, through a unique temp file. Call it while holding $state.lock.
# jq -e fails on empty output, so an empty file is never written over the state.
update_state() {
  local state=$1 tmp; shift
  tmp=$(mktemp "$state.XXXXXX") || return 1
  if jq -e "$@" "$state" >"$tmp"; then mv "$tmp" "$state"; else rm -f "$tmp"; return 1; fi
}
