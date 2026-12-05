"""Run unchanged combined native stack regressions with the pinned toolchain."""
import argparse
import importlib.util
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location('bottom', ROOT / 'tools/verify-value-bottom.py')
bottom = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bottom)
CASES = {
    'quota': {
        'array_operand_cells': None,
        'public_program': ['image_quota_is_exact_and_independent_of_the_public_backing_limit'],
        'call_copy_plan_work': ['empty_copy_fast_path_matches_complete_plan_validation_without_mutation'],
        'static_image': ['admission_and_failed_interning_preserve_exact_limits_and_scratch',
                         'full_capacity_builder_matches_checked_constructor'],
        'array_expression_projections': ['combined_group_index_and_32_deep_captured_call_bounds_stay_original'],
    },
    'routing': {
        'public_program': ['source_routing_keeps_legacy_profiles_and_admits_the_extended_path',
                           'image_quota_is_exact_and_independent_of_the_public_backing_limit',
                           'private_api_gates_and_native_host_budgets_remain_unchanged'],
    },
    'annotation': {
        'value_signature_depth': None,
        'value_buffer_view_lowering': [
            'body_type_rows_wait_for_catalog_proof_and_publish_once',
            'body_type_interning_keeps_first_match_fuel_and_failed_appends',
            'body_types_and_later_function_headers_match_raw_ir_and_first_error',
            'repeated_header_admission_publishes_no_binding_on_rejection',
        ],
        'value_source_must_use_source': ['unused_results_parameters_overwrites_scope_exits_and_error_names_are_distinct'],
    },
    'builder': {
        'literal_collection_work': None,
        'literal_compiler': [
            'source_byte_projection_executes_with_exact_fuel_and_no_guest_backing',
            'source_spelling_dedup_retains_one_exact_used_prefix',
            'whole_literal_collection_rolls_back_lexical_and_image_failures',
        ],
        'value_signature_depth': None,
    },
    'lowering': {
        'slice_result_source_origins': None,
        'output_source': ['timed_headers_and_qualified_origins_match_synchronous_output_ir'],
        'value_signature_depth': None,
    },
}

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--case', choices=CASES, required=True)
    parser.add_argument('--profile', choices=['development', 'release', 'all'], default='development')
    parser.add_argument('--discover', action='store_true')
    parser.add_argument('--regression-only', action='store_true')
    args = parser.parse_args()
    bottom.MODULES = CASES[args.case]
    bottom.WINDOWS_COMPANION = args.case in {'annotation', 'builder', 'lowering'}
    if args.regression_only:
        identities = {
            'quota': ('public_program', 'image_quota_is_exact_and_independent_of_the_public_backing_limit'),
            'routing': ('public_program', 'source_routing_keeps_legacy_profiles_and_admits_the_extended_path'),
            'annotation': ('value_signature_depth', 'four_wrapper_local_annotations_with_32_controls_execute_and_33_reject'),
            'builder': ('literal_collection_work', 'builder_publication_seeds_dirty_scratch_and_applies_delta_once'),
            'lowering': ('output_source', 'timed_headers_and_qualified_origins_match_synchronous_output_ir'),
        }
        module, name = identities[args.case]
        bottom.MODULES = {module: [name]}
    bottom.DIRECTORY = 'build/native-stack/' + args.case
    if args.regression_only:
        bottom.DIRECTORY += '-original'
    bottom.EXTRA_INPUTS = {'tools/verify-native-stack.py'}
    profiles = ['development', 'release'] if args.profile == 'all' else [args.profile]
    # One profile per runner invocation: never overlap MSVC builds or alter its
    # timeout, default native stack, selected fixtures or optimization flags.
    for profile in profiles:
        sys.argv = [__file__, '--profile', profile] + (['--discover'] if args.discover else [])
        bottom.main()
        if args.discover:
            break
