#!/usr/bin/env bash
# Build and publish the Cue Lab website + web game. Uses the least-privilege
# "cuelab" AWS profile; sets correct content types and cache lifetimes, then
# clears the CDN cache so players get the new version.
set -euo pipefail
cd "$(dirname "$0")"
export AWS_PROFILE=cuelab AWS_REGION=us-east-1
python3 build-web.py
node smoke-web.mjs   # refuse to publish a build that fails to start
B=$(aws cloudformation describe-stacks --stack-name cuelab-web --query "Stacks[0].Outputs[?OutputKey=='Bucket'].OutputValue" --output text)
D=$(aws cloudformation describe-stacks --stack-name cuelab-web --query "Stacks[0].Outputs[?OutputKey=='DistributionId'].OutputValue" --output text)
cd build/web
put() { aws s3 cp "$1" "s3://$B/$1" --content-type "$2" --cache-control "$3" --only-show-errors; }
find . -type f | sed 's#^\./##' | while read -r f; do
  case "$f" in
    *.html) put "$f" "text/html; charset=utf-8" "no-cache" ;;
    *.mjs|*.js) put "$f" "text/javascript; charset=utf-8" "no-cache" ;;
    *.css) put "$f" "text/css; charset=utf-8" "no-cache" ;;
    *.json) put "$f" "application/json" "public, max-age=300" ;;
    *.txt) put "$f" "text/plain; charset=utf-8" "public, max-age=3600" ;;
    *.webmanifest) put "$f" "application/manifest+json" "public, max-age=300" ;;
    *.svg) put "$f" "image/svg+xml" "public, max-age=86400" ;;
    *.png) put "$f" "image/png" "public, max-age=86400" ;;
    *.jpg) put "$f" "image/jpeg" "public, max-age=86400" ;;
    *.ico) put "$f" "image/x-icon" "public, max-age=86400" ;;
    *.mp4) put "$f" "video/mp4" "public, max-age=86400" ;;
    *.mp3) echo "refusing to publish audio file $f" >&2; exit 1 ;;
    *) echo "unknown file type, not published: $f" >&2 ;;
  esac
done
aws cloudfront create-invalidation --distribution-id "$D" --paths '/*' --query 'Invalidation.Status' --output text
echo "published to https://cuelab.holadmex.online/ (game at /play/)"
