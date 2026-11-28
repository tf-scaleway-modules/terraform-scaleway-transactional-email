#!/usr/bin/env bash
# Integration test of the module against a real Scaleway project (terraform-testing).
#
#   MODE=owner    tests/integration/run.sh   domain + DNS records in leminnov.net, owner key
#   MODE=least    tests/integration/run.sh   same fixture, least-privilege key; prints SKIPPED when
#                                            SCW_ACCESS_KEY_LEAST / SCW_SECRET_KEY_LEAST are unset
#   MODE=complete tests/integration/run.sh   examples/complete: the sending identity, key secret
#                                            in Secret Manager, real-key leak proof
#
# Environment:
#   SCW_ACCESS_KEY, SCW_SECRET_KEY   key of the mode (never printed, never in an argument list)
#   SCW_DEFAULT_PROJECT_ID           sandbox project
#   SCW_DEFAULT_ORGANIZATION_ID      organization (IAM objects of complete)
#   RUN_SUFFIX                       optional, default the epoch (the CI workflow passes the run ID)
#
# DNS scope (paladin P1): the only DNS this script writes is under tfmod-it.leminnov.net in the
# leminnov.net zone. After the domain exists (targeted apply), the plan is parsed and the run ABORTS
# unless every scaleway_domain_record change is a pure create or delete in that zone with a name
# under <run>.tem.tfmod-it. The same guard runs before the destroy.
# Never sends an email; no recipient exists. Needs a TEM offer subscription on the project (the free
# essential offer is enough): checked up front, never created by this script.
# Leftovers are only listed by name, never deleted by prefix. Secrets are searched for with
# `grep -qF -f <file>` and never printed or passed in argv.
set -euo pipefail
set +x

mode=${MODE:?set MODE to owner, least or complete}
if [ "$mode" = least ]; then
  if [ -z "${SCW_ACCESS_KEY_LEAST:-}" ] || [ -z "${SCW_SECRET_KEY_LEAST:-}" ]; then
    echo "integration[least]: SKIPPED, SCW_ACCESS_KEY_LEAST / SCW_SECRET_KEY_LEAST are not set (TESTING.md)"
    exit 0
  fi
  export SCW_ACCESS_KEY=$SCW_ACCESS_KEY_LEAST SCW_SECRET_KEY=$SCW_SECRET_KEY_LEAST
fi
: "${SCW_ACCESS_KEY:?set SCW_ACCESS_KEY (see TESTING.md)}"
: "${SCW_SECRET_KEY:?set SCW_SECRET_KEY}"
project_id=${SCW_DEFAULT_PROJECT_ID:?set SCW_DEFAULT_PROJECT_ID}
export SCW_DEFAULT_REGION=fr-par

zone=leminnov.net
label=tfmod-it
prefix=tfmod-transactional-email-it
raw_suffix=$(printf '%s' "${RUN_SUFFIX:-$(date +%s)}" | tr -c 'a-z0-9-' '-')
name="$prefix-${raw_suffix%-}"
[ "$mode" = owner ] || name="$name-$mode"
domain="$name.tem.$label.$zone"
dns_base="$name.tem.$label" # every record name is this or ends with ".$dns_base"

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
case $mode in
  owner | least) dir=$root/tests/integration ;;
  complete) dir=$root/examples/complete ;;
  *)
    echo "integration: MODE must be owner, least or complete" >&2
    exit 1
    ;;
esac
umask 077
work=$(mktemp -d)
state=$work/terraform.tfstate
needle=$work/needle
: >"$work/stderr.txt"
: >"$work/all-stderr.log"
export TF_IN_AUTOMATION=1 TF_INPUT=0 TF_DATA_DIR=$work/.terraform
expires_at=$(date -u -d '+2 days' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v+2d +%Y-%m-%dT%H:%M:%SZ)
export TF_VAR_project_id=$project_id
if [ "$mode" = complete ]; then
  export TF_VAR_name_prefix=$name TF_VAR_domain_name=$domain TF_VAR_dns_zone=$zone TF_VAR_api_key_expires_at=$expires_at
