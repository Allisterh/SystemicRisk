% Executes enabled measure families and optionally persists a complete execution.
%
% [INPUT]
% configuration = A canonical configuration returned by load_configuration.
% dataset = A canonical dataset returned by load_dataset.
% project_root = The absolute project root used to load the configuration.
% configuration_path = The path to the original configuration JSON file.
%
% [OUTPUT]
% results = A scalar structure containing completed family results.
% result_directory = The directory containing saved results, or an empty string.
%
% [NOTES]
% Only Component Measures is migrated in this increment.
% Each saved execution owns a new directory; existing directories are never reused.
% Saved inputs are checked against the loaded inputs before computation.

function [results,result_directory] = execute_measures(configuration,dataset,project_root,configuration_path)

    arguments
        configuration
        dataset
        project_root {must_be_path_text}
        configuration_path {must_be_path_text}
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
    settings = configuration.Execution;
    results = struct();
    result_directory = "";

    execution = struct();
    execution.SchemaVersion = 1;
    execution.ExecutionSerial = create_execution_serial();
    execution.ExecutionDate = datetime('now','TimeZone','local');
    execution.ExecutionEndDate = NaT('TimeZone',execution.ExecutionDate.TimeZone);
    execution.Status = "running";
    execution.ExpectedFamilies = "component";
    execution.CompletedFamilies = strings(1,0);
    execution.MATLABRelease = string(version('-release'));

    if (output.Save)
        configuration_path = resolve_path(configuration_path,project_root);
        result_directory = create_result_directory(output.OutputDirectory,execution);

        try
            copy_input(configuration_path,fullfile(result_directory,'configuration.json'));
            archived_configuration = load_configuration(project_root,fullfile(result_directory,'configuration.json'));

            if (~isequaln(configuration,archived_configuration))
                error('SystemicRisk:ExecutionInputChanged','The archived configuration does not match the configuration loaded for execution.');
            end

            copy_input(configuration.Dataset,fullfile(result_directory,'dataset.mat'));
            archived_dataset = load_dataset(fullfile(result_directory,'dataset.mat'));

            if (~isequaln(dataset,archived_dataset))
                error('SystemicRisk:ExecutionInputChanged','The archived dataset does not match the dataset loaded for execution.');
            end

            % Compute from the preserved inputs, not from the mutable sources.
            configuration = archived_configuration;
            dataset = archived_dataset;
            write_manifest(result_directory,execution);
        catch exception
            % No family result has been published yet. Remove only our new folder.
            [removed,message] = rmdir(result_directory,'s');

            if (~removed)
                warning('SystemicRisk:OutputCleanupFailed','Cannot remove the incomplete input snapshot: %s',message);
            end

            rethrow(exception);
        end
    end

    original_stream = RandStream.getGlobalStream();
    cleanup_rng = onCleanup(@()RandStream.setGlobalStream(original_stream));
    RandStream.setGlobalStream(RandStream('mt19937ar','Seed',settings.RandomSeed));

    pool = prepare_parallel_pool(parallel_profile,workers);

    try
        if (settings.Mode == "parallel")
            if (isempty(which('parpool')) || ~license('test','Distrib_Computing_Toolbox'))
                error('SystemicRisk:ParallelUnavailable','Parallel execution requires Parallel Computing Toolbox.');
            end

            if (~isempty(gcp('nocreate')))
                error('SystemicRisk:ParallelPoolActive','Close the existing parallel pool before starting this execution.');
            end

            profile = settings.ParallelProfile;

            if (profile == "auto")
                profile = string(parallel.defaultClusterProfile());
            end

            if (isstring(settings.Workers))
                pool = parpool(char(profile));
            else
                pool = parpool(char(profile),settings.Workers);
            end

            cleanup_pool = onCleanup(@()delete(pool));

            if (isa(pool,'parallel.ThreadPool'))
                error('SystemicRisk:UnsupportedParallelPool','The legacy Component calculations require a process-based parallel pool during migration.');
            end

            execution.ParallelProfile = profile;
            execution.Workers = pool.NumWorkers;
        else
            execution.Workers = 0;
        end

        if (output.Save)
            write_manifest(result_directory,execution);
        end

        [family_result,stopped] = run_component(dataset,configuration,pool);

        if (stopped)
            execution.Status = "cancelled";
            execution.ExecutionEndDate = datetime('now','TimeZone',execution.ExecutionDate.TimeZone);

            if (output.Save)
                write_manifest(result_directory,execution);
            end

            warning('MATLAB:SystemicRisk','Component Measures execution was cancelled.');
            return;
        end

        result = struct();
        result.SchemaVersion = 1;
        result.Family = "component";
        result.ExecutionSerial = execution.ExecutionSerial;
        result.ExecutionDate = execution.ExecutionDate;
        result.ResultDate = datetime('now','TimeZone',execution.ExecutionDate.TimeZone);

        fields = fieldnames(family_result);

        for i = 1:numel(fields)
            if (isfield(result,fields{i}))
                error('SystemicRisk:InvalidResult','A measure family must not supply common result metadata.');
            end

            result.(fields{i}) = family_result.(fields{i});
        end

        validate_component_result(result,dataset,configuration.Measures.Component);

        if (output.Save)
            result_path = fullfile(result_directory,'component.mat');

            if (isfile(result_path) || isfolder(result_path))
                error('SystemicRisk:OutputExists','The result file already exists in the new result directory.');
            end

            stage_path = string(tempname(result_directory)) + ".mat";
            cleanup_result = onCleanup(@()remove_file(stage_path));
            save(stage_path,'result','-v7.3');
            [moved,message] = movefile(stage_path,result_path);

            if (~moved)
                error('SystemicRisk:OutputWriteFailed','Cannot publish the Component result: %s',message);
            end
        end

        results.Component = result;
        execution.CompletedFamilies = "component";
        execution.Status = "completed";
        execution.ExecutionEndDate = datetime('now','TimeZone',execution.ExecutionDate.TimeZone);

        if (output.Save)
            write_manifest(result_directory,execution);
        end
    catch exception
        if (output.Save)
            execution.Status = "failed";
            execution.ExecutionEndDate = datetime('now','TimeZone',execution.ExecutionDate.TimeZone);
            execution.ErrorIdentifier = string(exception.identifier);
            execution.ErrorMessage = string(exception.message);

            try
                write_manifest(result_directory,execution);
            catch manifest_exception
                warning('SystemicRisk:OutputWriteFailed','Cannot update the failed execution manifest: %s',manifest_exception.message);
            end
        end

        rethrow(exception);
    end

