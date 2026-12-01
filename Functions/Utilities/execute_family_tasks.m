% Executes independent tasks for one stage of a measure family.
%
% [INPUT]
% task_function = A function handle returning one output per task.
% task_arguments = A cell array containing a cell array of inputs for each task.
% mode = The canonical execution mode ("serial" or "parallel").
% pool = The process-based parallel pool, or [] in serial mode.
% bar = The optional family progress dialog.
% progress_range = A two-element vector defining this stage's progress interval.
%
% [OUTPUT]
% results = A cell array of outputs in the original task order and shape.
% stopped = Whether execution was cancelled.
%
% [NOTES]
% This function does not create, terminate or reconfigure a parallel pool.
% Task functions own their calculation and any task-local random stream.
% On cancellation, unfinished tasks are cancelled and partial outputs are discarded.

function [results,stopped] = execute_family_tasks(task_function,task_arguments,mode,pool,bar,progress_range)

    if (~ismember(mode,["serial","parallel"]) || ...
        (mode == "serial" && ~isempty(pool)) || (mode == "parallel" && isempty(pool)))
        error('SystemicRisk:InvalidExecutionPool','The supplied pool does not match the configured execution mode.');
    end

    validateattributes(task_arguments,{'cell'},{'nonempty'});
    validateattributes(progress_range,{'double'},{'real' 'finite' 'size' [1 2] '>=' 0 '<=' 1});

    if (progress_range(2) < progress_range(1))
        error('SystemicRisk:InvalidProgressRange','The task progress interval must be nondecreasing.');
    end

    count = numel(task_arguments);
    results = cell(size(task_arguments));
    stopped = update_family_progress(bar,progress_range(1));

    if (stopped)
        results = [];
        return;
    end

    if (mode == "serial")
        for i = 1:count
            if (update_family_progress(bar))
                results = [];
                stopped = true;
                return;
            end

            inputs = task_arguments{i};
            results{i} = task_function(inputs{:});

            if (update_family_progress(bar,progress_fraction(progress_range,i,count)))
                results = [];
                stopped = true;
                return;
            end
        end
    else
        futures = parallel.FevalFuture.empty(1,0);

        try
            for i = 1:count
                if (update_family_progress(bar))
                    cancel_tasks(futures);
                    results = [];
                    stopped = true;
                    return;
                end

                inputs = task_arguments{i};
                futures(i) = parfeval(pool,task_function,1,inputs{:});
            end

            completed = 0;

            while (completed < count)
                if (update_family_progress(bar))
                    cancel_tasks(futures);
                    results = [];
                    stopped = true;
                    return;
                end

                [future_index,value] = fetchNext(futures,0.2);

                if (~isempty(future_index))
                    results{future_index} = value;
                    completed = completed + 1;
                end

                if (update_family_progress(bar,progress_fraction(progress_range,completed,count)))
                    cancel_tasks(futures);
                    results = [];
                    stopped = true;
                    return;
                end
            end
        catch exception
            cancel_tasks(futures);
            rethrow(exception);
        end
    end

end

function fraction = progress_fraction(progress_range,completed,count)

    fraction = progress_range(1) + (progress_range(2) - progress_range(1)) * (completed / count);

end

function cancel_tasks(futures)

    if (~isempty(futures))
        try
            cancel(futures);
        catch exception
            warning('SystemicRisk:TaskCancellationFailed','Cannot cancel outstanding family tasks: %s',exception.message);
        end
    end

end
