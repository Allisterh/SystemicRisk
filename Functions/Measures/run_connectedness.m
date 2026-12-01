% Executes Connectedness Measures using the canonical dataset and configuration.
%
% [INPUT]
% dataset = A canonical dataset returned by load_dataset.
% configuration = A canonical configuration returned by load_configuration.
% pool = The process-based parallel pool, or [] in serial mode.
%
% [OUTPUT]
% result = A structure containing intermediate and final Connectedness calculations.
% stopped = A boolean indicating whether execution was cancelled.
%
% [NOTES]
% The legacy rolling windows, estimators and aggregate network are retained.
% Default masking and group permutations are confined to the local working data.
% All firm-indexed outputs retain the canonical dataset order.
% A single supplied group has no intergroup connections; absent groups yield NaN.

function [result,stopped] = run_connectedness(dataset,configuration,pool)

    arguments
        dataset
        configuration
        pool
    end

    settings = configuration.Measures.Connectedness;
    execution = configuration.Execution;
    [t,n] = size(dataset.Returns);

    if (n < 2 || t <= settings.WindowLength)
        error('SystemicRisk:InvalidConnectednessDataset','The legacy Connectedness runner requires at least two firms and more observations than its rolling window length.');
    end

    if (settings.Analyze && configuration.Analysis.SmoothingWindow > t)
        error('SystemicRisk:InvalidConnectednessDataset','The smoothing window must not exceed the number of observations.');
    end

    if ((execution.Mode == "serial" && ~isempty(pool)) || (execution.Mode == "parallel" && isempty(pool)))
        error('SystemicRisk:InvalidExecutionPool','The supplied pool does not match the configured execution mode.');
    end

    offsets = NaN(1,n);
    [present,indices] = ismember(dataset.DefaultDates,dataset.Dates);
    offsets(present) = indices(present);
    returns = distress_data(dataset.Returns,offsets);
    windows = extract_rolling_windows(returns,settings.WindowLength);
    observation_indices = extract_rolling_windows((1:t).',settings.WindowLength);

    order = 1:n;
    gd = [];
    single_group = false;

    if (isfield(dataset,'Groups'))
        membership = dataset.Groups.Membership;
        [~,order] = sort(membership);
        g = numel(dataset.Groups.Names);
        gd = cumsum(accumarray(membership(:),1,[g 1]));
        gd(end) = [];
        single_group = g == 1;
    end

    result = [];
    stopped = false;
    bar = [];

    if (execution.ShowProgress)
        bar = waitbar(0,'Calculating connectedness measures...','CreateCancelBtn',@(src,event)setappdata(gcbf(),'Stop',true));
        setappdata(bar,'Stop',false);
        cleanup_bar = onCleanup(@()close_progress(bar));
    end

    futures_results = cell(t,1);
    sst = settings.GrangerSignificance;
    rp = settings.RobustPValues;

    if (execution.Mode == "serial")
        for i = 1:t
            if (is_cancelled(bar))
                stopped = true;
                return;
            end

            futures_results{i} = main_loop(windows{i},sst,rp,order,gd,single_group);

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

                futures(i) = parfeval(pool,@main_loop,1,windows{i},sst,rp,order,gd,single_group);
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
        waitbar(1,bar,'Finalizing connectedness measures...');
    end

    assembled = finalize(futures_results,t,n);
    assembled.ObservationIndices = observation_indices;

    if (is_cancelled(bar))
        stopped = true;
        return;
    end

    close_progress(bar);
    result = assembled;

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

function window_results = main_loop(r,sst,rp,order,gd,single_group)

    window_results = struct();

    am = causal_adjacency(r,sst,rp);
    window_results.AdjacencyMatrix = am;

    % The legacy metric expects contiguous group delimiters. Only its input
    % is permuted; network matrices and centralities stay in firm order.
    if (isempty(gd))
        [dci,cio,cioo] = connectedness_metrics(am);
    else
        [dci,cio,cioo] = connectedness_metrics(am(order,order),gd);
    end

    if (single_group)
        cioo = 0;
    end

    window_results.DCI = dci;
    window_results.ConnectionsInOut = cio;
    window_results.ConnectionsInOutOther = cioo;

    [bc,cc,dc,ec,kc,clc,deg,deg_in,deg_out] = network_centralities(am);
    window_results.BetweennessCentralities = bc;
    window_results.ClosenessCentralities = cc;
    window_results.DegreeCentralities = dc;
    window_results.EigenvectorCentralities = ec;
    window_results.KatzCentralities = kc;
    window_results.ClusteringCoefficients = clc;
    window_results.Degrees = deg;
    window_results.DegreesIn = deg_in;
    window_results.DegreesOut = deg_out;

end

function result = finalize(results,t,n)

    result = struct();
    result.DCI = NaN(t,1);
    result.ConnectionsInOut = NaN(t,1);
    result.ConnectionsInOutOther = NaN(t,1);
    result.AdjacencyMatrices = cell(t,1);
    result.BetweennessCentralities = NaN(t,n);
    result.ClosenessCentralities = NaN(t,n);
    result.DegreeCentralities = NaN(t,n);
    result.EigenvectorCentralities = NaN(t,n);
    result.KatzCentralities = NaN(t,n);
    result.ClusteringCoefficients = NaN(t,n);
    result.Degrees = NaN(t,n);
    result.DegreesIn = NaN(t,n);
    result.DegreesOut = NaN(t,n);

    for i = 1:t
        window = results{i};
        result.DCI(i) = window.DCI;
        result.ConnectionsInOut(i) = window.ConnectionsInOut;
        result.ConnectionsInOutOther(i) = window.ConnectionsInOutOther;
        result.AdjacencyMatrices{i} = window.AdjacencyMatrix;
        result.BetweennessCentralities(i,:) = window.BetweennessCentralities;
        result.ClosenessCentralities(i,:) = window.ClosenessCentralities;
        result.DegreeCentralities(i,:) = window.DegreeCentralities;
        result.EigenvectorCentralities(i,:) = window.EigenvectorCentralities;
        result.KatzCentralities(i,:) = window.KatzCentralities;
        result.ClusteringCoefficients(i,:) = window.ClusteringCoefficients;
        result.Degrees(i,:) = window.Degrees;
        result.DegreesIn(i,:) = window.DegreesIn;
        result.DegreesOut(i,:) = window.DegreesOut;
    end

    am = sum(cat(3,result.AdjacencyMatrices{:}),3) ./ numel(result.AdjacencyMatrices);
    am_threshold = mean(mean(am));
    am(am < am_threshold) = 0;
    am(am >= am_threshold) = 1;
    result.AverageAdjacencyMatrix = am;

    [bc,cc,dc,ec,kc,clc,deg,deg_in,deg_out] = network_centralities(am);
    result.AverageBetweennessCentralities = bc;
    result.AverageClosenessCentralities = cc;
    result.AverageDegreeCentralities = dc;
    result.AverageEigenvectorCentralities = ec;
    result.AverageKatzCentralities = kc;
    result.AverageClusteringCoefficients = clc;
    result.AverageDegrees = deg;
    result.AverageDegreesIn = deg_in;
    result.AverageDegreesOut = deg_out;

end
