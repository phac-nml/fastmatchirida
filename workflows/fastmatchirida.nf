/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    PRINT PARAMS SUMMARY
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

include { paramsSummaryLog; paramsSummaryMap; fromSamplesheet  } from 'plugin/nf-validation'
include { loadIridaSampleIds                                   } from 'plugin/nf-iridanext'

def logo = NfcoreTemplate.logo(workflow, params.monochrome_logs)
def citation = '\n' + WorkflowMain.citation(workflow) + '\n'
def summary_params = paramsSummaryMap(workflow)

// Print parameter summary log to screen
log.info logo + paramsSummaryLog(workflow) + citation

Workflowfastmatchirida.initialise(params, log)

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    CONFIG FILES
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    IMPORT LOCAL MODULES/SUBWORKFLOWS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
include { WRITE_METADATA                           } from '../modules/local/write/main'
include { COPY_FILE                                } from '../modules/local/copyFile/main'
include { LOCIDEX_MERGE as LOCIDEX_MERGE_REF       } from '../modules/local/locidex/merge/main'
include { LOCIDEX_MERGE as LOCIDEX_MERGE_QUERY     } from '../modules/local/locidex/merge/main'
include { LOCIDEX_CONCAT as LOCIDEX_CONCAT_QUERY   } from '../modules/local/locidex/concat/main'
include { LOCIDEX_CONCAT as LOCIDEX_CONCAT_REF     } from '../modules/local/locidex/concat/main'
include { PROFILE_DISTS                            } from '../modules/local/profile_dists/main'
include { PROCESS_OUTPUT as PROCESS_OUTPUT_LARGEST } from '../modules/local/process_output/main'
include { PROCESS_OUTPUT as PROCESS_OUTPUT_OTHER   } from '../modules/local/process_output/main'
include { APPEND_METADATA                          } from '../modules/local/append_metadata/main'
include { COMBINE_RESULTS                          } from '../modules/local/combine_results/main'

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    IMPORT NF-CORE MODULES/SUBWORKFLOWS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

//
// MODULE: Installed directly from nf-core/modules
//
include { CUSTOM_DUMPSOFTWAREVERSIONS } from '../modules/nf-core/custom/dumpsoftwareversions/main'

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    RUN MAIN WORKFLOW
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/


def prepareFilePath(String filep){
    // Rerturns null if a file is not valid
    def return_path = null
    if(filep){
        file_in = file(filep)
        if(file_in.exists()){
            return_path = file_in
        }
    }else{
        return_path = []
    }

    return return_path // empty value if file argument is null
}

def findScheduledPipelineColumn(List headers, String columnName) {
    def idx = headers.indexOf(columnName)
    if (idx == -1) error "'${columnName}' column not found in input"
    log.info "Found '${columnName}' at metadata_${idx}, replacing ref_query with metadata_${idx} values"
    return idx
}