else
  export TF_VAR_name=$name
fi

log() { echo "integration[$mode]: $*"; }
fail() {
  echo "integration[$mode]: FAIL: $*" >&2
  exit 1
}

# tofu with stderr captured (and kept in all-stderr.log for the leak search): on failure it is
# printed with the real key secret, when known, removed.
tf() {
  local rc=0
  tofu -chdir="$dir" "$@" 2>>"$work/stderr.txt" || rc=$?
  cat "$work/stderr.txt" >>"$work/all-stderr.log"
  if [ "$rc" -ne 0 ] && [ -s "$work/stderr.txt" ]; then
    if [ -s "$needle" ]; then grep -avF -f "$needle" "$work/stderr.txt" | tail -40 >&2 || true; else tail -40 "$work/stderr.txt" >&2; fi
  fi
  : >"$work/stderr.txt"
  return "$rc"
}
tfs() { tf "$1" -no-color -state="$state" "${@:2}"; }

json() { python3 -I -c "$1" "${@:2}"; }

# Lists what this run may have left: TEM domains (not revoked), DNS records of the zone under the
# run label, IAM applications and policies, Secret Manager secrets. Only lists.
# Returns 0 when nothing is left, 1 when something is, 2 when a listing failed (fail closed: an
# unknown state is never reported as clean).
list_leftovers() {
  local c out found=0 failed=0 rc
  for c in "tem domain list" "iam application list" "iam policy list" "secret secret list"; do
    rc=0
    # shellcheck disable=SC2086 # $c is a fixed multi-word command
    scw $c -o json >"$work/list.json" 2>"$work/list.err" || rc=$?
    if [ "$rc" -eq 0 ]; then
      out=$(PREFIX=$name python3 -I -c '
import json, os, sys
p = os.environ["PREFIX"]
for i in json.load(open(sys.argv[1])) or []:
    label = i.get("name") or ""
    if label.startswith(p) and i.get("status") != "revoked":
        print("  %s  %s  %s" % (i.get("id"), label, i.get("status", "")))' "$work/list.json") || rc=$?
    fi
    if [ "$rc" -ne 0 ]; then
      echo "listing failed, leftovers unknown [$c]"
      failed=1
      continue
    fi
    if [ -n "$out" ]; then
      echo "leftover [$c]:"
      echo "$out"
      found=1
    fi
  done
  rc=0
  scw dns record list "dns-zone=$zone" -o json >"$work/list.json" 2>"$work/list.err" || rc=$?
  if [ "$rc" -eq 0 ]; then
    out=$(BASE=$dns_base python3 -I -c '
import json, os, sys
b = os.environ["BASE"]
for r in json.load(open(sys.argv[1])) or []:
    n = r.get("name", "")
    if n == b or n.endswith("." + b):
        print("  %s  %s  %s" % (r.get("id"), r.get("type"), n))' "$work/list.json") || rc=$?
  fi
  if [ "$rc" -ne 0 ]; then
    echo "listing failed, leftovers unknown [dns record list $zone]: dangling $label records cannot be excluded"
    failed=1
  elif [ -n "$out" ]; then
    echo "!!!!! LOUD: DNS records of this run survive in $zone (delete them, they are dangling): !!!!!"
    echo "$out"
    found=1
  fi
  [ "$failed" -eq 0 ] || return 2
  return "$found"
}

# P1: aborts unless every scaleway_domain_record change of the plan $1 is a pure create or delete in
# the zone, with a name equal to or under <run>.tem.tfmod-it. At least one record change must exist
# when $2 is "expect" (positive control).
dns_guard() {
  json '
import json, sys
plan, zone, base, expect = sys.argv[1:5]
p = json.load(open(plan))
n = 0
for c in p.get("resource_changes", []):
    acts = c["change"]["actions"]
    if acts == ["no-op"] or not c["type"].startswith("scaleway_domain"):
        continue
    assert c["type"] == "scaleway_domain_record", "%s: only scaleway_domain_record may change, not %s" % (c["address"], c["type"])
    assert acts in (["create"], ["delete"]), "record change %s is %s, not a pure create or delete" % (c["address"], acts)
    v = c["change"]["after"] if acts == ["create"] else c["change"]["before"]
    assert v["dns_zone"] == zone, "record %s is in zone %s" % (c["address"], v["dns_zone"])
    nm = v.get("name")
    assert isinstance(nm, str), "record %s has an unknown name" % c["address"]
    assert nm == base or nm.endswith("." + base), "record %s name %r is not under %s" % (c["address"], nm, base)
    n += 1
if expect == "expect":
    assert n >= 3, "expected at least 3 record changes, found %d" % n
print(n)' "$work/plan.json" "$zone" "$dns_base" "$2" >"$work/guard.txt" ||
    fail "DNS guard: a plan would write DNS outside $label.$zone for this run (nothing was applied)"
  log "DNS guard passed: $(cat "$work/guard.txt") record change(s), all under $dns_base.$zone"
}

plan_json() {
  tfs plan "$@" -out="$work/plan.bin" >"$work/plan.txt"
  tf show -no-color -json "$work/plan.bin" >"$work/plan.json"
}

# P1: the targeted plan (domain only) must create nothing but the TEM domain with autoconfig false:
# no record, no other scaleway_domain_* object, and no autoconfig (Scaleway would write records
# outside the state).
target_guard() {
  json '
import json, sys
p = json.load(open(sys.argv[1]))
changed = [c for c in p.get("resource_changes", []) if c["change"]["actions"] != ["no-op"]]
assert [c["address"] for c in changed] == ["module.tem.scaleway_tem_domain.this"], [c["address"] for c in changed]
c = changed[0]
assert c["change"]["actions"] == ["create"], c["change"]["actions"]
assert c["change"]["after"]["autoconfig"] is False, "autoconfig is not false"' "$work/plan.json" ||
    fail "targeted plan guard: the domain-only plan is not a plain create with autoconfig = false (nothing was applied)"
  log "targeted plan guard passed: one domain, autoconfig false, no record"
}

# Creates the domain first (no DNS involved), so that every record name is known in the plan the
# guard parses, then applies the rest. Both applies use the saved, guarded plan.
guarded_apply() {
  plan_json -target=module.tem.scaleway_tem_domain.this
  target_guard
  tfs apply -auto-approve "$work/plan.bin" >/dev/null
  log "domain created (targeted)"
  plan_json
  dns_guard create expect
  tfs apply -auto-approve "$work/plan.bin" >"$work/apply.txt"
  log "applied"
}

guarded_destroy() {
  local expect=none
  grep -q '"scaleway_domain_record"' "$state" 2>/dev/null && expect=expect
  plan_json -destroy
  dns_guard destroy "$expect"
  tfs apply -auto-approve "$work/plan.bin" >"$work/destroy.txt"
  # The real key secret (complete mode) must not be in the destroy log either.
  if [ -s "$needle" ]; then
    ! grep -aqF -f "$needle" "$work/destroy.txt" || fail "the real key secret appears in destroy.txt"
  fi
}

destroyed=false
cleanup() {
  local rc=$?
  trap - EXIT INT TERM
  set +x
  if ! $destroyed && [ -f "$state" ]; then
    log "destroying"
    if ! guarded_destroy; then
      echo "integration[$mode]: destroy FAILED; state kept in $work (TF_DATA_DIR=$work/.terraform); listing what is left (nothing is deleted by prefix):" >&2
      list_leftovers >&2 || true
      # Everything but the state is removed; the state is the way to finish the cleanup.
      find "$work" -mindepth 1 -maxdepth 1 ! -name "${state##*/}" -exec rm -rf {} + 2>/dev/null || true
      exit 1
    fi
    destroyed=true
  fi
  if $destroyed || [ ! -f "$state" ]; then
    local lrc=0
    list_leftovers >"$work/leftovers.txt" || lrc=$?
    case $lrc in
      0) log "no leftover named $name* (TEM domain, DNS records under $dns_base.$zone, IAM, secrets)" ;;
      1)
        cat "$work/leftovers.txt" >&2
        echo "integration[$mode]: FAIL: resources named $name* are left" >&2
        rc=1
        ;;
      *)
        cat "$work/leftovers.txt" >&2
        echo "integration[$mode]: FAIL: listing failed, leftovers unknown" >&2
        rc=1
        ;;
    esac
    rm -rf "$work"
  fi
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

