#!/usr/bin/env bash
# Writes the newest facts about Oopsdex between the two comments in README.md.
# .github/workflows/update.yml runs it every day. To try it: GH_TOKEN=$(gh auth token) ./update.sh
set -euo pipefail
cd "$(dirname "$0")"

repo=ultradevx/oopsdex
team="ultradevx mustafatkdev zheyarothman iamtalan YadJamil" # everybody else is from outside

work=$(mktemp -d)
trap 'rm -r "$work"' EXIT

gh api --paginate "repos/$repo/releases?per_page=100" --jq '.[] | select(.draft or .prerelease | not)
  | {tag_name, html_url, published_at}' > "$work/releases"

search="repo:$repo is:pr is:merged"
for name in $team; do search+=" -author:$name"; done
gh api --paginate -X GET search/issues -f q="$search" -F per_page=100 --jq '.items[] | select(.user.type != "Bot")
  | {title, html_url, merged: .pull_request.merged_at, name: .user.login, page: .user.html_url}' > "$work/pulls"

jq -rn --slurpfile releases "$work/releases" --slurpfile pulls "$work/pulls" --arg url "https://github.com/$repo" '
  # Titles come from other people, so nothing in them may format the page.
  def plain: gsub("\\s+"; " ") | if length > 80 then .[:79] + "…" else . end
    | gsub("&"; "&amp;") | gsub("<"; "&lt;") | gsub("(?<c>[\\\\`*_\\[\\]|#~>])"; "\\\(.c)");
  ($releases | max_by(.published_at)) as $new
  | ($pulls | map(.name) | unique | length) as $people
  | if $new == null or $people == 0 then error("GitHub sent no releases or no pull requests") else . end
  | "**Right now**",
    "",
    "- Newest version: [\($new.tag_name)](\($new.html_url)), release number \($releases | length)",
    "- **\($people) people from outside my team** have a merged [pull request](\($url)/pulls?q=is%3Apr+is%3Amerged)",
    "- The newest ones, thank you! 💛",
    # one for each person, the newest first
    ($pulls | sort_by(.merged) | reverse
      | reduce .[] as $p ([]; if any(.[]; .name == $p.name) then . else . + [$p] end) | .[:3][]
      | "  - [\(.title | plain)](\(.html_url)) by [\(.name)](\(.page))")
' > "$work/facts"

# Only the part between the comments changes. Without both of them, nothing does.
grep -qx '<!-- oopsdex: start -->' README.md && grep -qx '<!-- oopsdex: end -->' README.md
awk -v facts="$work/facts" '
  $0 == "<!-- oopsdex: end -->" { skip = 0 }
  !skip { print }
  $0 == "<!-- oopsdex: start -->" { while ((getline line < facts) > 0) print line; skip = 1 }
' README.md > "$work/README.md"
cp "$work/README.md" README.md