workflow FASTMATCH {
    SAMPLE_HEADER = "sample"
    ch_versions = Channel.empty()
    // Track processed IDs and MLST files
    def processedIDs  = [] as Set
    def processedMLST  = [] as Set
    // Create a new channel of metadata from a sample sheet
    // NB: `input` corresponds to `params.input` and associated sample sheet schema
    pre_input = Channel.fromSamplesheet("input")
    // and remove non-alphanumeric characters in sample_names (meta.id), whilst also correcting for duplicate sample_names (meta.id)
    .map { meta, mlst_file, ref_query ->
            uniqueMLST = true
            if (!meta.id) {
                meta.id = meta.irida_id
            } else {
                // Non-alphanumeric characters (excluding _,-,.) will be replaced with "_"
                meta.id = meta.id.replaceAll(/[^A-Za-z0-9_.\-]/, '_')
            }
            // Ensure ID is unique by appending meta.irida_id if needed
            while (processedIDs.contains(meta.id)) {
                meta.id = "${meta.id}_${meta.irida_id}"

            }
            // Check if the MLST file is unique
            if (processedMLST.contains(mlst_file.baseName)) {
                uniqueMLST = false
            }
            // Add the ID to the set of processed IDs
            processedIDs << meta.id
            processedMLST << mlst_file.baseName

            // If the fastmatch_category is blank make the default "reference"
            if (!ref_query) {
                meta.ref_query = "reference"
            } else {
                meta.ref_query = ref_query
            }
            tuple(meta, mlst_file, uniqueMLST)}.loadIridaSampleIds()

    // For the MLST files that are not unique, rename them
    pre_input
        .branch { meta, mlst_file, uniqueMLST ->
            keep: uniqueMLST == true // Keep the unique MLST files as is
            replace: uniqueMLST == false // Rename the non-unique MLST files to avoid collisions
        }.set {mlst_file_rename}
    renamed_input = COPY_FILE(mlst_file_rename.replace)
    unchanged_input = mlst_file_rename.keep
        .map { meta, mlst_file, uniqueMLST ->
            tuple(meta, mlst_file) }
    input = unchanged_input.mix(renamed_input)

    metadata_headers_list = [
        SAMPLE_HEADER,
        params.metadata_1_header, params.metadata_2_header,
        params.metadata_3_header, params.metadata_4_header,
        params.metadata_5_header, params.metadata_6_header,
        params.metadata_7_header, params.metadata_8_header,
        params.metadata_9_header, params.metadata_10_header,
        params.metadata_11_header, params.metadata_12_header,
        params.metadata_13_header, params.metadata_14_header,
        params.metadata_15_header, params.metadata_16_header]

    // Metadata formatting
    metadata_headers = Channel.of(metadata_headers_list)

    metadata_rows = input.map{
        meta, mlst_files -> tuple(meta.id, meta.irida_id,
        meta.metadata_1, meta.metadata_2, meta.metadata_3, meta.metadata_4,
        meta.metadata_5, meta.metadata_6, meta.metadata_7, meta.metadata_8,
        meta.metadata_9, meta.metadata_10, meta.metadata_11, meta.metadata_12,
        meta.metadata_13, meta.metadata_14, meta.metadata_15, meta.metadata_16)
    }.toList()

    // Do we have the correct metadata for a scheduled pipelines run?
    if (params.output_type == "scheduled") {
        genomic_address_name_count = metadata_headers_list.count("genomic_address_name")
        national_outbreak_code_count = metadata_headers_list.count("national_outbreak_code")

        if (genomic_address_name_count < 1) {
            error "The workflow was run in scheduled pipelines mode without providing a 'genomic_address_name' metadata column."
        }
        else if (genomic_address_name_count > 1) {
            error "The workflow was run in scheduled pipelines mode with too many 'genomic_address_name' metadata columns provided. Expected 1 column but found ${genomic_address_name_count} columns."
        }

        if (national_outbreak_code_count < 1) {
            error "The workflow was run in scheduled pipelines mode without providing a 'national_outbreak_code' metadata column."
        }
        else if (national_outbreak_code_count > 1) {
            error "The workflow was run in scheduled pipelines mode with too many 'national_outbreak_code' metadata columns provided. Expected 1 column but found ${national_outbreak_code_count} columns."
        }
    }

    // Scheduled Pipeline Parameter:
    // If true, determine reference or query status based on 'fastmatch_status' column in samplesheet rather than 'fastmatch_category'
    // Additionally, if the fastmatch_category is blank make the default "query", and value of "Completed" will be considered "reference"
    scheduled_pipeline_column = "fastmatch_status"

    if (params.query_selection_method == scheduled_pipeline_column) {

        metadata_headers
            .map { headers -> findScheduledPipelineColumn(headers, scheduled_pipeline_column) }
            .combine(input) // Combine the index (idx) with the input channel (meta, mlst_file) to use for branching
            .branch { idx, meta, mlst_file ->
                reference: meta["metadata_${idx}"] == "Completed"
                query:     meta["metadata_${idx}"] == ""
            }
            .set { merged_alleles_raw }

            def stripIdx = { idx, meta, mlst_file -> [meta, mlst_file] }
            merged_alleles_raw.reference.map(stripIdx).set { merged_alleles_reference_raw }
            merged_alleles_raw.query.map(stripIdx).set     { merged_alleles_query_raw }


    } else {
        // Default behaviour:Seperate the input into two channels based on the referemce or query samples
        log.info "Using 'fastmatch_category' to determine reference or query status, as per default behaviour"
        input
        .branch { meta, mlst_file ->
            reference: meta.ref_query == "reference"
            query: meta.ref_query == "query"
            }.set {merged_alleles}

        merged_alleles.reference.set { merged_alleles_reference_raw }
        merged_alleles.query.set     { merged_alleles_query_raw }
    }
    // Prepare reference and query MLST files for LOCIDEX_MERGE
    merged_alleles_query = merged_alleles_query_raw.map{
        meta, mlst_files -> mlst_files
    }.collect()

    merged_alleles_reference = merged_alleles_reference_raw.
    concat(merged_alleles_query_raw).map{   // Reference will contain both query and reference
        meta, mlst_files -> mlst_files
    }.collect()

    // LOCIDEX BLOCK
    // Two Steps: 1) Merge and 2) Concatenate
    // LOCIDEX value channels
    ref_tag   = Channel.value("ref")                                             // Seperate the reference samples
    query_tag = Channel.value("query")                                           // Seperate the query samples

    // Create channels to be used to create a MLST override file (below)
    SAMPLE_HEADER = "sample"
    MLST_HEADER   = "mlst_alleles"

    write_metadata_headers = Channel.of(
        tuple(
            SAMPLE_HEADER, MLST_HEADER)
        )

    write_metadata_rows = input.map{
        def meta = it[0]
        def mlst = it[1]
        tuple(meta.id,mlst)
    }.toList()

    merge_tsv = WRITE_METADATA (write_metadata_headers, write_metadata_rows).results.first() // MLST override file value channel

    // LOCIDEX Step 1:
    // Merge MLST files into TSV

    // 1A) Divide up inputs into groups for LOCIDEX
    def refbatchCounter = 1
    grouped_ref_files = merged_alleles_reference.flatten() //
        .buffer( size: params.batch_size, remainder: true )
                .map { batch ->
        def index = refbatchCounter++
        return tuple(index, batch)
    }
    def quebatchCounter = 1
    grouped_query_files = merged_alleles_query.flatten() //
        .buffer( size: params.batch_size, remainder: true )
        .map { batch ->
        def index = quebatchCounter++
        return tuple(index, batch)
    }

    // 1B) Run LOCIDEX on grouped query and reference samples
    references = LOCIDEX_MERGE_REF(grouped_ref_files, ref_tag, merge_tsv)
    ch_versions = ch_versions.mix(references.versions)

    queries = LOCIDEX_MERGE_QUERY(grouped_query_files, query_tag, merge_tsv)
    ch_versions = ch_versions.mix(queries.versions)

    // LOCIDEX Step 2:
    // Combine outputs

    // LOCIDEX Concatenate References
    combined_references = LOCIDEX_CONCAT_REF(references.combined_profiles.collect(),
        references.combined_error_report.collect(),
        ref_tag,
        references.combined_profiles.collect().flatten().count())
    ch_versions = ch_versions.mix(combined_references.versions)
    // LOCIDEX Concatenate References
    combined_queries = LOCIDEX_CONCAT_QUERY(queries.combined_profiles.collect(),
        queries.combined_error_report.collect(),
        query_tag,
        queries.combined_profiles.collect().flatten().count())
    ch_versions = ch_versions.mix(combined_queries.versions)

    // optional files passed in
    mapping_file = prepareFilePath(params.pd_mapping_file)
    if(mapping_file == null){
        error "${params.pd_mapping_file}: Does not exist but was passed to the pipeline. Exiting now."
    }

    columns_file = prepareFilePath(params.pd_columns)
    if(columns_file == null){
        error "--pd_columns ${params.pd_columns}: Does not exist but was passed to the pipeline. Exiting now."
    }

    // Check that only 'hamming' or 'scaled' are provided to pd_distm
    if ((params.pd_distm != 'hamming') & (params.pd_distm != 'scaled')) {
        error "'--pd_distm ${params.pd_distm}' is an invalid value. Please set to either 'hamming' or 'scaled'."
    }

    def thresholds = process_thresholds(params.threshold, params.multiple_thresholds)
    def threshold_values = thresholds[0]
    def threshold_labels = thresholds[1]

    // Check that when using scaled distances, the threshold exists between 0-100
    if (params.pd_distm == 'scaled') {
        if ((threshold_values.any { threshold -> threshold < 0.0 }) || (threshold_values.any { threshold -> threshold > 100.0 })) {
            error ("'--pd_distm ${params.pd_distm}' is set, but one or more thresholds (${threshold_values}) were outside of range [0, 100].")
        }
    }

    largest_threshold_value = threshold_values.removeLast()
    largest_threshold_label = threshold_labels.removeLast()

    largest_threshold_value_channel = channel.value(largest_threshold_value)
    largest_threshold_label_channel = channel.value(largest_threshold_label)

    other_threshold_values_channel = channel.fromList(threshold_values)
    other_threshold_labels_channel = channel.fromList(threshold_labels)

    // Options related to profile dists
    mapping_format = Channel.value("pairwise")

    distances = PROFILE_DISTS(combined_queries.combined_profiles, combined_references.combined_profiles, mapping_format, mapping_file, columns_file)
    ch_versions = ch_versions.mix(distances.versions)

    // Append metadata to references:
    distances_metadata = APPEND_METADATA(distances.results, metadata_rows, metadata_headers).distances.first() // .first() converts the single item channel into a value channel that won't be exhausted

    // Process the largest threshold output (always 1 threshold):
    process_output_largest = PROCESS_OUTPUT_LARGEST(distances_metadata, largest_threshold_value_channel, largest_threshold_label_channel, true)
    ch_versions = ch_versions.mix(process_output_largest.versions)

    // Process the other threshold outputs (0 to many thresholds)
    process_output_other = PROCESS_OUTPUT_OTHER(distances_metadata, other_threshold_values_channel, other_threshold_labels_channel, false)
    ch_versions = ch_versions.mix(process_output_other.versions)

    // Combine results
    results_files = process_output_largest.scheduled.concat(process_output_other.scheduled).collect()
    combined_results = COMBINE_RESULTS(results_files)

    CUSTOM_DUMPSOFTWAREVERSIONS (
        ch_versions.unique().collectFile(name: 'collated_versions.yml')
    )
}

