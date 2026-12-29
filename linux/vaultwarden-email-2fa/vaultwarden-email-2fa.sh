#!/bin/bash
# vaultwarden-email-2fa.sh – make email 2FA mandatory in Vaultwarden (SQLite) with database triggers
# usage: ./vaultwarden-email-2fa.sh status  TARGET    report only, changes nothing
#        ./vaultwarden-email-2fa.sh apply   TARGET    back up the database, then (re)install the triggers
#        ./vaultwarden-email-2fa.sh enroll  TARGET    same, and turn email 2FA on for verified users without any 2FA
#        ./vaultwarden-email-2fa.sh remove  TARGET    back up the database, then drop the triggers
# TARGET: --container NAME   Docker container or Home Assistant add-on: stopped and restarted by the script
#         --db FILE          path to db.sqlite3: stop Vaultwarden yourself before anything but status
set -uo pipefail

usage() { sed -n '3,8s/^# //p' "$0"; }
die() { echo "❌ $*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

ACTION="${1:-}"
case "$ACTION" in
  status | apply | enroll | remove) ;;
  -h | --help | "") usage; exit 0 ;;
  *) usage; die "Unknown action: $ACTION" ;;
esac
[[ $# -eq 3 ]] || { usage; die "Expected: $ACTION --container NAME | --db FILE"; }
CONTAINER=""; DB=""; IMAGE=""; DATA=""
case "$2" in
  --container) CONTAINER="$3" ;;
  --db) DB="$3" ;;
  *) usage; die "Unknown option: $2" ;;
esac

# --- where the database is, and how to run sqlite3 on it ---------------------------------------
if [[ -n $CONTAINER ]]; then
  have docker || die "docker not found"
  DATA=$(docker inspect "$CONTAINER" \
    --format '{{range .Mounts}}{{if eq .Destination "/data"}}{{.Source}}{{end}}{{end}}' 2>/dev/null) ||
    die "No container named $CONTAINER (it must be running: docker ps)"
  [[ -n $DATA ]] || die "$CONTAINER has nothing mounted on /data"
  if [[ -f $DATA/db.sqlite3 ]] && have sqlite3; then
    DB="$DATA/db.sqlite3"
  else
    # Home Assistant: the host path is not visible from the SSH add-on, so borrow that add-on's
    # own image, which ships sqlite3. Elsewhere set SQLITE_IMAGE, or install sqlite3 as root.
    IMAGE="${SQLITE_IMAGE:-$(docker ps --format '{{.Names}} {{.Image}}' | awk '$1 ~ /_ssh$/ {print $2; exit}')}"
    [[ -n $IMAGE ]] || die "Can't read $DATA: run as root with sqlite3 installed, or set SQLITE_IMAGE"
    DB="/data/db.sqlite3"
  fi
else
  have sqlite3 || die "sqlite3 not found"
  [[ -f $DB ]] || die "No such file: $DB"
  DB=$(realpath "$DB")
fi

sql() { # sqlite3 with stdin as the script; extra arguments go before the file name
  if [[ -n $IMAGE ]]; then
    docker run --rm -i --network none -v "$DATA:/data" --entrypoint sqlite3 "$IMAGE" -bail "$@" "$DB"
  else
    sqlite3 -bail "$@" "$DB"
  fi
}

# --- the triggers ------------------------------------------------------------------------------
TRIGGERS=(email2fa_signup email2fa_verified email2fa_keep email2fa_userdel)
# atype 1 = email. Types from 1000 up are temporary challenges, not real 2FA methods.
NO_2FA="u.verified_at IS NOT NULL AND NOT EXISTS (SELECT 1 FROM twofactor WHERE user_uuid = u.uuid AND atype < 1000)"

