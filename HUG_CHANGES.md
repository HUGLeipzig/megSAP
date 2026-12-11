# HUG Leipzig changes to megSAP

Every difference between our branch `hug/<release>` and upstream
`imgag/megSAP` `<release>_with_fixes` is listed here. Conventions: see [CLAUDE.md](CLAUDE.md).

- IDs `HUG-NNN` are assigned in order and **never reused**, even after an entry is dropped.
- Edits in upstream files carry an inline marker `//HUG-NNN: <reason>` (or `#HUG-NNN:`).
- `src/HUG/check_changes.sh` compares this file to the actual diff against upstream.
- `Files:` lists every file the change adds or modifies, one per line as `` - `path` ``
  (the check script reads these lines).

**Status values:** `active` (in our branch) · `upstreamed` (upstream has it, patch dropped) ·
`dropped` (no longer needed). **Upstream values:** `local-only` (HUG-specific) ·
`candidate` (should go upstream) · `proposed <link>` · `merged <tag/commit>`.

## Release ports

| HUG branch    | Upstream base                    | Created    | Notes                    |
|---------------|----------------------------------|------------|--------------------------|
| `hug/2026_06` | `2026_06_with_fixes` @ `7aa60836` | 2026-12-08 | first HUG branch; production still on 2025_10 |

## Active changes

### HUG-001 Fork infrastructure: conventions and change log

- Status: active
- Upstream: local-only
- Type: docs/infra
- Jira: –
- Since: hug/2026_06, 2026-12-08
- Files:
  - `CLAUDE.md`
  - `HUG_CHANGES.md`
  - `src/HUG/check_changes.sh`
  - `.gitignore`
- Why: we need shared conventions for the fork and a complete record of what we change vs upstream.
- What: adds the conventions (`CLAUDE.md`), this change log, the consistency check
  `src/HUG/check_changes.sh`, and a `.gitignore` entry for `CLAUDE.local.md`
  (local environment notes that must not reach GitHub).
- Tested: `src/HUG/check_changes.sh` on hug/2026_06.
- Re-apply notes: copy the files; append the `#HUG-001` block at the end of `.gitignore`.

### HUG-002 HGMD CNV converter: select the largest range correctly

- Status: active
- Upstream: candidate
- Type: fix
- Jira: –
- Since: hug/2026_06, 2026-12-08
- Files:
  - `src/Install/db_converter_hgmd_cnvs.php`
- Why: for genes with several genomic ranges, the "select largest range" loop read `$stdout[0]`
  in every iteration, so the first range always won (bug also in upstream master as of 2026-12-08).
- What: reads `$stdout[$i]`. One-line change.
- Tested: not run (licensed HGMD data needed); code review only.
- Re-apply notes: `gene2coords()` loop, `db_converter_hgmd_cnvs.php@2026_06 L34`. Drop if upstream fixes it.
  The speed-up (batching GenesToApproved/GenesToBed like HUG-006) is not done.

### HUG-003 download_dbs.sh: safe re-runs (gnomAD mito, NCG)

- Status: active
- Upstream: candidate
- Type: fix
- Jira: –
- Since: hug/2026_06, 2026-12-08
- Files:
  - `data/download_dbs.sh`
- Why: re-running the script after a failure appended the gnomAD mito VCF a second time (`>>`,
  duplicated variants) and `bgzip` failed on the existing `.gz`. An HTTP error of the NCG download
  was silently written into `ncg.tsv`.
- What: mito VCF written with `>` and compressed with `bgzip -f`; NCG `curl --fail` (aborts via pipefail).
- Tested: `bash -n` only; first full run in the gsvar-stack-ops setup workflow.
- Re-apply notes: marked with `#HUG-003` (NCG block, gnomAD mito block; `download_dbs.sh@2026_06 ~L94, ~L152`).

### HUG-004 download_dbs.sh: fix `$$` in awk (Ensembl GTF, hemoglobin FASTA)

- Status: active
- Upstream: candidate
- Type: fix
- Jira: –
- Since: hug/2026_06, 2026-12-08
- Files:
  - `data/download_dbs.sh`
- Why: two single-quoted awk programs use `$$1`/`$$i` (Makefile escaping), which awk reads as `$($1)`.
  The hemoglobin FASTA (`data/misc/human_hemoglobin_tx.fa`, input for kraken2 via `db_download.php -dbs kraken2`)
  had whole records as header lines plus duplicated sequence, i.e. it was malformed. The Ensembl 107 GTF
  `chr` prefix was only correct by coincidence. Still present in upstream master as of 2026-12-08.
