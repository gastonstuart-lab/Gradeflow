#!/usr/bin/env bash
# Local/CI-only synthetic source reconciliation. Never merge, push, or deploy.
set -euo pipefail
if [[ $# != 3 ]]; then
  echo "Usage: bash $0 <exact-main-sha> <exact-equipment-sha> <new-worktree-path>" >&2
  exit 2
fi
main="$1"
equipment="$2"
target="$3"
for sha in "$main" "$equipment"; do
  [[ "$sha" =~ ^[0-9a-f]{40}$ ]] && git cat-file -e "$sha^{commit}" || {
    echo "Expected an available full commit SHA: $sha" >&2; exit 2;
  }
done
[[ ! -e "$target" && ! -L "$target" ]] || { echo "Target must not exist" >&2; exit 2; }
ancestor="$(git merge-base "$main" "$equipment")"
overlap="scripts/build-classroom-static-review.sh"
nav="lib/nav.dart"
# Stop on any new overlapping path. No guessing about conflicts.
python3 - "$ancestor" "$main" "$equipment" "$overlap" "$nav" <<'PY'
import subprocess, sys
ancestor, main, equipment, allowed, nav = sys.argv[1:]
def changed(head):
    raw = subprocess.check_output(["git","diff","--name-only","--no-renames","-z",ancestor,head])
    return {p.decode("utf-8") for p in raw.split(b"\0") if p}
overlap = changed(main) & changed(equipment)
if overlap != {allowed, nav}:
    raise SystemExit("Review changed overlap before continuing: " + repr(sorted(overlap)))
print("Reviewed overlaps:", allowed, nav)
PY
# The Equipment edit must be precisely the extra test invocation.
# Preserve the entire latest main script, including the Activities bundle.
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
git show "$ancestor:$overlap" > "$scratch/base"
git show "$equipment:$overlap" > "$scratch/equipment"
git show "$main:$overlap" > "$scratch/main"
python3 - "$scratch" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
anchor=b"flutter test test/native_period_review_test.dart\n"
addition=b"flutter test test/equipment_workflow_test.dart\n"
base=(p/"base").read_bytes()
main=(p/"main").read_bytes()
equipment=(p/"equipment").read_bytes()
if base.count(anchor)!=1 or main.count(anchor)!=1 or addition in main:
    raise SystemExit("Review preview build anchor before continuing")
if equipment!=base.replace(anchor,anchor+addition,1):
    raise SystemExit("Equipment preview build script has additional changes")
for line in (b"bash scripts/build-activities-review.sh ",b"cp -a build/activities-review/"):
    if line not in main:
        raise SystemExit("Missing Activities packaging in main")
(p/"combined").write_bytes(main.replace(anchor,anchor+addition,1))
PY
# The only Equipment navigation edits are the two reviewed access predicates.
git show "$ancestor:$nav" > "$scratch/nav-base"
git show "$equipment:$nav" > "$scratch/nav-equipment"
git show "$main:$nav" > "$scratch/nav-main"
python3 - "$scratch" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
base=(p/"nav-base").read_bytes()
main=(p/"nav-main").read_bytes()
equipment=(p/"nav-equipment").read_bytes()
old=b"EquipmentSurface.demoRouteAvailable"
new=b"EquipmentSurface.routeAvailable"
teach_old=b"child: const TeachSurface(),"
teach_new=b"child: TeachSurface(openActivities: state.uri.queryParameters['tool'] == 'activities'),"
if base.count(old)!=2 or main.count(old)!=2 or base.count(teach_old)!=1:
    raise SystemExit("Review navigation anchors before continuing")
if equipment!=base.replace(old,new) or main!=base.replace(teach_old,teach_new,1):
    raise SystemExit("Navigation has additional changes requiring review")
(p/"nav-combined").write_bytes(main.replace(old,new))
PY
git diff --binary --full-index --no-renames "$ancestor" "$main" -- . ":(exclude)$overlap" ":(exclude)$nav" > "$scratch/main.patch"
git worktree add --detach "$target" "$equipment"
if ! git -C "$target" apply --check "$scratch/main.patch"; then
  echo "Main patch does not apply cleanly; detached worktree retained for review" >&2
  exit 1
fi
git -C "$target" apply "$scratch/main.patch"
cat "$scratch/combined" > "$target/$overlap"
cat "$scratch/nav-combined" > "$target/$nav"
git -C "$target" add -A
# The only newly reconciled content is the reviewed overlap; check it strictly.
git -C "$target" diff --cached --check -- "$overlap" "$nav"
# Import main's other files byte-for-byte. Report existing whitespace warnings,
# but reject any diagnostics not already present in the exact pinned main diff.
main_status=0
combined_status=0
git diff --check "$ancestor" "$main" -- . ":(exclude)$overlap" ":(exclude)$nav" > "$scratch/main-whitespace" || main_status=$?
git -C "$target" diff --cached --check -- . ":(exclude)$overlap" ":(exclude)$nav" > "$scratch/combined-whitespace" || combined_status=$?
if [[ "$main_status" != "$combined_status" || ( "$main_status" != 0 && "$main_status" != 2 ) ]] ||
   ! cmp -s "$scratch/main-whitespace" "$scratch/combined-whitespace"; then
  echo "Unexpected reconciliation whitespace diagnostics" >&2
  cat "$scratch/combined-whitespace" >&2
  exit 1
fi
if [[ "$main_status" == 2 ]]; then
  echo "Existing main whitespace diagnostics (source retained unchanged):"
  cat "$scratch/main-whitespace"
fi
# Prove that all independently changed main paths match main byte-for-byte,
# and Equipment-only paths remain exactly the Equipment checkpoint.
python3 - "$ancestor" "$main" "$equipment" "$overlap" "$nav" "$target" <<'PY'
import subprocess,sys
ancestor, main, equipment, overlap, nav, target=sys.argv[1:]
def git(*args):
    return subprocess.check_output(["git","-C",target,*args])
def paths(head):
    return {p for p in git("diff","--name-only","--no-renames","-z",ancestor,head).split(b"\0") if p}
def index_tree(path):
    return git("ls-files","--stage","-z","--",path).split(b"\t",1)[0].rsplit(b" ",1)[0]
def commit_tree(head,path):
    entry=git("ls-tree","-z",head,"--",path)
    if not entry:return b""
    mode,_,sha=entry.split(b"\t",1)[0].split()
    return mode+b" "+sha
def verify(head,selected):
    for path in selected:
        name=path.decode("utf-8")
        if index_tree(name)!=commit_tree(head,name):
            raise SystemExit("Unexpected source difference: "+name)
main_paths,equipment_paths=paths(main),paths(equipment)
verify(main,main_paths-{overlap.encode(),nav.encode()})
verify(equipment,equipment_paths-main_paths)
print("Preserved main and Equipment paths:",len(main_paths),len(equipment_paths))
PY
echo "CONSOLIDATED_MAIN=$main"
echo "CONSOLIDATED_EQUIPMENT=$equipment"
echo "CONSOLIDATED_ANCESTOR=$ancestor"
echo "CONSOLIDATED_TREE=$(git -C "$target" write-tree)"
echo "Detached synthetic source prepared at $target; no merge, ref update, or deployment."
