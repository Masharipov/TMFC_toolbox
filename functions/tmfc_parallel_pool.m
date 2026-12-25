function [nAvailable,p,createdPool] = tmfc_parallel_pool(defaults,openPool)

% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% Checks the availability of parallel workers and optionally opens a process
% pool. An existing process pool is reused without changing its size.
%
% FORMAT [nAvailable,p,createdPool] = tmfc_parallel_pool(defaults,openPool)
%
%   defaults.parallel - 0 or 1 (sequential or allow parallel computing)
%   defaults.nWorkers - Requested maximum number of active workers (default: 4)
%   openPool          - 0 = check availability without opening a pool (default)
%                       1 = open a local process pool if needed
%
%   nAvailable        - Maximum number of available workers within the
%                       requested limit (1 = sequential computations)
%   p                 - Process pool object, or [] if no usable pool exists
%   createdPool       - True if a pool was created by this call
%
% The pool size is independent of the number of computational tasks.
% The calling function selects the computation mode and limits the number
% of active workers according to the workload and memory requirements.
%
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

if nargin < 2 || isempty(openPool), openPool = false; end
if ~isfield(defaults,'parallel') || isempty(defaults.parallel), defaults.parallel = 0; end
if ~isfield(defaults,'nWorkers') || isempty(defaults.nWorkers), defaults.nWorkers = 4; end

validateattributes(defaults.parallel,{'numeric','logical'},{'real','finite','scalar'});
validateattributes(defaults.nWorkers,{'numeric'},{'real','finite','scalar','integer','positive'});
validateattributes(openPool,{'numeric','logical'},{'real','finite','scalar'});
if ~ismember(defaults.parallel,[0 1]) || ~ismember(openPool,[0 1])
    error('tmfc_parallel_pool:Defaults','parallel and openPool must be 0 or 1.');
end

nAvailable = 1;
p = [];
createdPool = false;
requested = double(defaults.nWorkers);

if defaults.parallel == 0 || requested == 1
    return;
end

% Check Parallel Computing Toolbox availability
if ~license('test','Distrib_Computing_Toolbox')
    warning('tmfc_parallel_pool:NoPCT','Parallel Computing Toolbox is unavailable. Switching to sequential computations.');
    return;
end

try
    % Check the existing pool or the local cluster capacity
    p = gcp('nocreate');
    if isa(p,'parallel.ThreadPool')
        warning('tmfc_parallel_pool:ThreadPool','TMFC requires a process pool. Switching to sequential computations.');
        p = [];
        return;
    end

    if isempty(p)
        cluster = parcluster('local');
        nAvailable = min(requested,cluster.NumWorkers);
    else
        nAvailable = min(requested,p.NumWorkers);
    end

    % Open a pool only when parallel computations have been selected
    if openPool && nAvailable > 1 && isempty(p)
        p = parpool(cluster,nAvailable);
        createdPool = true;
        nAvailable = min(requested,p.NumWorkers);
    end

    if nAvailable < 2
        nAvailable = 1;
        warning('tmfc_parallel_pool:Workers','Fewer than two workers available. Switching to sequential computations.');
    elseif openPool && nAvailable < requested
        fprintf('TMFC: %d of %d requested workers are available.\n',nAvailable,requested);
    end
catch ME
    % Close only a pool created by this call if pool setup fails
    if createdPool
        try, delete(p); end
    end
    if strcmp(ME.identifier,'MATLAB:OperationTerminated')
        rethrow(ME);
    end
    warning('tmfc_parallel_pool:Pool','%s Switching to sequential computations.',ME.message);
    nAvailable = 1;
    p = [];
    createdPool = false;
end
end
