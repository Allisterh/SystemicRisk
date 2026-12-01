% Returns the fixed dispatch entries for migrated measure families.
%
% [OUTPUT]
% families = A row structure array of family names, identifiers and function handles.
%
% [NOTES]
% Entries are ordered by execution order; handles are never persisted.

function families = get_measure_families()

    families = struct('Name',{'Component','Connectedness'}, ...
        'Identifier',{"component","connectedness"}, ...
        'Run',{@run_component,@run_connectedness}, ...
        'Validate',{@validate_component_result,@validate_connectedness_result}, ...
        'Analyze',{@analyze_component_result,@analyze_connectedness_result});

end
