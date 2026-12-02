function tests = test_execute_measures()

    tests = functiontests(localfunctions);

end

function setupOnce(test_case)

    root = string(fileparts(fileparts(fileparts(mfilename('fullpath')))));
    paths = {
        fullfile(root,'Core','Metrics')
        fullfile(root,'Core','Models')
        fullfile(root,'Core','Utilities')
        fullfile(root,'Functions','Data')
        fullfile(root,'Functions','Measures')
        fullfile(root,'Functions','Utilities')
        fullfile(root,'Functions','Validation')
    };

    for i = 1:numel(paths)
        test_case.applyFixture(matlab.unittest.fixtures.PathFixture(paths{i}));
    end

    test_case.TestData.Source = fileread(fullfile(root,'Tests','Integration','Fixtures','configuration.json'));
    test_case.TestData.VersionPath = fullfile(root,'VERSION');

end

function setup(test_case)

    fixture = test_case.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture());
    root = string(fixture.Folder);
    copyfile(test_case.TestData.VersionPath,fullfile(root,'VERSION'));
    dataset = struct();
    dataset.SchemaVersion = 1;
    dataset.Dates = datetime(2020,1,(1:5).');
    dataset.FirmNames = ["A","B","C"];
    dataset.Returns = zeros(5,3);
    dataset.DefaultDates = NaT(1,3);
    dataset_path = fullfile(root,'source.mat');
    save(dataset_path,'dataset');

    raw = jsondecode(test_case.TestData.Source);
    raw.dataset = 'source.mat';
    raw.execution.mode = 'serial';
    raw.execution.show_progress = false;
    raw.measures.component.analyze = false;
    raw.output.output_directory = 'Results';
    raw.output.save = true;
    test_case.TestData.Root = root;
    test_case.TestData.Path = fullfile(root,'configuration.json');
    test_case.TestData.Raw = raw;
    test_case.TestData.Dataset = load_dataset(dataset_path);
    test_case.TestData.Configuration = write_configuration(test_case,raw);

end

function test_no_enabled_families(test_case)

    configuration = test_case.TestData.Configuration;
    configuration.Measures.Component.Enabled = false;
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:UnsupportedExecution');
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function test_unmigrated_operations(test_case)

    configuration = test_case.TestData.Configuration;
    configuration.Comparison.Enabled = true;
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:UnsupportedExecution');
    configuration.Comparison.Enabled = false;
    configuration.Analysis.Dataset = true;
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:UnsupportedExecution');

end

function test_insufficient_component_sample(test_case)

    configuration = test_case.TestData.Configuration;
    rng_before = rng();
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:InvalidComponentDataset');
    verifyEqual(test_case,rng(),rng_before);
    verifyEqual(test_case,load_dataset(configuration.Dataset),test_case.TestData.Dataset);
    entries = dir(fullfile(configuration.Output.OutputDirectory,'*','execution.mat'));
    assertEqual(test_case,numel(entries),1);
    directory = string(entries(1).folder);
    contents = load(fullfile(directory,'execution.mat'),'execution');
    verifyEqual(test_case,contents.execution.Status,"failed");
    verifyEqual(test_case,contents.execution.LibraryVersion,string(strtrim(fileread(test_case.TestData.VersionPath))));
    verifyEqual(test_case,contents.execution.ErrorIdentifier,"SystemicRisk:InvalidComponentDataset");
    verifyEqual(test_case,read_bytes(fullfile(directory,'dataset.mat')),read_bytes(configuration.Dataset));
    verifyEqual(test_case,read_bytes(fullfile(directory,'configuration.json')),read_bytes(test_case.TestData.Path));
    verifyFalse(test_case,isfile(fullfile(directory,'component.mat')));
    verifyError(test_case,@()load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory),'SystemicRisk:NoCompletedExecution');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:IncompleteExecution');

end

function test_unsaved_failure(test_case)

    raw = test_case.TestData.Raw;
    raw.output.save = false;
    configuration = write_configuration(test_case,raw);
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:InvalidComponentDataset');
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function test_changed_configuration(test_case)

    configuration = test_case.TestData.Configuration;
    raw = test_case.TestData.Raw;
    raw.execution.random_seed = raw.execution.random_seed + 1;
    write_configuration(test_case,raw);
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:ExecutionInputChanged');
    verifyEmpty(test_case,dir(fullfile(configuration.Output.OutputDirectory,'*','execution.mat')));

end

function test_changed_dataset(test_case)

    configuration = test_case.TestData.Configuration;
    dataset = test_case.TestData.Dataset;
    dataset.Returns(1,1) = 0.01;
    save(configuration.Dataset,'dataset');
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:ExecutionInputChanged');
    verifyEqual(test_case,load_dataset(configuration.Dataset),dataset);
    verifyEmpty(test_case,dir(fullfile(configuration.Output.OutputDirectory,'*','execution.mat')));

end

function test_failed_executions_are_distinct(test_case)

    configuration = test_case.TestData.Configuration;
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:InvalidComponentDataset');
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:InvalidComponentDataset');
    entries = dir(fullfile(configuration.Output.OutputDirectory,'*','execution.mat'));
    assertEqual(test_case,numel(entries),2);
    first = load(fullfile(entries(1).folder,'execution.mat'),'execution');
    second = load(fullfile(entries(2).folder,'execution.mat'),'execution');
    verifyNotEqual(test_case,first.execution.ExecutionSerial,second.execution.ExecutionSerial);

end

function test_completed_execution_round_trip(test_case)

    % Test the persistence layer with a deterministic family fixture, not the
    % expensive financial estimators. The real runner is exercised by the
    % insufficient-sample tests and the separate numerical regression test.
    raw = test_case.TestData.Raw;
    raw.output.output_directory = 'Archived Results';
    test_case.TestData.Raw = raw;
    [configuration,fixture_result] = install_component_fixture(test_case,false);
    [results,directory] = execute(test_case,configuration);
    assertTrue(test_case,isfolder(directory));
    verifyEqual(test_case,string(fileparts(directory)),configuration.Output.OutputDirectory);
    verifyTrue(test_case,isfile(fullfile(directory,'component.mat')));
    verifyEqual(test_case,read_bytes(fullfile(directory,'dataset.mat')),read_bytes(configuration.Dataset));
    verifyEqual(test_case,read_bytes(fullfile(directory,'configuration.json')),read_bytes(test_case.TestData.Path));
    variables = whos('-file',fullfile(directory,'component.mat'));
    verifyEqual(test_case,{variables.name},{'result'});
    verifyEqual(test_case,results.Component.AbsorptionRatio,fixture_result.AbsorptionRatio);
    verifyFalse(test_case,isfield(results.Component,'Returns'));
    verifyFalse(test_case,isfield(results.Component,'BW'));
    delete(configuration.Dataset);
    delete(test_case.TestData.Path);
    [manifest,dataset,archived,loaded,selected] = load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory);
    verifyEqual(test_case,selected,directory);
    verifyEqual(test_case,manifest.Status,"completed");
    verifyEqual(test_case,manifest.LibraryVersion,string(strtrim(fileread(test_case.TestData.VersionPath))));
    local_date = datetime('now','TimeZone','local');
    verifyEqual(test_case,manifest.ExecutionDate.TimeZone,local_date.TimeZone);
    verifyEqual(test_case,manifest.ExecutionEndDate.TimeZone,local_date.TimeZone);
    verifyEqual(test_case,loaded.Component.ExecutionDate.TimeZone,local_date.TimeZone);
    verifyEqual(test_case,loaded.Component.ResultDate.TimeZone,local_date.TimeZone);
    verifyNotEmpty(test_case,regexp(char(manifest.ExecutionSerial),'^[0-9a-f]{32}$','once'));
    [~,directory_name] = fileparts(directory);
    verifyNotEmpty(test_case,regexp(char(directory_name),'^[0-9]{8}_[0-9]{6}_[0-9]{3}_[0-9a-f]{32}$','once'));
    verifyEqual(test_case,directory_name,string(manifest.ExecutionDate,"yyyyMMdd_HHmmss_SSS") + "_" + manifest.ExecutionSerial);
    verifyEqual(test_case,dataset,test_case.TestData.Dataset);
    verifyEqual(test_case,archived,configuration);
    verifyEqual(test_case,loaded,results);
    relative_directory = fullfile("Archived Results",directory_name);
    [~,~,~,explicit_results,explicit_directory] = load_execution(test_case.TestData.Root,relative_directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,explicit_directory,directory);
    verifyEqual(test_case,explicit_results,results);
    verifyEqual(test_case,loaded.Component.ExecutionSerial,manifest.ExecutionSerial);
    verifyEqual(test_case,loaded.Component.ExecutionDate,manifest.ExecutionDate);
    verifyTrue(test_case,loaded.Component.ResultDate <= manifest.ExecutionEndDate);

    % Older archives remain readable without assigning current provenance.
    execution = rmfield(manifest,'LibraryVersion');
    save(fullfile(directory,'execution.mat'),'execution');
    [legacy_manifest,~,~,legacy_results] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyTrue(test_case,ismissing(legacy_manifest.LibraryVersion));
    verifyEqual(test_case,legacy_results,results);

    execution = manifest;
    execution.LibraryVersion = "invalid version";
    save(fullfile(directory,'execution.mat'),'execution');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidExecution');
    execution = manifest;
    save(fullfile(directory,'execution.mat'),'execution');

    % A newer interrupted execution must not replace the latest completed one.
    execution = manifest;
    execution.ExecutionSerial = "0123456789abcdef0123456789abcdef";
    execution.ExecutionDate = manifest.ExecutionEndDate + seconds(1);
    execution.ExecutionEndDate = NaT('TimeZone',execution.ExecutionDate.TimeZone);
    execution.Status = "running";
    execution.CompletedFamilies = strings(1,0);
    interrupted = fullfile(configuration.Output.OutputDirectory,'interrupted_fixture');
    mkdir(interrupted);
    save(fullfile(interrupted,'execution.mat'),'execution');
    [~,~,~,~,selected] = load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory);
    verifyEqual(test_case,selected,directory);

    % An archive created in another time zone remains analyzable.
    execution = manifest;
    alternate_zone = 'Pacific/Auckland';

    if (strcmp(manifest.ExecutionDate.TimeZone,alternate_zone))
        alternate_zone = 'America/New_York';
    end

    execution.ExecutionDate.TimeZone = alternate_zone;
    execution.ExecutionEndDate.TimeZone = alternate_zone;
    result = results.Component;
    result.ExecutionDate.TimeZone = alternate_zone;
    result.ResultDate.TimeZone = alternate_zone;
    save(fullfile(directory,'execution.mat'),'execution');
    save(fullfile(directory,'component.mat'),'result');
    [alternate_manifest,~,~,alternate_results] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,alternate_manifest.ExecutionDate.TimeZone,alternate_zone);
    verifyEqual(test_case,alternate_results.Component.ResultDate.TimeZone,alternate_zone);
    verifyTrue(test_case,alternate_manifest.ExecutionDate == manifest.ExecutionDate);

    % Unzoned timestamps are not valid execution metadata.
    result.ResultDate.TimeZone = '';
    save(fullfile(directory,'component.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidExecution');
    result.ResultDate = alternate_results.Component.ResultDate;
    result.ExecutionSerial = "wrong_execution";
    save(fullfile(directory,'component.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidExecution');

end

function test_invalid_execution_serial(test_case)

    [configuration,~] = install_component_fixture(test_case,false);
    [results,directory] = execute(test_case,configuration);
    contents = load(fullfile(directory,'execution.mat'),'execution');
    execution = contents.execution;
    result = results.Component;
    invalid_serials = ["0123456789abcdef0123456789abcde", ...
        "0123456789abcdef0123456789abcdef0", ...
        "0123456789ABCDEF0123456789ABCDEF", ...
        "0123456789abcdef0123456789abcdeg"];

    for i = 1:numel(invalid_serials)
        execution.ExecutionSerial = invalid_serials(i);
        result.ExecutionSerial = invalid_serials(i);
        save(fullfile(directory,'execution.mat'),'execution');
        save(fullfile(directory,'component.mat'),'result');
        verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidExecution');
    end

end

function test_workspace_only_result(test_case)

    [~,fixture_result] = install_component_fixture(test_case,false);
    raw = test_case.TestData.Raw;
    raw.output.save = false;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,directory,"");
    verifyEqual(test_case,results.Component.CATFIN,fixture_result.CATFIN);
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function test_cancelled_execution(test_case)

    [configuration,~] = install_component_fixture(test_case,true);
    [results,directory] = execute(test_case,configuration);
    verifyEmpty(test_case,fieldnames(results));
    contents = load(fullfile(directory,'execution.mat'),'execution');
    verifyEqual(test_case,contents.execution.Status,"cancelled");
    verifyFalse(test_case,isfile(fullfile(directory,'component.mat')));
    verifyError(test_case,@()load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory),'SystemicRisk:NoCompletedExecution');

