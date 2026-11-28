# access Specification

## Purpose
Optional least-privilege sending identity (IAM application, project-scoped policy and API key) whose key secret is written to Secret Manager and kept out of state.

## Requirements

### Requirement: Optional least-privilege sending identity
When `sending_access` is not null the module SHALL create one `scaleway_iam_application` and one `scaleway_iam_policy` with a single rule scoped to `project_ids = [project_id]` (never an organization); when it is null no IAM object is created. Fields: `name` (1-64 characters), `description`, `protocols`, `api_key`. The permission sets derive from `protocols` (`smtp` -> `TransactionalEmailEmailSmtpCreate`, `api` -> `TransactionalEmailEmailApiCreate`, default `["smtp"]`).

#### Scenario: Off by default
- **WHEN** `sending_access = null`
- **THEN** no application, policy or API key is planned and the IAM outputs are `null`

#### Scenario: Default identity
- **WHEN** `sending_access = {}` and `project_id` is set
- **THEN** one application and one policy with `TransactionalEmailEmailSmtpCreate` on that project are planned, and no API key

#### Scenario: Both protocols
- **WHEN** `protocols = ["smtp", "api"]`
- **THEN** the policy rule carries both permission sets

#### Scenario: Project required
- **WHEN** `sending_access` is set and `project_id` is null
- **THEN** the plan is rejected with "sending_access requires project_id: the policy is scoped to one project."

#### Scenario: Invalid protocols
- **WHEN** `protocols = []`, `["imap"]` or `["smtp", "smtp"]`
- **THEN** the plan is rejected with "sending_access.protocols must be a non-empty list of unique values among smtp and api."

#### Scenario: Invalid name
- **WHEN** `sending_access.name = ""`
- **THEN** the plan is rejected with "sending_access.name must be 1-64 characters."

### Requirement: API key without secret in state
When `sending_access.api_key` is set the module SHALL create one `scaleway_iam_api_key` for the application with `description`, `expires_at` (UTC `YYYY-MM-DDTHH:MM:SSZ` or null), `default_project_id = project_id` and `secret_id`. With `secret_id` (UUID or `<region>/<uuid>` of a caller-owned Secret Manager secret) the key secret is stored as a version of that secret and is not in state; `iam_api_key_secret_key` is then `null`.

#### Scenario: Key stored in Secret Manager
- **WHEN** `sending_access.api_key = { secret_id = "fr-par/<uuid>" }`
- **THEN** an API key with that `secret_id` and `default_project_id = project_id` is planned and `iam_api_key_secret_key` is `null`

#### Scenario: Invalid secret ID
- **WHEN** `api_key.secret_id = "my-secret"`
- **THEN** the plan is rejected with "secret_id must be a UUID or <region>/<uuid>."

#### Scenario: Invalid expiry
- **WHEN** `api_key.expires_at = "next year"`
- **THEN** the plan is rejected with "expires_at must be a UTC timestamp YYYY-MM-DDTHH:MM:SSZ."

### Requirement: Secret key in state is an explicit opt-in
Without `secret_id` the key secret lands in state; the module SHALL accept it only with `api_key.allow_secret_in_state = true` (`DEVIATION(terraform-security)`), and then expose it in the sensitive output `iam_api_key_secret_key`.

#### Scenario: Refused by default
- **WHEN** `api_key = {}` without `secret_id` and without `allow_secret_in_state`
- **THEN** the plan is rejected with "An API key without secret_id stores its secret in state: set allow_secret_in_state = true to accept it, or give a Secret Manager secret_id."

#### Scenario: Accepted opt-in
- **WHEN** `api_key = { allow_secret_in_state = true }`
- **THEN** the key is planned and `iam_api_key_secret_key` is sensitive and not `null` once applied

### Requirement: Key lifetime
The check `api_key_expiry` SHALL warn when an API key has no `expires_at`.

#### Scenario: Expiring key
- **WHEN** `api_key.expires_at = "2027-01-01T00:00:00Z"`
- **THEN** the check does not warn
