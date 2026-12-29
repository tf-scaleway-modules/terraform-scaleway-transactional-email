# Testing

Two suites: unit tests that never contact Scaleway, and an integration fixture that applies the module to a real account. Run the cheap checks first.

## Format, lint, validate, scan

```sh
tofu fmt -check -recursive
tflint --init && tflint --recursive
tofu init -backend=false && tofu validate
for d in examples/*/ tests/integration/; do (cd "$d" && tofu init -backend=false && tofu validate); done
mise run scan     # trivy config and trivy fs, as the Trivy CI job
```

`pre-commit run -a` runs the formatting and lint hooks and regenerates the terraform-docs block of the README.

## Unit tests

```sh
mise run test     # tofu test
```

`tests/main.tftest.hcl` uses `mock_provider "scaleway"`, so it needs no account, no key and no network beyond `tofu init`. It covers:

- the defaults and the arguments sent to the domain (accept_tos, autoconfig per mode), the DNS records of the `records` mode (relative names, TTL, MX opt-in, DMARC override), webhooks, blocked list entries and the sending identity;
- one rejected-input run per validation block and per precondition/postcondition, each valid except for the rule under test;
- one run per `check` in `checks.tf` (`expect_failures = [check.<name>]`) and a clean configuration that raises none;
- the outputs (`command = apply` on the mock provider).

- a regression run (`tests/unknown`, a helper module) that feeds values known only after apply (secret ID, project, zone, domain, topic ARN, mailbox) to the module: a `for_each` keyed on them would fail the plan (this run fails without the `locals.tf` fix found by the real run);

Known limitation: values computed by the server (`status`, `dmarc_config`, `validated`) are unknown at plan time, so the checks and the postcondition that read them are tested with `command = apply` and `override_resource`.

## Integration tests

`tests/integration/` applies the module to a real Scaleway account (region `fr-par`). It is run by `mise run test-integration` and by the `integration` GitHub workflow, never by the unit suite. `tests/integration/run.sh` has two modes (plus `complete` for the example):

| Mode | Keys | What it proves |
|------|------|----------------|
| `owner` | `SCW_ACCESS_KEY`, `SCW_SECRET_KEY` | Plan and apply of a domain `<suffix>.tem.tfmod-it.leminnov.net` with its DNS records in the `leminnov.net` zone; the server reports the domain `checked` after a bounded wait, the records exist (TXT SPF, DKIM and `p=quarantine` DMARC); the second plan is empty; destroy (domain revocation, records removed); no resource carrying the run suffix is left |
| `least` | `SCW_ACCESS_KEY_LEAST`, `SCW_SECRET_KEY_LEAST`; prints `SKIPPED` when unset | The same flow with the least-privilege keys listed in `SECURITY.md` |
| `complete` | owner keys | `examples/complete`: the sending identity. The REAL key secret is read from Secret Manager into a 0600 file; positive controls (the value authenticates on SMTP, nothing is sent; grep finds a planted copy) then it is searched in the state, state JSON, outputs, plan JSON and text, every unzipped plan member and the logs: it must appear nowhere |

Before each apply and destroy `run.sh` parses the plan and aborts unless every DNS record change is a pure create or delete in `leminnov.net` under `<run>.tem.tfmod-it` (the domain is created first, so the names are known). The first (domain-only) apply is itself a saved plan that must create nothing but the domain with `autoconfig = false`, and any change of another `scaleway_domain_*` type aborts. A record of the run that survives a failed destroy is reported loudly, and a failing leftover listing is a FAIL ("listing failed, leftovers unknown"), never a clean result. DNS is only ever written under `tfmod-it.leminnov.net` in the `leminnov.net` zone, by the run, and removed by its destroy. No email is sent. Every name carries the prefix `tfmod-transactional-email-it-<suffix>` and the tag `purpose=module-test` where tags exist. The run destroys what it created on exit, also on failure or interruption (`EXIT`, `INT`, `TERM`). The leftover check only lists, never deletes.

### Cost and duration

The project must have a Transactional Email offer subscription (creating a domain otherwise fails with HTTP 403 and `run.sh` stops in its preflight). The module and the run never subscribe: do it once by hand with the free `essential` offer (`scw tem offer-subscriptions update name=essential`; 300 emails per month, 5 domains, 1 webhook and no custom blocklist per domain; it cannot be cancelled). No email is sent and no webhook or blocked entry is created, so a run costs nothing beyond free IAM/Secret Manager objects (a Secret Manager secret version is billed by the month, deleted by the run). Duration: DNS propagation and the validation wait dominate, bounded to 10 minutes.

### Running in CI

The workflow `.github/workflows/integration.yml` needs `SCW_ACCESS_KEY`, `SCW_SECRET_KEY` and `SCW_DEFAULT_PROJECT_ID` (and optionally `SCW_ACCESS_KEY_LEAST` and `SCW_SECRET_KEY_LEAST`) as **secrets of the GitHub environment `scaleway-sandbox`**, created by a maintainer. The environment is restricted to the `main` branch and `v*` tags (deployment branches and tags), so a pull request or any other ref never receives the keys, and only the integration job declares it: no other job (pre-commit, changelog check, release) can read them. The workflow never runs on pull requests. Without the secrets it shows the test job as skipped, with a `SKIPPED` warning. It runs the `owner` and `least` modes on release tags, on pushes to `main` that change `*.tf` or `tests/**`, weekly (Monday 03:17 UTC) and on manual dispatch, one run at a time (`concurrency: scaleway-sandbox`), with `tofu` and `scw` downloaded and checksum-verified; the project needs the Transactional Email offer subscription above. `MODE=complete` (`examples/complete`) is run by hand before a release.

### Running locally

Pass the keys for the command only, from your secret store or `mise.local.toml` (gitignored), never through a committed file:

```sh
SCW_DEFAULT_PROJECT_ID=<project id> SCW_ACCESS_KEY=<key> SCW_SECRET_KEY=<secret> mise run test-integration
```
