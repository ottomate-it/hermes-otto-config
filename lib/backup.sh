#!/usr/bin/env bash
# lib/backup.sh — validate and merge-restore an existing Hermes home backup.
# Sourced by otto.sh after lib/common.sh and lib/distro.sh.
# shellcheck shell=bash

_backup_is_hermes_home() {  # directory containing at least one recognized marker
  local dir="$1"
  [ -d "$dir" ] || return 1
  [ -f "$dir/config.yaml" ] || [ -f "$dir/.env" ] || [ -f "$dir/state.db" ] || \
    [ -d "$dir/sessions" ] || [ -d "$dir/skills" ] || [ -d "$dir/memories" ]
}

_backup_find_hermes_home() {  # prints the selected directory
  local root="$1" candidate found
  for candidate in "$root" "$root/.hermes" "$root/home" "$root/home/.hermes"; do
    if _backup_is_hermes_home "$candidate"; then printf '%s' "$candidate"; return 0; fi
  done

  # Also accept an enclosing export directory or other nested layout. Do not
  # follow symlinks while searching untrusted archive contents.
  while IFS= read -r -d '' candidate; do
    if _backup_is_hermes_home "$candidate"; then
      printf '%s' "$candidate"
      return 0
    fi
  done < <(find "$root" -type d -print0 2>/dev/null)
  return 1
}

_backup_describe_root() {  # bounded listing for an actionable no-match error
  local root="$1" listing
  listing="$(find "$root" -mindepth 1 -maxdepth 3 -printf '%y %P\n' 2>/dev/null | sed -n '1,40p')"
  [ -n "$listing" ] || listing="(no entries found)"
  printf '%s' "$listing"
}

# Portable lowercase helper (works on bash 3.2 as well as bash ≥4.4).
_backup_lc() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

_backup_extract() {  # _backup_extract ARCHIVE DEST — caller handles dry-run
  local archive="$1" dest="$2"
  case "$(_backup_lc "$archive")" in
    *.tar.gz|*.tgz)
      run tar -xzf "$archive" -C "$dest" \
        || die "Could not extract tar archive '$archive'. Verify it is a valid .tar.gz/.tgz backup."
      ;;
    *.zip)
      if command_exists unzip; then
        run unzip -q "$archive" -d "$dest" \
          || die "Could not extract ZIP '$archive'. Verify the archive and available disk space."
      elif command_exists python3; then
        run python3 -m zipfile -e "$archive" "$dest" \
          || die "Python could not extract ZIP '$archive'. Verify the archive and available disk space."
      else
        die "Importing .zip requires unzip or python3. Install one, or provide a directory/.tar.gz backup."
      fi
      ;;
    *) die "Unsupported backup '$archive'. Use a directory, .tar.gz, .tgz or .zip file." ;;
  esac
}

_backup_validate_archive() {  # reject traversal and link entries before extraction
  local archive="$1" entries entry
  case "$(_backup_lc "$archive")" in
    *.tar.gz|*.tgz)
      entries="$(tar -tzf "$archive" 2>/dev/null)" || die "Cannot list tar archive '$archive'."
      if tar -tvzf "$archive" 2>/dev/null | awk '$1 ~ /^[lh]/ {found=1} END {exit found ? 0 : 1}'; then
        die "Refusing to import '$archive': it contains hardlinks or symlinks (a link could point outside the extraction directory)."
      fi
      while IFS= read -r entry; do
        case "$entry" in
          /*|../*|*/../*|*/..) die "Refusing to import '$archive': unsafe member path '$entry'." ;;
        esac
      done <<< "$entries"
      ;;
    *.zip)
      command_exists python3 || die "Validating .zip imports requires python3 (or provide a .tar.gz)."
      python3 - "$archive" <<'PY' || die "Refusing to import '$archive': unsafe path or symlink entry."
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as zf:
    for info in zf.infolist():
        parts = info.filename.replace('\\', '/').split('/')
        if info.filename.startswith(('/', '\\')) or '..' in parts:
            sys.exit(f'unsafe member path: {info.filename}')
        # unix file type is stored in the high 16 bits of external_attr
        if (info.external_attr >> 16) & 0o170000 == 0o120000:
            sys.exit(f'symlink entry: {info.filename}')