end

function test_connectedness_execution_round_trip(test_case)

    configuration = install_connectedness_dataset(test_case,false);
    dataset = test_case.TestData.Dataset;
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Connectedness'});
    verifyTrue(test_case,isfile(fullfile(directory,'connectedness.mat')));
    verifyFalse(test_case,isfile(fullfile(directory,'component.mat')));
    result = results.Connectedness;
    settings = configuration.Measures.Connectedness;
    returns = dataset.Returns;
    returns(12:end,3) = NaN;
    windows = extract_rolling_windows(returns,settings.WindowLength);
    cross_group = dataset.Groups.Membership(:) ~= dataset.Groups.Membership;

    for i = 1:numel(windows)
        am = causal_adjacency(windows{i},settings.GrangerSignificance,settings.RobustPValues);
        verifyEqual(test_case,result.AdjacencyMatrices{i},am);
        verifyEqual(test_case,result.DCI(i),sum(am(:)) / 6);
        verifyEqual(test_case,result.ConnectionsInOut(i),sum(am(:)) / 2);
        verifyEqual(test_case,result.ConnectionsInOutOther(i),sum(am(cross_group)) / 3);
    end

    verifyEqual(test_case,result.ObservationIndices,extract_rolling_windows((1:22).',settings.WindowLength));
    verifyEqual(test_case,load_dataset(configuration.Dataset),dataset);
    verifyEqual(test_case,read_bytes(fullfile(directory,'dataset.mat')),read_bytes(configuration.Dataset));
    verifyEqual(test_case,read_bytes(fullfile(directory,'configuration.json')),read_bytes(test_case.TestData.Path));
    delete(configuration.Dataset);
    delete(test_case.TestData.Path);
    [manifest,archived_dataset,archived_configuration,loaded] = load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.ExpectedFamilies,"connectedness");
    verifyEqual(test_case,manifest.CompletedFamilies,"connectedness");
    verifyEqual(test_case,manifest.Status,"completed");
    verifyEqual(test_case,archived_dataset,dataset);
    verifyEqual(test_case,archived_configuration,configuration);
    verifyTrue(test_case,isequaln(loaded,results));

    result.AdjacencyMatrices{1} = zeros(2);
    save(fullfile(directory,'connectedness.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidConnectednessResult');

end

function test_connectedness_group_delimiter(test_case)

    am = [0 1 1 0;0 0 0 1;0 1 0 1;0 0 0 0];
    [dci,cio,cioo] = connectedness_metrics(am,2);
    verifyEqual(test_case,dci,5 / 12);
    verifyEqual(test_case,cio,5 / 3);
    verifyEqual(test_case,cioo,3 / 4);

end

function test_connectedness_group_availability(test_case)

    configuration = install_connectedness_dataset(test_case,false);
    configuration.Output.Save = false;
    dataset = test_case.TestData.Dataset;
    dataset = rmfield(dataset,'Groups');
    [result,stopped] = run_connectedness(dataset,configuration,[]);
    verifyFalse(test_case,stopped);
    verifyTrue(test_case,all(isnan(result.ConnectionsInOutOther)));
    dataset.Groups = struct('Names',"Group A",'ShortNames',"GA",'Membership',[1 1 1]);
    [result_single,stopped] = run_connectedness(dataset,configuration,[]);
    verifyFalse(test_case,stopped);
    verifyEqual(test_case,result_single.ConnectionsInOutOther,zeros(22,1));
    verifyEqual(test_case,result_single.AdjacencyMatrices,result.AdjacencyMatrices);

end

function test_connectedness_workspace_only(test_case)

    configuration = install_connectedness_dataset(test_case,false);
    raw = test_case.TestData.Raw;
    raw.output.save = false;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,directory,"");
    verifyEqual(test_case,fieldnames(results),{'Connectedness'});
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function test_multi_family_execution(test_case)

    [~,fixture_result] = install_component_fixture(test_case,false);
    configuration = install_connectedness_dataset(test_case,true);
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Component';'Connectedness'});
    verifyTrue(test_case,isfile(fullfile(directory,'component.mat')));
    verifyTrue(test_case,isfile(fullfile(directory,'connectedness.mat')));
    verifyEqual(test_case,results.Component.AbsorptionRatio,fixture_result.AbsorptionRatio);
    verifyEqual(test_case,results.Component.ExecutionSerial,results.Connectedness.ExecutionSerial);
    verifyEqual(test_case,results.Component.ExecutionDate,results.Connectedness.ExecutionDate);
    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.ExpectedFamilies,["component","connectedness"]);
    verifyEqual(test_case,manifest.CompletedFamilies,manifest.ExpectedFamilies);
    verifyEqual(test_case,manifest.Status,"completed");
    verifyTrue(test_case,isequaln(loaded,results));
    result = results.Connectedness;
    result.ExecutionSerial = "0123456789abcdef0123456789abcdef";
    save(fullfile(directory,'connectedness.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidExecution');
    delete(fullfile(directory,'connectedness.mat'));
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidExecution');

end

function test_multi_family_failure(test_case)

    install_component_fixture(test_case,false);
    install_connectedness_dataset(test_case,true);
    raw = test_case.TestData.Raw;
    raw.measures.connectedness.window_length = 252;
    configuration = write_configuration(test_case,raw);
    verifyError(test_case,@()execute(test_case,configuration),'SystemicRisk:InvalidConnectednessDataset');
    entries = dir(fullfile(configuration.Output.OutputDirectory,'*','execution.mat'));
    assertEqual(test_case,numel(entries),1);
    directory = string(entries(1).folder);
    contents = load(fullfile(directory,'execution.mat'),'execution');
    verifyEqual(test_case,contents.execution.Status,"failed");
    verifyEqual(test_case,contents.execution.ExpectedFamilies,["component","connectedness"]);
    verifyEqual(test_case,contents.execution.CompletedFamilies,"component");
    verifyTrue(test_case,isfile(fullfile(directory,'component.mat')));
    verifyFalse(test_case,isfile(fullfile(directory,'connectedness.mat')));
    verifyError(test_case,@()load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory),'SystemicRisk:NoCompletedExecution');

end

function test_multi_family_cancellation(test_case)

    install_component_fixture(test_case,false);
    configuration = install_connectedness_dataset(test_case,true);
    stub_directory = fullfile(test_case.TestData.Root,'connectedness_stub');
    mkdir(stub_directory);
    stub_path = fullfile(stub_directory,'run_connectedness.m');
    file_id = fopen(stub_path,'wt');
    assert(file_id ~= -1);
    cleanup = onCleanup(@()fclose(file_id));
    fprintf(file_id,'function [result,stopped] = run_connectedness(~,~,~)\n    result = [];\n    stopped = true;\nend\n');
    clear cleanup;
    test_case.applyFixture(matlab.unittest.fixtures.PathFixture(stub_directory));
    clear run_connectedness;
    test_case.addTeardown(@()clear_connectedness_runner());
    assertEqual(test_case,string(which('run_connectedness')),stub_path);
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,fieldnames(results),{'Component'});
    contents = load(fullfile(directory,'execution.mat'),'execution');
    verifyEqual(test_case,contents.execution.Status,"cancelled");
    verifyEqual(test_case,contents.execution.CompletedFamilies,"component");
    verifyTrue(test_case,isfile(fullfile(directory,'component.mat')));
    verifyFalse(test_case,isfile(fullfile(directory,'connectedness.mat')));
    verifyError(test_case,@()load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory),'SystemicRisk:NoCompletedExecution');

end