- What: `$1`/`$i` instead of `$$1`/`$$i` in both awk programs.
- Tested: hemoglobin awk reproduced and fixed on a mock cDNA FASTA (original: malformed, fixed: `>header` + one sequence line).
- Re-apply notes: marked with `#HUG-004` (`download_dbs.sh@2026_06 ~L223, ~L228`). Rebuild `human_hemoglobin_tx.fa` and the kraken2 DB after the fix.

### HUG-005 CADD converter: larger reference sequence cache

- Status: active
- Upstream: candidate
- Type: performance
- Jira: –
- Since: hug/2026_06, 2026-12-08
- Files:
  - `src/Install/db_converter_cadd.php`
- Why: InDel normalization fetched the previous base with a 100 kb cache, i.e. ~15k `samtools faidx`
  container starts for the CADD InDel file.
- What: cache size 10 Mb instead of 100 kb (~300 container starts). Output unchanged (`get_ref_seq()` only serves from cache).
- Tested: code review only; first full run in the gsvar-stack-ops setup workflow.
- Re-apply notes: one line, `db_converter_cadd.php@2026_06 L59`.

### HUG-006 OMIM converter: one ngs-bits call for all genes

- Status: active
- Upstream: candidate (after the equivalence check)
- Type: performance
- Jira: –
- Since: hug/2026_06, 2026-12-08
- Files:
  - `src/Install/db_converter_omim.php`
- Why: the converter started 4 ngs-bits containers per OMIM entry (~20k container starts); very slow on our cluster.
- What: parses `genemap2.txt` first, then calls `GenesToApproved` and `GenesToBed` once for all genes;
  `BedExtend -n 5000 | BedMerge` per gene is done in PHP (`extend_and_merge()`). Progress goes to STDERR.
  Written in the GSvar PoC (gsvar_poc_tools `megsap_updated/`).
  Expected to give identical output, including the `##` skip statistics (the original also counts genes without
  regions on the OMIM chromosome as "not convertable", because `exec2()` runs with `pipefail` and `egrep` exits 1).
  Checked against the ngs-bits source (commit 65753fda, the 2026_06 container): `GenesToApproved` prints one line per input
  line in input order and exits 0 on unknown genes; `GenesToBed` only warns on unknown genes (exit 0), prints one line per
  transcript with the approved symbol as name, sorted by position; `BedExtend` clamps start at 0 and chrM end at 16569;
  `BedMerge` merges overlapping and back-to-back regions. `extend_and_merge()` does the same.
- Tested: **NOT yet run.** Before deploying: run original and new converter on the same `genemap2.txt` + NGSD and diff the
  complete output (`verify_omim` target in gsvar-stack-ops).
- Re-apply notes: whole-file rewrite; the original was byte-identical from 2025_10 to master (2026-12-08). If upstream changes
  the file, re-do the change on top of it instead of resolving conflicts line by line.

### HUG-007 download_dbs_licensed.sh: executable OMIM/HGMD/COSMIC installation

- Status: active
- Upstream: candidate
- Type: feature
- Jira: –
- Since: hug/2026_06, 2026-12-08
- Files:
  - `data/download_dbs_licensed.sh`
- Why: the licensed DBs are only commented-out sections at the end of `download_dbs.sh`, so the setup
  workflow (gsvar-stack-ops) would have to copy those commands. With a script in the fork it just calls it.
- What: new script `./download_dbs_licensed.sh omim|hgmd|cosmic`, run from `data/` like the other download scripts.
  Same commands, file names and versions as the commented sections (OMIM genemap2.txt, HGMD 2026.1, COSMIC v103);
  additionally checks that the manually downloaded source files exist and uses `tabix -f` for safe re-runs.
  `download_dbs.sh` itself is unchanged.
- Tested: `bash -n` only; first run in the gsvar-stack-ops setup workflow.
- Re-apply notes: on every release, compare with the commented licensed sections at the end of `download_dbs.sh`
  and update versions/file names (they must match what `data_setup.php` and `an_vcf.php` expect, e.g.
  `HGMD_PRO_2026_1_fixed.vcf.gz`, `cmc_export_v103.vcf.gz`).

### HUG-008 bam_to_cram.php: write CRAM in the temp folder, then copy it to the output folder

