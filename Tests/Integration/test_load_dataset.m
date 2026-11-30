function tests = test_load_dataset()
% TEST_LOAD_DATASET Validate the canonical MAT dataset loading contract.

    tests = functiontests(localfunctions);

end

function setupOnce(test_case)

    test_directory = fileparts(mfilename('fullpath'));
    project_root = fileparts(fileparts(test_directory));
    test_case.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(project_root,'Functions','Utilities')));
    test_case.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(project_root,'Functions','Validation')));

end

function setup(test_case)

    fixture = test_case.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture());
    test_case.TestData.Path = fullfile(string(fixture.Folder),"dataset.mat");

end

function test_minimal_dataset(test_case)

    dataset = minimal_dataset();
    actual = load_source(test_case,dataset);
    verifyTrue(test_case,isequaln(actual,dataset));
    verifyEqual(test_case,fieldnames(actual),fieldnames(dataset));
    verifyFalse(test_case,isfield(actual,'T'));
    verifyFalse(test_case,isfield(actual,'N'));
    verifyFalse(test_case,isfield(actual,'StateVariablesCount'));

    % No estimator-specific minimum observation count or firm count.
    dataset.Dates = dataset.Dates(1);
    dataset.FirmNames = dataset.FirmNames(1);
    dataset.Returns = NaN;
    dataset.DefaultDates = dataset.Dates;
    verifyTrue(test_case,isequaln(load_source(test_case,dataset),dataset));

end

function test_file_contract(test_case)

    file = test_case.TestData.Path;
    dataset = minimal_dataset();
    verifyError(test_case,@()load_dataset(file),'SystemicRisk:InvalidDatasetPath');
    verifyError(test_case,@()load_dataset(file + ".xlsx"),'SystemicRisk:InvalidDatasetPath');
    verifyError(test_case,@()load_dataset(char(file)),'SystemicRisk:InvalidDatasetPath');
    verifyError(test_case,@()load_dataset(""),'SystemicRisk:InvalidDatasetPath');

    wrong = dataset; %#ok<NASGU>
    save(file,'wrong');
    verifyError(test_case,@()load_dataset(file),'SystemicRisk:InvalidDatasetFile');

    extra = 1; %#ok<NASGU>
    save(file,'dataset','extra');
    verifyError(test_case,@()load_dataset(file),'SystemicRisk:InvalidDatasetFile');
    verifyError(test_case,@()load_source(test_case,1),'SystemicRisk:InvalidDatasetFile');
    verifyError(test_case,@()load_source(test_case,[dataset dataset]),'SystemicRisk:InvalidDatasetFile');

end

function test_mat_versions(test_case)

    dataset = minimal_dataset();
    file = test_case.TestData.Path;
    save(file,'dataset','-v7');
    verifyTrue(test_case,isequaln(load_dataset(file),dataset));
    save(file,'dataset','-v7.3');
    verifyTrue(test_case,isequaln(load_dataset(file),dataset));

end

function test_full_dataset(test_case)

    dataset = minimal_dataset();
    dataset.IndexName = "Index";
    dataset.IndexReturns = [0.01;0.02;-0.01];
    dataset.Prices = ones(3);
    dataset.Volumes = zeros(3);
    dataset.Capitalizations = 10*ones(3);
    dataset.RiskFreeRate = [-0.01;0;0.01];
    dataset.CDS = zeros(3);
    dataset.Assets = 10*ones(3);
    dataset.Equity = 4*ones(3);
    dataset.Liabilities = 6*ones(3);
    dataset.SeparateAccounts = ones(3);
    dataset.StateVariableNames = ["Rate","Spread"];
    dataset.StateVariables = zeros(3,2);
    dataset.InsolvencyDates = NaT(1,3);
    dataset.Currency = "CHF";
    dataset.Groups = struct('Names',["A";"B"],'ShortNames',["A";"B"],'Membership',[2 1 2]);
    dataset.Crises = struct('Type',"events",'Names',"Event",'StartDates',dataset.Dates(2),'EndDates',dataset.Dates(2));
    actual = load_source(test_case,dataset);
    verifyTrue(test_case,isequaln(actual,dataset));
    verifyEqual(test_case,numel(fieldnames(actual)),22);

