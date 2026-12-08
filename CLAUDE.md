# CLAUDE.md – HUG Leipzig fork of megSAP

This repository is the **HUG Leipzig fork** (`github.com/HUGLeipzig/megSAP`) of
upstream **imgag/megSAP** (`github.com/imgag/megSAP`, IMGAG Tübingen).
We adapt megSAP to our environment (Slurm cluster, CIFS shares, nested Apptainer
container, our NGSD/GSvarServer). Upstream does all core development; we carry a
small, well-documented set of patches on top of upstream releases.

Environment details (hosts, shares, settings.ini values) are in `CLAUDE.local.md`
(gitignored, not on GitHub). **Never commit hostnames, IPs, share paths,
credentials or patient/sample data** – this fork is on GitHub.

## Golden rules

1. **Every divergence from upstream is logged in [HUG_CHANGES.md](HUG_CHANGES.md)**
   with an ID `HUG-NNN`. No change to an upstream file without an entry.
2. **Keep the diff to upstream minimal.** Prefer, in this order:
   1. a setting in `settings.ini` (no code change at all),
   2. a new file in a fork-owned location (`src/HUG/`, `doc/hug/`, `test/hug/`),
   3. a small, marked edit in an upstream file.
   Do not reformat, re-indent, reorder or "clean up" upstream code: it creates merge conflicts.
3. **Mark every edit in an upstream file** with a comment carrying the change ID,
   so it is greppable and obvious during merges:
   ```php
   //HUG-003: write CRAM to local tmp first, then copy to the share (CIFS write errors)
   ```
   Multi-line edits: `//HUG-003 begin` … `//HUG-003 end`. Use the comment syntax
   of the file (`#HUG-003:` in shell/Makefiles/ini).
4. **Upstream first when it is generic.** If a fix is useful to everyone, mark it
   `Upstream: candidate` and propose it to imgag/megSAP (issue/PR). Once upstream
   has it, the entry becomes `upstreamed` and our patch is dropped at the next rebase.
5. Run `src/HUG/check_changes.sh` before committing; it must report no problems.

## Branching model

- `master` = **pure mirror of upstream `master`**. Never commit to it.
  (Sync via GitHub "Sync fork" or `git merge --ff-only upstream/master`.)
- `<release>_with_fixes` (e.g. `2026_06_with_fixes`) = mirrors of upstream release branches.
- **`hug/<release>`** (e.g. `hug/2026_06`) = our working/deployment branch:
  upstream `<release>_with_fixes` + our `HUG-NNN` patches. Deploy from this branch.
- Feature branches: `hug/<release>/<short-topic>` or `HUG-NNN-<topic>`, merged into `hug/<release>`.
- Getting upstream fixes into `hug/<release>`: `git merge upstream/<release>_with_fixes`.
- **New upstream release** (e.g. 2026_12): create `hug/2026_12` from
  `upstream/2026_12_with_fixes`, then port each *active* entry of `HUG_CHANGES.md`
  (cherry-pick its commits or re-apply by hand, following its "Re-apply notes"),
  re-check line references, drop entries that upstream now covers, and run the tests.
  Record the port in the "Release ports" table of `HUG_CHANGES.md`.
- The remote for upstream is called `upstream`:
  `git remote add upstream https://github.com/imgag/megSAP.git` (once per clone).

## Commits, Jira, PRs

- Commit/push only when asked. Never commit on `master` or `*_with_fixes`.
- Commit message: `HUG-NNN <file or area>: <what changed>` – upstream style is
  `<file>: <lowercase description>`, e.g.
  `HUG-003 bam_to_cram.php: write CRAM to local tmp before copying to output folder`.
  Put the Jira key in the body (`Jira: BI-5278`).
- Jira: site qm21hug.atlassian.net, project **BI** (infrastructure: IT).
  Ticket summaries are prefixed with the tool (`megSAP - …`). The ticket
  **description must start with the tool name that matches the fix version**
  (a Jira automation sets the fix version from it) – for this repo that is `megSAP`.