function test_spillover_execution_round_trip(test_case)

    configuration = install_spillover_dataset(test_case,false);
    dataset = test_case.TestData.Dataset;
    settings = configuration.Measures.Spillover;
    rng_before = rng();
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),rng_before);
    assertEqual(test_case,fieldnames(results),{'Spillover'});
    verifyTrue(test_case,isfile(fullfile(directory,'spillover.mat')));
    result = results.Spillover;

    indices = [1 11 21 22];
    verifyEqual(test_case,result.WindowsIndices,indices);
    windows = extract_rolling_windows((1:22).',settings.WindowLength);
    verifyEqual(test_case,result.ObservationIndices,windows(indices));
    returns = dataset.Returns;
    returns(22,3) = NaN;
    windows = extract_rolling_windows(returns,settings.WindowLength);

    previous_stream = RandStream.getGlobalStream();
    cleanup_stream = onCleanup(@()RandStream.setGlobalStream(previous_stream));
    for i = indices
        stream = RandStream('Threefry','Seed',configuration.Execution.RandomSeed);
        stream.Substream = i;
        RandStream.setGlobalStream(stream);
        vd = variance_decomposition(windows{i},'G',settings.VARLags,settings.ForecastHorizon);
        verifyEqual(test_case,result.VarianceDecompositions{i},vd,AbsTol=1e-10);
    end
    clear cleanup_stream;

    x = datenum(dataset.Dates); %#ok<DATNM>
    for i = setdiff(1:22,indices)
        expected = zeros(3);
        for j = 1:3
            for k = 1:3
                values = cellfun(@(vd)vd(j,k),result.VarianceDecompositions(indices));
                expected(j,k) = spline(x(indices),values,x(i));
            end
        end
        expected = expected ./ sum(expected,2);
        verifyEqual(test_case,result.VarianceDecompositions{i},expected,AbsTol=1e-10);
    end

    for i = 1:22
        [sf,st,sn,si] = spillover_metrics(result.VarianceDecompositions{i});
        if (i == 22)
            sf(3) = NaN;
            st(3) = NaN;
            sn(3) = NaN;
        end
        verifyTrue(test_case,isequaln(result.SpilloversFrom(i,:),sf));
        verifyTrue(test_case,isequaln(result.SpilloversTo(i,:),st));
        verifyTrue(test_case,isequaln(result.SpilloversNet(i,:),sn));
        verifyEqual(test_case,result.SpilloverIndex(i),si);
    end

    verifyEqual(test_case,load_dataset(configuration.Dataset),dataset);
    verifyEqual(test_case,read_bytes(fullfile(directory,'dataset.mat')),read_bytes(configuration.Dataset));
    verifyEqual(test_case,read_bytes(fullfile(directory,'configuration.json')),read_bytes(test_case.TestData.Path));
    delete(configuration.Dataset);
    delete(test_case.TestData.Path);
    [manifest,archived_dataset,archived_configuration,loaded] = load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.ExpectedFamilies,"spillover");
    verifyEqual(test_case,manifest.CompletedFamilies,"spillover");
    verifyEqual(test_case,manifest.Status,"completed");
    verifyEqual(test_case,archived_dataset,dataset);
    verifyEqual(test_case,archived_configuration,configuration);
    verifyTrue(test_case,isequaln(loaded,results));

    original_result = result;
    result.WindowsIndices(end) = 21;
    save(fullfile(directory,'spillover.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidSpilloverResult');
    result = original_result;
    result.SpilloversFrom(end,3) = 0;
    save(fullfile(directory,'spillover.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidSpilloverResult');

end

function test_spillover_workspace_only(test_case)

    configuration = install_spillover_dataset(test_case,false);
    raw = test_case.TestData.Raw;
    raw.output.save = false;
    raw.measures.spillover.fevd_type = 'orthogonal';
    raw.measures.spillover.window_step = 1;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,directory,"");
    verifyEqual(test_case,fieldnames(results),{'Spillover'});
    verifyEqual(test_case,results.Spillover.WindowsIndices,1:22);
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function test_spillover_invalid_dataset(test_case)

    configuration = install_spillover_dataset(test_case,false);
    dataset = test_case.TestData.Dataset;
    dataset.Returns(:,1) = NaN;
    verifyError(test_case,@()run_spillover(dataset,configuration,[]),'SystemicRisk:InvalidSpilloverDataset');
    dataset = test_case.TestData.Dataset;
    configuration.Measures.Spillover.WindowLength = 22;
    verifyError(test_case,@()run_spillover(dataset,configuration,[]),'SystemicRisk:InvalidSpilloverDataset');

end

function test_spillover_multi_family_execution(test_case)

    install_component_fixture(test_case,false);
    configuration = install_spillover_dataset(test_case,true);
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Component';'Connectedness';'Spillover'});
    verifyEqual(test_case,results.Component.ExecutionSerial,results.Spillover.ExecutionSerial);
    verifyEqual(test_case,results.Connectedness.ExecutionSerial,results.Spillover.ExecutionSerial);
    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.ExpectedFamilies,["component","connectedness","spillover"]);
    verifyEqual(test_case,manifest.CompletedFamilies,manifest.ExpectedFamilies);
    verifyTrue(test_case,isequaln(loaded,results));

end

function test_tail_dependence_execution_round_trip(test_case)

    configuration = install_tail_dependence_dataset(test_case,false);
    dataset = test_case.TestData.Dataset;
    settings = configuration.Measures.TailDependence;
    rng_before = rng();
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),rng_before);
    assertEqual(test_case,fieldnames(results),{'TailDependence'});
    verifyTrue(test_case,isfile(fullfile(directory,'tail_dependence.mat')));
    result = results.TailDependence;
    verifyEqual(test_case,result.EffectiveTailWindowLength,42);

    % Compare the scheduled pair calculations with the full matrix estimator.
    returns = dataset.Returns;
    returns(46:end,3) = NaN;
    [chi,~] = asymptotic_tail_dependence(returns,'L',settings.WindowLength,settings.TailFraction,settings.InitialSamplePenalty);
    [achi,adr] = chi_metrics(chi);
    verifyTrue(test_case,isequaln(result.AverageChi,achi));
    verifyTrue(test_case,isequaln(result.AsymptoticDependenceRate,adr));

    % Independently reconstruct the legacy firm tasks, including distress
    % masking and the seed/substream used by each task.
    previous_stream = RandStream.getGlobalStream();
    cleanup_stream = onCleanup(@()RandStream.setGlobalStream(previous_stream));
    expected = NaN(48,3);
    for i = 1:3
        stream = RandStream('Threefry','Seed',configuration.Execution.RandomSeed);
        stream.Substream = i;
        RandStream.setGlobalStream(stream);
        offset = 48;
        if (i == 3)
            offset = 45;
        end
        y = extract_rolling_windows(returns(1:offset,i),settings.WindowLength);
        x = extract_rolling_windows(returns(1:offset,[1:i-1 i+1:3]),settings.WindowLength);
        for j = 1:offset
            predictors = x{j};
            predictors(isnan(predictors)) = 0;
            [~,lambda] = lasso_quantile_regression(y{j},predictors,settings.FRMQuantile,settings.FRMMaxSteps);
            expected(j,i) = abs(lambda);
        end
    end
    clear cleanup_stream;
    verifyTrue(test_case,isequaln(result.FRMLambdas,expected));
    verifyTrue(test_case,isequaln(result.FinancialRiskMeter,mean(expected,2,'omitnan')));
    verifyTrue(test_case,all(isnan(result.FRMLambdas(46:end,3))));
    verifyEqual(test_case,load_dataset(configuration.Dataset),dataset);
    verifyEqual(test_case,read_bytes(fullfile(directory,'dataset.mat')),read_bytes(configuration.Dataset));
    verifyEqual(test_case,read_bytes(fullfile(directory,'configuration.json')),read_bytes(test_case.TestData.Path));
    delete(configuration.Dataset);
    delete(test_case.TestData.Path);
    [manifest,archived_dataset,archived_configuration,loaded] = load_execution(test_case.TestData.Root,"latest",configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.ExpectedFamilies,"tail_dependence");
    verifyEqual(test_case,manifest.CompletedFamilies,"tail_dependence");
    verifyEqual(test_case,manifest.Status,"completed");
    verifyEqual(test_case,archived_dataset,dataset);
    verifyEqual(test_case,archived_configuration,configuration);
    verifyTrue(test_case,isequaln(loaded,results));

    original_result = result;
    result.FRMLambdas(end,3) = 0;
    save(fullfile(directory,'tail_dependence.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidTailDependenceResult');
    result = original_result;
    result.EffectiveTailWindowLength = 21;
    save(fullfile(directory,'tail_dependence.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidTailDependenceResult');

end

function test_tail_dependence_distress_alignment(test_case)

    install_tail_dependence_dataset(test_case,false);
    returns = test_case.TestData.Dataset.Returns;
    [chi,chi_bar] = asymptotic_tail_dependence(returns,'L',21,0.1,0.5);
    returns(46:end,3) = NaN;
    [masked,masked_bar] = asymptotic_tail_dependence(returns,'L',21,0.1,0.5);

    % A missing observation must not invalidate earlier date pages.
    verifyTrue(test_case,isequaln(masked(:,:,1:45),chi(:,:,1:45)));
    verifyTrue(test_case,isequaln(masked_bar(:,:,1:45),chi_bar(:,:,1:45)));
    verifyTrue(test_case,all(isnan(masked(3,:,46:end)),'all'));
    verifyTrue(test_case,all(isnan(masked(:,3,46:end)),'all'));
    verifyTrue(test_case,all(isnan(masked_bar(3,:,46:end)),'all'));
    verifyTrue(test_case,all(isnan(masked_bar(:,3,46:end)),'all'));
    verifyTrue(test_case,isequaln(masked(1:2,1:2,:),chi(1:2,1:2,:)));
    verifyTrue(test_case,isequaln(masked_bar(1:2,1:2,:),chi_bar(1:2,1:2,:)));

end

function test_tail_dependence_workspace_only(test_case)

    install_tail_dependence_dataset(test_case,true);
    raw = test_case.TestData.Raw;
    raw.output.save = false;
    configuration = write_configuration(test_case,raw);
    rng_before = rng();
    [first,directory] = execute(test_case,configuration);
    [second,second_directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),rng_before);
    verifyEqual(test_case,directory,"");
    verifyEqual(test_case,second_directory,"");
    verifyEqual(test_case,fieldnames(first),{'TailDependence'});
    verifyTrue(test_case,isequaln(first.TailDependence.FRMLambdas,second.TailDependence.FRMLambdas));
    verifyTrue(test_case,isequaln(first.TailDependence.FinancialRiskMeter,second.TailDependence.FinancialRiskMeter));
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function test_tail_dependence_invalid_dataset(test_case)

    configuration = install_tail_dependence_dataset(test_case,false);
    dataset = test_case.TestData.Dataset;
    dataset.Returns(10,1) = NaN;
    verifyError(test_case,@()run_tail_dependence(dataset,configuration,[]),'SystemicRisk:InvalidTailDependenceDataset');
    dataset = test_case.TestData.Dataset;
    dataset.DefaultDates(3) = dataset.Dates(22);
    verifyError(test_case,@()run_tail_dependence(dataset,configuration,[]),'SystemicRisk:InvalidTailDependenceDataset');
    dataset = test_case.TestData.Dataset;
    configuration.Measures.TailDependence.WindowLength = 24;
    verifyError(test_case,@()run_tail_dependence(dataset,configuration,[]),'SystemicRisk:InvalidTailDependenceDataset');

end

function test_tail_dependence_multi_family_execution(test_case)

    install_tail_dependence_dataset(test_case,false);
    raw = test_case.TestData.Raw;
    raw.measures.connectedness.enabled = true;
    raw.measures.connectedness.analyze = false;
    raw.measures.connectedness.window_length = 21;
    raw.measures.spillover.enabled = true;
    raw.measures.spillover.analyze = false;
    raw.measures.spillover.window_length = 21;
    raw.measures.spillover.var_lags = 1;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Connectedness';'Spillover';'TailDependence'});
    verifyEqual(test_case,results.Connectedness.ExecutionSerial,results.TailDependence.ExecutionSerial);
    verifyEqual(test_case,results.Spillover.ExecutionSerial,results.TailDependence.ExecutionSerial);
    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.ExpectedFamilies,["connectedness","spillover","tail_dependence"]);
    verifyEqual(test_case,manifest.CompletedFamilies,manifest.ExpectedFamilies);
    verifyTrue(test_case,isequaln(loaded,results));