end

function test_required_fields(test_case)

    dataset = minimal_dataset();
    fields = fieldnames(dataset);

    for i = 1:numel(fields)
        verifyError(test_case,@()load_source(test_case,rmfield(dataset,fields{i})),'SystemicRisk:MissingDatasetField',fields{i});
    end

end

function test_unknown_fields(test_case)

    dataset = minimal_dataset();
    fields = {'Extra','T','N','K','StateVariablesCount','SupportsComponent','ResultAnalysis'};

    for i = 1:numel(fields)
        modified = dataset;
        modified.(fields{i}) = 1;
        verifyError(test_case,@()load_source(test_case,modified),'SystemicRisk:UnknownDatasetField',fields{i});
    end

end

function test_schema_version(test_case)

    dataset = minimal_dataset();
    invalid = {0,2,1.5,"1",single(1),true,NaN,Inf,sparse(1)};

    for i = 1:numel(invalid)
        dataset.SchemaVersion = invalid{i};
        verify_invalid(test_case,dataset);
    end

end

function test_dates(test_case)

    dataset = minimal_dataset();
    dates = dataset.Dates;
    zoned = dates;
    zoned.TimeZone = 'UTC';
    invalid = {dates.',dates([2 1 3]),dates([1 1 3]),[dates(1);NaT;dates(3)],dates + hours(1),zoned,NaT(0,1),datenum(dates)}; %#ok<DATNM>

    for i = 1:numel(invalid)
        dataset.Dates = invalid{i};
        verify_invalid(test_case,dataset);
    end

end

function test_firm_names(test_case)

    dataset = minimal_dataset();
    invalid = {['A';'B';'C'],{'A','B','C'},["A";"B";"C"],["A","a","C"],["A"," B","C"],["A","","C"],["A",string(missing),"C"],strings(1,0)};

    for i = 1:numel(invalid)
        dataset.FirmNames = invalid{i};
        verify_invalid(test_case,dataset);
    end

end

function test_returns(test_case)

    dataset = minimal_dataset();
    values = dataset.Returns;
    invalid = {single(values),sparse(values),values + 1i,Inf(3),zeros(2,3),zeros(3,3,2),[],true(3)};

    for i = 1:numel(invalid)
        dataset.Returns = invalid{i};
        verify_invalid(test_case,dataset);
    end

    dataset.Returns = NaN(3);
    actual = load_source(test_case,dataset);
    verifyTrue(test_case,isequaln(actual.Returns,dataset.Returns));

end

function test_distress_dates(test_case)

    dataset = minimal_dataset();
    dataset.DefaultDates = [dataset.Dates(1),NaT,dataset.Dates(2)];
    dataset.InsolvencyDates = [NaT,dataset.Dates(3),NaT];
    actual = load_source(test_case,dataset);
    verifyTrue(test_case,isequaln(actual,dataset));
    verifyEqual(test_case,actual.Returns(3,1),dataset.Returns(3,1));

    invalid = {[dataset.Dates(1) - days(1),NaT,NaT], [dataset.Dates(2) + days(1),NaT,NaT], NaT(3,1), NaT(1,2)};

    for i = 1:numel(invalid)
        modified = dataset;
        modified.DefaultDates = invalid{i};
        verify_invalid(test_case,modified);
        modified = dataset;
        modified.InsolvencyDates = invalid{i};
        verify_invalid(test_case,modified);
    end

end

function test_index_fields(test_case)

    dataset = minimal_dataset();
    dataset.IndexName = "Benchmark";
    verify_invalid(test_case,dataset);
    dataset.IndexReturns = [0.1;0;-0.1];
    verifyTrue(test_case,isequaln(load_source(test_case,dataset),dataset));
    verify_invalid(test_case,rmfield(dataset,'IndexName'));
    modified = dataset;
    modified.IndexName = 'Benchmark';
    verify_invalid(test_case,modified);
    modified = dataset;
    modified.IndexReturns(1) = NaN;
    verify_invalid(test_case,modified);
    modified.IndexReturns = dataset.IndexReturns.';
    verify_invalid(test_case,modified);

end

function test_risk_free_rate(test_case)

    dataset = minimal_dataset();
    dataset.RiskFreeRate = [-0.01;0;0.03];
    actual = load_source(test_case,dataset);
    verifyEqual(test_case,actual.RiskFreeRate,dataset.RiskFreeRate);
    dataset.RiskFreeRate(1) = NaN;
    verify_invalid(test_case,dataset);
    dataset.RiskFreeRate(1) = Inf;
    verify_invalid(test_case,dataset);

end

function test_financial_domains(test_case)

    base = minimal_dataset();
    base.Currency = "USD";
    fields = {'Prices','Volumes','Capitalizations','CDS','Assets','Equity','Liabilities','SeparateAccounts'};

    for i = 1:numel(fields)
        field = fields{i};
        dataset = base;
        values = ones(3);
        values(1) = NaN;
        dataset.(field) = values;
        verifyTrue(test_case,isequaln(load_source(test_case,dataset),dataset),field);
        values(1) = Inf;
        dataset.(field) = values;
        verify_invalid(test_case,dataset);
        dataset.(field) = [];
        verify_invalid(test_case,dataset);
        dataset.(field) = -ones(3);

        if (strcmp(field,'Equity'))
            verifyTrue(test_case,isequaln(load_source(test_case,dataset),dataset));
        else
            verify_invalid(test_case,dataset);
        end

        dataset.(field) = zeros(3);

        if (strcmp(field,'Prices'))
            verify_invalid(test_case,dataset);
        else
            verifyTrue(test_case,isequaln(load_source(test_case,dataset),dataset));
        end
    end

    dataset = minimal_dataset();
    dataset.CDS = zeros(3);
    verifyTrue(test_case,isequaln(load_source(test_case,dataset),dataset));

end

function test_currency(test_case)

    dataset = minimal_dataset();
    monetary = {'Prices','Volumes','Capitalizations','Assets','Equity','Liabilities','SeparateAccounts'};

    for i = 1:numel(monetary)
        modified = dataset;
        modified.(monetary{i}) = ones(3);
        verifyError(test_case,@()load_source(test_case,modified),'SystemicRisk:MissingDatasetField',monetary{i});
    end

    dataset.Prices = ones(3);
    valid = ["CHF","EUR","USD","DEM"];

    for i = 1:numel(valid)
        dataset.Currency = valid(i);
        actual = load_source(test_case,dataset);
        verifyEqual(test_case,actual.Currency,valid(i));
    end

    invalid = {"usd",'USD',"ZZZ","XXX","XTS","US","USD ",string(missing)};

    for i = 1:numel(invalid)
        dataset.Currency = invalid{i};
        verify_invalid(test_case,dataset);
    end

end

function test_state_variables(test_case)

    dataset = minimal_dataset();
    dataset.StateVariableNames = ["Rate","Spread"];
    verify_invalid(test_case,dataset);
    dataset.StateVariables = [0 1; 2 3; -1 0];
    verifyTrue(test_case,isequaln(load_source(test_case,dataset),dataset));
    verify_invalid(test_case,rmfield(dataset,'StateVariableNames'));
    modified = dataset;
    modified.StateVariableNames = ["Rate","RATE"];
    verify_invalid(test_case,modified);
    modified = dataset;
    modified.StateVariables(1) = NaN;
    verify_invalid(test_case,modified);
    modified.StateVariables = zeros(3,1);
    verify_invalid(test_case,modified);
    modified.StateVariableNames = strings(1,0);
    modified.StateVariables = zeros(3,0);
    verify_invalid(test_case,modified);

end

function test_groups(test_case)

    dataset = minimal_dataset();
    dataset.Groups = struct('Names',["Banks";"Insurance"],'ShortNames',["B";"I"],'Membership',[1 2 1]);
    verifyTrue(test_case,isequaln(load_source(test_case,dataset),dataset));
    invalid = {[1 1 1],[1 2 3],[1 2 0],[1 2 1.5],[1;2;1],[1 NaN 1]};

    for i = 1:numel(invalid)
        modified = dataset;
        modified.Groups.Membership = invalid{i};
        verify_invalid(test_case,modified);
    end

    modified = dataset;
    modified.Groups.Names = ["Banks";"BANKS"];
    verify_invalid(test_case,modified);
    modified = dataset;
    modified.Groups.ShortNames = ["B";"b"];
    verify_invalid(test_case,modified);
    modified = dataset;
    modified.Groups.Extra = 1;
    verifyError(test_case,@()load_source(test_case,modified),'SystemicRisk:UnknownDatasetField');
    modified = dataset;
    modified.Groups = rmfield(modified.Groups,'Membership');
    verifyError(test_case,@()load_source(test_case,modified),'SystemicRisk:MissingDatasetField');

end

function test_crisis_events(test_case)

    dataset = minimal_dataset();
    dates = dataset.Dates;
    dataset.Crises = struct('Type',"events",'Names',["Event A";"Event B"],'StartDates',dates([1 3]),'EndDates',dates([1 3]));
    verifyTrue(test_case,isequaln(load_source(test_case,dataset),dataset));
    modified = dataset;
    modified.Crises.EndDates(1) = dates(2);
    verify_invalid(test_case,modified);
    modified = dataset;
    modified.Crises.StartDates(1) = dates(2) + days(1);
    modified.Crises.EndDates(1) = modified.Crises.StartDates(1);
    verify_invalid(test_case,modified);
    modified = dataset;
    modified.Crises.Type = 'events';
    verify_invalid(test_case,modified);
    modified.Crises.Type = "EVENTS";
    verify_invalid(test_case,modified);

end

function test_crisis_ranges(test_case)

    dataset = minimal_dataset();
    dates = dataset.Dates;
    dataset.Crises = struct('Type',"ranges",'Names',["Range A";"Range B"],'StartDates',[dates(1)-days(5);dates(2)],'EndDates',[dates(2);dates(3)+days(5)]);
    % Overlap, partial out-of-sample ranges and coverage of the full sample
    % are all valid. Preserve the original endpoints.
    verifyTrue(test_case,isequaln(load_source(test_case,dataset),dataset));
    modified = dataset;
    modified.Crises.StartDates(1) = dates(2) + days(1);
    modified.Crises.EndDates(1) = dates(3) - days(1);
    verify_invalid(test_case,modified);
    modified = dataset;
    modified.Crises.StartDates(1) = dates(3);
    verify_invalid(test_case,modified);
    modified = dataset;
    modified.Crises.EndDates(1) = NaT;
    verify_invalid(test_case,modified);
    modified = dataset;
    modified.Crises.Names = ["Range A";"range a"];
    verify_invalid(test_case,modified);

end

function test_balance_sheet_combinations(test_case)

    base = minimal_dataset();
    base.Currency = "USD";
    fields = {'Assets','Equity','Liabilities'};
    values = {10*ones(3),-2*ones(3),12*ones(3)};

    for mask = 0:7
        supplied = logical(bitget(mask,1:3));
        dataset = base;

        for i = find(supplied)
            dataset.(fields{i}) = values{i};
        end

        actual = load_source(test_case,dataset);

        for i = 1:3
            if (supplied(i) || nnz(supplied) >= 2)
                verifyEqual(test_case,actual.(fields{i}),values{i});
            else
                verifyFalse(test_case,isfield(actual,fields{i}));
            end
        end
    end

end

function test_balance_sheet_reconstruction(test_case)

    dataset = minimal_dataset();
    dataset.Currency = "USD";
    dataset.Assets = 10*ones(3);
    dataset.Equity = 4*ones(3);
    dataset.Liabilities = 6*ones(3);
    dataset.Assets(1) = NaN;
    dataset.Equity(2) = NaN;
    dataset.Liabilities(3) = NaN;
    dataset.Assets(4) = NaN;
    dataset.Equity(4) = NaN;
    actual = load_source(test_case,dataset);
    verifyEqual(test_case,actual.Assets(1),10);
    verifyEqual(test_case,actual.Equity(2),4);
    verifyEqual(test_case,actual.Liabilities(3),6);
    verifyTrue(test_case,isnan(actual.Assets(4)) && isnan(actual.Equity(4)));
    verifyEqual(test_case,actual.Liabilities(4),6);
    verifyTrue(test_case,isequaln(load_source(test_case,actual),actual));

    dataset = rmfield(dataset,'Liabilities');
    dataset.Assets(:) = NaN;
    actual = load_source(test_case,dataset);
    verifyFalse(test_case,isfield(actual,'Liabilities'));
    verifyTrue(test_case,isfield(actual,'Assets'));

end

function test_balance_sheet_tolerance(test_case)

    dataset = minimal_dataset();
    dataset.Currency = "USD";
    dataset.Assets = 0.3*ones(3);
    dataset.Equity = 0.1*ones(3);
    dataset.Liabilities = 0.2*ones(3);
    % Floating-point representation error is accepted, not overwritten.
    verifyTrue(test_case,isequaln(load_source(test_case,dataset),dataset));
    dataset.Assets(1) = 0.31;
    verify_invalid(test_case,dataset);

    dataset.Assets = ones(3);
    dataset.Equity = zeros(3);
    dataset.Liabilities = ones(3);
    dataset.Liabilities(1) = 1 + 4 * eps(1);
    verifyTrue(test_case,isequaln(load_source(test_case,dataset),dataset));
    dataset.Liabilities(1) = 1 + 16 * eps(1);
    verify_invalid(test_case,dataset);

    dataset.Assets = 1e-20*ones(3);
    dataset.Equity = zeros(3);
    dataset.Liabilities = 2e-20*ones(3);
    verify_invalid(test_case,dataset);

end

function test_invalid_balance_sheet_derivation(test_case)

    dataset = minimal_dataset();
    dataset.Currency = "USD";
    dataset.Assets = ones(3);
    dataset.Equity = 2*ones(3);
    verify_invalid(test_case,dataset); % Negative derived liabilities.
    dataset = rmfield(dataset,'Assets');
    dataset.Equity = -2*ones(3);
    dataset.Liabilities = ones(3);
    verify_invalid(test_case,dataset); % Negative derived assets.
    dataset.Equity = realmax*ones(3);
    dataset.Liabilities = realmax*ones(3);
    verify_invalid(test_case,dataset); % Overflow in derived assets.

end

function test_source_not_modified(test_case)

    dataset = minimal_dataset();
    dataset.Currency = "USD";
    dataset.Assets = 10*ones(3);
    dataset.Equity = 4*ones(3);
    actual = load_source(test_case,dataset);
    verifyTrue(test_case,isfield(actual,'Liabilities'));
    saved = load(test_case.TestData.Path,'dataset');
    verifyTrue(test_case,isequaln(saved.dataset,dataset));

end

function dataset = minimal_dataset()

    dataset = struct();
    dataset.SchemaVersion = 1;
    dataset.Dates = datetime(2024,1,[4;5;8]);
    dataset.FirmNames = ["Firm A","Firm B","Firm C"];
    dataset.Returns = [0.01 0.02 -0.01; NaN -0.03 0.02; 0.02 0.01 0];
    dataset.DefaultDates = NaT(1,3);

end

function result = load_source(test_case,dataset)

    file = test_case.TestData.Path;
    save(file,'dataset');
    result = load_dataset(file);

end

function verify_invalid(test_case,dataset)

    verifyError(test_case,@()load_source(test_case,dataset),'SystemicRisk:InvalidDatasetValue');

end
