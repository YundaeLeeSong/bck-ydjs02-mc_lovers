# Pre-move baseline (task 1.1)

Content-preservation baseline captured before the `server/` relocation (spec `refactor03-monorepo_restructure`). Consumed by property tests:

- **6.5 Content preservation** (Property 2): re-hash every tracked file and compare against `tracked-files.sha256`. A file that moved into `server/` must have the identical hash under its new `server/<path>` name; untouched files must keep their exact path and hash.
- **6.4 Relocation completeness** (Property 1) and **6.6 Root closed set** (Property 3): compare the post-move root listing against `root-listing.txt`.

## Location rationale

This `.baseline/` folder lives under the spec directory (`.kiro/specs/refactor03-monorepo_restructure/.baseline/`). `.kiro/` is **not** in the relocation manifest, so this baseline is outside the moved set and survives the `git mv` into `server/`.

## Capture context

- Repository root: `bck-ydjs02-mc_lovers`
- Git commit at capture: `4e89a61647a7ac4514204c7bde092051098bcdc9`
- Branch: `main`
- Captured (UTC): `2026-09-30T00:14:47Z`
- Working-tree note: `docs/current.md` had an uncommitted modification at capture time; the recorded hash reflects the working-tree content, which is the correct byte-for-byte reference for the post-move comparison.

## Files

### `tracked-files.sha256`

One line per git-tracked path, format `<sha256>  <path>`, sorted by path. Paths are repo-root-relative with forward slashes. Enumerated via `git ls-files -z | sort -z`; each hash is `sha256sum` of the working-tree file content. 89 entries.

Regeneration / comparison command (run from repo root):

```sh
git ls-files -z | sort -z | while IFS= read -r -d '' f; do
  printf '%s  %s\n' "$(sha256sum -- "$f" | cut -d' ' -f1)" "$f"
done
```

### `root-listing.txt`

The repository root entry set at capture time (`ls -1A | sort`), establishing the "before" root set. A trailing `/` marks directories and `*` marks executable files.