end

function test_cross_quantilogram_execution_round_trip(test_case)

    configuration = install_cross_quantilogram_dataset(test_case,true,"stationary_bootstrap");
    dataset = test_case.TestData.Dataset;
    settings = configuration.Measures.CrossQuantilogram;
    before = rng();
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),before);
    assertEqual(test_case,fieldnames(results),{'CrossQuantilogram'});
    result = results.CrossQuantilogram;
    verifyEqual(test_case,result.ObservationIndices,{(1:120).';(1:120).';(1:95).'});
    verifySize(test_case,result.CQFullFrom,[10 3 3]);
    verifySize(test_case,result.CQFullTo,[10 3 3]);
    verifySize(test_case,result.CQPartialFrom,[10 3 3]);
    verifySize(test_case,result.CQPartialTo,[10 3 3]);

    previous_stream = RandStream.getGlobalStream();
    cleanup_stream = onCleanup(@()RandStream.setGlobalStream(previous_stream));
    stream = RandStream('Threefry','Seed',configuration.Execution.RandomSeed);
    stream.Substream = 1;
    RandStream.setGlobalStream(stream);
    [cq,ci] = cross_quantilograms_sb([dataset.Returns(:,1) dataset.IndexReturns],settings.Quantile,1,settings.SignificanceLevelSB,settings.BootstrapIterations);
    verifyTrue(test_case,isequaln(reshape(result.CQFullFrom(1,1,:),1,3),[cq ci]));
    [cq,ci] = cross_quantilograms_sb([dataset.IndexReturns dataset.Returns(:,1)],settings.Quantile,1,settings.SignificanceLevelSB,settings.BootstrapIterations);
    verifyTrue(test_case,isequaln(reshape(result.CQFullTo(1,1,:),1,3),[cq ci]));
    clear cleanup_stream;

    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.CompletedFamilies,"cross_quantilogram");
    verifyTrue(test_case,isequaln(loaded,results));
    verifyTrue(test_case,isfile(fullfile(directory,'cross_quantilogram.mat')));

    result.ObservationIndices{3}(end) = 96;
    save(fullfile(directory,'cross_quantilogram.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidCrossQuantilogramResult');

end

function test_cross_quantilogram_workspace_only(test_case)

    install_cross_quantilogram_dataset(test_case,false,"stationary_bootstrap");
    raw = test_case.TestData.Raw;
    raw.output.save = false;
    configuration = write_configuration(test_case,raw);
    [first,directory] = execute(test_case,configuration);
    [second,~] = execute(test_case,configuration);
    verifyEqual(test_case,directory,"");
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));
    verifyFalse(test_case,isfield(first.CrossQuantilogram,'CQPartialFrom'));
    verifyFalse(test_case,isfield(first.CrossQuantilogram,'CQPartialTo'));
    verifyTrue(test_case,isequaln(first.CrossQuantilogram.CQFullFrom,second.CrossQuantilogram.CQFullFrom));
    verifyTrue(test_case,isequaln(first.CrossQuantilogram.CQFullTo,second.CrossQuantilogram.CQFullTo));

end

function test_cross_quantilogram_self_normalization(test_case)

    configuration = install_cross_quantilogram_dataset(test_case,true,"self_normalization");
    dataset = test_case.TestData.Dataset;
    settings = configuration.Measures.CrossQuantilogram;
    [results,~] = execute(test_case,configuration);
    result = results.CrossQuantilogram;
    [cq,ci] = cross_quantilograms_sn([dataset.Returns(:,1) dataset.IndexReturns dataset.StateVariables],settings.Quantile,10,settings.SignificanceLevelSN,0);
    verifyTrue(test_case,isequaln(reshape(result.CQPartialFrom(10,1,:),1,3),[cq ci]));
    verifyTrue(test_case,isfinite(cq));
    verifySize(test_case,result.CQPartialTo,[10 3 3]);

end

function test_cross_quantilogram_invalid_dataset(test_case)

    configuration = install_cross_quantilogram_dataset(test_case,false,"stationary_bootstrap");
    dataset = test_case.TestData.Dataset;
    verifyError(test_case,@()run_cross_quantilogram(rmfield(dataset,{'IndexReturns','IndexName'}),configuration,[]),'SystemicRisk:InvalidCrossQuantilogramDataset');
    dataset.Returns(3,1) = NaN;
    verifyError(test_case,@()run_cross_quantilogram(dataset,configuration,[]),'SystemicRisk:InvalidCrossQuantilogramDataset');
    dataset = test_case.TestData.Dataset;
    dataset.DefaultDates(3) = dataset.Dates(12);
    verifyError(test_case,@()run_cross_quantilogram(dataset,configuration,[]),'SystemicRisk:InvalidCrossQuantilogramDataset');
    dataset.DefaultDates(3) = dataset.Dates(16);
    verifyError(test_case,@()run_cross_quantilogram(dataset,configuration,[]),'SystemicRisk:InvalidCrossQuantilogramDataset');

end

function test_cross_quantilogram_multi_family_execution(test_case)

    install_cross_quantilogram_dataset(test_case,false,"stationary_bootstrap");
    raw = test_case.TestData.Raw;
    raw.measures.connectedness.enabled = true;
    raw.measures.connectedness.analyze = false;
    raw.measures.connectedness.window_length = 21;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Connectedness';'CrossQuantilogram'});
    verifyEqual(test_case,results.Connectedness.ExecutionSerial,results.CrossQuantilogram.ExecutionSerial);
    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.ExpectedFamilies,["connectedness","cross_quantilogram"]);
    verifyEqual(test_case,manifest.CompletedFamilies,manifest.ExpectedFamilies);
    verifyTrue(test_case,isequaln(loaded,results));

end

function test_regime_switching_execution_round_trip(test_case)

    configuration = install_regime_switching_dataset(test_case,[true true true]);
    before = rng();
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),before);
    assertEqual(test_case,fieldnames(results),{'RegimeSwitching'});
    result = results.RegimeSwitching;
    verifyEqual(test_case,result.StateCounts,[2 3 4]);
    verifyEqual(test_case,result.ObservationIndices,{(1:180).';(1:180).';(1:145).'});
    verifySize(test_case,result.AverageProbabilities,[180 3]);
    verifySize(test_case,result.JointProbabilities,[180 3]);

    for j = 1:3
        k = result.StateCounts(j);
        high = NaN(180,3);

        for i = 1:3
            verifySize(test_case,result.MeanParams{j,i},[1 k]);
            verifySize(test_case,result.VarianceParams{j,i},[1 k]);
            verifySize(test_case,result.TransitionMatrices{j,i},[k k]);
            verifySize(test_case,result.SmoothedProbabilities{j,i},[180 k]);
            verifySize(test_case,result.Durations{j,i},[1 k]);
            verifySize(test_case,result.ConditionalMeans{j,i},[180 1]);
            verifySize(test_case,result.ConditionalVariances{j,i},[180 1]);
            mu = result.MeanParams{j,i};
            s2 = result.VarianceParams{j,i};
            expected_cs2 = mean(s2 + (mu - mean(mu)).^2);
            verifyEqual(test_case,result.ConditionalVariances{j,i}(1),expected_cs2,'AbsTol',1e-12);
            verifyEqual(test_case,result.Durations{j,i},round(1 ./ (1 - diag(result.TransitionMatrices{j,i}).'),0));
            high(:,i) = result.SmoothedProbabilities{j,i}(:,1);

            if (k == 4)
                high(:,i) = high(:,i) + result.SmoothedProbabilities{j,i}(:,2);
            end
        end

        verifyTrue(test_case,all(isnan(result.ConditionalMeans{j,3}(146:end))));
        verifyTrue(test_case,all(isnan(result.ConditionalVariances{j,3}(146:end))));
        verifyTrue(test_case,all(isnan(result.SmoothedProbabilities{j,3}(146:end,:)),'all'));
        verifyTrue(test_case,isequaln(result.AverageProbabilities(:,j),mean(high,2,'omitnan')));
        high(isnan(high)) = 1;
        verifyTrue(test_case,isequaln(result.JointProbabilities(:,j),prod(high,2)));
    end

    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.CompletedFamilies,"regime_switching");
    verifyTrue(test_case,isequaln(loaded,results));
    verifyTrue(test_case,isfile(fullfile(directory,'regime_switching.mat')));

    result.ConditionalMeans{1,3}(146) = 0;
    save(fullfile(directory,'regime_switching.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidRegimeSwitchingResult');

end

function test_regime_switching_workspace_only(test_case)

    install_regime_switching_dataset(test_case,[true false true]);
    raw = test_case.TestData.Raw;
    raw.output.save = false;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    result = results.RegimeSwitching;
    verifyEqual(test_case,directory,"");
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));
    verifyEqual(test_case,result.StateCounts,[2 4]);
    verifySize(test_case,result.TransitionMatrices,[2 3]);
    verifySize(test_case,result.TransitionMatrices{2,1},[4 4]);
    verifySize(test_case,result.AverageProbabilities,[180 2]);
    result.StateCounts = [2 3];
    verifyError(test_case,@()validate_regime_switching_result(result,test_case.TestData.Dataset,configuration.Measures.RegimeSwitching),'SystemicRisk:InvalidRegimeSwitchingResult');

end

function test_regime_switching_invalid_dataset(test_case)

    configuration = install_regime_switching_dataset(test_case,[true false false]);
    dataset = test_case.TestData.Dataset;
    dataset.Returns(3,1) = NaN;
    verifyError(test_case,@()run_regime_switching(dataset,configuration,[]),'SystemicRisk:InvalidRegimeSwitchingDataset');
    dataset = test_case.TestData.Dataset;
    dataset.DefaultDates(1) = dataset.Dates(2);
    verifyError(test_case,@()run_regime_switching(dataset,configuration,[]),'SystemicRisk:InvalidRegimeSwitchingDataset');
    dataset = test_case.TestData.Dataset;
    dataset.Returns(:,1) = 0;
    verifyError(test_case,@()run_regime_switching(dataset,configuration,[]),'SystemicRisk:InvalidRegimeSwitchingDataset');
    configuration.Measures.RegimeSwitching.TwoStates = false;
    verifyError(test_case,@()run_regime_switching(test_case.TestData.Dataset,configuration,[]),'SystemicRisk:InvalidRegimeSwitchingDataset');

end

function test_regime_switching_multi_family_execution(test_case)

    install_regime_switching_dataset(test_case,[true false false]);
    raw = test_case.TestData.Raw;
    raw.measures.connectedness.enabled = true;
    raw.measures.connectedness.analyze = false;
    raw.measures.connectedness.window_length = 21;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Connectedness';'RegimeSwitching'});
    verifyEqual(test_case,results.Connectedness.ExecutionSerial,results.RegimeSwitching.ExecutionSerial);
    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.ExpectedFamilies,["connectedness","regime_switching"]);
    verifyEqual(test_case,manifest.CompletedFamilies,manifest.ExpectedFamilies);
    verifyTrue(test_case,isequaln(loaded,results));

end

function test_bubbles_detection_execution_round_trip(test_case)

    configuration = install_bubbles_detection_dataset(test_case);
    before = rng();
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),before);
    assertEqual(test_case,fieldnames(results),{'BubblesDetection'});
    result = results.BubblesDetection;
    verifyEqual(test_case,result.ObservationIndices,{(1:30).';(1:30).';(1:24).'});
    verifySize(test_case,result.BSADFS,[30 3]);
    verifySize(test_case,result.CVS,[30 3]);
    verifySize(test_case,result.Breakdowns,[1 3]);
    verifyTrue(test_case,all(isnan(result.BUB(25:end,3))));
    verifyTrue(test_case,all(isnan(result.BMPH(25:end,3))));
    verifyTrue(test_case,all(isnan(result.BRPH(25:end,3))));
    caps = test_case.TestData.Dataset.Capitalizations;
    caps(25:end,3) = NaN;
    expected = sum(result.BUB .* caps,2,'omitnan');
    verifyEqual(test_case,result.BubbleCapitalization,expected);
    verifyEqual(test_case,result.BubbleCapitalizationFraction,expected ./ sum(caps,2,'omitnan'));
    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.CompletedFamilies,"bubbles_detection");
    verifyTrue(test_case,isequaln(loaded,results));
    verifyTrue(test_case,isfile(fullfile(directory,'bubbles_detection.mat')));

    result.BUB(25,3) = 0;
    save(fullfile(directory,'bubbles_detection.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidBubblesDetectionResult');

end

function test_bubbles_detection_workspace_only(test_case)

    install_bubbles_detection_dataset(test_case);
    raw = test_case.TestData.Raw;
    raw.output.save = false;
    configuration = write_configuration(test_case,raw);
    before = rng();
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),before);
    verifyEqual(test_case,directory,"");
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));
    [repeat,stopped] = run_bubbles_detection(test_case.TestData.Dataset,configuration,[]);
    verifyFalse(test_case,stopped);
    result = results.BubblesDetection;
    fields = fieldnames(repeat);

    for i = 1:numel(fields)
        verifyTrue(test_case,isequaln(result.(fields{i}),repeat.(fields{i})));
    end

