function pool = prepare_parallel_pool(parallel_profile,workers)

    pool = [];

    if (workers == 0)
        return;
    end

    if (isempty(which('gcp')) || ~license('test','Distrib_Computing_Toolbox'))
        error('SystemicRisk:ParallelComputingUnavailable','Parallel Computing Toolbox is required for parallel execution.');
    end

    pool = gcp('nocreate');

    if (~isempty(pool))
        if (pool.Busy)
            error('SystemicRisk:ParallelPoolBusy','The existing parallel pool is currently busy.');
        end

        if (~pool.Connected || isa(pool,'parallel.ThreadPool') || pool.NumWorkers ~= workers || ~strcmp(pool.Cluster.Profile,parallel_profile))
            delete(pool);
            pool = [];
        end
    end

    if (isempty(pool))
        pool = parpool(parallel_profile,workers);
    else
        updateAttachedFiles(pool);
    end

end