function sub_check = tmfc_FIR(tmfc,start_sub,end_sub,write_residuals,subjects_to_process)

% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% Estimates FIR GLM and optionally saves residual time-series images in
% Float32 format instead of Float64 to save disk space and reduce
% computation time.
%
% FIR task regression is used to remove co-activations from BOLD time series.
% Co-activations are simultaneous (de)activations without communication
% between brain regions.
%
% This function uses SPM.mat file (which contains the specification of the
% 1st-level GLM) to specify and estimate 1st-level GLM with FIR basis
% functions.
%
% FIR model regresses out: (1) co-activations with arbitrary hemodynamic
% response shapes and (2) confounds specified in the original SPM.mat file
% (e.g., motion, physiological noise, etc).
%
% Residual time series (Res_*.nii images stored in FIR_regression folder)
% can be further used for FC analysis to control for spurious inflation of
% FC estimates due to co-activations.
%
% GLMs are specified and estimated in memory. Residuals can be written
% during parameter estimation.
%
% Note: Parametric or time modulators present in the original GLMs will be
% removed from the FIR GLMs.
%
% FORMAT [sub_check] = tmfc_FIR(tmfc)
% Run a function starting from the first subject in the list.
%
%   tmfc.subjects.path     - Paths to individual SPM.mat files
%   tmfc.subjects.name     - Subject names within the TMFC project
%   tmfc.project_path      - Path where all results will be saved
%   tmfc.defaults.parallel - 0 or 1 (sequential or parallel computing)
%   tmfc.defaults.nWorkers - Requested maximum number of active workers (default: 4)
%   tmfc.defaults.maxmem   - Memory budget per worker (default: 2^32 = 4 GiB)
%   tmfc.defaults.headless - True or false (disable GUI and waitbars)
%   tmfc.defaults.ufp      - F-test p-threshold for ReML voxel selection
%                            If no voxels pass, relax to 0.05 and then 1.
%   tmfc.FIR.window        - FIR window length (in seconds)
%   tmfc.FIR.bins          - Number of FIR time bins
%
% FORMAT [sub_check] = tmfc_FIR(tmfc,start_sub)
% Run the function starting from a specific subject in the path list.
%
%   tmfc           - As above
%   start_sub      - Subject number in the list to start computations from
%
% FORMAT [sub_check] = tmfc_FIR(tmfc,start_sub,end_sub)
% Run the function for a specified range of subjects (inclusive).
%
%   tmfc           - As above
%   start_sub      - First subject number
%   end_sub        - Last subject number
%
% FORMAT [sub_check] = tmfc_FIR(tmfc,start_sub,end_sub,write_residuals)
% Run the function for a specified range of subjects (inclusive), with an
% option to write residual images.
%
%   write_residuals  - 0 or 1
%                      0 = do not save Res_*.nii images (default)
%                      1 = save Res_*.nii images
%
% FORMAT sub_check = tmfc_FIR(tmfc,[],[],write_residuals,subjects_to_process)
% Process an explicit list of subject indices.
%
%   subjects_to_process - Vector of unique subject indices to process
%
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru


% Check subject range and defaults
if nargin < 5 && (nargin < 2 || isempty(start_sub))
    start_sub = 1;
end
if ~isfield(tmfc,'defaults'), tmfc.defaults = struct(); end
if ~isfield(tmfc.defaults,'headless') || isempty(tmfc.defaults.headless), tmfc.defaults.headless = false; end
if ~isfield(tmfc.defaults,'parallel') || isempty(tmfc.defaults.parallel), tmfc.defaults.parallel = 0; end
if ~isfield(tmfc.defaults,'nWorkers') || isempty(tmfc.defaults.nWorkers)
    tmfc.defaults.nWorkers = 4;
end
if ~isfield(tmfc.defaults,'maxmem') || isempty(tmfc.defaults.maxmem)
    tmfc.defaults.maxmem = 2^32;
