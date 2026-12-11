<?php
require_once(dirname($_SERVER['SCRIPT_FILENAME'])."/../Common/all.php");

error_reporting(E_ERROR | E_WARNING | E_PARSE | E_NOTICE);

//parse command line arguments
$parser = new ToolBase("bam_to_cram", "Convert BAM to CRAM file.");
$parser->addInfile("bam", "Input BAM file.", false);
$parser->addOutFile("cram", "Output CRAM file.", false);
$parser->addString("build", "The genome build to use.", true, "GRCh38");
$parser->addInt("threads", "Number of threads to use.", true, 1);
$parser->addEnum("format", "Output CRAM format", true, ["3.0", "3.1"], "3.0");
extract($parser->parse($argv));

//init
$genome = genome_fasta($build);

//HUG-008 begin: write and index the CRAM in the megSAP temp folder (where the pipelines keep the input BAM), then copy it to the output folder (direct writes to CIFS shares fail under load)
$cram_out = $cram;
$cram = $parser->tempFile(".cram");
//HUG-008 end

//convert BAM to CRAM
$parser->execApptainer("samtools", "samtools view", "-@ {$threads} -C --output-fmt-option version={$format} -T {$genome} -o {$cram} {$bam}", [$genome, $bam], [dirname($cram)]);

//index CRAM
$parser->execApptainer("samtools", "samtools index", "-@ {$threads} {$cram}", [dirname($cram)]);

//HUG-008 begin: copy CRAM and index to the output folder with rsync (writes a hidden temp file and renames it, so a failed copy leaves no truncated CRAM)
$parser->addTempFile($cram.".crai");
foreach([$cram_out.".crai", $cram_out] as $file)
{
	if (file_exists($file) && !unlink($file)) trigger_error("Could not remove existing file '{$file}'!", E_USER_ERROR);
}
foreach([$cram=>$cram_out, $cram.".crai"=>$cram_out.".crai"] as $from => $to)
{
	$start = microtime(true);
	$parser->exec("rsync", "{$from} {$to}", false);
	if (!file_exists($to) || filesize($from)!=filesize($to)) trigger_error("Copying '{$from}' to '{$to}' failed: file missing or size differs!", E_USER_ERROR);
	$parser->log("Execution time of copying '{$from}' to '{$to}': ".time_readable(microtime(true) - $start));
}
//HUG-008 end

?>