add_email_2fa() { # $1 = extra condition on users u
  cat <<SQL
  INSERT INTO twofactor (uuid, user_uuid, atype, enabled, data, last_used)
  SELECT lower(hex(randomblob(16))), u.uuid, 1, 1,
         json_object('email', u.email, 'last_token', NULL,
                     'token_sent', CAST(strftime('%s', 'now') AS INTEGER), 'attempts', 0), 0
  FROM users u WHERE $1 $NO_2FA;
SQL
}
drop_triggers() { printf 'DROP TRIGGER IF EXISTS %s;\n' "${TRIGGERS[@]}"; }
create_triggers() {
  cat <<SQL
CREATE TRIGGER email2fa_signup AFTER INSERT ON users WHEN NEW.verified_at IS NOT NULL
BEGIN
$(add_email_2fa 'u.uuid = NEW.uuid AND')
END;
CREATE TRIGGER email2fa_verified AFTER UPDATE OF verified_at ON users
WHEN OLD.verified_at IS NULL AND NEW.verified_at IS NOT NULL
BEGIN
$(add_email_2fa 'u.uuid = NEW.uuid AND')
END;
CREATE TRIGGER email2fa_keep AFTER DELETE ON twofactor WHEN OLD.atype < 1000
BEGIN
$(add_email_2fa 'u.uuid = OLD.user_uuid AND')
END;
CREATE TRIGGER email2fa_userdel BEFORE DELETE ON users
BEGIN
  UPDATE users SET verified_at = NULL WHERE uuid = OLD.uuid;
  DELETE FROM twofactor WHERE user_uuid = OLD.uuid;
END;
SQL
}

# --- checks ------------------------------------------------------------------------------------
# A trigger that no longer fits the table would make every sign-up fail, so compare it first.
EXPECTED="atype,data,enabled,last_used,user_uuid,uuid"
schema_ok() {
  local cols
  cols=$(sql -readonly <<<"SELECT group_concat(name) FROM (SELECT name FROM pragma_table_info('twofactor') ORDER BY name);") ||
    die "Can't read the database"
  [[ $cols == "$EXPECTED" ]] && return 0
  echo "⚠️  Table twofactor has changed: expected $EXPECTED, found ${cols:-nothing}"
  return 1
}
installed() { sql -readonly <<<"SELECT count(*) FROM sqlite_master WHERE type = 'trigger' AND name LIKE 'email2fa\_%' ESCAPE '\\';"; }

report() {
  local n
  n=$(installed) || die "Can't read the database"
  case "$n" in
    "${#TRIGGERS[@]}") echo "✅ Rule installed ($n triggers)" ;;
    0) echo "⚠️  Rule missing: run apply" ;;
    *) echo "⚠️  Rule incomplete ($n of ${#TRIGGERS[@]} triggers): run apply" ;;
  esac
  echo "   Verified users without any 2FA: $(sql -readonly <<<"SELECT count(*) FROM users u WHERE $NO_2FA;")"
  echo "   Users with an unverified email: $(sql -readonly <<<"SELECT count(*) FROM users WHERE verified_at IS NULL;")"
}

if [[ $ACTION == status ]]; then
  schema_ok || true
  report
  exit 0
fi

# --- change ------------------------------------------------------------------------------------
[[ $ACTION == remove ]] || schema_ok ||
  die "Nothing changed. If the old rule is still there, run remove so that sign-ups keep working"

ADDON=""
[[ $CONTAINER =~ ^(app|addon)_(.+)$ ]] && have ha && ADDON="${BASH_REMATCH[2]}"
service() { # stop | start
  [[ -n $CONTAINER ]] || return 0
  if [[ -n $ADDON ]]; then
    ha apps "$1" "$ADDON" || ha addons "$1" "$ADDON"
  else
    docker "$1" "$CONTAINER" >/dev/null
  fi
}

if [[ -n $CONTAINER ]]; then echo "Stopping $CONTAINER"; else echo "Vaultwarden must already be stopped"; fi
trap 'service start || echo "❌ Start Vaultwarden by hand"' EXIT
service stop || die "Could not stop $CONTAINER"
if [[ -n $CONTAINER ]] && docker ps --format '{{.Names}}' | grep -qxF "$CONTAINER"; then
  die "$CONTAINER is still running, nothing changed"
fi

BACKUP="${DB%/*}/db-before-email-2fa-$(date +%Y%m%d-%H%M%S).sqlite3"
sql <<<".backup '$BACKUP'" || die "Backup failed, nothing changed"
echo "Backup: ${DATA:-${DB%/*}}/${BACKUP##*/}"

{
  echo "PRAGMA foreign_keys = ON;"
  echo "BEGIN IMMEDIATE;"
  drop_triggers
  [[ $ACTION == remove ]] || create_triggers
  [[ $ACTION != enroll ]] || add_email_2fa ''
  echo "COMMIT;"
} | sql || die "Change rolled back, the database is as before"

[[ $(sql <<<"PRAGMA integrity_check;") == ok ]] || die "Integrity check failed: restore the backup"
if [[ $ACTION == remove ]]; then
  echo "✅ Rule removed. Users keep the 2FA they have and can now turn it off"
else
  report
fi
