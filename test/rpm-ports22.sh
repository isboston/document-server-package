#!/usr/bin/env bash
set -eu
DIR=$(mktemp -d)
trap 'rm -rf "$DIR"' EXIT
mkdir -p "$DIR/server/schema/mysql"
touch "$DIR/server/schema/mysql/"{removetbl,createdb}.sql
sed -n '/^    DB_PORT=\$(\$JSON services.CoAuthoring.sql.dbPort)/,/^    esac$/p' "${1:-rpm/common.spec}" > "$DIR/upgrade"
DB_HOST=db.example DB_USER=demo DB_NAME=docs DB_PWD='' DB_SCHEMA='' JSON=read_config
read_config() {
  if [ "$1" = services.CoAuthoring.sql.dbPort ]; then echo "$port"; fi
}
psql() { echo "psql $*" >> "$DIR/log"; }
mysql() { echo "mysql $*" >> "$DIR/log"; }
failed=0
check() {
  local DB_TYPE=$1 port=$2 flag=$3 DB_PORT
  : > "$DIR/log"
  source "$DIR/upgrade" >/dev/null
  echo "$DB_TYPE port=${port:-default}"
  cat "$DIR/log"
  if [ "$(wc -l < "$DIR/log")" -ne 3 ]; then exit 2; fi
  if [ -n "$port" ]; then
    if grep -qvF -- " $flag$port " "$DIR/log"; then
      echo "Missing $flag$port"
      failed=1
    fi
  elif grep -qE ' -[pP]' "$DIR/log"; then
    echo "Unexpected port override"
    failed=1
  fi
}
check postgres 55432 -p
check mysql 13306 -P
check postgres '' -p
check mysql '' -P
exit "$failed"
