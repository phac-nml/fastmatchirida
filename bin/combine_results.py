#!/usr/bin/env python

from pathlib import Path
from enum import Enum
from collections import defaultdict
import sys
import argparse
import pandas as pd

DEFAULT_OUTPUT_NAME = "results"

class Metadata(Enum):
    QUERY_ID = "query_id"
    QUERY_SAMPLE_NAME = "query_sample_name"
    REFERENCE_ID = "reference_id"
    REFERENCE_SAMPLE_NAME = "reference_sample_name"
    STATUS = "fastmatch_status"
    TOP_SAMPLES = "fastmatch_top_samples"
    MATCHED_SAMPLES_COUNT = "fastmatch_matched_samples_count"
    THRESHOLD = "fastmatch_threshold"
    DATE = "fastmatch_date"
    CODE_MATCH = "fastmatch_code_match"
    TOP_GENOMIC_ADDRESS = "fastmatch_top_genomic_address"
    RESULTS_FILENAME = "fastmatch_results_filename"

def join_data(frame, thresholds, data):
    headers = data.columns.values
    threshold = data[Metadata.THRESHOLD.value][0]
    thresholds.append(str(threshold))

    fastmatch_top_samples_header = next(header for header in headers if Metadata.TOP_SAMPLES.value in header)
    fastmatch_matched_samples_count_header = next(header for header in headers if Metadata.MATCHED_SAMPLES_COUNT.value in header)
    fastmatch_code_match_header = next(header for header in headers if Metadata.CODE_MATCH.value in header)
    fastmatch_top_genomic_address_header = next(header for header in headers if Metadata.TOP_GENOMIC_ADDRESS.value in header)

    columns_to_keep = [fastmatch_top_samples_header,
                        fastmatch_matched_samples_count_header,
                        fastmatch_code_match_header,
                        fastmatch_top_genomic_address_header]

    data = data[columns_to_keep]

    return frame.join(data)

def main(argv=None):

    parser = argparse.ArgumentParser(
        description="Combines multiple scheduled fastmatch results together.",
        epilog="Example: python combine_results.py --input fastmatch_5.scheduled.tsv fastmatch_10.scheduled.tsv --output results",
    )

    parser.add_argument(
        "--input",
        action="store",
        dest="input",
        type=str,
        help="the scheduled fastmatch results to combine",
        nargs="+",
        default=None,
        required=True,
    )

    parser.add_argument(
        "--output",
        action="store",
        dest="output",
        type=str,
        help="The output name (without extension). For example: 'results' -> 'results.tsv'.",
        default=DEFAULT_OUTPUT_NAME,
        required=False,
    )

    args = parser.parse_args(argv)

    inputs = []
    output_string = args.output

    for input in args.input:
        inputs.append(Path(input))

    tsv_path = Path(output_string + ".tsv")

    # Create the base DataFrame:
    types = defaultdict(lambda: pd.StringDtype())
    data = pd.read_csv(inputs[0], sep="\t", dtype=types, keep_default_na=False)
    thresholds = []

    result = data[[Metadata.QUERY_ID.value,
                   Metadata.STATUS.value,
                   Metadata.DATE.value,
                   Metadata.RESULTS_FILENAME.value]]

    # Combine the first input:
    result = join_data(result, thresholds, data)

    # Combine remaining inputs:
    for input in inputs[1:]:
        data = pd.read_csv(input, sep="\t", dtype=types, keep_default_na=False)
        result = join_data(result, thresholds, data)

    # Insert thresholds:
    thresholds.sort(key=lambda threshold: float(threshold)) # Sort as though they were floats, but keep as strings.
    thresholds_string = ",".join(thresholds)
    result.insert(len(result.columns), Metadata.THRESHOLD.value, thresholds_string)

    result.to_csv(tsv_path, sep="\t", index=False)
    print("Output written to:")
    print(tsv_path)


if __name__ == "__main__":
    sys.exit(main())
