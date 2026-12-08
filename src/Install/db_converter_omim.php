<?php

require_once(dirname($_SERVER['SCRIPT_FILENAME'])."/../Common/all.php");

//HUG-006: rewritten for speed. Converts OMIM 'genemap2.txt' (in the current folder) to a BED file (written to STDOUT).
//All ngs-bits tools are called only once for all genes (instead of 4 container calls per OMIM entry). Progress info is written to STDERR.

function progress($message)
{
	fwrite(STDERR, date("H:i:s")." {$message}\n");
}

//init
$skipped = array(
	"approved gene missing" => array(),
	"approved gene name unknown" => array(),
	"approved gene not convertable to genomic coordinates" => array(),
	);

//parse "genemap2.txt" for genes and disorders
/*
# Chromosome	Genomic Position Start	Genomic Position End	Cyto Location	Computed Cyto Location	Mim Number	Gene Symbols	Gene Name	Approved Symbol	Entrez Gene ID	Ensembl Gene ID	Comments	Phenotypes	Mouse Gene Symbol/ID
chr1	975197	982116	1p36.33	1p36.33	615921	PERM1, C1orf170	PPARGC1-and ESRR-induced regulator, muscle, 1	PERM1	84808	ENSG00000187642			
chr1	998961	1001051	1p36.31	1p36.33	608060	HES4	Hairy/enhancer of split, Drosophila, homolog of, 4	HES4	57801	ENSG00000188290			
*/
progress("Parsing genemap2.txt...");
$entries = array(); //list of [mim_id, chr, gene, disorders]
$handle = fopen2("genemap2.txt", "r");
while(!feof($handle))
{
	$line = nl_trim(fgets($handle));
	if($line=="" || $line[0]=="#") continue;
	
	$parts = explode("\t", $line);
	if (count($parts)<14)
	{
		print_r($parts);
		trigger_error("Line '$line' does not contain 14 tab-separated parts!", E_USER_ERROR);
	}
	
	//id
	$mim_id = trim($parts[5]);
	
	//disorders not empty
	$disorders = trim(strtr($parts[12], array("["=>"", "]"=>"")));
	if ($disorders=="") continue;
	
	//chromosome
	$chr_omim = trim($parts[0]);
	
	//extract gene
	$gene = trim($parts[8]);
	if ($gene=="")
	{
		$skipped["approved gene missing"][] = $mim_id;
		continue;
	}
	
	$entries[] = array($mim_id, $chr_omim, $gene, $disorders);
}
fclose($handle);
progress(count($entries)." OMIM entries with phenotype and gene");

//convert gene names to approved symbols (one call for all genes)
progress("Converting gene names to approved symbols...");
$genes = array_values(array_unique(array_column($entries, 2)));
$tmp_genes = temp_file("_omim_genes.txt");
file_put_contents($tmp_genes, implode("\n", $genes)."\n");
	$ngs_bits_command = execApptainer("ngs-bits", "GenesToApproved", "", [], [], true);
list($stdout) = exec2("cat {$tmp_genes} | {$ngs_bits_command}");
$stdout = array_values(array_filter($stdout, function($line) { return trim($line)!=""; }));
if (count($stdout)!=count($genes))
{
	trigger_error("GenesToApproved returned ".count($stdout)." lines for ".count($genes)." genes!", E_USER_ERROR);
}
$gene2approved = array(); //gene name > approved symbol (missing if unknown)
foreach($genes as $i => $gene)
{
	list($gene_approved, $message) = array_pad(explode("\t", trim($stdout[$i]), 2), 2, "");
	if (contains($message, "ERROR")) continue;
	$gene2approved[$gene] = $gene_approved;
}

//determine gene regions (one call for all approved genes)
progress("Determining gene regions...");
$genes_approved = array_values(array_unique($gene2approved));
file_put_contents($tmp_genes, implode("\n", $genes_approved)."\n");
$ngs_bits_command = execApptainer("ngs-bits", "GenesToBed", "-source ensembl -mode gene -fallback", [], [], true);
list($stdout) = exec2("cat {$tmp_genes} | {$ngs_bits_command}");
$gene2regions = array(); //approved symbol (upper-case) > list of [chr, start (1-based), end]
foreach($stdout as $line)
{
	$line = trim($line);
	if ($line=="" || $line[0]=="#") continue;
	list($chr, $start, $end, $name) = explode("\t", $line);
	$gene2regions[strtoupper(trim($name))][] = array($chr, (int)$start + 1, (int)$end);
}

//extend by 5000 and merge regions (same as 'BedExtend -n 5000 | BedMerge' per gene)
function extend_and_merge($regions)
{
	foreach($regions as &$region)
	{
		list($chr, $start, $end) = $region;
		$start = max(1, $start - 5000);
		$end = $end + 5000;
		if (in_array($chr, array("chrM", "chrMT")) && $end>16569) $end = 16569; //as ngs-bits BedFile::extend
		$region = array($chr, $start, $end);
	}
	unset($region);

	usort($regions, function($a, $b) { return $a[1]==$b[1] ? $a[2] <=> $b[2] : $a[1] <=> $b[1]; });

	$output = array();
	foreach($regions as $region)
	{
		$last = count($output)-1;
		if ($last>=0 && $region[1]<=$output[$last][2]+1) //overlapping or back-to-back
		{
			$output[$last][2] = max($output[$last][2], $region[2]);
		}
		else
		{
			$output[] = $region;
		}
	}
	return $output;
}

//output
progress("Writing output...");
print "#chr	start	end	omim\n";
foreach($entries as list($mim_id, $chr_omim, $gene, $disorders))
{
	if (!isset($gene2approved[$gene]))
	{
		$skipped["approved gene name unknown"][] = $mim_id."/".$gene;
		continue;
	}
	$gene_approved = $gene2approved[$gene];
	
	//only gene regions on right chromosome
	$regions = array();
	foreach($gene2regions[strtoupper($gene_approved)] ?? array() as $region)
	{
		if ($chr_omim=="" || $region[0]==$chr_omim) $regions[] = $region;
	}
	if (count($regions)==0)
	{
		$skipped["approved gene not convertable to genomic coordinates"][] = $mim_id."/".$gene_approved."/".$chr_omim;
		continue;
	}
	
	foreach(extend_and_merge($regions) as list($chr, $start, $end))
	{
		print "$chr	".($start-1)."	$end	{$mim_id}_[GENE={$gene_approved}_PHENOS={$disorders}]\n";
	}	
}

print "##MIM entries skipped because:\n";
foreach($skipped as $reason => $entries)
{
	print "##  {$reason}: ".count($entries)."\n";
}
progress("Done");

?>