- The `HUG_CHANGES.md` entry is updated **in the same commit** as the code change.

## Codebase orientation (upstream)

- Language: PHP 8 CLI scripts. Entry points:
  - `src/Pipelines/` – main pipelines (`analyze.php`, `trio.php`, `multisample.php`,
    `somatic_tumor_normal.php`, `somatic_tumor_only.php`, `analyze_rna.php`, `analyze_longread.php`, …).
  - `src/Tools/` – building blocks called by pipelines (`mapping.php`, `vc_*.php`, `an_*.php`, `bam_to_cram.php`, `data_setup.php`, …).
  - `src/Common/` – shared code, include via `all.php`: `ToolBase.php` (argument parsing, logging,
    `exec`, `execApptainer`, `execTool`, `execParallel`, temp files), `genomics.php` (`get_path()`,
    `get_db()`, NGSD access), `db.php`, `functions.php`.
  - `src/Install/` – DB download/converters (`db_download.php`, `db_converter_*.php`); `data/download_*.sh`.
  - `src/IMGAG/` – Tübingen-only scripts (backups, copy_sample, …). Do not adapt these for us; write our own in `src/HUG/`.
  - `src/MVH/` – Modellvorhaben Genomsequenzierung export (IMGAG-run).
  - `src/Migration/` – date-prefixed migration scripts between releases.
- Configuration: `settings.ini` (gitignored) read via `get_path("key")` / `get_db(...)`.
  Template `settings.ini.default`; test settings `settings_nightly.ini`. Container versions
  live in `[apptainer-container]`. A new setting must be added to **both** templates.
- External tools run in Apptainer containers via `$parser->execApptainer("<container>", "<cmd>", $args, [in_files], [out_folders])`;
  never call tool binaries directly. Inside our setup megSAP itself runs in `megSAP_container.sif`
  and starts nested tool containers (`megSAP_container_used = true`): paths must be container paths
  and symlinks relative (`ln -sr`).
- `$parser->exec()` refuses pipes; use `execPipeline()`.
- Code style (match it exactly): **tabs**, Allman braces, `//comment` without space after `//` is common,
  `snake_case` functions/variables, files end with `?>`. Scripts start with
  `require_once(dirname($_SERVER['SCRIPT_FILENAME'])."/../Common/all.php");` and a `ToolBase` parser.
- Steps of `analyze.php`: `ma` (mapping), `vc` (small variants), `cn` (CNVs), `sv` (SVs), `re` (repeats), `db` (NGSD import), …;
  parallel runs: `php src/Tools/data_setup.php -build GRCh38` once, then pipelines with `-no_sync`.

## Testing

- PHP is **not installed** on the dev machine (WSL); run PHP via the megSAP container,
  e.g. `apptainer exec megSAP_container.sif php src/...` (see `CLAUDE.local.md` for paths).
- Upstream tests: `test/tool_test_<tool>.php` (one per tool, `make test_tools`),
  `test/test_*.php` (`make test_functions`), pipeline tests in `test/data_*/Makefile`
  (`make test_pipeline_x` etc.; need the NGSD test DB `NGSD_TEST` and downloaded data).
- A change to an upstream tool must keep its `tool_test_*.php` passing; a new tool in
  `src/HUG/` should get `test/hug/tool_test_<name>.php` when feasible.
- Real-sample validation (WES/WGS edge cases, somatic, identity check) is done in the
  GSvar PoC (BI-5172, BI-5174, BI-5176); note which test was run in the change entry.
- Line references in docs/entries must name the release or commit they refer to (`analyze.php@2026_06 ~L843`).

## Shell/tooling rules for Claude

- No `cd` in Bash; use absolute paths or `git -C <dir>`.
- Python only via the `claude_works` conda env; do not pip-install, ask the user.
- GitHub is not reachable from the Claude sandbox; ask the user to run `git fetch`/`git push`.