def process_thresholds(threshold, multiple_thresholds)
{
    /*
    threshold (number): the single threshold
    multiple_thresholds (string: "1,2,3"): multiple thresholds

    returns: a tuple of threshold lists: (threshold_values, threshold_labels)

    When both threshold and multiple_thresholds are provided,
    multiple_thresholds should take precedence. The function will
    generate an error if the threshold is not valid (ex: negative
    number).
    */

    DELIMITER = ","

    // Multiple thresholds parameter specified:
    if (multiple_thresholds != null)
    {
        thresholds = []
        tokens = multiple_thresholds.toString().split(DELIMITER) // .toString is safety because a single threshold will type as a number or integer

        try
        {
            thresholds = tokens.collect { token -> return new Tuple(token.toDouble(), token.strip()) }
        }
        catch (NumberFormatException nfe)
        {
            error ("Unable to format the thresholds provided by '--multiple_thresholds ${multiple_thresholds}'")
        }
    }
    // Single threshold (multiple threshold parameter not specified):
    else
    {
        thresholds = [new Tuple(threshold.toDouble(), threshold.toString())]
    }

    thresholds = thresholds.sort{ it[0] } // Sort on the value, not the label.
    threshold_values = thresholds.collect { it[0] } // Ex: 0.5,10.0,20.0
    threshold_labels = thresholds.collect { it[1] } // Ex: "0.5","10","20.0"

    if (threshold_values.any{ item -> item < 0 })
    {
        error ("At least one of the provided thresholds (${threshold_values}) was negative.")
    }

    result = new Tuple(threshold_values, threshold_labels)

    return result
}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    COMPLETION EMAIL AND SUMMARY
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

workflow.onComplete {
    if (params.email || params.email_on_fail) {
        NfcoreTemplate.email(workflow, params, summary_params, projectDir, log)
    }
    NfcoreTemplate.dump_parameters(workflow, params)
    NfcoreTemplate.summary(workflow, params, log)
    if (params.hook_url) {
        NfcoreTemplate.IM_notification(workflow, params, summary_params, projectDir, log)
    }
}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    THE END
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