end
if ~isfield(tmfc.defaults,'ufp') || isempty(tmfc.defaults.ufp)
    try
        tmfc.defaults.ufp = spm_get_defaults('stats.fmri.ufp');
        validateattributes(tmfc.defaults.ufp,{'numeric'},{'real','finite','scalar','>=',0,'<=',1});
    catch
        tmfc.defaults.ufp = 0.001;
    end
else
    validateattributes(tmfc.defaults.ufp,{'numeric'},{'real','finite','scalar','>=',0,'<=',1});
end
validateattributes(tmfc.defaults.headless,{'numeric','logical'},{'real','finite','scalar'});
if tmfc.defaults.headless ~= 0 && tmfc.defaults.headless ~= 1
    error('tmfc_FIR:Headless','headless must be 0 or 1.');
end
validateattributes(tmfc.defaults.parallel,{'numeric','logical'},{'real','finite','scalar'});
if tmfc.defaults.parallel ~= 0 && tmfc.defaults.parallel ~= 1
    error('tmfc_FIR:Parallel','parallel must be 0 or 1.');
end
validateattributes(tmfc.defaults.nWorkers,{'numeric'},{'real','finite','scalar','integer','positive'});
validateattributes(tmfc.defaults.maxmem,{'numeric'},{'real','finite','scalar','positive'});
showGUI = ~tmfc.defaults.headless && usejava('desktop');
nW = double(tmfc.defaults.nWorkers);
maxmem = double(tmfc.defaults.maxmem);
tmfc.defaults.maxmem = maxmem;
nSub = numel(tmfc.subjects);
if nargin < 5
    if nargin < 3 || isempty(end_sub)
        end_sub = nSub;
    end
    validateattributes(start_sub,{'numeric'},{'scalar','integer','>=',1,'<=',nSub});
    validateattributes(end_sub,{'numeric'},{'scalar','integer','>=',start_sub,'<=',nSub});
    subjects_to_process = start_sub:end_sub;
else
    if ~isempty(start_sub) || ~isempty(end_sub)
        error('tmfc_FIR:InvalidSubjectSelection','Specify either a subject range or a list of subject indices.');
    end
    validateattributes(subjects_to_process,{'numeric'},{'vector','nonempty','real','finite','integer','>=',1,'<=',nSub});
    subjects_to_process = subjects_to_process(:)';
    if numel(unique(subjects_to_process)) ~= numel(subjects_to_process)
        error('tmfc_FIR:DuplicateSubjects','Subject indices must be unique.');
    end
end
nSubRun = numel(subjects_to_process);
showWaitbar = showGUI && nSubRun > 1;
sub_check = zeros(1,nSub);
nDoneBefore = 0;
if nargin < 3 && start_sub > 1
    sub_check(1:start_sub-1) = 1;
elseif nargin >= 5 && showGUI && isfield(tmfc.subjects,'FIR')
    previous_done = [tmfc.subjects.FIR] == 1;
    if numel(previous_done) == nSub
        previous_done(subjects_to_process) = false;
        nDoneBefore = nnz(previous_done);
    end
end
if nargin < 4 || isempty(write_residuals)
    write_residuals = 0;
end
validateattributes(write_residuals,{'numeric','logical'},{'real','finite','scalar'});
if write_residuals ~= 0 && write_residuals ~= 1
    error('tmfc_FIR:Residuals','write_residuals must be 0 or 1.');
end
if ~isfield(tmfc.subjects,'name')
    for iSub = 1:nSub
        tmfc.subjects(iSub).name = sprintf('Subject_%04d',iSub);
    end
end

% Initialize SPM
spm('defaults','fmri');
spm_get_defaults('cmdline',true);

% Restore GUI if computations are interrupted
if showGUI
    cleanupObj = onCleanup(@unfreeze_after_ctrl_c);
end

