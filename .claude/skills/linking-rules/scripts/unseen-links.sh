#!/usr/bin/env bash
# Lists the links in the last commit that the rules check doesn't see, and would never find broken or stale.
# usage, from the root of the repository: unseen-links.sh <command of the rules check>...
# In a copy, it gives every link a version of its own that no rule has, and runs the check. What the check doesn't report, it doesn't see.
set -euo pipefail
[[ $# -gt 0 ]] || { echo "usage: $0 <command of the rules check>..." >&2; exit 2; }

root=$(git rev-parse --show-toplevel)
tmp=$(mktemp -d)
trap '(cd "$tmp/copy" && tracey kill) > /dev/null 2>&1 || true; cd "$root"; git worktree remove --force "$tmp/copy"; rm -rf "$tmp"' EXIT
git worktree add --quiet --detach "$tmp/copy"
cd "$tmp/copy"

# The links with the common slips count too. They get no version, so the check can't report it. Backticks mean that a comment only mentions a link.
{ git grep -lzP '[rR]\s*\[' -- ':!*.md' || true; } | xargs -0 perl -i -pe '
  BEGIN { $n = 90000; open $links, ">", shift or die }
  if (m{//|/\*|#|--|^\s*\*?\s*[rR]\s*\[\w+[\s:]}) {
    s{(?<![\w`])[rR]\s*\[[^\]]*[\w-]\.[a-zA-Z][^\]]*\]?}{
      my $link = $&;
      $n++;
      print $links "$n $ARGV:$.: $link\n" =~ s/\n(?!\z)//gr;
      $link =~ s/^(r\[(?:[a-zA-Z]+ )?[a-z][a-z0-9-]*(?:\.[a-z0-9-]+)+)(?:\+\d+)?\]$/$1+$n]/r
    }ge
  }
  close ARGV if eof' "$tmp/links"
[[ -s $tmp/links ]] || { echo "no links in the last commit" >&2; exit 2; }

"$@" > "$tmp/output" 2>&1 || true
grep -q '+9[0-9]\{4\}' "$tmp/output" || { echo "the check reported no link at all:" >&2; tail -20 "$tmp/output" >&2; exit 2; }

unseen=0
while read -r version link; do
  grep -q "+$version\b" "$tmp/output" || { echo "$link"; unseen=$((unseen + 1)); }
done < "$tmp/links"
echo "The check sees $(($(wc -l < "$tmp/links") - unseen)) of $(wc -l < "$tmp/links" | tr -d ' ') links."
[[ $unseen -eq 0 ]]