end

function serial = create_execution_serial()

    if (~usejava('jvm'))
        error('SystemicRisk:ExecutionSerialUnavailable','Execution identifier generation requires the MATLAB JVM.');
    end

    serial = lower(erase(string(char(java.util.UUID.randomUUID())),"-"));

end

function directory = create_result_directory(output_directory,execution)

    if (~isfolder(output_directory))
        [created,message] = mkdir(output_directory);

        if (~created)
            error('SystemicRisk:InvalidOutputPath','Cannot create the output directory: %s',message);
        end
    end

    timestamp = string(execution.ExecutionDate,"yyyyMMdd_HHmmss_SSS");
    directory = fullfile(output_directory,timestamp + "_" + execution.ExecutionSerial);

    if (isfolder(directory) || isfile(directory))
        error('SystemicRisk:OutputExists','The new result directory already exists.');
    end

    [created,message,message_id] = mkdir(directory);

    if (~created || ~isempty(message_id))
        error('SystemicRisk:InvalidOutputPath','Cannot exclusively create the execution directory: %s',message);
    end

end

function copy_input(source,destination)

    if (~isfile(source) || isfile(destination) || isfolder(destination))
        error('SystemicRisk:InvalidOutputPath','Cannot archive input "%s".',source);
    end

    [copied,message] = copyfile(source,destination);

    if (~copied)
        error('SystemicRisk:OutputWriteFailed','Cannot archive "%s": %s',source,message);
    end

end

function write_manifest(directory,execution)

    stage_path = string(tempname(directory)) + ".mat";
    cleanup = onCleanup(@()remove_file(stage_path));
    save(stage_path,'execution','-v7');
    [moved,message] = movefile(stage_path,fullfile(directory,'execution.mat'),'f');

    if (~moved)
        error('SystemicRisk:OutputWriteFailed','Cannot write the execution manifest: %s',message);
    end

end

function remove_file(path)

    if (isfile(path))
        delete(path);
    end

end
