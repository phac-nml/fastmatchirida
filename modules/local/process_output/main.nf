process PROCESS_OUTPUT {
    label 'process_single'

    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/staramr:0.10.0--pyhdfd78af_0':
        'biocontainers/staramr:0.10.0--pyhdfd78af_0' }"

    input:
    path distances
    val threshold
    val threshold_label
    val largest // bool: whether or not this execution represents the largest threshold of all thresholds

    output:
    path "*fastmatch_*.tsv", emit: tsv
    path "*fastmatch_*.xlsx", emit: excel
    path "*fastmatch_*.scheduled.tsv", emit: scheduled, optional: true
    path "versions.yml", emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args = task.ext.args ?: ''

    """
    process_output.py \\
        $args \\
        --input $distances \\
        --threshold $threshold \\
        --threshold_label $threshold_label

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        process_output : 0.1.0
    END_VERSIONS
    """
}
