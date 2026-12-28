#!/bin/bash
# Creates the database if needed, deploys the worker and gives its address to
# the app's build. Run by .github/workflows/deploy.yml.
set -euo pipefail

# Pasted values may bring spaces or line breaks; none of these has any.
clean() { printf '%s' "${1:-}" | tr -d '[:space:]'; }
CLOUDFLARE_API_TOKEN=$(clean "${CLOUDFLARE_API_TOKEN:-}")
CLOUDFLARE_ACCOUNT_ID=$(clean "${CLOUDFLARE_ACCOUNT_ID:-}")
key=$(clean "${ANTHROPIC_API_KEY:-}")
export CLOUDFLARE_API_TOKEN CLOUDFLARE_ACCOUNT_ID
unset ANTHROPIC_API_KEY

if [ -z "$CLOUDFLARE_API_TOKEN" ] || [ -z "$CLOUDFLARE_ACCOUNT_ID" ] || [ -z "$key" ]; then
  echo "::warning::Add ANTHROPIC_API_KEY, CLOUDFLARE_ACCOUNT_ID and CLOUDFLARE_API_TOKEN in Settings > Secrets and variables > Actions. Until then the app cannot make lessons."
  exit 0
fi

find_db() { npx wrangler d1 list --json | jq -r '.[] | select(.name == "study-app") | .uuid'; }
id=$(find_db)
if [ -z "$id" ]; then
  npx wrangler d1 create study-app
  id=$(find_db)
fi
sed -i "s/__D1_DATABASE_ID__/$id/" wrangler.toml

npx wrangler d1 migrations apply study-app --remote
npx wrangler deploy
printf '%s' "$key" | npx wrangler secret put ANTHROPIC_API_KEY

subdomain=$(curl -fsS -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
  "https://api.cloudflare.com/client/v4/accounts/$CLOUDFLARE_ACCOUNT_ID/workers/subdomain" | jq -er '.result.subdomain')
echo "url=https://study-app-api.$subdomain.workers.dev" >> "$GITHUB_OUTPUT"
