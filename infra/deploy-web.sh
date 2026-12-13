#!/usr/bin/env bash
# Build and publish the Cue Lab website + web game. Uses the least-privilege
# "cuelab" AWS profile; sets correct content types and cache lifetimes, then
# clears the CDN cache so players get the new version.
set -euo pipefail
cd "$(dirname "$0")"
export AWS_PROFILE=cuelab AWS_REGION=us-east-1
python3 build-web.py
# (the web game is gone, so there is no game start-up smoke test; build-web.py checks the required pages)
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
    *.webp) put "$f" "image/webp" "public, max-age=86400" ;;
    *.wav) put "$f" "audio/wav" "public, max-age=86400" ;;
    *.mp4) put "$f" "video/mp4" "public, max-age=86400" ;;
    *.mp3) echo "refusing to publish audio file $f" >&2; exit 1 ;;
    *) echo "unknown file type, not published: $f" >&2 ;;
  esac
done
# Remove stale objects from S3 that are no longer in build/web (e.g. removed tutorials).
local_list=$(mktemp)
remote_list=$(mktemp)
trap 'rm -f "$local_list" "$remote_list"' EXIT
find . -type f | sed 's#^\./##' | sort > "$local_list"
aws s3api list-objects-v2 --bucket "$B" --query 'Contents[].Key' --output text | tr '\t' '\n' | grep -v '^None$' | sort > "$remote_list" || true
# media/ holds files the apps download (Godot iPhone face-off videos), uploaded on their own: never removed here.
comm -23 "$remote_list" "$local_list" | { grep -v '^media/' || true; } | while read -r stale; do
  [ -n "$stale" ] && aws s3 rm "s3://$B/$stale" --only-show-errors
done
aws cloudfront create-invalidation --distribution-id "$D" --paths '/*' --query 'Invalidation.Status' --output text
echo "published to https://cuelab.holadmex.online/"