% Select sequential or parallel computations
useParSub = false;
if tmfc.defaults.parallel == 1 && nW > 1 && nSubRun > 1
    nW = tmfc_FIR_parallel_workers(tmfc.defaults,maxmem,nSubRun,showGUI);
    useParSub = nW > 1;
end

% Initialize GUI progress
D = []; w = [];
start_time = tic;
if showGUI
    try
        figure(findobj('Tag','TMFC_GUI'));
        main_GUI = guidata(findobj('Tag','TMFC_GUI'));
        set(main_GUI.TMFC_GUI_S8,'String','Updating...', ...
            'ForegroundColor',[0.772 0.353 0.067]);
    end
end
if showWaitbar
    if ~useParSub
        w = waitbar(0,'Please wait...','Name','FIR task regression','Tag','tmfc_waitbar');
    else
        try % Waitbar for MATLAB R2017a and higher
            D = parallel.pool.DataQueue;
            w = waitbar(0,'Please wait...','Name','FIR task regression','Tag','tmfc_waitbar');
            afterEach(D,@tmfc_FIR_parfor_waitbar);
            tmfc_FIR_parfor_waitbar(w,nSubRun);
        catch % No waitbar for MATLAB R2016b and earlier
            D = [];
            opts = struct('WindowStyle','non-modal','Interpreter','tex');
            w = warndlg({'\fontsize{12}Sorry, waitbar progress update is not available for parallel computations in MATLAB R2016b and earlier.',[],...
                'Please wait until all computations are completed.',[],...
                'If you want to interrupt computations:',...
                '   1) Do not close this window;',...
                '   2) Select MATLAB main window;',...
                '   3) Press Ctrl+C.'},'Please wait...',opts);
        end
    end
end

% -------------------------------------------------------------------------
% Subject loop
% -------------------------------------------------------------------------
% ======================= Sequential computing ============================
if ~useParSub
    for kSub = 1:nSubRun
        iSub = subjects_to_process(kSub);
        sub_check(iSub) = tmfc_FIR_one_subject(tmfc,iSub,write_residuals);
        if showGUI
            try
                main_GUI = guidata(findobj('Tag','TMFC_GUI'));
                set(main_GUI.TMFC_GUI_S8,'String',sprintf('%d/%d done',nDoneBefore + nnz(sub_check),nSub), ...
                    'ForegroundColor',[0.219 0.341 0.137]);
            end
        end
        if showWaitbar
            try
                count_sub = kSub;
                time_remaining = toc(start_time)/count_sub*(nSubRun-kSub);
                hms = fix(mod(time_remaining,[0 3600 60])./[3600 60 1]);
                progress = count_sub/nSubRun;
                waitbar(progress,w,[num2str(progress*100,'%.f') '%, ' ...
                    num2str(hms(1),'%02.f') ':' num2str(hms(2),'%02.f') ':' ...
                    num2str(hms(3),'%02.f') ' [hr:min:sec] remaining']);
            end
        end
        fprintf('FIR: subject %d completed (%d/%d selected, %.1f min).\n',iSub,kSub,nSubRun,toc(start_time)/60);
    end
% ======================== Parallel computing =============================
else
    run_check = zeros(1,nSubRun);
    parfor (kSub = 1:nSubRun,nW)
        iSub = subjects_to_process(kSub);
        run_check(kSub) = tmfc_FIR_one_subject(tmfc,iSub,write_residuals);
        if showWaitbar && ~isempty(D)
            try, send(D,[]); end
        end
    end
    sub_check(subjects_to_process) = run_check;
    if showGUI
        try
            main_GUI = guidata(findobj('Tag','TMFC_GUI'));
            set(main_GUI.TMFC_GUI_S8,'String',sprintf('%d/%d done',nDoneBefore + nnz(sub_check),nSub), ...
                'ForegroundColor',[0.219 0.341 0.137]);
        end
    end
    fprintf('FIR: %d subjects completed (%.1f min).\n',nSubRun,toc(start_time)/60);
