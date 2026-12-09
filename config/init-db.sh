#!/bin/sh
set -eu

createdb --username "$POSTGRES_USER" "$POSTGRES_DB_MAIN"
createdb --username "$POSTGRES_USER" "$POSTGRES_DB_TEST"
