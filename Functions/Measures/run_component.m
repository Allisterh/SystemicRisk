% Executes Component Measures using the canonical dataset and configuration.
%
% [INPUT]
% dataset = A canonical dataset returned by load_dataset.
% configuration = A canonical configuration returned by load_configuration.
% pool = The execution-owned process pool, or [] in serial mode.
%
% [OUTPUT]
% result = A structure containing intermediate and final Component calculations.
% stopped = A boolean indicating whether execution was cancelled.
%
% [NOTES]
% The legacy Component calculations and plotting logic are retained during framework migration.
% Derived legacy fields and distress masking are confined to the local working copy.
% The result contains only family-specific outputs; execution metadata is assigned centrally.

function [result,stopped] = run_component(dataset,configuration,pool)

    arguments
        dataset
        configuration
        pool
    end

    settings = configuration.Measures.Component;
    execution = configuration.Execution;

    ds = prepare_dataset(dataset,settings,configuration.Analysis.SmoothingWindow);
    ds = initialize(ds,settings.WindowLength,settings.CATFINConfidenceLevel,...
        settings.CATFINDecayFactor,settings.CATFINGPDThreshold,settings.AbsorptionFraction);

    result = [];
    stopped = false;
    t = ds.T;

    if ((execution.Mode == "serial" && ~isempty(pool)) || (execution.Mode == "parallel" && isempty(pool)))
        error('SystemicRisk:InvalidExecutionPool','The supplied pool does not match the configured execution mode.');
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

    close_progress(bar);

    result = struct();
    result.TailProbability = ds.A;
    result.AbsorptionRatio = ds.Indicators(:,1);
    result.CATFIN = ds.Indicators(:,2);
    result.CorrelationSurprise = ds.Indicators(:,3);
    result.TurbulenceIndex = ds.Indicators(:,4);
    result.CATFINReturns = ds.CATFINReturns;
    result.CATFINVaRs = ds.CATFINVaRs;
    result.CATFINFirstCoefficients = ds.CATFINFirstCoefficients;
    result.CATFINFirstExplained = ds.CATFINFirstExplained;
    result.CATFINPCAIndices = find(~any(isnan(ds.CATFINVaRs),1));
    result.PCACoefficients = ds.PCACoefficients;
    result.PCAExplained = ds.PCAExplained;
    result.PCAScores = ds.PCAScores;
    result.PCAObservationIndices = extract_rolling_windows((1:t).',ds.BW);
    result.PCAFirmIndices = cellfun(@(window)find(~any(isnan(window),1)),windows_rf,'UniformOutput',false);
    result.PCACoefficientsOverall = ds.PCACoefficientsOverall;
    result.PCAExplainedOverall = ds.PCAExplainedOverall;
    result.PCAScoresOverall = ds.PCAScoresOverall;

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

function ds = initialize(ds,bw,k,g,u,f)

    n = ds.N;
    t = ds.T;

    r = ds.Returns;
    rw = 1 ./ (repmat(n,t,1) - sum(isnan(r),2));
    rp = sum(r .* repmat(rw,1,n),2,'omitnan');

    ds.A = 1 - k;
    ds.BW = bw;
    ds.G = g;
    ds.U = u;
    ds.F = f;

    ds.CATFINReturns = rp;

    ds.CATFINVaRs = NaN(t,4);
    ds.CATFINFirstCoefficients = NaN(1,4);
    ds.CATFINFirstExplained = NaN;

    ds.Indicators = NaN(t,4);

    ds.PCACoefficients = cell(t,1);
    ds.PCAExplained = cell(t,1);
    ds.PCAScores = cell(t,1);

    ds.PCACoefficientsOverall = NaN(n,n);
    ds.PCAExplainedOverall = NaN(n,1);
    ds.PCAScoresOverall = NaN(t,n);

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
    ds.PCAScoresOverall = scores;

end