end
% Close waitbar
if showWaitbar
    try, delete(w); end
end

function unfreeze_after_ctrl_c()
    try
        delete(findall(0,'type','figure','Tag', 'tmfc_waitbar'));
        GUI = guidata(findobj('Tag','TMFC_GUI'));
        set([GUI.TMFC_GUI_B1, GUI.TMFC_GUI_B2, GUI.TMFC_GUI_B3, GUI.TMFC_GUI_B4,...
           GUI.TMFC_GUI_B5a, GUI.TMFC_GUI_B5b, GUI.TMFC_GUI_B6, GUI.TMFC_GUI_B7,...
           GUI.TMFC_GUI_B8, GUI.TMFC_GUI_B9,...
           GUI.TMFC_GUI_B12a,GUI.TMFC_GUI_B12b,GUI.TMFC_GUI_B13a,GUI.TMFC_GUI_B13b,...
           GUI.TMFC_GUI_B14a, GUI.TMFC_GUI_B14b], 'Enable', 'on');
    end
end
end

%% ========================================================================

%--------------------------------------------------------------------------
% FIR for one subject
%--------------------------------------------------------------------------
function ok = tmfc_FIR_one_subject(tmfc,iSub,write_residuals)
    cd(tmfc.project_path);
    restoreDir = onCleanup(@() cd(tmfc.project_path));
    ok = 0;
    tmp = load(tmfc.subjects(iSub).path,'SPM');
    SPM = tmp.SPM;
    clear tmp
    hasSpace = isfield(SPM,'space');
    if hasSpace
        space = SPM.space;
    end
    isConcat = numel(SPM.nscan) ~= numel(SPM.Sess);
    concatScans = SPM.nscan;
    isRWLS = strcmpi(SPM.xVi.form,'wls');
    subdir = fullfile(tmfc.project_path,'FIR_regression',tmfc.subjects(iSub).name);
    if exist(subdir,'dir'), rmdir(subdir,'s'); end
    mkdir(subdir);
    job = struct();
    job.dir = {subdir};
    job.timing.units = SPM.xBF.UNITS;
    job.timing.RT = SPM.xY.RT;
    job.timing.fmri_t = SPM.xBF.T;
    job.timing.fmri_t0 = SPM.xBF.T0;

    for jSess = 1:length(SPM.Sess)

        % Functional images
        if isConcat == 0
            for kImage = 1:SPM.nscan(jSess)
                job.sess(jSess).scans{kImage,1} = ...
                    [SPM.xY.VY(SPM.Sess(jSess).row(kImage)).fname ',' ...
                    num2str(SPM.xY.VY(SPM.Sess(jSess).row(kImage)).n(1))];
            end
        else
            for kImage = 1:size(SPM.xY.VY,1)
                job.sess(jSess).scans{kImage,1} = ...
                    [SPM.xY.VY(SPM.Sess(jSess).row(kImage)).fname ',' ...
                    num2str(SPM.xY.VY(SPM.Sess(jSess).row(kImage)).n(1))];
            end
        end

        job.sess(jSess).cond = struct('name',{},'onset',{},'duration',{},'tmod',{},'pmod',{},'orth',{});

        % Conditions
        kCond2 = 0;
        RT   = SPM.xY.RT;
        if isConcat
            runScans = SPM.nscan(:)';
        else
            runScans = numel(SPM.Sess(jSess).row);
        end
        tStart = [0 cumsum(runScans(1:end-1))] * RT;
        tMax = (cumsum(runScans)-1) * RT - tmfc.FIR.window;

        for kCond = 1:length(SPM.Sess(jSess).U)

            ons = SPM.Sess(jSess).U(kCond).ons;

            % Convert onsets to seconds
            if strcmpi(SPM.xBF.UNITS,'scans')
                ons_sec = ons * RT;
            else
                ons_sec = ons;
            end

            % Keep onsets with a complete FIR window within each run
            keep = false(size(ons_sec));
            for jRun = 1:numel(runScans)
                keep = keep | (ons_sec >= tStart(jRun) & ons_sec <= tMax(jRun));
            end
            if ~any(keep)
                continue
            end

            kCond2 = kCond2 + 1;

            job.sess(jSess).cond(kCond2).name = SPM.Sess(jSess).U(kCond).name{1};
            job.sess(jSess).cond(kCond2).onset = ons(keep);
            job.sess(jSess).cond(kCond2).duration = 0;
            job.sess(jSess).cond(kCond2).tmod = 0;
            job.sess(jSess).cond(kCond2).pmod = struct('name', {}, 'param', {}, 'poly', {});
            job.sess(jSess).cond(kCond2).orth = 1;
        end

        clear kCond2 RT runScans tStart tMax jRun ons ons_sec keep

        job.sess(jSess).regress = struct('name',{},'val',{});
        % Confounds
        for kConf = 1:length(SPM.Sess(jSess).C.name)
            job.sess(jSess).regress(kConf).name = SPM.Sess(jSess).C.name{1,kConf};
            job.sess(jSess).regress(kConf).val = SPM.Sess(jSess).C.C(:,kConf);
        end

        job.sess(jSess).multi = {''};
        job.sess(jSess).multi_reg = {''};
        job.sess(jSess).hpf = SPM.xX.K(jSess).HParam;
    end

    job.fact = struct('name', {}, 'levels', {});
    job.bases.fir.length = tmfc.FIR.window;
    job.bases.fir.order = tmfc.FIR.bins;
    job.volt = 1;
    job.global = SPM.xGX.iGXcalc;
    job.mthresh = SPM.xM.gMT;

    if isfield(SPM.xM,'VM') && ~isempty(SPM.xM.VM)
        job.mask = {SPM.xM.VM.fname};
    else
        job.mask = {''};
    end

    if any(strcmpi(SPM.xVi.form,{'i.i.d','i.i.d.','none'}))
        job.cvi = 'None';
    elseif strcmpi(SPM.xVi.form,'FAST')
        job.cvi = 'FAST';
    else
        job.cvi = 'AR(1)';
    end

    % Specify FIR GLM
    SPM = tmfc_fmri_spec(job);
    if isConcat, SPM = tmfc_fmri_concatenate(SPM,concatScans); end
    SPM.swd = subdir;
    if isRWLS
        SPM.xVi.form = 'wls';
        nScan = size(SPM.xX.X,1);
        SPM.xVi.Vi = cell(1,nScan);
        for j = 1:nScan
            SPM.xVi.Vi{j} = sparse(j,j,1,nScan,nScan);
        end
        if isfield(SPM.xVi,'V'), SPM.xVi = rmfield(SPM.xVi,'V'); end
    end

    % Estimate FIR GLM
    cd(subdir);
    SPM = tmfc_GLM_estimate(SPM,tmfc.defaults,isRWLS,write_residuals);
    if hasSpace
        SPM.space = space;
    end
    info = whos('SPM');
    if info.bytes >= 2^31
        save('SPM.mat','SPM','-v7.3');
    else
        save('SPM.mat','SPM','-v6');
    end
    % Save GLM batch after successful estimation
    matlabbatch = {struct('spm',struct('stats',struct('fmri_spec',job)))};
    save('_tmp_GLM_batch.mat','matlabbatch');
    [moved,msg] = movefile('_tmp_GLM_batch.mat','GLM_batch.mat','f');
    if ~moved, error('tmfc_FIR:Publish','Failed to publish GLM batch: %s',msg); end
    ok = 1;
