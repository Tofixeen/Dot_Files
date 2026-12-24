#!/usr/bin/env bash
# Quick automated helper to sign notaty via Mozilla AMO API
# Requires API Key & Secret from: https://addons.mozilla.org/developers/addon/api/key/
set -e

if [ -z "$AMO_JWT_ISSUER" ] || [ -z "$AMO_JWT_SECRET" ]; then
    echo "Usage: AMO_JWT_ISSUER='user:...' AMO_JWT_SECRET='...' ./sign-addon.sh"
    echo ""
    echo "Get your free API keys at:"
    echo "  https://addons.mozilla.org/developers/addon/api/key/"
    exit 1
fi

cd "$(dirname "$0")"
./node_modules/.bin/web-ext sign \
    --api-key="$AMO_JWT_ISSUER" \
    --api-secret="$AMO_JWT_SECRET" \
    --channel=unlisted

echo "Signed .xpi saved in ./web-ext-artifacts/"
