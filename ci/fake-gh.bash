# Shared by ci/release.bats: a fake `gh` that keeps releases in $GH_STATE/<tag>/
# (asset files, body.md, an optional `draft` file) and logs every write to $LOG.
# $GH_STATE/order lists the tags, newest first, like `gh release list`.

fake_gh_setup() {
  GH_STATE=$BATS_TEST_TMPDIR/releases; LOG=$BATS_TEST_TMPDIR/calls
  export GH_STATE LOG
  mkdir -p "$GH_STATE" "$BATS_TEST_TMPDIR/bin"; : > "$LOG"; : > "$GH_STATE/order"
  cat > "$BATS_TEST_TMPDIR/bin/gh" <<'S'
#!/usr/bin/env bash
set -euo pipefail
[ "$1" = release ] || { echo "fake gh: unsupported $*" >&2; exit 2; }
sub=$2; shift 2
case $sub in
  list)
    first=1; printf '['
    while read -r t; do
      [ -n "$t" ] || continue
      d=false; [ -e "$GH_STATE/$t/draft" ] && d=true
      [ $first = 1 ] || printf ','; first=0
      printf '{"tagName":"%s","isDraft":%s}' "$t" "$d"
    done < "$GH_STATE/order"
    printf ']\n' ;;
  view)
    t=$1; [ -d "$GH_STATE/$t" ] || { echo "release not found" >&2; exit 1; }
    jq_expr=; while [ $# -gt 0 ]; do [ "$1" = --jq ] && jq_expr=$2; shift; done
    d=false; [ -e "$GH_STATE/$t/draft" ] && d=true
    python3 -c 'import json,sys; print(json.dumps({"body":open(sys.argv[1]).read(),"isDraft":sys.argv[2]=="true","url":"https://github.com/o/r/releases/tag/"+sys.argv[3]}))' \
      "$GH_STATE/$t/body.md" "$d" "$t" | jq -r "${jq_expr:-.}" ;;
  edit)
    t=$1; f=; while [ $# -gt 0 ]; do [ "$1" = --notes-file ] && f=$2; shift; done
    echo "gh release edit $t" >> "$LOG"; cp "$f" "$GH_STATE/$t/body.md" ;;
  download)
    t=$1; shift; dir=.; pats=()
    while [ $# -gt 0 ]; do case $1 in -D) dir=$2; shift ;; -p) pats+=("$2"); shift ;; esac; shift; done
    got=0
    for f in "$GH_STATE/$t"/*; do
      n=$(basename "$f"); case $n in body.md | draft | '*') continue ;; esac
      if [ ${#pats[@]} -gt 0 ]; then
        hit=0; for p in "${pats[@]}"; do case $n in $p) hit=1 ;; esac; done; [ $hit = 1 ] || continue
      fi
      cp "$f" "$dir/$n"; got=1
    done
    # like real gh: no match is an error
    if [ $got = 0 ]; then
      [ ${#pats[@]} -gt 0 ] && echo "no assets match the file pattern" >&2 || echo "no assets to download" >&2
      exit 1
    fi ;;
  upload)
    t=$1; shift; echo "gh release upload $t" >> "$LOG"
    while [ $# -gt 0 ]; do
      case $1 in --repo) shift ;; --clobber) ;; *) cp "$1" "$GH_STATE/$t/" ;; esac; shift
    done ;;
  delete-asset)
    echo "gh release delete-asset $1 $2" >> "$LOG"; rm -f "$GH_STATE/$1/$2" ;;
  *) echo "fake gh: unsupported release $sub" >&2; exit 2 ;;
esac
S
  chmod +x "$BATS_TEST_TMPDIR/bin/gh"
  export PATH=$BATS_TEST_TMPDIR/bin:$PATH
}

# make_release <tag> <body> [draft]: adds it as the newest release
make_release() {
  mkdir -p "$GH_STATE/$1"; printf '%s' "$2" > "$GH_STATE/$1/body.md"
  [ "${3:-}" = draft ] && : > "$GH_STATE/$1/draft"
  { echo "$1"; cat "$GH_STATE/order"; } > "$GH_STATE/order.new" && mv "$GH_STATE/order.new" "$GH_STATE/order"
}

# asset <tag> <name> <content>
asset() { printf '%s' "$3" > "$GH_STATE/$1/$2"; }

writes() { grep -c -E 'upload|edit|delete-asset' "$LOG" || true; }
