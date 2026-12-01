% Returns the fixed dispatch entries for migrated measure families.
%
% [OUTPUT]
% families = A row structure array of family names, identifiers and function handles.
%
% [NOTES]
% Entries are ordered by execution order; handles are never persisted.

function families = get_measure_families()

    families = struct('Name',{'Component','Connectedness','Spillover','TailDependence'}, ...
        'Identifier',{"component","connectedness","spillover","tail_dependence"}, ...
        'Run',{@run_component,@run_connectedness,@run_spillover,@run_tail_dependence}, ...
        'Validate',{@validate_component_result,@validate_connectedness_result,@validate_spillover_result,@validate_tail_dependence_result}, ...
        'Analyze',{@analyze_component_result,@analyze_connectedness_result,@analyze_spillover_result,@analyze_tail_dependence_result});

end