end

function test_bubbles_detection_finite_sample(test_case)

    configuration = install_bubbles_detection_dataset(test_case);
    configuration.Measures.BubblesDetection.CVMethod = "finite_sample";
    configuration.Measures.BubblesDetection.MinBubbleDuration = "auto";
    dataset = test_case.TestData.Dataset;
    dataset.Dates = dataset.Dates(1:12);
    dataset.Returns = dataset.Returns(1:12,:);
    dataset.Prices = dataset.Prices(1:12,:);
    dataset.Capitalizations = dataset.Capitalizations(1:12,:);
    dataset.DefaultDates = NaT(1,3);
    [result,stopped] = run_bubbles_detection(dataset,configuration,[]);
    verifyFalse(test_case,stopped);
    verifySize(test_case,result.BSADFS,[12 3]);
    verifySize(test_case,result.CVS,[12 3]);
    verifyTrue(test_case,all(isnan(result.CVS(1:5,:)),'all'));
    verifyTrue(test_case,all(isfinite(result.CVS(6:end,:)),'all'));

end

function test_bubbles_detection_invalid_dataset(test_case)

    configuration = install_bubbles_detection_dataset(test_case);
    dataset = rmfield(test_case.TestData.Dataset,'Prices');
    verifyError(test_case,@()run_bubbles_detection(dataset,configuration,[]),'SystemicRisk:InvalidBubblesDetectionDataset');
    dataset = rmfield(test_case.TestData.Dataset,'Capitalizations');
    verifyError(test_case,@()run_bubbles_detection(dataset,configuration,[]),'SystemicRisk:InvalidBubblesDetectionDataset');
    dataset = test_case.TestData.Dataset;
    dataset.Prices(1,1) = NaN;
    verifyError(test_case,@()run_bubbles_detection(dataset,configuration,[]),'SystemicRisk:InvalidBubblesDetectionDataset');
    dataset = test_case.TestData.Dataset;
    dataset.DefaultDates(1) = dataset.Dates(5);
    verifyError(test_case,@()run_bubbles_detection(dataset,configuration,[]),'SystemicRisk:InvalidBubblesDetectionDataset');
    configuration.Measures.BubblesDetection.MaxLag = 10;
    verifyError(test_case,@()run_bubbles_detection(test_case.TestData.Dataset,configuration,[]),'SystemicRisk:InvalidBubblesDetectionDataset');

end

function test_bubbles_detection_multi_family_execution(test_case)

    install_bubbles_detection_dataset(test_case);
    raw = test_case.TestData.Raw;
    raw.measures.connectedness.enabled = true;
    raw.measures.connectedness.analyze = false;
    raw.measures.connectedness.window_length = 21;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Connectedness';'BubblesDetection'});
    verifyEqual(test_case,results.Connectedness.ExecutionSerial,results.BubblesDetection.ExecutionSerial);
    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.CompletedFamilies,["connectedness","bubbles_detection"]);
    verifyTrue(test_case,isequaln(loaded,results));

end

function test_liquidity_execution_round_trip(test_case)

    configuration = install_liquidity_dataset(test_case,false,'baseline');
    before = rng();
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),before);
    assertEqual(test_case,fieldnames(results),{'Liquidity'});
    result = results.Liquidity;
    verifyEqual(test_case,result.ObservationIndices,{(1:102).';(1:102).';(1:95).'});
    verifyFalse(test_case,isfield(result,'ILLIQC'));
    verifyFalse(test_case,isfield(result,'ILLIQKnots'));
    fields = {'HHLR','ILLIQ','RIS','TR','VR'};
    caps = test_case.TestData.Dataset.Capitalizations;
    caps(96:end,3) = NaN;
    weights = max(0,caps ./ sum(caps,2,'omitnan'));

    for j = 1:numel(fields)
        field = fields{j};
        values = result.(field);
        verifySize(test_case,values,[102 3]);
        verifyTrue(test_case,all(isnan(values(96:end,3))));
        expected = sum(values .* weights,2,'omitnan');

        if (ismember(field,{'HHLR','ILLIQ','TR'}))
            expected = (expected - min(expected)) ./ (max(expected) - min(expected));
        end

        verifyTrue(test_case,isequaln(result.(['Average' field]),expected));
    end

    verifyTrue(test_case,all(isfinite(result.RIS(1:95,:)),'all'));
    verifyGreaterThan(test_case,min(result.RIS(1:95,:),[],'all'),0);
    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.CompletedFamilies,"liquidity");
    verifyTrue(test_case,isequaln(loaded,results));
    verifyTrue(test_case,isfile(fullfile(directory,'liquidity.mat')));

    result.RIS(96,3) = 0;
    save(fullfile(directory,'liquidity.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidLiquidityResult');

end

function test_liquidity_workspace_only(test_case)

    install_liquidity_dataset(test_case,true,'asymmetric');
    raw = test_case.TestData.Raw;
    raw.output.save = false;
    configuration = write_configuration(test_case,raw);
    before = rng();
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),before);
    verifyEqual(test_case,directory,"");
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));
    result = results.Liquidity;
    verifySize(test_case,result.ILLIQC,[102 3]);
    verifySize(test_case,result.AverageILLIQC,[102 1]);
    verifyTrue(test_case,all(isnan(result.ILLIQC(96:end,3))));
    caps = test_case.TestData.Dataset.Capitalizations;
    caps(96:end,3) = NaN;
    weights = max(0,caps ./ sum(caps,2,'omitnan'));
    expected = sum(result.ILLIQC .* weights,2,'omitnan');
    expected = (expected - min(expected)) ./ (max(expected) - min(expected));
    verifyTrue(test_case,isequaln(result.AverageILLIQC,expected));
    [repeat,stopped] = run_liquidity(test_case.TestData.Dataset,configuration,[]);
    verifyFalse(test_case,stopped);
    fields = fieldnames(repeat);

    for i = 1:numel(fields)
        verifyTrue(test_case,isequaln(result.(fields{i}),repeat.(fields{i})));
    end

    verifyEqual(test_case,rng(),before);

end

function test_liquidity_mem_variants(test_case)

    configuration = install_liquidity_dataset(test_case,true,'spline');
    dataset = test_case.TestData.Dataset;
    dataset.FirmNames = dataset.FirmNames(1:2);
    dataset.DefaultDates = dataset.DefaultDates(1:2);
    fields = {'Returns','Prices','Volumes','Capitalizations'};

    for i = 1:numel(fields)
        value = dataset.(fields{i});
        dataset.(fields{i}) = value(:,1:2);
    end

    [result,stopped] = run_liquidity(dataset,configuration,[]);
    verifyFalse(test_case,stopped);
    verifySize(test_case,result.ILLIQKnots,[1 2]);
    verifySize(test_case,result.ILLIQCKnots,[1 2]);
    verifyTrue(test_case,all(ismember(result.ILLIQKnots,2:15)));
    verifyTrue(test_case,all(ismember(result.ILLIQCKnots,2:15)));
    verifySize(test_case,result.ILLIQC,[102 2]);

    configuration.Measures.Liquidity.MEMType = "asymmetric_power";
    [result,stopped] = run_liquidity(dataset,configuration,[]);
    verifyFalse(test_case,stopped);
    verifyFalse(test_case,isfield(result,'ILLIQKnots'));
    verifySize(test_case,result.ILLIQ,[102 2]);
    verifySize(test_case,result.ILLIQC,[102 2]);

end

function test_liquidity_invalid_dataset(test_case)

    configuration = install_liquidity_dataset(test_case,false,'baseline');
    dataset = test_case.TestData.Dataset;
    fields = {'Prices','Volumes','Capitalizations'};

    for i = 1:numel(fields)
        invalid = rmfield(dataset,fields{i});
        verifyError(test_case,@()run_liquidity(invalid,configuration,[]),'SystemicRisk:InvalidLiquidityDataset');
    end

    invalid = dataset;
    invalid.DefaultDates(1) = invalid.Dates(91);
    verifyError(test_case,@()run_liquidity(invalid,configuration,[]),'SystemicRisk:InvalidLiquidityDataset');
    invalid = dataset;
    invalid.Volumes(:,1) = 0;
    verifyError(test_case,@()run_liquidity(invalid,configuration,[]),'SystemicRisk:InvalidLiquidityDataset');
    invalid = dataset;
    invalid.Prices(1,1) = NaN;
    verifyError(test_case,@()run_liquidity(invalid,configuration,[]),'SystemicRisk:InvalidLiquidityDataset');

