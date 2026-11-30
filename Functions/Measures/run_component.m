% Executes Component Measures using the canonical dataset and configuration.
%
% [INPUT]
% dataset = A canonical dataset returned by load_dataset.
% configuration = A canonical configuration returned by load_configuration.
% execution_serial = A string identifying the current execution.
% pool = The execution-owned process pool, or [] in serial mode.
% template_path = The report template path, or an empty string if Excel output is disabled.
% excel_path = A temporary Excel output path, or an empty string if Excel output is disabled.
%
% [OUTPUT]
% result = A structure containing intermediate and final Component calculations.
% stopped = A boolean indicating whether execution was cancelled.
%
% [NOTES]
% The legacy Component calculations and plotting logic are retained during framework migration.
% Derived legacy fields and distress masking are confined to the local working copy.
% The returned result structure is transitional and is not a canonical input dataset.

function [result,stopped] = run_component(dataset,configuration,execution_serial,pool,template_path,excel_path)

    arguments
        dataset
        configuration
        execution_serial {must_be_path_text}
        pool
        template_path
        excel_path
    end

    settings = configuration.Measures.Component;
    execution = configuration.Execution;

    ds = prepare_dataset(dataset,settings,configuration.Analysis.SmoothingWindow);
    ds = initialize(ds,char(execution_serial),settings.WindowLength,settings.CATFINConfidenceLevel,...
        settings.CATFINDecayFactor,settings.CATFINGPDThreshold,settings.AbsorptionFraction,settings.SurpriseQuantile);

    result = [];
    stopped = false;
    t = ds.T;

    if ((execution.Mode == "serial" && ~isempty(pool)) || (execution.Mode == "parallel" && isempty(pool)))
        error('SystemicRisk:InvalidExecutionPool','The supplied pool does not match the configured execution mode.');
    end

    if (configuration.Output.SaveExcel)
        validate_template(char(template_path));

        if (isfile(excel_path) || isfolder(excel_path))
            error('SystemicRisk:OutputExists','The temporary Component output path must not already exist.');
        end
    end

    windows_rf = extract_rolling_windows(ds.Returns,ds.BW);
    windows_rp = extract_rolling_windows(ds.CATFINReturns,ds.BW);

    % The existing runner accesses three principal components per window.
    % CATFIN's existing GPD estimator also requires more than round(1/U) observations.
    for i = 1:t
        if (sum(all(isfinite(windows_rf{i}),1)) < 3 || numel(windows_rp{i}) <= round(1 / ds.U))
            error('SystemicRisk:InvalidComponentDataset','Component window %d has insufficient complete firm series or observations for the legacy estimators.',i);
        end
    end

    bar = [];

    if (execution.ShowProgress)
        bar = waitbar(0,'Calculating component measures...','CreateCancelBtn',@(src,event)setappdata(gcbf(),'Stop',true));
        setappdata(bar,'Stop',false);
        cleanup_bar = onCleanup(@()close_progress(bar));
    end

    futures_results = cell(t,1);

    if (execution.Mode == "serial")
        for i = 1:t
            if (is_cancelled(bar))
                stopped = true;
                return;
            end

            futures_results{i} = main_loop(windows_rf{i},windows_rp{i},ds.A,ds.G,ds.U,ds.F,execution.RandomSeed,i);

            if (~isempty(bar) && isgraphics(bar))
                waitbar(i / t,bar);
            end
        end
    else
        futures = parallel.FevalFuture.empty(1,0);

        try
            for i = 1:t
                if (~isempty(bar))
                    drawnow limitrate;
                end

                if (is_cancelled(bar))
                    if (~isempty(futures))
                        cancel(futures);
                    end

                    stopped = true;
                    return;
                end

                futures(i) = parfeval(pool,@main_loop,1,windows_rf{i},windows_rp{i},ds.A,ds.G,ds.U,ds.F,execution.RandomSeed,i); %#ok<AGROW>
            end

            completed = 0;

            while (completed < t)
                if (is_cancelled(bar))
                    if (~isempty(futures))
                        cancel(futures);
                    end

                    stopped = true;
                    return;
                end

                [future_index,value] = fetchNext(futures,0.2);

                if (~isempty(future_index))
                    futures_results{future_index} = value;
                    completed = completed + 1;
                end

                if (~isempty(bar) && isgraphics(bar))
                    waitbar(completed / t,bar);
                end
            end
        catch exception
            if (~isempty(futures))
                cancel(futures);
            end

            rethrow(exception);
        end
    end

    if (is_cancelled(bar))
        stopped = true;
        return;
    end

    if (~isempty(bar) && isgraphics(bar))
        waitbar(1,bar,'Finalizing component measures...');
    end

    ds = finalize(ds,futures_results);

    if (is_cancelled(bar))
        stopped = true;
        return;
    end

    if (configuration.Output.SaveExcel)
        if (~isempty(bar) && isgraphics(bar))
            waitbar(1,bar,'Writing component measures...');
        end

        write_results(ds,char(template_path),char(excel_path));
    end

    if (is_cancelled(bar))
        stopped = true;
        return;
    end

    close_progress(bar);

    if (settings.Analyze)
        analyze_component_result(ds,configuration.Analysis.SmoothingWindow);
    end

    result = ds;