end

%--------------------------------------------------------------------------
% Select the number of parallel workers
%--------------------------------------------------------------------------
function nW = tmfc_FIR_parallel_workers(defaults,maxmem,nJobs,showGUI)
    requested = min(double(defaults.nWorkers),nJobs);
    [nW,p] = tmfc_parallel_pool(defaults,false);
    nW = min(nW,nJobs);
    if nW < 2, nW = 1; return; end

    % Check RAM before opening a pool (or when reusing an existing pool)
    warned = [false false];
    if isempty(p) || isa(p.Cluster,'parallel.cluster.Local')
        warned = tmfc_FIR_check_ram(nW,maxmem,showGUI,warned);
    else
        warning('tmfc_FIR:RemoteRAM','RAM preflight is unavailable for the existing non-local pool.');
    end

    if isempty(p)
        [nAvailable,p,createdPool] = tmfc_parallel_pool(defaults,true);
        nW = min(nW,nAvailable);
        if nW < 2
            if createdPool, delete(p); end
            nW = 1;
            return;
        end

        % Recheck RAM after the newly started worker processes occupy RAM
        if createdPool
            try
                tmfc_FIR_check_ram(nW,maxmem,showGUI,warned);
            catch ME
                % Cancellation is not a pool failure: do not switch to SEQ
                try, delete(p); end
                rethrow(ME);
            end
        end
    end
    if nW < requested
        fprintf('FIR: number of active workers reduced from %d to %d.\n',requested,nW);
    end
