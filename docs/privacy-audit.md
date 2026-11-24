# Privacy audit — 2026-11-24

Scope: every tracked file in the working tree, every commit reachable from any
local or remote branch (`git rev-list --all`, 10 commits), the workflow files,
the patch series, the scripts, the documentation and the git metadata
(`.git/config`, refs, notes, tags). Binary content was scanned through `git
grep -I` and by decoding the one PNG in the tree; no other binaries exist.

## Findings

### 1. Local development path in the patch series — found and fixed in the tree

```
patches/0001-native-software-core.patch:758
+study="$HOME/.hermes/workspace/ps5-dev/vulkan-study"
```

Disclosed the private build host's directory layout: the agent workspace
(`.hermes/workspace`) and the name of the local Vulkan study directory. It is
not an absolute path and contains no username, but it is specific to one
machine and useless to anybody else.

Working tree: **fixed**. The line now reads

```
+study="${PS5_VULKAN_STUDY_ROOT:?set PS5_VULKAN_STUDY_ROOT to the directory holding PS5_Vulkan and PS5_VulkanTemplate}"
```

and the surrounding paragraph explains that the directory is prepared outside
the repository. No functional change: the variable is still resolved by the
same script.

History: the string is in the blob introduced by `8b660e7` and inherited by all
nine later commits, i.e. every commit in the repository (see the rewrite plan).

### 2. Title folder id `PPSA99742` — kept, deliberately

Appears in `param.json`, `stage.sh`, `test-core.sh`, the docs and the patch
series. This is a homebrew placeholder id used by many unrelated PS5 homebrew
projects, not a Sony-issued entitlement, an account id or anything tied to a
person. The build needs it to name the package folder, so it stays.

### 3. Git identity — clean

Authored and committed entirely by `manobot-manoma080[bot]
<352999534+manobot-manoma080[bot]@users.noreply.github.com>`. Merge commits are
attributed to `GitHub <noreply@github.com>`. No personal name, no personal
email address, no `Co-authored-by` trailer, no signed-off-by with a real name.
`.git/config` has no `user.name`/`user.email` override.

### 4. Everything else — not present

Searched the working tree and all history for: IPv4 literals in private ranges,
`/home/<name>`, `/Users/`, `C:\`, `phuong`, the machine's hostname, `klog`
capture paths, `ftp://` URLs with credentials, `password`, `token`, `ghp_`,
`BEGIN … PRIVATE KEY`, save files, `*.pkg`, `*.zip`, `*.dat`. Results:

- No LAN IP, no console address, no FTP credentials.
- No Windows user paths, no absolute home paths.
- No klog or kernel log captures, no save files, no screenshots.
- No credentials, tokens or keys.
- The only "password" hits are the GPL-3.0 text in `LICENSE.OpenRCT2-PS5`
  ("must require no special password or key"), which is licence boilerplate.
- No binaries other than `sce_sys/icon0.png`; the icon is user-supplied
  generated artwork.

## Proposed history rewrite — NOT executed

Rewriting published history needs explicit approval, and this repository has
five merged pull requests whose commit lists GitHub has already recorded.
Nothing below has been run.

**Blast radius.** One added line in one file. Because the file has been rewritten
in place ever since, the rewrite touches every commit from `8b660e7` to `main`:

```
8b660e7  feat: cross-build the Fallout 2 CE software core for PS5
0774625  Merge pull request #1
be119e6  ci: validate pinned port patches on main
f4f81e7  Merge pull request #2
5393b45  feat: add DualSense control to the PS5 port
98cacbb  Merge pull request #3
8b63e8e  fix: use PS5 data path and stage launcher icon
1d11053  Merge pull request #4
813741d  fix: load Fallout data from the PS5 app sandbox
4160227  Merge pull request #5
```

`a32ee2d` (the initial docs commit) predates the leak and is unaffected.

**Plan, if approved:**

1. Freeze the branch: no merges or pushes while rewriting.
2. Rewrite with `git filter-repo`, keeping merges and replacing only the exact
   leaked string, so every other byte and the commit dates/messages survive:

   ```bash
   printf '%s==>%s\n' \
     '$HOME/.hermes/workspace/ps5-dev/vulkan-study' \
     '${PS5_VULKAN_STUDY_ROOT:-/path/to/ps5-vulkan-checkouts}' > /tmp/replace.txt
   git filter-repo --replace-text /tmp/replace.txt --preserve-merge-commits
   ```

3. Verify: `git log --all -S'ps5-dev'` returns nothing; the tree of the new head
   is byte-identical to the current `main` except that one line; `tools/test-core.sh`
   still passes on a fresh engine checkout.
4. Force-push every branch (via the bot, with `--force-with-lease`) and restore
   the branch-tracking setup.
5. Because PRs #1–#5 recorded the old commits, ask GitHub Support to purge the
   unreachable objects and the PR commit lists. Without that step the old blobs
   remain reachable through `refs/pull/*` and the PR "Commits" tab, so the
   rewrite is cosmetic. `git filter-repo` cannot fix GitHub-side copies.
6. Reopen/recreate any PR that needs its diff to show the corrected line.

**Cost/benefit.** The leaked string is a relative workspace path with no
username, hostname or credential. It is embarrassing rather than dangerous. A
rewrite invalidates every existing clone, breaks the five PR links, and needs a
GitHub Support request to be meaningful. Recommended: leave history alone, since
the working tree is already fixed and the string will not appear in any future
commit, or rewrite only if this repository is ever made public.

## Guard for the future

`tools/privacy-check.sh` scans the working tree for the same categories and runs
in CI. It cannot look at history; run it before publishing anything.

## Re-run this audit

```bash
git grep -I -n -E '192\.168\.|/home/[a-z]|C:\\|/Users/|klog|\$HOME|\.hermes' $(git rev-list --all)
bash tools/privacy-check.sh
```