end

function ds = prepare_dataset(dataset,settings,smoothing_window)

    [t,n] = size(dataset.Returns);

    if (n < 3 || t <= settings.WindowLength)
        error('SystemicRisk:InvalidComponentDataset','The legacy Component runner requires at least three firms and more observations than its rolling window length.');
    end

    if (settings.Analyze && smoothing_window > t)
        error('SystemicRisk:InvalidComponentDataset','The smoothing window must not exceed the number of observations.');
    end

    ds = dataset;
    ds.N = n;
    ds.T = t;
    ds.DatesNum = datenum(dataset.Dates); %#ok<DATNM>
    ds.DatesStr = cellstr(string(dataset.Dates,'dd/MM/yyyy'));
    ds.MonthlyTicks = numel(unique(year(dataset.Dates))) <= 3;
    ds.FirmNames = cellstr(dataset.FirmNames);

    % Preserve the legacy Component policy: exclude defaulted observations
    % from the default date onwards, without modifying the input dataset.
    offsets = NaN(1,n);
    [present,indices] = ismember(dataset.DefaultDates,dataset.Dates);
    offsets(present) = indices(present);
    ds.Returns = distress_data(dataset.Returns,offsets);

    if (any(all(isnan(ds.Returns),2)) || any(all(isnan(ds.Returns),1)))
        error('SystemicRisk:InvalidComponentDataset','The legacy Component runner requires at least one usable return per date and per firm.');
    end

end

function stopped = is_cancelled(bar)

    stopped = ~isempty(bar) && (~isgraphics(bar) || isequal(getappdata(bar,'Stop'),true));

end

function close_progress(bar)

    if (~isempty(bar) && isgraphics(bar))
        delete(bar);
    end

end

%% PROCESS

function ds = initialize(ds,sn,bw,k,g,u,f,q)

    n = ds.N;
    t = ds.T;

    r = ds.Returns;
    rw = 1 ./ (repmat(n,t,1) - sum(isnan(r),2));
    rp = sum(r .* repmat(rw,1,n),2,'omitnan');

    ds.Result = 'Component';
    ds.ResultDate = now(); %#ok<TNOW1> 
    ds.ResultSerial = sn;

    ds.A = 1 - k;
    ds.BW = bw;
    ds.G = g;
    ds.U = u;
    ds.F = f;
    ds.K = k;
    ds.Q = q;

    ds.CATFINReturns = rp;

    g_label = num2str(ds.G);
    u_label = num2str(ds.U);
    f_label = [num2str(ds.F * 100) '%'];
    k_label = [num2str(ds.K * 100) '%'];
    q_label = num2str(ds.Q);

    ds.LabelsCATFINVaRs = {['NP (G=' g_label ')'] ['GPD (U=' u_label ')'] 'GEV' 'SGED'};
    ds.LabelsPCAExplained = {'PC' 'EV'};

    ds.LabelsIndicatorsSimple = {'AR' 'CATFIN' 'CS' 'TI'};
    ds.LabelsIndicators = {['AR (F=' f_label ')'] ['CATFIN (K=' k_label ')'] ['CS (Q=' q_label ')'] ['TI (Q=' q_label ')']};

    ds.LabelsSheetsSimple = {'CATFIN VaRs' 'Indicators' 'PCA Overall Explained' 'PCA Overall Coefficients' 'PCA Overall Scores'};
    ds.LabelsSheets = {['CATFIN VaRs (K=' k_label ')'] 'Indicators' 'PCA Overall Explained' 'PCA Overall Coefficients' 'PCA Overall Scores'};

    ds.CATFINVaRs = NaN(t,4);
    ds.CATFINFirstCoefficients = NaN(1,4);
    ds.CATFINFirstExplained = NaN;

    ds.Indicators = NaN(t,numel(ds.LabelsIndicators));

    ds.PCACoefficients = cell(t,1);
    ds.PCAExplained = cell(t,1);
    ds.PCAExplainedSums = NaN(t,4);
    ds.PCAScores = cell(t,1);

    ds.PCACoefficientsOverall = NaN(n,n);
    ds.PCAExplainedOverall = NaN(n,1);
    ds.PCAExplainedSumsOverall = NaN(1,4);
    ds.PCAScoresOverall = NaN(t,n);

    ds.ComparisonReferences = {'Indicators' [] strcat({'CO-'},ds.LabelsIndicatorsSimple)};

end

function window_results = main_loop(rf,rp,a,g,u,f,seed,window_index)

    % Independent per-window substreams make random perturbations independent
    % of worker scheduling and preserve the calling worker's stream.
    previous_stream = RandStream.getGlobalStream();
    cleanup_stream = onCleanup(@()RandStream.setGlobalStream(previous_stream));
    stream = RandStream('Threefry','Seed',seed);
    stream.Substream = window_index;
    RandStream.setGlobalStream(stream);

    window_results = struct();

    [var_np,var_gpd,var_gev,var_sged] = catfin(rp,a,g,u);
    window_results.CATFINVaRs = -1 .* [var_np var_gpd var_gev var_sged];

    [ar,cs,ti] = component_metrics(rf,f);
    window_results.AbsorptionRatio = ar;
    window_results.CorrelationSurprise = cs;
    window_results.TurbulenceIndex = ti;

    [coefficients,scores,explained] = pca_shorthand(rf,true);
    window_results.PCACoefficients = coefficients;
    window_results.PCAExplained = explained;
    window_results.PCAScores = scores;