end

function test_liquidity_multi_family_execution(test_case)

    install_liquidity_dataset(test_case,false,'baseline');
    raw = test_case.TestData.Raw;
    raw.measures.connectedness.enabled = true;
    raw.measures.connectedness.analyze = false;
    raw.measures.connectedness.window_length = 21;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Connectedness';'Liquidity'});
    verifyEqual(test_case,results.Connectedness.ExecutionSerial,results.Liquidity.ExecutionSerial);
    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.CompletedFamilies,["connectedness","liquidity"]);
    verifyTrue(test_case,isequaln(loaded,results));

end

function test_bubbles_detection_breakdown_durations(test_case)

    configuration = install_bubbles_detection_dataset(test_case);
    [results,~] = execute(test_case,configuration);
    result = results.BubblesDetection;
    indices = result.ObservationIndices{1};
    result.BUB(indices,1) = 0;
    result.BMPH(indices,1) = 0;
    result.BRPH(indices,1) = 0;
    result.BUB(10:15,1) = 1;
    result.BMPH(10:13,1) = 1;
    result.BRPH(14:15,1) = 1;
    result.Breakdowns{1} = [10 13 15 6 4 2];
    dataset = test_case.TestData.Dataset;
    caps = dataset.Capitalizations;
    caps(25:end,3) = NaN;
    result.BubbleCapitalization = sum(result.BUB .* caps,2,'omitnan');
    result.BubbleCapitalizationFraction = result.BubbleCapitalization ./ sum(caps,2,'omitnan');
    validate_bubbles_detection_result(result,dataset,configuration.Measures.BubblesDetection);
    result.Breakdowns{1} = [10 13 15 6 3 3];
    verifyError(test_case,@()validate_bubbles_detection_result(result,dataset,configuration.Measures.BubblesDetection),'SystemicRisk:InvalidBubblesDetectionResult');

end