end

%--------------------------------------------------------------------------
% Conservative RAM preflight. maxmem is a budget, not a hard allocation cap.
%--------------------------------------------------------------------------
function warned = tmfc_FIR_check_ram(nActive,maxmem,showGUI,warned)
    availableRAM = tmfc_available_ram();
    % Track unknown-RAM and memory-budget warnings separately
    if ~isfinite(availableRAM)
        if ~warned(1)
            warning('tmfc_FIR:UnknownRAM','Available physical RAM could not be determined. Parallel memory has not been verified.');
            warned(1) = true;
        end
        return;
    end
    budgetBytes = nActive*maxmem;
    if budgetBytes > 0.8*availableRAM && ~warned(2)
        msg = sprintf(['Potentially insufficient RAM for parallel FIR.\n\n' ...
            'Available physical RAM: %.2f GiB\n' ...
            'Active workers: %d\n' ...
            'maxmem per worker: %.2f GiB\n' ...
            'Estimated computational budget: %.2f GiB\n\n' ...
            'Consider reducing nWorkers or maxmem.\n' ...
            'The budget is not a hard limit on memory use.'], ...
            availableRAM/2^30,nActive,maxmem/2^30,budgetBytes/2^30);
        warning('tmfc_FIR:MemoryBudget','%s',msg);
        if showGUI
            answer = questdlg(msg,'FIR memory warning','Continue','Cancel','Cancel');
            if ~strcmp(answer,'Continue')
                error('tmfc_FIR:MemoryCancelled','FIR cancelled before estimation. Adjust nWorkers or maxmem.');
            end
        end
        warned(2) = true;
    end
end

%--------------------------------------------------------------------------
% Waitbar for parallel mode
%--------------------------------------------------------------------------
function tmfc_FIR_parfor_waitbar(waitbarHandle,iterations)
    persistent w nSub start_time count_sub
    if nargin == 2
        w = waitbarHandle;
        nSub = iterations;
        start_time = tic;
        count_sub = 0;
    else
        count_sub = count_sub+1;
        if ~isempty(w) && ishandle(w)
            elapsed_time = toc(start_time);
            time_per_sub = elapsed_time/count_sub;
            time_remaining = (nSub-count_sub)*time_per_sub;
            hms = fix(mod(time_remaining,[0 3600 60])./[3600 60 1]);
            try
                waitbar(count_sub/nSub,w,[num2str(count_sub/nSub*100,'%.f') '%, ' ...
                    num2str(hms(1),'%02.f') ':' num2str(hms(2),'%02.f') ':' ...
                    num2str(hms(3),'%02.f') ' [hr:min:sec] remaining']);
            end
        end
    end
end