init() { tf init -no-color -input=false >/dev/null; }

second_plan_empty() {
  local rc=0
  tfs plan -detailed-exitcode -out="$work/plan2.bin" >"$work/plan2.txt" || rc=$?
  [ "$rc" -eq 0 ] || {
    grep -aE '^ *(#|[~+<-])' "$work/plan2.txt" | head -60 >&2 || true
    fail "second plan is not empty (exit $rc)"
  }
  log "second plan empty"
}

# Server-side assertions on the domain, and its records.
check_domain() {
  local id uuid
  id=$(tf output -state="$state" -raw domain_id)
  uuid=${id#*/}
  scw tem domain get "$uuid" region=fr-par -o json | json '
import json, sys
d = json.load(sys.stdin)
assert d["name"] == sys.argv[1], d["name"]
assert d["status"] == "checked", "status %s" % d["status"]
assert d["autoconfig"] is False
assert d["project_id"] == sys.argv[2], "project"' "$domain" "$project_id" || fail "TEM domain state"
  log "domain $domain is checked (validated by Scaleway), autoconfig off, in the sandbox project"

  scw dns record list "dns-zone=$zone" -o json | json '
import json, sys
base = sys.argv[1]
recs = [r for r in json.load(sys.stdin) if r["name"] == base or r["name"].endswith("." + base)]
by = {}
for r in recs:
    kind = "dmarc" if r["name"].startswith("_dmarc.") else "dkim" if "_domainkey." in r["name"] else "spf"
    by[kind] = r
assert set(by) == {"spf", "dkim", "dmarc"}, sorted(by)
assert all(r["type"] == "TXT" and r["ttl"] == 300 for r in by.values()), by
assert "include:_spf.tem.scaleway.com" in by["spf"]["data"], by["spf"]["data"]
assert "p=" in by["dkim"]["data"], "dkim: %s" % by["dkim"]["data"][:40]
assert "p=quarantine" in by["dmarc"]["data"], by["dmarc"]["data"]' "$dns_base" || fail "DNS records of the run"
  log "SPF, DKIM and enforcing DMARC (p=quarantine) TXT records exist in $zone under $dns_base"

}

# The domain cannot be created without an offer subscription (HTTP 403): fail before any create.
preflight() {
  scw tem offer-subscriptions list "project-id=$project_id" region=fr-par -o json | json '
import json, sys
s = json.load(sys.stdin)
assert len(s) == 1 and s[0]["offer_name"], "no offer subscription"' ||
    fail "the project has no Transactional Email offer subscription: scw tem offer-subscriptions update name=essential (free), then rerun"
  log "offer subscription present"
}

run_fixture() {
  preflight
  init
  guarded_apply
  check_domain
  second_plan_empty
}

# Leak proof on the REAL sending key secret (paladin P2): read from Secret Manager into a 0600 file,
# positive controls first, then searched in every artifact. No location is allowed to hold it.
check_sending_key() {
  local out=$work/outputs.json secret_id access_key
  tf output -no-color -state="$state" -json >"$out"
  secret_id=$(json 'import json,sys; print(json.load(open(sys.argv[1]))["api_key_secret_id"]["value"].split("/")[-1])' "$out")
  access_key=$(json 'import json,sys; print(json.load(open(sys.argv[1]))["iam_api_key_access_key"]["value"])' "$out")

  scw secret version access "$secret_id" revision=latest_enabled raw=true | tr -d '\r\n' >"$needle"
  [ "$(wc -c <"$needle")" -ge 20 ] || fail "the key secret read from Secret Manager is missing or too short"
  chmod 600 "$needle"

  # Control 1: grep -f finds the needle in a file that holds it.
  {
    printf 'x'
    cat "$needle"
    printf 'y\n'
  } >"$work/control.txt"
  grep -aqF -f "$needle" "$work/control.txt" || fail "search control: grep does not find a planted needle"
  rm -f "$work/control.txt"
  # Control 2: the stored value authenticates (SMTP AUTH handshake, then QUIT: nothing is sent).
  json '
import smtplib, sys
secret = open(sys.argv[1]).read()
s = smtplib.SMTP("smtp.tem.scaleway.com", 587, timeout=30)
s.starttls()
s.login(sys.argv[2], secret)
s.quit()' "$needle" "$project_id" || fail "positive control: the key stored in Secret Manager does not authenticate on SMTP"
  log "the stored key secret authenticates (SMTP AUTH, nothing sent)"
  # Control 3: the non-secret access key is found in the state file.
  grep -aqF -f <(printf '%s' "$access_key") "$state" || fail "search control: the access key is not in the state file"

  # Artifacts that exist after the apply: the empty second plan (prior state included) and every
  # member of the unzipped plan file, state, outputs, logs.
  tf show -no-color -json "$work/plan2.bin" >"$work/plan2.json"
  mkdir "$work/plan2x"
  python3 -I -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$work/plan2.bin" "$work/plan2x"
  tf show -no-color -json "$state" >"$work/state-pull.json"
  local f
  for f in "$state" "$work/state-pull.json" "$work/plan.json" "$work/plan.txt" "$work/plan2.json" "$work/plan2.txt" \
    "$out" "$work/apply.txt" "$work/all-stderr.log"; do
    # The stderr log is legitimately empty when nothing failed.
    [ -s "$f" ] || { [ -e "$f" ] && [ "${f##*/}" = all-stderr.log ]; } || fail "cannot search ${f##*/}: missing or empty"
    ! grep -aqF -f "$needle" "$f" || fail "the real key secret appears in ${f##*/}"
  done
  while IFS= read -r -d '' f; do
    ! grep -aqF -f "$needle" "$f" || fail "the real key secret appears in the plan file member ${f#"$work"/}"
  done < <(find "$work/plan2x" -type f -print0)
  log "the real key secret is in Secret Manager only: absent from state, state JSON, outputs, plan JSON, plan file members and logs"
  json 'import json,sys; assert json.load(open(sys.argv[1])).get("iam_api_key_secret_key", {}).get("value") is None' "$out" || fail "iam_api_key_secret_key output is not null"

  scw iam api-key get "$access_key" -o json | json '
import json, sys
k = json.load(sys.stdin)["APIKey"]
assert k["expires_at"], "key has no expiry"
assert k["default_project_id"] == sys.argv[1], "default project"' "$project_id" || fail "sending API key"
  log "sending API key expires and is bound to the project"
}

run_complete() {
  preflight
  init
  guarded_apply
  check_domain_complete
  second_plan_empty
  check_sending_key
}

check_domain_complete() {
  local id uuid
  id=$(tf output -state="$state" -raw domain_id)
  uuid=${id#*/}
  scw tem domain get "$uuid" region=fr-par -o json | json '
import json, sys
d = json.load(sys.stdin)
assert d["name"] == sys.argv[1] and d["status"] == "checked", (d["name"], d["status"])' "$domain" || fail "TEM domain state"
  log "domain $domain is checked"
}

case $mode in
  owner | least) run_fixture ;;
  complete) run_complete ;;
esac

guarded_destroy
destroyed=true
log "destroyed"
log "PASS"
