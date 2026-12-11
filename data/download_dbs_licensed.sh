#!/bin/bash
#HUG-007: executable form of the commented licensed-DB sections at the end of download_dbs.sh (OMIM, HGMD, COSMIC).
#Commands, file names and versions are kept identical to download_dbs.sh - keep them in sync when upstream updates a version.
#
#Usage (from the data/ folder, like the other download scripts): ./download_dbs_licensed.sh omim|hgmd|cosmic
#
#The manually downloaded source files must already be in <data_folder>/dbs/<DB>/:
#  OMIM:   genemap2.txt
#  HGMD:   HGMD_Pro_2026.1_hg38.vcf.gz, hgmd_pro-2026.1.dump.gz
#  COSMIC: the *.tar files of cmc-v103 and cosmic-v103 (see download_dbs.sh for the URLs)
#OMIM and HGMD need the production NGSD (genes) to be initialized and reachable via settings.ini.
set -e
set -o pipefail
set -o verbose

db=$1
if [ "$db" != "omim" ] && [ "$db" != "hgmd" ] && [ "$db" != "cosmic" ]; then
    echo "Usage: $0 omim|hgmd|cosmic"
    exit 1
fi

root=`pwd`
src=$root/../src/

# Get data_folder path
SETTINGS_FILE=$root/../settings.ini
if [ ! -f "$SETTINGS_FILE" ]; then
    SETTINGS_FILE="$root/../settings.ini.default"
fi
DATA_FOLDER=$(grep -E "^data_folder" "$SETTINGS_FILE" | awk -F ' = ' '{print $2}' | sed "s|\[path\]|$(dirname "$root")|")
dbs=$DATA_FOLDER/dbs/

# Get container paths
CONTAINER_FOLDER=$(grep -E "^container_folder" "$SETTINGS_FILE" | awk -F ' = ' '{print $2}' | sed "s|\[path\]|$(dirname "$root")|")
NGSBITS_VERSION=$(grep -E "^container_ngs-bits" "$SETTINGS_FILE" | awk -F ' = ' '{print $2}')
HTSLIB_VERSION=$(grep -E "^container_htslib" "$SETTINGS_FILE" | awk -F ' = ' '{print $2}')
htslib=$CONTAINER_FOLDER/htslib_$HTSLIB_VERSION.sif
ngsbits=$CONTAINER_FOLDER/ngs-bits_$NGSBITS_VERSION.sif

#check that the source files are present
check_files() {
    for f in "$@"; do
        if [ ! -f "$f" ]; then
            echo "Error: source file '$(pwd)/$f' not found. Download it manually first."
            exit 1
        fi
    done
}

# install OMIM (you might need a license; production NGSD has to be available and initialized)
if [ "$db" == "omim" ]; then
cd $dbs
mkdir -p OMIM
cd OMIM
check_files genemap2.txt
php $src/Install/db_converter_omim.php | singularity exec $ngsbits BedSort -with_name > omim.bed
fi

# install HGMD (you need a license; production NGSD has to be available and initialized)
if [ "$db" == "hgmd" ]; then
cd $dbs
mkdir -p HGMD
cd HGMD
check_files HGMD_Pro_2026.1_hg38.vcf.gz hgmd_pro-2026.1.dump.gz
zcat HGMD_Pro_2026.1_hg38.vcf.gz | php $src/Install/db_converter_hgmd.php | singularity exec $htslib bgzip > HGMD_PRO_2026_1_fixed.vcf.gz
singularity exec $htslib tabix -f -p vcf HGMD_PRO_2026_1_fixed.vcf.gz
#CNVs
zcat hgmd_pro-2026.1.dump.gz | php $src/Install/db_converter_hgmd_cnvs.php > HGMD_CNVS_2026_1.bed
singularity exec $ngsbits BedSort -with_name -in HGMD_CNVS_2026_1.bed -out HGMD_CNVS_2026_1.bed
fi

# install COSMIC
if [ "$db" == "cosmic" ]; then
cd $dbs
mkdir -p COSMIC
cd COSMIC
ls *.tar | xargs -l1 tar -xf
check_files CancerMutationCensus_AllData_v103_GRCh37.tsv.gz Cosmic_GenomeScreensMutant_v103_GRCh38.vcf.gz Cosmic_NonCodingVariants_v103_GRCh38.vcf.gz Cosmic_CompleteTargetedScreensMutant_v103_GRCh38.vcf.gz
gunzip -c CancerMutationCensus_AllData_v103_GRCh37.tsv.gz | php $src/Install/db_converter_cosmic.php -in_genome_vcf Cosmic_GenomeScreensMutant_v103_GRCh38.vcf.gz -in_non_coding_vcf Cosmic_NonCodingVariants_v103_GRCh38.vcf.gz -in_target_screens_vcf Cosmic_CompleteTargetedScreensMutant_v103_GRCh38.vcf.gz -out cmc_export_v103.vcf.gz
fi
