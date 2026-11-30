% Executes the enabled measure families using a validated configuration and dataset.
%
% [INPUT]
% configuration = A canonical configuration returned by load_configuration.
% dataset = A canonical dataset returned by load_dataset.
%
% [OUTPUT]
% results = A scalar structure containing the completed family results.
%
% [NOTES]
% This migration increment supports Component Measures only.
% Other families, dataset analysis and comparison must be migrated before use.
% The execution function owns any parallel pool and temporary output files it creates.

function results = execute_measures(configuration,dataset)

    arguments
        configuration
        dataset
    end

    validateattributes(configuration,{'struct'},{'scalar'});
    validateattributes(dataset,{'struct'},{'scalar'});

    family_names = fieldnames(configuration.Measures);
    enabled = false(size(family_names));

    for i = 1:numel(family_names)
        enabled(i) = configuration.Measures.(family_names{i}).Enabled;
    end

    if (~isequal(family_names(enabled),{'Component'}))
        error('SystemicRisk:UnsupportedExecution','This migration increment supports only Component Measures. Enable Component and disable all other measure families.');
    end

    if (configuration.Comparison.Enabled || configuration.Analysis.Dataset)
        error('SystemicRisk:UnsupportedExecution','Comparison and dataset analysis have not yet been migrated to the canonical workflow.');
    end

    output = configuration.Output;
    execution = configuration.Execution;

    % Check output paths before opening a pool or starting computations.
    result_base = fullfile(output.ResultDirectory,output.ResultPrefix + "Component");
    mat_path = result_base + ".mat";
    excel_path = result_base + ".xlsx";
    template_path = "";
    stage_mat = "";
    stage_excel = "";

    if (output.SaveMAT || output.SaveExcel)
        if (~isfolder(output.ResultDirectory))
            [created,message] = mkdir(output.ResultDirectory);

            if (~created)
                error('SystemicRisk:InvalidOutputPath','Cannot create the result directory: %s',message);
            end
        end

        % Stage files in the destination directory to avoid changing existing
        % result files during computation or cancellation.
        stage_base = string(tempname(output.ResultDirectory));

        if (output.SaveMAT)
            check_output_path(mat_path,output.Overwrite);
            check_distinct_paths(configuration.Dataset,mat_path);
            stage_mat = stage_base + ".mat";
        end

        if (output.SaveExcel)
            check_output_path(excel_path,output.Overwrite);
            stage_excel = stage_base + ".xlsx";
            template_path = fullfile(output.TemplateDirectory,output.TemplatePrefix + "Component.xlsx");

            if (~isfile(template_path))
                error('SystemicRisk:InvalidTemplate','The Component template "%s" does not exist.',template_path);
            end

            check_distinct_paths(template_path,excel_path);
        end
    end

    cleanup_files = onCleanup(@()remove_staged_files(stage_mat,stage_excel));

    % Generate the serial independently of the configured random seed.
    [~,serial] = fileparts(tempname());
    execution_serial = "INIT-" + upper(string(serial));

    original_stream = RandStream.getGlobalStream();
    cleanup_rng = onCleanup(@()RandStream.setGlobalStream(original_stream));
    RandStream.setGlobalStream(RandStream('mt19937ar','Seed',execution.RandomSeed));

    pool = [];

    if (execution.Mode == "parallel")
        if (isempty(which('parpool')) || ~license('test','Distrib_Computing_Toolbox'))
            error('SystemicRisk:ParallelUnavailable','Parallel execution requires Parallel Computing Toolbox.');
        end

        if (~isempty(gcp('nocreate')))
            error('SystemicRisk:ParallelPoolActive','Close the existing parallel pool before starting this execution.');
        end

        profile = execution.ParallelProfile;

        if (profile == "auto")
            profile = string(parallel.defaultClusterProfile());
        end

        if (isstring(execution.Workers))
            pool = parpool(char(profile));
        else
            pool = parpool(char(profile),execution.Workers);
        end

        cleanup_pool = onCleanup(@()delete(pool));

        if (isa(pool,'parallel.ThreadPool'))
            error('SystemicRisk:UnsupportedParallelPool','The legacy Component calculations require a process-based parallel pool during migration.');
        end
    end

    results = struct();
    [result_component,stopped] = run_component(dataset,configuration,execution_serial,pool,template_path,stage_excel);

    if (stopped)
        warning('MATLAB:SystemicRisk','Component Measures execution was cancelled. No result files have been published.');
        return;
    end

    if (output.SaveMAT)
        save(stage_mat,'result_component','-v7.3');
    end

    % Recheck all output destinations before publishing the staged files.
    if (output.SaveMAT)
        check_output_path(mat_path,output.Overwrite);
        check_distinct_paths(configuration.Dataset,mat_path);
    end

    if (output.SaveExcel)
        check_output_path(excel_path,output.Overwrite);
        check_distinct_paths(template_path,excel_path);
    end

    if (output.SaveMAT)
        publish_output(stage_mat,mat_path,output.Overwrite);
    end

    if (output.SaveExcel)
        publish_output(stage_excel,excel_path,output.Overwrite);
    end

    results.Component = result_component;

end

function check_output_path(file_path,overwrite)

    if (isfolder(file_path) || (~overwrite && isfile(file_path)))
        error('SystemicRisk:OutputExists','The result path "%s" cannot be overwritten.',file_path);
    end

end

function check_distinct_paths(input_path,output_path)

    % Resolve existing paths (and links where the JVM is available) before
    % allowing an output to replace an input dataset or report template.
    if (~isfile(input_path) || ~isfile(output_path))
        return;
    end

    if (usejava('jvm'))
        input_file = java.io.File(char(input_path));
        output_file = java.io.File(char(output_path));
        input_name = char(input_file.getCanonicalPath());
        output_name = char(output_file.getCanonicalPath());
    else
        [input_status,input_info] = fileattrib(input_path);
        [output_status,output_info] = fileattrib(output_path);

        if (~input_status || ~output_status)
            error('SystemicRisk:InvalidOutputPath','Cannot resolve input and output file paths.');
        end

        input_name = input_info.Name;
        output_name = output_info.Name;
    end

    if ((ispc() && strcmpi(input_name,output_name)) || strcmp(input_name,output_name))
        error('SystemicRisk:InvalidOutputPath','An output file must not overwrite an input dataset or report template.');
    end

end

function publish_output(source,destination,overwrite)

    check_output_path(destination,overwrite);

    if (overwrite)
        [moved,message] = movefile(source,destination,'f');
    else
        [moved,message] = movefile(source,destination);
    end

    if (~moved)
        error('SystemicRisk:OutputWriteFailed','Cannot publish "%s": %s',destination,message);
    end

end

function remove_staged_files(mat_path,excel_path)

    for file_path = [mat_path excel_path]
        if (strlength(file_path) > 0 && isfile(file_path))
            delete(file_path);
        end
    end

end
