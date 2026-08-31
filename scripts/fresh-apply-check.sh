#!/usr/bin/env bash
# Fresh sequential apply of every migration into a throwaway database.
# Catches migration-ORDERING defects that pgTAP structurally cannot: the suite
# runs against an already-migrated database, so a forward reference (a FK to a
# table created later in the same file) is invisible to all 2623 assertions.
set -uo pipefail
cd /Users/admin/Desktop/careOS
DB=careos_freshapply
# The container name follows the project directory, which is `careOS` locally and on a
# GitHub checkout alike. Overridable for anyone whose checkout is named differently —
# same escape hatch the evals job takes with CAREOS_EVALS_DB_CONTAINER.
CONTAINER="${CAREOS_DB_CONTAINER:-supabase_db_careOS}"
if ! docker inspect "$CONTAINER" >/dev/null 2>&1; then
  echo "FAIL no such container: $CONTAINER — start the stack, or set CAREOS_DB_CONTAINER" >&2
  exit 1
fi
P() { docker exec -i "$CONTAINER" psql -U postgres -d "$1" -X -q -v ON_ERROR_STOP=1; }

docker exec -i "$CONTAINER" psql -U postgres -d postgres -X -q \
  -c "drop database if exists $DB;" -c "create database $DB;" >/dev/null 2>&1

# Supabase provides auth/storage itself; scaffold the minimum so we test OUR ordering.
P "$DB" >/dev/null 2>&1 <<'SQL'
create schema if not exists auth;
create schema if not exists extensions;
create schema if not exists storage;
create table auth.users (id uuid primary key, email text,
  raw_app_meta_data jsonb default '{}'::jsonb, raw_user_meta_data jsonb default '{}'::jsonb,
  created_at timestamptz default now());
create table auth.sessions (id uuid primary key default gen_random_uuid(), user_id uuid,
  aal text, created_at timestamptz default now());
create table auth.refresh_tokens (id bigserial primary key, session_id uuid, revoked boolean default false);
create function auth.uid() returns uuid language sql stable
  as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create function auth.jwt() returns jsonb language sql stable
  as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
create schema if not exists vault;
create table vault.secrets (id uuid primary key default gen_random_uuid(), name text unique,
  description text, secret text, created_at timestamptz default now());
create view vault.decrypted_secrets as
  select id, name, description, secret as decrypted_secret, created_at from vault.secrets;
create function vault.create_secret(new_secret text, new_name text default null,
  new_description text default '') returns uuid language sql
  as $$ insert into vault.secrets(name, description, secret)
        values (new_name, new_description, new_secret) returning id $$;
create schema if not exists cron;
create table cron.job (jobid bigserial primary key, schedule text, command text,
  jobname text, active boolean default true);
create function cron.schedule(job_name text, schedule text, command text) returns bigint
  language sql as $$ insert into cron.job(jobname, schedule, command)
    values (job_name, schedule, command) returning jobid $$;
create function cron.unschedule(job_name text) returns boolean
  language sql as $$ delete from cron.job where jobname = job_name returning true $$;
create table storage.buckets (id text primary key, name text, public boolean default false,
  created_at timestamptz default now());
create table storage.objects (id uuid primary key default gen_random_uuid(),
  bucket_id text references storage.buckets(id), name text, owner uuid, metadata jsonb,
  created_at timestamptz default now());
create function storage.foldername(name text) returns text[] language sql immutable
  as $$ select string_to_array(name, '/') $$;
create function storage.filename(name text) returns text language sql immutable
  as $$ select (string_to_array(name, '/'))[array_length(string_to_array(name,'/'),1)] $$;
create function storage.extension(name text) returns text language sql immutable
  as $$ select nullif(split_part(name, '.', array_length(string_to_array(name,'.'),1)), name) $$;
SQL

for f in $(ls supabase/migrations/*.sql | sort); do
  # pg_cron/pg_net can only be installed in the `postgres` database; a real reset runs
  # there. Neutralised in the throwaway copy so this harness tests OUR ordering only.
  out=$(sed -E "s/^[[:space:]]*create extension( if not exists)? (pg_cron|pg_net)[^;]*;/-- [fresh-apply] extension line neutralised;/I" "$f" | P "$DB" 2>&1)
  if echo "$out" | grep -qiE '(ERROR|FATAL)'; then
    echo "FAIL $(basename "$f")"
    echo "$out" | grep -iE 'ERROR|FATAL' | head -3
    exit 1
  fi
done
echo "PASS — all $(ls supabase/migrations/*.sql | wc -l | tr -d ' ') migrations applied cleanly from scratch"