- Status: active
- Upstream: candidate
- Type: fix
- Jira: BI-5278, BI-5276
- Since: hug/2026_06, 2026-12-11
- Files:
  - `src/Tools/bam_to_cram.php`
- Why: `samtools view` wrote the CRAM directly to the output folder on the results share and `samtools index`
  read it back from there. On WGS this failed (`samtools view: error closing <cram>: -1`, truncated CRAM) and
  made the share unavailable for all machines (BI-5276). An unthrottled rsync from the node SSD failed in the
  same way; `rsync --bwlimit=50m` worked (cause: RAM/swap of the storage server full under load).
- What: the CRAM and CRAI are written to a megSAP temp file (`$parser->tempFile()`, i.e.
  `sys_get_temp_dir()/megSAP_user_<user>/`, the same folder where `mapping.php`/`mapping_minimap.php`/
  `analyze_longread.php` keep the input BAM). Then existing target CRAM/CRAI are removed and both files are
  copied with `rsync` (hidden temp file + rename, so a failed copy leaves no truncated CRAM), followed by a size check.
  Indexing no longer reads from the share. No bandwidth limit for now; if copies still fail, add
  `--bwlimit` (e.g. via a setting). Temp space needed: CRAM size in addition to the BAM.
- Tested: code review only (no PHP on the dev machine); to be tested with a WGS sample in the PoC.
- Re-apply notes: two marked blocks in `bam_to_cram.php@2026_06` (before the `samtools view` call and after
  `samtools index`), the samtools lines themselves are unchanged.

<!-- Template – copy below the last entry and fill in:

### HUG-NNN <Short title>

- Status: active
- Upstream: local-only | candidate | proposed <link> | merged <tag>
- Type: fix | feature | config | performance | docs/infra
- Jira: BI-NNNN
- Since: hug/<release>, YYYY-MM-DD
- Files:
  - `src/...`
- Why: problem in our environment (symptom, error message).
- What: what the change does, and how it behaves differently from upstream.
- Tested: tool test / pipeline test / real samples (which).
- Re-apply notes: what to check when porting to the next release
  (upstream function names, line refs with release, e.g. `analyze.php@2026_06 ~L843`).
-->

## Backlog (planned, not yet in the fork)

Planned or proposed megSAP changes. They get an ID when they are implemented here.

| Topic | Where (ref. release) | Jira | Upstream? | Notes |
|-------|----------------------|------|-----------|-------|
| PRS also for our panel processing system | `src/Pipelines/analyze.php@2026_06 L828`: `if ($is_wgs)` | – | local-only (better: a processing-system/settings switch → candidate) | which `name_short`? Caveat: score SNPs outside the panel target (<10x) are imputed from population AF |
| HGMD CNV converter speed-up: batch GenesToApproved/GenesToBed like HUG-006 | `src/Install/db_converter_hgmd_cnvs.php` | – | candidate | |
| `download_dbs.sh` speed-ups: parallel/resumable downloads, gnomAD per chromosome | `data/download_dbs.sh` | – | candidate | only if the plain script is too slow in the setup workflow |
| ngs-bits settings file with NGSD/GenLab credentials is written to `<data_folder>/tools/ngsbits_settings.ini` (container mode) and `chmod 777`ed | `src/Common/functions.php@2026_06 ~L779-826` (`execApptainer`) | – | candidate (raise as upstream issue first) | on our CIFS shares chmod has no effect (mode comes from the mount options), so a code change alone would not help us; secure via mount options / share ACLs |
| `vcf2gsvar.php`: URL-decode custom columns (`vcf_decode_url_string()`) | `src/Tools/vcf2gsvar.php` | BI-5266 | candidate | would let custom annotations keep spaces; not required |
| NGSD export: `-threads`, `make -j3`, piped sort + `bgzip -@`, weekly cron in container | ngs-bits/NGSD export Makefile | – | candidate | may belong to ngs-bits, not megSAP |

Not megSAP code (handled in gsvar-stack-ops / elsewhere): custom annotation columns (BI-5266, built by
gsvar_custom_annotations, configured via `settings.ini` `custom_columns`), temp folder cleanup (BI-5188).

Not megSAP: running megSAP through `apptainer exec … megSAP_container.sif php …` is patched
in GSvarServer (ngs-bits branch `local/2025_12-gsvar`, `megsap_php_command`).

## Retired changes

None yet. Move entries here (keeping their ID) when they become `upstreamed` or `dropped`,
with the release in which this happened.