PY
      ;;
  esac
}

_backup_assert_safe_tree() {  # no symlinks or special files may reach the restore step
  local src="$1"
  if find "$src" -type l -print -quit | grep -q .; then
    die "Refusing to restore '$src': it contains symlinks. Root would follow them during chown/chmod."
  fi
  if find "$src" \( ! -type d ! -type f \) -print -quit | grep -q .; then
    die "Refusing to restore '$src': it contains non-regular files (devices, sockets or FIFOs)."
  fi
}

_backup_summary() {
  local src="$1" files dirs has_env="no" has_db="no"
  files="$(find "$src" -type f 2>/dev/null | wc -l)"
  dirs="$(find "$src" -type d 2>/dev/null | wc -l)"
  files="${files//[[:space:]]/}"
  dirs="${dirs//[[:space:]]/}"
  [ -f "$src/.env" ] && has_env="yes"
  [ -f "$src/state.db" ] && has_db="yes"
  step "Backup contents: $src"
  info "Files: $files   Directories: $dirs"
  info ".env present: $has_env   state.db present: $has_db"
  info "Only file names/counts are shown; .env contents are never printed."
}

_backup_binary() {
  if declare -F _hermes_binary >/dev/null 2>&1; then
    _hermes_binary
    return
  fi
  local home candidate
  home="$(dirname -- "${OTTO_HERMES_HOME:-/opt/hermes/.hermes}")"
  for candidate in "$home/.local/bin/hermes" /opt/hermes/.local/bin/hermes; do
    if [ -x "$candidate" ]; then printf '%s' "$candidate"; return 0; fi
  done
  return 1
}