function test_cross_sectional_execution_round_trip(test_case)

    configuration = install_cross_sectional_dataset(test_case,true);
    before = rng();
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),before);
    assertEqual(test_case,fieldnames(results),{'CrossSectional'});
    result = results.CrossSectional;
    verifyEqual(test_case,result.ObservationIndices,{(1:180).';(1:180).';(1:160).'});
    verifySize(test_case,result.RankingConcordance,[9 9]);
    verifySize(test_case,result.RankingStability,[1 9]);
    verifySize(test_case,result.CAViaRIRFM,[3 1]);
    verifySize(test_case,result.CAViaRIRMF,[3 1]);
    dataset = test_case.TestData.Dataset;
    settings = configuration.Measures.CrossSectional;
    lb = dataset.Liabilities;
    sa = dataset.SeparateAccounts;
    lb(161:end,3) = NaN;
    sa(161:end,3) = NaN;
    expected = lb - ((1 - settings.SeparateAccountsFraction) .* sa);
    verifyTrue(test_case,isequaln(result.TargetLiabilities,expected));
    dates = datenum(dataset.Dates); %#ok<DATNM>
    expected = forward_roll_data(lb,dates,settings.LiabilityRollMonths) - ((1 - settings.SeparateAccountsFraction) .* forward_roll_data(sa,dates,settings.LiabilityRollMonths));
    verifyTrue(test_case,isequaln(result.TargetLiabilitiesRolled,expected));
    caps = dataset.Capitalizations;
    caps(161:end,3) = NaN;
    weights = max(0,caps ./ repmat(sum(caps,2,'omitnan'),1,3));
    measures = {'Beta','VaR','ES','CAViaR','CoVaR','DeltaCoVaR','MES','SES','SRISK'};

    for j = 1:numel(measures)
        field = measures{j};
        values = result.(field);
        verifySize(test_case,values,[180 3]);
        verifyTrue(test_case,all(isnan(values(161:end,3))));
        verifyTrue(test_case,isequaln(result.(['Average' field]),sum(values .* weights,2,'omitnan')));
    end

    for i = 1:3
        verifySize(test_case,result.CAViaRIRFM{i},[200 3]);
        verifySize(test_case,result.CAViaRIRMF{i},[200 3]);
    end

    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.CompletedFamilies,"cross_sectional");
    verifyTrue(test_case,isequaln(loaded,results));
    verifyTrue(test_case,isfile(fullfile(directory,'cross_sectional.mat')));
    result.Beta(161,3) = 0;
    save(fullfile(directory,'cross_sectional.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidCrossSectionalResult');

end

function test_cross_sectional_invalid_dataset(test_case)

    configuration = install_cross_sectional_dataset(test_case,false);
    dataset = test_case.TestData.Dataset;
    missing = rmfield(dataset,'IndexReturns');
    verifyError(test_case,@()run_cross_sectional(missing,configuration,[]),'SystemicRisk:InvalidCrossSectionalDataset');
    missing = rmfield(dataset,'Liabilities');
    verifyError(test_case,@()run_cross_sectional(missing,configuration,[]),'SystemicRisk:InvalidCrossSectionalDataset');
    dataset.DefaultDates(1) = dataset.Dates(4);
    verifyError(test_case,@()run_cross_sectional(dataset,configuration,[]),'SystemicRisk:InvalidCrossSectionalDataset');
    dataset = test_case.TestData.Dataset;
    dataset.Capitalizations(1,1) = 0;
    verifyError(test_case,@()run_cross_sectional(dataset,configuration,[]),'SystemicRisk:InvalidCrossSectionalDataset');

end

function test_cross_sectional_multi_family_execution(test_case)

    install_cross_sectional_dataset(test_case,false);
    raw = test_case.TestData.Raw;
    raw.measures.connectedness.enabled = true;
    raw.measures.connectedness.analyze = false;
    raw.measures.connectedness.window_length = 21;
    raw.output.save = false;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Connectedness';'CrossSectional'});
    verifyEqual(test_case,results.Connectedness.ExecutionSerial,results.CrossSectional.ExecutionSerial);
    expected = test_case.TestData.Dataset.Liabilities;
    expected(161:end,3) = NaN;
    verifyTrue(test_case,isequaln(results.CrossSectional.TargetLiabilities,expected));
    verifyEqual(test_case,directory,"");
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function test_cross_entropy_orthant_dimensions(test_case)

    pods = [0.07; 0.12; 0.20];
    g = dec2bin(0:7,3) - '0';
    p = prod(g .* pods.' + (1 - g) .* (1 - pods.'),2);
    [jpod,fsi,pce,dide,si,sv,cojpods] = cross_entropy_metrics(pods,g,p);
    verifyEqual(test_case,jpod,prod(pods),'AbsTol',1e-12);
    verifyEqual(test_case,fsi,sum(pods) / (1 - p(1)),'AbsTol',1e-12);
    verifyEqual(test_case,pce,sum(p(sum(g,2) >= 2)) / (1 - p(1)),'AbsTol',1e-12);
    verifyEqual(test_case,diag(dide),ones(3,1));
    verifySize(test_case,dide,[3 3]);
    verifyEqual(test_case,numel(si),3);
    verifyEqual(test_case,numel(sv),3);
    verifyEqual(test_case,cojpods,(jpod ./ pods).','AbsTol',1e-12);

end

function test_cross_entropy_execution_round_trip(test_case)

    configuration = install_cross_entropy_dataset(test_case,'firms','exponential','normal');
    before = rng();
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),before);
    assertEqual(test_case,fieldnames(results),{'CrossEntropy'});
    result = results.CrossEntropy;
    verifyEqual(test_case,result.PortfolioMembership,{repmat(1:3,24,1)});
    verifyEqual(test_case,result.ObservationIndices,extract_rolling_windows((1:24).',21));
    verifySize(test_case,result.JPoD,[24 1]);
    verifySize(test_case,result.DiDe,[24 1]);
    verifyTrue(test_case,isequaln(result.AverageDiDe,sum(cat(3,result.DiDe{:}),3) ./ 24));
    verifySize(test_case,result.SI,[24 3]);
    verifySize(test_case,result.SV,[24 3]);
    verifyTrue(test_case,any(isfinite(result.JPoD)));
    verifyTrue(test_case,all(isnan(result.CoJPoDs(19:end,3))));

    for i = 19:24
        verifyTrue(test_case,all(isnan(result.DiDe{i}(3,:))));
        verifyTrue(test_case,all(isnan(result.DiDe{i}(:,3))));
    end

    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.CompletedFamilies,"cross_entropy");
    verifyTrue(test_case,isequaln(loaded,results));
    verifyTrue(test_case,isfile(fullfile(directory,'cross_entropy.mat')));
    result.PortfolioMembership{1}(1,1) = 2;
    save(fullfile(directory,'cross_entropy.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidCrossEntropyResult');

end

function test_cross_entropy_grouped_execution(test_case)

    configuration = install_cross_entropy_dataset(test_case,'groups','equal','normal');
    dataset = test_case.TestData.Dataset;
    [result,stopped] = run_cross_entropy(dataset,configuration,[]);
    verifyFalse(test_case,stopped);
    verifySize(test_case,result.SI,[24 2]);
    verifyEqual(test_case,result.PortfolioMembership,{repmat(1:2,24,1)});
    verifyTrue(test_case,any(isfinite(result.JPoD)));

    % Independently construct the same two groups in canonical membership order.
    grouped = dataset;
    grouped.FirmNames = ["GA","GB"];
    grouped.Returns = [mean(distress_data(dataset.Returns(:,[1 3]),[NaN 19]),2,'omitnan') dataset.Returns(:,2)];
    grouped.CDS = [mean(distress_data(dataset.CDS(:,[1 3]),[NaN 19]),2,'omitnan') dataset.CDS(:,2)];
    grouped.DefaultDates = NaT(1,2);
    grouped = rmfield(grouped,'Groups');
    configuration.Measures.CrossEntropy.EntityType = "firms";
    [expected,stopped] = run_cross_entropy(grouped,configuration,[]);
    verifyFalse(test_case,stopped);
    verifyTrue(test_case,isequaln(result,expected));

end

function test_cross_entropy_reduced_portfolios(test_case)

    configuration = install_cross_entropy_dataset(test_case,'firms','equal','normal');
    dataset = test_case.TestData.Dataset;
    dataset = rmfield(dataset,'Groups');
    dataset.FirmNames = "Firm" + string(1:11);
    dataset.Returns = zeros(24,11);
    dataset.CDS = repmat((1:11) .* 0.001,24,1);
    dataset.DefaultDates = NaT(1,11);
    dataset.Capitalizations = repmat(11:-1:1,24,1);
    dataset.Liabilities = repmat(1:11,24,1);
    dataset.Currency = "USD";
    [result,stopped] = run_cross_entropy(dataset,configuration,[]);
    verifyFalse(test_case,stopped);
    verifySize(test_case,result.PortfolioMembership,[4 1]);
    verifyEqual(test_case,result.PortfolioMembership{1},repmat([11 10 9 3 2 1],24,1));
    verifyEqual(test_case,result.PortfolioMembership{3},repmat([1 2 3 9 10 11],24,1));
    verifyEqual(test_case,result.PortfolioMembership{4},result.PortfolioMembership{1});
    verifySize(test_case,result.SV,[24 6]);
    verifyTrue(test_case,all(isnan(result.JPoD)));

    % Six distinct eligible entities are required for every reduced portfolio.
    dataset.CDS(:,1:6) = NaN;
    [result,stopped] = run_cross_entropy(dataset,configuration,[]);
    verifyFalse(test_case,stopped);
    verifyTrue(test_case,all(isnan(result.PortfolioMembership{1}),'all'));
    verifyTrue(test_case,all(isnan(result.JPoD)));

    % No optional ranking criteria: keep the two mandatory portfolio rows.
    dataset = rmfield(dataset,{'Capitalizations','Liabilities'});
    [result,stopped] = run_cross_entropy(dataset,configuration,[]);
    verifyFalse(test_case,stopped);
    verifySize(test_case,result.PortfolioMembership,[2 1]);

end

function test_cross_entropy_invalid_dataset(test_case)

    configuration = install_cross_entropy_dataset(test_case,'groups','equal','normal');
    dataset = test_case.TestData.Dataset;
    verifyError(test_case,@()run_cross_entropy(rmfield(dataset,'CDS'),configuration,[]),'SystemicRisk:InvalidCrossEntropyDataset');
    verifyError(test_case,@()run_cross_entropy(rmfield(dataset,'Groups'),configuration,[]),'SystemicRisk:InvalidCrossEntropyDataset');
    dataset.CDS(:,1) = 2 .* configuration.Measures.CrossEntropy.RecoveryRate;
    verifyError(test_case,@()run_cross_entropy(dataset,configuration,[]),'SystemicRisk:InvalidCrossEntropyDataset');
    dataset = test_case.TestData.Dataset;
    configuration.Measures.CrossEntropy.WindowLength = size(dataset.Returns,1);
    verifyError(test_case,@()run_cross_entropy(dataset,configuration,[]),'SystemicRisk:InvalidCrossEntropyDataset');

end

function test_cross_entropy_multi_family_execution(test_case)

    install_cross_entropy_dataset(test_case,'firms','equal','normal');
    raw = test_case.TestData.Raw;
    raw.measures.connectedness.enabled = true;
    raw.measures.connectedness.analyze = false;
    raw.measures.connectedness.window_length = 21;
    raw.output.save = false;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Connectedness';'CrossEntropy'});
    verifyEqual(test_case,results.Connectedness.ExecutionSerial,results.CrossEntropy.ExecutionSerial);
    verifyEqual(test_case,directory,"");
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function test_default_execution_round_trip(test_case)

    configuration = install_default_dataset(test_case);
    before = rng();
    [results,directory] = execute(test_case,configuration);
    verifyEqual(test_case,rng(),before);
    assertEqual(test_case,fieldnames(results),{'Default'});
    result = results.Default;
    verifySize(test_case,result.D2D,[24 4]);
    verifySize(test_case,result.D2C,[24 4]);
    verifySize(test_case,result.SCCACL,[24 4]);
    verifySize(test_case,result.DIP,[24 1]);
    verifySize(test_case,result.RankingConcordance,[4 4]);
    verifySize(test_case,result.RankingStability,[1 4]);
    verifyEqual(test_case,result.FirmObservationIndices{4},(1:20).');
    verifyEqual(test_case,result.SCCAObservationIndices{4},(1:18).');
    verifyTrue(test_case,all(isnan(result.D2D(21:end,4))));
    verifyTrue(test_case,all(isnan(result.SCCAEL(19:end,4))));
    verifyTrue(test_case,all(isfinite(result.D2D(1:20,4))));
    verifyEqual(test_case,result.SCCAQuantiles,0.99);
    verifyEqual(test_case,result.ObservationIndices,extract_rolling_windows((1:24).',21));
    verifyTrue(test_case,any(isfinite(result.DIP)));
    verifyTrue(test_case,any(isfinite(result.SCCAJES)));

    [manifest,~,~,loaded] = load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory);
    verifyEqual(test_case,manifest.CompletedFamilies,"default");
    verifyTrue(test_case,isequaln(loaded,results));
    verifyTrue(test_case,isfile(fullfile(directory,'default.mat')));
    result.SCCAObservationIndices{4} = (1:20).';
    save(fullfile(directory,'default.mat'),'result');
    verifyError(test_case,@()load_execution(test_case.TestData.Root,directory,configuration.Output.OutputDirectory),'SystemicRisk:InvalidDefaultResult');

end

function test_default_invalid_dataset(test_case)

    configuration = install_default_dataset(test_case);
    dataset = test_case.TestData.Dataset;
    verifyError(test_case,@()run_default(rmfield(dataset,'RiskFreeRate'),configuration,[]),'SystemicRisk:InvalidDefaultDataset');
    verifyError(test_case,@()run_default(rmfield(dataset,'CDS'),configuration,[]),'SystemicRisk:InvalidDefaultDataset');
    configuration.Measures.Default.SystematicFactors = 5;
    verifyError(test_case,@()run_default(dataset,configuration,[]),'SystemicRisk:InvalidDefaultDataset');
    configuration.Measures.Default.SystematicFactors = 2;
    configuration.Measures.Default.LongShortLiabilitiesRatio = {2,3};
    verifyError(test_case,@()run_default(dataset,configuration,[]),'SystemicRisk:InvalidDefaultDataset');
    configuration.Measures.Default.LongShortLiabilitiesRatio = 3;
    dataset.InsolvencyDates(1) = dataset.Dates(5);
    verifyError(test_case,@()run_default(dataset,configuration,[]),'SystemicRisk:InvalidDefaultDataset');

end

function test_default_workspace_only(test_case)

    install_default_dataset(test_case);
    raw = test_case.TestData.Raw;
    raw.output.save = false;
    raw.measures.connectedness.enabled = true;
    raw.measures.connectedness.analyze = false;
    raw.measures.connectedness.window_length = 21;
    configuration = write_configuration(test_case,raw);
    [results,directory] = execute(test_case,configuration);
    assertEqual(test_case,fieldnames(results),{'Connectedness';'Default'});
    verifyEqual(test_case,results.Connectedness.ExecutionSerial,results.Default.ExecutionSerial);
    verifyEqual(test_case,results.Default.ST,repmat(0.25,1,4));
    verifyEqual(test_case,directory,"");
    verifyFalse(test_case,isfolder(configuration.Output.OutputDirectory));

end

function [results,directory] = execute(test_case,configuration)

    [results,directory] = execute_measures(configuration,test_case.TestData.Dataset,test_case.TestData.Root,test_case.TestData.Path);

end

function configuration = write_configuration(test_case,raw)

    file_id = fopen(test_case.TestData.Path,'wb');
    assert(file_id ~= -1);
    cleanup = onCleanup(@()fclose(file_id));
    fwrite(file_id,unicode2native(jsonencode(raw),'UTF-8'),'uint8');
    clear cleanup;
    configuration = load_configuration(test_case.TestData.Root,test_case.TestData.Path);

end

function bytes = read_bytes(path)

    file_id = fopen(path,'rb');
    assert(file_id ~= -1);
    cleanup = onCleanup(@()fclose(file_id));
    bytes = fread(file_id,Inf,'*uint8');

end

function [configuration,result] = install_component_fixture(test_case,stopped)

    root = test_case.TestData.Root;
    raw = test_case.TestData.Raw;
    raw.measures.component.window_length = 21;
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);
    dataset = test_case.TestData.Dataset;
    t = 22;
    n = 3;
    dataset.Dates = datetime(2020,1,(1:t).');
    dataset.Returns = zeros(t,n);
    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

    result = struct();
    result.TailProbability = 1 - configuration.Measures.Component.CATFINConfidenceLevel;
    result.AbsorptionRatio = zeros(t,1);
    result.CATFIN = zeros(t,1);
    result.CorrelationSurprise = zeros(t,1);
    result.TurbulenceIndex = zeros(t,1);
    result.CATFINReturns = zeros(t,1);
    result.CATFINVaRs = zeros(t,4);
    result.CATFINFirstCoefficients = [1 0 0 0];
    result.CATFINFirstExplained = 100;
    result.CATFINPCAIndices = 1:4;
    result.PCAObservationIndices = extract_rolling_windows((1:t).',21);
    result.PCAFirmIndices = repmat({1:n},t,1);
    result.PCACoefficients = repmat({eye(n)},t,1);
    result.PCAExplained = repmat({[100;0;0]},t,1);
    result.PCAScores = cellfun(@(indices)zeros(numel(indices),n),result.PCAObservationIndices,'UniformOutput',false);
    result.PCACoefficientsOverall = eye(n);
    result.PCAExplainedOverall = [100;0;0];
    result.PCAScoresOverall = zeros(t,n);

    stub_directory = fullfile(root,'stub');
    mkdir(stub_directory);
    save(fullfile(stub_directory,'fixture.mat'),'result','stopped');
    stub_path = fullfile(stub_directory,'run_component.m');
    file_id = fopen(stub_path,'wt');
    assert(file_id ~= -1);
    cleanup = onCleanup(@()fclose(file_id));
    fprintf(file_id,'function [result,stopped] = run_component(~,~,~)\n    data = load(fullfile(fileparts(mfilename(''fullpath'')),''fixture.mat''));\n    result = data.result;\n    stopped = data.stopped;\nend\n');
    clear cleanup;
    test_case.applyFixture(matlab.unittest.fixtures.PathFixture(stub_directory));
    clear run_component;
    test_case.addTeardown(@()clear_runner());
    assertEqual(test_case,string(which('run_component')),stub_path);

end

function configuration = install_connectedness_dataset(test_case,component)

    raw = test_case.TestData.Raw;
    raw.measures.component.enabled = component;
    raw.measures.component.analyze = false;
    raw.measures.connectedness.enabled = true;
    raw.measures.connectedness.analyze = false;
    raw.measures.connectedness.window_length = 21;
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);

    dataset = test_case.TestData.Dataset;
    dataset.Dates = datetime(2020,1,(1:22).');
    stream = RandStream('mt19937ar','Seed',23);
    dataset.Returns = 0.01 .* randn(stream,22,3);
    dataset.DefaultDates(3) = dataset.Dates(12);
    dataset.Groups = struct('Names',["Group A";"Group B"],'ShortNames',["GA";"GB"],'Membership',[1 2 1]);
    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

end

function configuration = install_spillover_dataset(test_case,component)

    raw = test_case.TestData.Raw;
    raw.measures.component.enabled = component;
    raw.measures.component.analyze = false;
    raw.measures.connectedness.enabled = component;
    raw.measures.connectedness.analyze = false;
    raw.measures.connectedness.window_length = 21;
    raw.measures.spillover.enabled = true;
    raw.measures.spillover.analyze = false;
    raw.measures.spillover.window_length = 21;
    raw.measures.spillover.window_step = 10;
    raw.measures.spillover.var_lags = 1;
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);

    dataset = test_case.TestData.Dataset;
    dataset.Dates = datetime(2020,1,(1:22).');
    stream = RandStream('mt19937ar','Seed',23);
    dataset.Returns = 0.01 .* randn(stream,22,3);
    dataset.DefaultDates(3) = dataset.Dates(22);
    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

end

function configuration = install_tail_dependence_dataset(test_case,state_variables)

    raw = test_case.TestData.Raw;
    raw.measures.component.enabled = false;
    raw.measures.component.analyze = false;
    raw.measures.tail_dependence.enabled = true;
    raw.measures.tail_dependence.analyze = false;
    raw.measures.tail_dependence.window_length = 21;
    raw.measures.tail_dependence.frm_max_steps = 50;
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);

    dataset = test_case.TestData.Dataset;
    dataset.Dates = datetime(2020,1,(1:48).');
    stream = RandStream('mt19937ar','Seed',23);
    dataset.Returns = 0.01 .* randn(stream,48,3);
    dataset.Returns(2,1) = dataset.Returns(1,1);
    dataset.DefaultDates(3) = dataset.Dates(46);

    if (state_variables)
        dataset.StateVariableNames = "State";
        dataset.StateVariables = randn(stream,48,1);
    end

    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

end

function configuration = install_cross_quantilogram_dataset(test_case,state_variables,method)

    raw = test_case.TestData.Raw;
    raw.measures.component.enabled = false;
    raw.measures.component.analyze = false;
    raw.measures.cross_quantilogram.enabled = true;
    raw.measures.cross_quantilogram.analyze = false;
    raw.measures.cross_quantilogram.max_lag = 10;
    raw.measures.cross_quantilogram.confidence_method = char(method);
    raw.measures.cross_quantilogram.bootstrap_iterations = 10;
    raw.measures.cross_quantilogram.min_subsample_fraction = 0;
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);

    dataset = test_case.TestData.Dataset;
    dataset.Dates = datetime(2020,1,(1:120).');
    stream = RandStream('mt19937ar','Seed',23);
    dataset.Returns = 0.01 .* randn(stream,120,3);
    dataset.IndexName = "Index";
    dataset.IndexReturns = 0.01 .* randn(stream,120,1);
    dataset.DefaultDates(3) = dataset.Dates(96);

    if (state_variables)
        dataset.StateVariableNames = "State";
        dataset.StateVariables = randn(stream,120,1);
    end

    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

end

function configuration = install_regime_switching_dataset(test_case,states)

    raw = test_case.TestData.Raw;
    raw.measures.component.enabled = false;
    raw.measures.component.analyze = false;
    raw.measures.regime_switching.enabled = true;
    raw.measures.regime_switching.analyze = false;
    raw.measures.regime_switching.two_states = states(1);
    raw.measures.regime_switching.three_states = states(2);
    raw.measures.regime_switching.four_states = states(3);
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);

    dataset = test_case.TestData.Dataset;
    dataset.Dates = datetime(2020,1,(1:180).');
    stream = RandStream('mt19937ar','Seed',23);
    volatility = repmat([0.025 .* ones(15,1); 0.008 .* ones(15,1)],6,1);
    dataset.Returns = volatility .* randn(stream,180,3);
    dataset.DefaultDates(3) = dataset.Dates(146);

    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

end

function configuration = install_bubbles_detection_dataset(test_case)

    raw = test_case.TestData.Raw;
    raw.measures.component.enabled = false;
    raw.measures.component.analyze = false;
    raw.measures.bubbles_detection.enabled = true;
    raw.measures.bubbles_detection.analyze = false;
    raw.measures.bubbles_detection.cv_method = 'wild_bootstrap';
    raw.measures.bubbles_detection.max_lag = 0;
    raw.measures.bubbles_detection.lag_selection = 'fixed';
    raw.measures.bubbles_detection.min_bubble_duration = 3;
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);

    dataset = test_case.TestData.Dataset;
    dataset.Dates = datetime(2020,1,(1:30).');
    stream = RandStream('mt19937ar','Seed',27);
    dataset.Returns = 0.015 .* randn(stream,30,3);
    dataset.Prices = 100 .* exp(cumsum(dataset.Returns,1));
    dataset.Capitalizations = dataset.Prices .* [10 20 30];
    dataset.Currency = "USD";
    dataset.DefaultDates(3) = dataset.Dates(25);
    dataset.Prices(25:end,3) = NaN;
    dataset.Returns(25:end,3) = NaN;

    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

end

function configuration = install_liquidity_dataset(test_case,state_variables,mem)

    raw = test_case.TestData.Raw;
    raw.measures.component.enabled = false;
    raw.measures.component.analyze = false;
    raw.measures.liquidity.enabled = true;
    raw.measures.liquidity.analyze = false;
    raw.measures.liquidity.long_window_length = 90;
    raw.measures.liquidity.medium_window_length = 21;
    raw.measures.liquidity.short_window_length = 5;
    raw.measures.liquidity.mem_type = mem;
    raw.measures.liquidity.roll_sweeps = 500;
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);

    dataset = test_case.TestData.Dataset;
    dataset.Dates = datetime(2020,1,1) + days((0:101).');
    stream = RandStream('mt19937ar','Seed',29);
    dataset.Returns = 0.015 .* randn(stream,102,3);
    dataset.Prices = 100 .* exp(cumsum(dataset.Returns,1));
    dataset.Volumes = 1e5 .* (1 + rand(stream,102,3));
    dataset.Capitalizations = dataset.Prices .* [1e5 2e5 3e5];
    dataset.Currency = "USD";
    dataset.DefaultDates(3) = dataset.Dates(96);
    dataset.Returns(96:end,3) = NaN;
    dataset.Prices(96:end,3) = NaN;
    dataset.Volumes(96:end,3) = NaN;

    if (state_variables)
        dataset.StateVariableNames = "State";
        dataset.StateVariables = 0.5 + rand(stream,102,1);
    end

    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

end

function configuration = install_cross_sectional_dataset(test_case,state_variables)

    raw = test_case.TestData.Raw;
    raw.measures.component.enabled = false;
    raw.measures.component.analyze = false;
    raw.measures.cross_sectional.enabled = true;
    raw.measures.cross_sectional.analyze = false;
    raw.measures.cross_sectional.confidence_level = 0.95;
    raw.measures.cross_sectional.liability_roll_months = 3;
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);

    dataset = test_case.TestData.Dataset;
    dataset.Dates = datetime(2020,1,1) + days((0:179).');
    stream = RandStream('mt19937ar','Seed',53);
    dataset.IndexName = "Market";
    dataset.IndexReturns = 0.012 .* randn(stream,180,1);
    dataset.Returns = dataset.IndexReturns .* [0.6 0.9 1.2] + 0.01 .* randn(stream,180,3);
    dataset.Capitalizations = 1e6 .* exp(cumsum(dataset.Returns,1)) .* [1 2 3];
    dataset.Liabilities = 1e7 .* (1 + 0.1 .* rand(stream,180,3));
    dataset.Currency = "USD";
    dataset.DefaultDates(3) = dataset.Dates(161);
    dataset.Returns(161:end,3) = NaN;

    if (state_variables)
        dataset.SeparateAccounts = 0.1 .* dataset.Liabilities;
        dataset.StateVariableNames = ["State1","State2"];
        dataset.StateVariables = randn(stream,180,2);
    end

    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

end

function configuration = install_cross_entropy_dataset(test_case,entity_type,weighting,distribution)

    raw = test_case.TestData.Raw;
    raw.measures.component.enabled = false;
    raw.measures.component.analyze = false;
    raw.measures.cross_entropy.enabled = true;
    raw.measures.cross_entropy.analyze = false;
    raw.measures.cross_entropy.window_length = 21;
    raw.measures.cross_entropy.entity_type = entity_type;
    raw.measures.cross_entropy.probability_weighting = weighting;
    raw.measures.cross_entropy.distribution = distribution;
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);

    dataset = test_case.TestData.Dataset;
    dataset.Dates = datetime(2020,1,1) + days((0:23).');
    stream = RandStream('mt19937ar','Seed',57);
    dataset.Returns = 0.01 .* randn(stream,24,3);
    dataset.CDS = 0.01 + 0.015 .* rand(stream,24,3);
    dataset.DefaultDates(3) = dataset.Dates(19);
    dataset.Groups = struct('Names',["Group A";"Group B"],'ShortNames',["GA";"GB"],'Membership',[1 2 1]);
    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

end

function configuration = install_default_dataset(test_case)

    raw = test_case.TestData.Raw;
    raw.measures.component.enabled = false;
    raw.measures.component.analyze = false;
    raw.measures.default.enabled = true;
    raw.measures.default.analyze = false;
    raw.measures.default.window_length = 21;
    raw.measures.default.option_pricing_model = 'black_scholes_merton';
    raw.measures.default.long_short_liabilities_ratio = 3;
    raw.measures.default.systematic_factors = 2;
    raw.measures.default.simulation_samples = 50;
    raw.measures.default.simulation_iterations = 5;
    raw.measures.default.scca_confidence_level = 0.99;
    test_case.TestData.Raw = raw;
    configuration = write_configuration(test_case,raw);

    dataset = test_case.TestData.Dataset;
    dataset.Dates = datetime(2020,1,1) + days((0:23).');
    dataset.FirmNames = ["A","B","C","D"];
    stream = RandStream('mt19937ar','Seed',61);
    dataset.Returns = 0.015 .* randn(stream,24,4) + 0.03 .* randn(stream,24,1) .* [0.6 0.8 1 1.2];
    dataset.Capitalizations = 1e6 .* exp(cumsum(dataset.Returns,1)) .* [1 1.1 1.2 1.3];
    dataset.Liabilities = 4e6 .* exp(cumsum(0.02 .* randn(stream,24,4),1));
    dataset.CDS = 0.02 + 0.01 .* rand(stream,24,4);
    dataset.RiskFreeRate = repmat(0.01,24,1);
    dataset.Currency = "USD";
    dataset.DefaultDates = [NaT(1,3) dataset.Dates(21)];
    dataset.InsolvencyDates = [NaT(1,3) dataset.Dates(19)];
    dataset.Returns(21:end,4) = NaN;
    save(configuration.Dataset,'dataset');
    test_case.TestData.Dataset = load_dataset(configuration.Dataset);

end

function clear_runner()

    clear run_component;

end

function clear_connectedness_runner()

    clear run_connectedness;

end
