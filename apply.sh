#!/usr/bin/env bash
# Applies the public-repo GitHub standard (see README.md) to one repository. Safe to run again.
#
#   ./apply.sh <owner/repo> [required-check ...]
#   ./apply.sh chelomama-dev/yuzuy backend frontend
#
# Required checks are the CI *job* names that must pass before merging, pinned to GitHub Actions (app 15368)
# so no other app can report a fake green status with the same name. Without them the ruleset still
# forces PRs, squash, linear history and signed commits, but doesn't wait for CI.
# Needs: gh (logged in as the repo admin) and jq.
set -euo pipefail

repo="${1:?usage: apply.sh <owner/repo> [required-check ...]}"
shift
checks=("$@")
api() { gh api -H "Accept: application/vnd.github+json" "$@"; }

echo "==> Merge settings: squash only, PR title as commit title, delete merged branches"
api -X PATCH "repos/$repo" --silent \
  -F allow_squash_merge=true -F allow_merge_commit=false -F allow_rebase_merge=false \
  -f squash_merge_commit_title=PR_TITLE -f squash_merge_commit_message=COMMIT_MESSAGES \
  -F delete_branch_on_merge=true -F allow_update_branch=true -F allow_auto_merge=false \
  -F has_wiki=false -F has_projects=false

echo "==> Secret scanning + push protection"
api -X PATCH "repos/$repo" --silent --input - <<'JSON'
{"security_and_analysis": {
  "secret_scanning": {"status": "enabled"},
  "secret_scanning_push_protection": {"status": "enabled"}
}}
JSON

echo "==> Dependabot alerts on, automatic security updates off (an auto-triage rule decides, see README.md)"
api -X PUT "repos/$repo/vulnerability-alerts" --silent
api -X DELETE "repos/$repo/automated-security-fixes" --silent

echo "==> Private vulnerability reporting"
api -X PUT "repos/$repo/private-vulnerability-reporting" --silent

echo "==> Actions: read-only GITHUB_TOKEN, can't approve PRs, fork PRs need approval from every outside contributor"
api -X PUT "repos/$repo/actions/permissions/workflow" --silent \
  -f default_workflow_permissions=read -F can_approve_pull_request_reviews=false
api -X PUT "repos/$repo/actions/permissions/fork-pr-contributor-approval" --silent \
  -f approval_policy=all_external_contributors

echo "==> Ruleset 'protect-main' on the default branch"
rules=$(jq -n '[
  {type: "deletion"},
  {type: "non_fast_forward"},
  {type: "required_linear_history"},
  {type: "required_signatures"},
  {type: "pull_request", parameters: {
    required_approving_review_count: 0,
    dismiss_stale_reviews_on_push: false,
    require_code_owner_review: false,
    require_last_push_approval: false,
    required_review_thread_resolution: false,
    allowed_merge_methods: ["squash"]
  }}
]')
if ((${#checks[@]})); then
  status=$(printf '%s\n' "${checks[@]}" | jq -R '{context: ., integration_id: 15368}' | jq -s '{
    type: "required_status_checks",
    parameters: {strict_required_status_checks_policy: true, do_not_enforce_on_create: false, required_status_checks: .}
  }')
  rules=$(jq --argjson s "$status" '. + [$s]' <<<"$rules")
fi
body=$(jq -n --argjson rules "$rules" '{
  name: "protect-main",
  target: "branch",
  enforcement: "active",
  bypass_actors: [],
  conditions: {ref_name: {include: ["~DEFAULT_BRANCH"], exclude: []}},
  rules: $rules
}')
id=$(api "repos/$repo/rulesets" --jq '.[] | select(.name == "protect-main") | .id')
if [[ -n "$id" ]]; then
  api -X PUT "repos/$repo/rulesets/$id" --silent --input - <<<"$body"
else
  api -X POST "repos/$repo/rulesets" --silent --input - <<<"$body"
fi

echo "==> Done. Manual steps left (no API): Dependabot auto-triage rule, see README.md section 3."