otto_import_backup() {
  : "${OTTO_IMPORT_BACKUP:=}"
  : "${OTTO_HERMES_HOME:=/opt/hermes/.hermes}"
  : "${OTTO_HERMES_USER:=hermes}"

  local input="$OTTO_IMPORT_BACKUP" target="$OTTO_HERMES_HOME"
  [ -n "$input" ] || die "--import-backup requires a directory, .tar.gz, .tgz or .zip path."
  [ -e "$input" ] || die "Backup does not exist: $input"
  [ -d "$input" ] || [ -f "$input" ] \
    || die "Backup is neither a regular file nor a directory: $input"
  if [ "$DRY_RUN" != "1" ]; then
    id "$OTTO_HERMES_USER" >/dev/null 2>&1 \
      || die "Service user '$OTTO_HERMES_USER' does not exist. Run the hermes module before importing."
  fi

  local restore_root="$input" extract_dir="" source_home owner group="$OTTO_HERMES_USER"
  if [ "$DRY_RUN" != "1" ]; then
    group="$(id -gn "$OTTO_HERMES_USER")" \
      || die "Could not resolve the primary group for '$OTTO_HERMES_USER'."
  fi
  owner="$OTTO_HERMES_USER:$group"
  if [ -f "$input" ]; then
    case "$(_backup_lc "$input")" in
      *.tar.gz|*.tgz|*.zip) : ;;
      *) die "Unsupported backup '$input'. Use a directory, .tar.gz, .tgz or .zip file." ;;
    esac
    _backup_validate_archive "$input"
    if [ "$DRY_RUN" = "1" ]; then
      extract_dir="${TMPDIR:-/tmp}/otto-hermes-import.dry-run.$$"
      step "Dry-run archive import"
      run mkdir -p "$extract_dir"
      _backup_extract "$input" "$extract_dir"
      info "Dry run: archive contents cannot be summarized without extraction."
      info "Would locate the Hermes home, back up $target if present, then merge-restore it."
      run rm -rf -- "$extract_dir"
      return 0
    fi
    extract_dir="$(mktemp -d "${TMPDIR:-/tmp}/otto-hermes-import.XXXXXX")" \
      || die "Could not create a temporary extraction directory. Check TMPDIR and free disk space."
    _backup_extract "$input" "$extract_dir"
    restore_root="$extract_dir"
  fi

  if ! source_home="$(_backup_find_hermes_home "$restore_root")"; then
    local found
    found="$(_backup_describe_root "$restore_root")"
    [ -z "$extract_dir" ] || run rm -rf -- "$extract_dir"
    die "No Hermes home found in '$input'. Expected config.yaml, .env, state.db, sessions/, skills/ or memories/ in the root, a nested .hermes/, or home/. Found (up to 40 entries):\n$found"
  fi
  if [ -e "$target" ] && [ "$source_home" -ef "$target" ]; then
    [ -z "$extract_dir" ] || run rm -rf -- "$extract_dir"
    die "Backup source and destination are the same directory ($target). Supply a separate backup copy."
  fi

  # Canonical containment, then reject links/special files before any root-owned copy.
  local src_real root_real
  src_real="$(cd "$source_home" && pwd -P)"
  root_real="$(cd "$restore_root" && pwd -P)"
  case "$src_real" in
    "$root_real"|"$root_real"/*) : ;;
    *) die "Backup home escapes the extraction root ($src_real)." ;;
  esac
  _backup_assert_safe_tree "$src_real"

  _backup_summary "$source_home"
  if [ "$DRY_RUN" != "1" ]; then
    if ! otto_confirm "Merge-restore this backup into $target (matching files will be overwritten)?" "n"; then
      [ -z "$extract_dir" ] || run rm -rf -- "$extract_dir"
      die "Import cancelled; no files in $target were changed."
    fi
  fi

  step "Restore into $target"
  if [ -e "$target" ]; then
    backup_path "$target"
    ok "Existing Hermes home backed up before restore."
  fi
  ensure_dir "$target" 700 "$owner"
  if command_exists rsync; then
    run rsync -a -- "$source_home/" "$target/" \
      || die "rsync restore failed. Your previous home is preserved under ${BACKUP_DIR:-the Otto backup directory}."
  else
    info "rsync unavailable; using cp -a for a merge copy."
    run cp -a -- "$source_home/." "$target/" \
      || die "cp restore failed. Your previous home is preserved under ${BACKUP_DIR:-the Otto backup directory}."
  fi
  run chown -R "$owner" "$target"
  run chmod 700 "$target"
  if [ -L "$target/.env" ]; then
    die "Refusing: $target/.env is a symlink (root chmod/chown would follow it outside the restored home)."
  fi
  if [ -f "$target/.env" ] || [ "$DRY_RUN" = "1" ]; then
    run chmod 600 "$target/.env"
    run chown "$owner" "$target/.env"
  fi
  [ -z "$extract_dir" ] || run rm -rf -- "$extract_dir"
  ok "Backup restored (merge copy; unrelated existing files were retained)."

  step "Verify restored Hermes home"
  local bin
  if [ "$DRY_RUN" = "1" ]; then
    bin="$(dirname -- "$target")/.local/bin/hermes"
  else
    bin="$(_backup_binary)" \
      || die "Restore completed, but no hermes binary was found for verification. Install Hermes, then run 'hermes doctor'."
  fi
  if ! run_as "$OTTO_HERMES_USER" env HERMES_HOME="$target" "$bin" --version; then
    die "Restore completed, but 'hermes --version' failed as $OTTO_HERMES_USER. Run 'hermes doctor' and inspect file ownership."
  fi

  if [ "$DRY_RUN" != "1" ]; then
    info "Restored top-level entries:"
    find "$target" -mindepth 1 -maxdepth 1 -printf '  %f\n' | sort
    ok "hermes --version succeeded as $OTTO_HERMES_USER."
  fi
  cat <<EOF
Follow-ups:
  sudo -H -u $OTTO_HERMES_USER env HERMES_HOME=$target $bin doctor
  sudo $bin gateway restart --system
  journalctl -u hermes-gateway -f
EOF
}