end

function ds = finalize(ds,results)

    t = ds.T;

    for i = 1:t
        result = results{i};

        ds.CATFINVaRs(i,:) = result.CATFINVaRs;

        ds.Indicators(i,[1 3 4]) = [result.AbsorptionRatio result.CorrelationSurprise result.TurbulenceIndex];

        ds.PCACoefficients{i} = result.PCACoefficients;
        ds.PCAExplained{i} = result.PCAExplained;
        ds.PCAExplainedSums(i,:) = fliplr([cumsum([result.PCAExplained(1) result.PCAExplained(2) result.PCAExplained(3)]) 100]);
        ds.PCAScores{i} = result.PCAScores;
    end

    ds.CATFINVaRs(:,4) = sanitize_data(ds.CATFINVaRs(:,4),ds.DatesNum,[],[]);

    [coefficients,scores,explained] = pca_shorthand(ds.CATFINVaRs,false);
    ds.CATFINFirstCoefficients = coefficients(:,1).';
    ds.CATFINFirstExplained = explained(1);

    ds.Indicators(:,1) = sanitize_data(ds.Indicators(:,1),ds.DatesNum,[],[0 1]);
    ds.Indicators(:,2) = scores(:,1);

    r = ds.Returns;
    nan_indices = isnan(r);
    r_m = repmat(mean(r,1,'omitnan'),size(r,1),1);
    r(nan_indices) = r_m(nan_indices);

    [coefficients,scores,explained] = pca_shorthand(r,true);
    ds.PCACoefficientsOverall = coefficients;
    ds.PCAExplainedOverall = explained;
    ds.PCAExplainedSumsOverall = fliplr([cumsum([explained(1) explained(2) explained(3)]) 100]);
    ds.PCAScoresOverall = scores;

end

function write_results(ds,temp,out)

    [out_path,~,~] = fileparts(out);

    try
        if (exist(out_path,'dir') ~= 7)
            mkdir(out_path);
        end

        if (isfile(out) || isfolder(out))
            error('SystemicRisk:OutputExists','The temporary Component output path must not already exist.');
        end
    catch
        error('A system I/O error occurred while writing the results.');
    end

    copy_result = copyfile(temp,out,'f');

    if (copy_result == 0)
        error('The results file could not be created from the template file.');
    end

    worksheets_batch(out,ds.LabelsSheetsSimple);

    dates_str = cell2table(ds.DatesStr,'VariableNames',{'Date'});

    labels = regexprep(ds.LabelsCATFINVaRs,'\s\([^)]+\)$','');
    tab = [dates_str array2table(ds.CATFINVaRs,'VariableNames',labels)];
    writetable(tab,out,'FileType','spreadsheet','Sheet',ds.LabelsSheetsSimple{1},'WriteRowNames',true);

    labels = ds.LabelsIndicatorsSimple;
    tab = [dates_str array2table(ds.Indicators,'VariableNames',labels)];
    writetable(tab,out,'FileType','spreadsheet','Sheet',ds.LabelsSheetsSimple{2},'WriteRowNames',true);

    labels = ds.LabelsPCAExplained;
    tab = array2table([(1:ds.N).' ds.PCAExplainedOverall],'VariableNames',labels);
    writetable(tab,out,'FileType','spreadsheet','Sheet',ds.LabelsSheetsSimple{3},'WriteRowNames',true);

    labels = [{'Firms'} ds.FirmNames];
    tab = cell2table([ds.FirmNames.' num2cell(ds.PCACoefficientsOverall)],'VariableNames',labels);
    writetable(tab,out,'FileType','spreadsheet','Sheet',ds.LabelsSheetsSimple{4},'WriteRowNames',true);

    labels = ds.FirmNames;
    tab = [dates_str array2table(ds.PCAScoresOverall,'VariableNames',labels)];
    writetable(tab,out,'FileType','spreadsheet','Sheet',ds.LabelsSheetsSimple{5},'WriteRowNames',true);

    worksheets_batch(out,ds.LabelsSheetsSimple,ds.LabelsSheets);

end

%% VALIDATION

function validate_template(temp)

    sheets = {'CATFIN VaRs' 'Indicators' 'PCA Overall Explained' 'PCA Overall Coefficients' 'PCA Overall Scores'};
    if (~isfile(temp))
        error('SystemicRisk:InvalidTemplate','The Component template does not exist.');
    end

    file_sheets = cellstr(sheetnames(temp));

    if (~all(ismember(sheets,file_sheets)))
        error(['The template must contain the following sheets: ' sheets{1} sprintf(', %s',sheets{2:end}) '.']);
    end

end