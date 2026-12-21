process COMBINE_RESULTS {
    label 'process_single'

    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/staramr:0.10.0--pyhdfd78af_0':
        'biocontainers/staramr:0.10.0--pyhdfd78af_0' }"

    input:
    path results

    output:
    path "combined.tsv", emit: tsv
    path "versions.yml", emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args = task.ext.args ?: ''
    def input_argument = results.join(" ")

    """
    combine_results.py \\
        $args \\
        --input $input_argument \\
        --output combined

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        combine_results : 0.1.0
    END_VERSIONS
    """
}
