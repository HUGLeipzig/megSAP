#!/usr/bin/env bash
#HUG-001: checks that HUG_CHANGES.md matches the actual diff of this branch against upstream.
#
#Usage: src/HUG/check_changes.sh [base-ref]
#
#  base-ref  upstream ref to compare against. Default: derived from the branch name
#            hug/<release>[/...] -> upstream/<release>_with_fixes (fallback origin/...),
#            otherwise upstream/master (fallback origin/master).
#
#Compares committed + staged + unstaged changes of tracked files (untracked files are ignored,
#'git add' new files first). Exit code 1 if errors were found.

set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
changes="$repo/HUG_CHANGES.md"
g() { git -C "$repo" "$@"; }

ref_exists() { g rev-parse --verify --quiet "$1^{commit}" >/dev/null; }

#determine base ref
base="${1:-}"
if [[ -z "$base" ]]; then
	branch="$(g rev-parse --abbrev-ref HEAD)"
	candidates=()
	if [[ "$branch" =~ ^hug/([^/]+) ]]; then
		rel="${BASH_REMATCH[1]}"
		candidates+=("upstream/${rel}_with_fixes" "origin/${rel}_with_fixes")
	fi
	candidates+=("upstream/master" "origin/master")
	for c in "${candidates[@]}"; do
		if ref_exists "$c"; then base="$c"; break; fi
	done
fi
if [[ -z "$base" ]] || ! ref_exists "$base"; then
	echo "ERROR: base ref '${base}' not found. Pass it explicitly, e.g. upstream/2026_06_with_fixes" >&2
	exit 2
fi
[[ -f "$changes" ]] || { echo "ERROR: $changes not found" >&2; exit 2; }

mb="$(g merge-base "$base" HEAD)"
echo "Base: $base (merge-base $(g rev-parse --short "$mb"))"
if [[ "$base" == origin/* ]]; then
	echo "NOTE: using the fork's copy '$base'; add/fetch the 'upstream' remote for an exact comparison."
fi

errors=0
warnings=0
err()  { echo "ERROR:   $*"; errors=$((errors+1)); }
warn() { echo "WARNING: $*"; warnings=$((warnings+1)); }

#parse HUG_CHANGES.md -> lines "<ID>\t<status>\t<file>" (file may be empty if no files listed)
entries="$(awk '
	function flush() { if (id!="") { if (n==0) print id "\t" status "\t"; for (i=1;i<=n;i++) print id "\t" status "\t" files[i] } }
	/^<!--/ { incomment=1 }
	incomment { if (/-->/) incomment=0; next }
	/^### HUG-[0-9]+/ { flush(); id=$2; status=""; n=0; infiles=0; next }
	/^## / { flush(); id=""; infiles=0; next }
	id!="" && /^- Status:/ { s=$0; sub(/^- Status:[ \t]*/, "", s); split(s, a, /[ \t]/); status=a[1]; next }
	id!="" && /^- Files:/ { infiles=1; next }
	id!="" && infiles && /^[ \t]+- `[^`]+`/ { f=$0; sub(/^[^`]*`/, "", f); sub(/`.*$/, "", f); files[++n]=f; next }
	id!="" && /^- / { infiles=0 }
	END { flush() }
' "$changes")"

#duplicate IDs
dups="$(grep -oE '^### HUG-[0-9]+' "$changes" | sort | uniq -d || true)"
[[ -n "$dups" ]] && err "duplicate IDs in HUG_CHANGES.md: $(echo $dups | sed 's/### //g')"

active_ids="$(awk -F'\t' '$2=="active" {print $1}' <<<"$entries" | sort -u)"
all_ids="$(cut -f1 <<<"$entries" | sort -u)"
listed_files="$(awk -F'\t' '$2=="active" && $3!="" {print $3}' <<<"$entries" | sort -u)"

#entries without status / files
while IFS=$'\t' read -r id status file; do
	[[ -z "$id" ]] && continue
	[[ -z "$status" ]] && err "$id has no 'Status:' line"
	[[ "$status" == "active" && -z "$file" ]] && err "$id is active but lists no files"
done < <(awk -F'\t' '!seen[$1]++' <<<"$entries")

#changed files vs. upstream
changed="$(g diff --name-only "$mb" | sort -u)"

#1) every changed file must be listed in an active entry
while read -r f; do
	[[ -z "$f" ]] && continue
	grep -qxF "$f" <<<"$listed_files" || err "changed file not listed in any active entry: $f"
done <<<"$changed"

#2) files listed in active entries should differ from upstream
while read -r f; do
	[[ -z "$f" ]] && continue
	grep -qxF "$f" <<<"$changed" || warn "listed in an active entry but identical to upstream (upstreamed? stale?): $f"
done <<<"$listed_files"

#3) markers in changed files
while read -r f; do
	[[ -z "$f" || ! -f "$repo/$f" ]] && continue
	[[ "$f" == "HUG_CHANGES.md" || "$f" == "CLAUDE.md" ]] && continue
	markers="$(grep -oE 'HUG-[0-9]{3,}' "$repo/$f" | sort -u || true)"
	if g cat-file -e "$mb:$f" 2>/dev/null; then
		#modified upstream file: needs a marker
		[[ -z "$markers" ]] && warn "modified upstream file has no //HUG-NNN marker: $f"
	fi
	for m in $markers; do
		if ! grep -qxF "$m" <<<"$all_ids"; then
			err "$f: marker $m has no entry in HUG_CHANGES.md"
		elif ! grep -qxF "$m" <<<"$active_ids"; then
			warn "$f: marker $m refers to an entry that is not active"
		elif ! awk -F'\t' -v id="$m" -v f="$f" '$1==id && $3==f {found=1} END {exit !found}' <<<"$entries"; then
			err "$f: has marker $m, but $m does not list this file"
		fi
	done
done <<<"$changed"

n_changed=$(grep -c . <<<"$changed" || true)
n_active=$(grep -c . <<<"$active_ids" || true)
echo "Changed files vs. upstream: $n_changed, active entries: $n_active, errors: $errors, warnings: $warnings"
[[ $errors -eq 0 ]] || exit 1
