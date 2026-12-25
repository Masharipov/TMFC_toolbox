function sub_check = tmfc_LSS(tmfc,start_sub,end_sub,subjects_to_process)

% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% For each individual trial, the Least-Squares Separate (LSS) approach
% estimates a separate GLM with two regressors. The first regressor models
% the expected BOLD response to the current trial of interest, and the 
% second (nuisance) regressor models the BOLD response to all other trials
% (of interest and no interest). For trials of no interest (e.g., errors),
% individual GLMs are not estimated. Trials of no interest are used only
% for the second (nuisance) regressor.
%
% This function uses SPM.mat file (which contains the specification of the
% 1st-level GLM with canonical HRF) to specify and estimate 1st-level GLMs
% for each individual trial of interest (LSS approach).
%
% Functional data are loaded once per run and reused across trials.
% GLMs are specified and estimated in memory, retaining separate
% ReML/rWLS covariance estimation for each trial.
%
% Note: If the original GLMs contain parametric or time modulators, they
% will be removed from the LSS GLMs. If the original GLMs contain time and
% dispersion derivatives, they will be removed from the LSS GLMs.
%
% FORMAT [sub_check] = tmfc_LSS(tmfc)
% Run a function starting from the first subject in the list.
%
%   tmfc.subjects.path     - Paths to individual SPM.mat files
%   tmfc.subjects.name     - Subject names within the TMFC project
%   tmfc.subjects.nScan    - Optional: SPM.nscan (scan counts per run, row vector)
%   tmfc.subjects.nVox     - Optional: SPM.xVol.S (original GLM mask voxel count)
%   tmfc.subjects.nSess    - Optional: number of SPM.Sess elements
%   tmfc.subjects.nTrials  - Optional: cell array, one cell per SPM.Sess;
%                            each cell holds event counts in SPM.Sess(s).U order
%   tmfc.project_path      - Path where all results will be saved
%   tmfc.defaults.parallel - 0 or 1 (sequential or parallel computing)
%   tmfc.defaults.nWorkers - Requested maximum number of active workers (default: 4)
%   tmfc.defaults.maxmem   - Memory budget in bytes (default: 2^32 = 4 GiB)
%   tmfc.defaults.headless - True or false (disable GUI and waitbars)
%   tmfc.defaults.ufp      - F-test p-threshold for ReML voxel selection
%                            If no voxels pass, relax to 0.05 and then 1.
%
%   tmfc.session_mode      - 'strict' or 'repeated'
%                            'strict'   - use the selected run-specific conditions
%                            'repeated' - process the same conditions across all runs
%
%   tmfc.LSS.conditions           - List of conditions of interest
%   tmfc.LSS.conditions.sess      - Session number 
%                                   (as specified in SPM.Sess)
%   tmfc.LSS.conditions.number    - Condition number
%                                   (as specified in SPM.Sess.U)
%   tmfc.LSS.conditions.name      - Condition name
%                                   (as specified in SPM.Sess.U.name)
%   tmfc.LSS.conditions.file_name - Condition-specific file names:
%   (['[Run_' num2str(iSess) ']_[Cond_' num2str(jCond) ']_[' ...
%    regexprep(char(SPM.Sess(iSess).U(jCond).name(1)),' ','_') ']'];)
%
% Run (session) number and condition number must match the original SPM.mat file.
% Consider, for example, a task design with two runs (SPM sessions). Both runs 
% contain three task regressors for "Cond A", "Cond B" and "Errors". If
% you are only interested in comparing "Cond A" and "Cond B", the following
% structure must be specified (see tmfc_conditions_GUI and tmfc_get_conditions):
%
%   tmfc.LSS.conditions(1).sess   = 1;     
%   tmfc.LSS.conditions(1).number = 1; 
%   tmfc.LSS.conditions(1).name = 'Cond_A';
%   tmfc.LSS.conditions(1).file_name = '[Run_1]_[Cond_1]_[Cond_A]';  
%
%   tmfc.LSS.conditions(2).sess   = 1;
%   tmfc.LSS.conditions(2).number = 2;
%   tmfc.LSS.conditions(2).name = 'Cond_B';
%   tmfc.LSS.conditions(2).file_name = '[Run_1]_[Cond_2]_[Cond_B]';  
%
%   tmfc.LSS.conditions(3).sess   = 2;
%   tmfc.LSS.conditions(3).number = 1;
%   tmfc.LSS.conditions(3).name = 'Cond_A';
%   tmfc.LSS.conditions(3).file_name = '[Run_2]_[Cond_1]_[Cond_A]';  
%
%   tmfc.LSS.conditions(4).sess   = 2;
%   tmfc.LSS.conditions(4).number = 2;
%   tmfc.LSS.conditions(4).name = 'Cond_B';
%   tmfc.LSS.conditions(4).file_name = '[Run_2]_[Cond_2]_[Cond_B]'; 
%
% FORMAT [sub_check] = tmfc_LSS(tmfc, start_sub)
% Run the function starting from a specific subject in the path list.
%
%   tmfc           - As above
%   start_sub      - Subject number in the list to start computations from
%
% FORMAT [sub_check] = tmfc_LSS(tmfc, start_sub, end_sub)
% Run the function for a specified range of subjects (inclusive).
%
%   tmfc           - As above
%   start_sub      - First subject number
%   end_sub        - Last subject number
%
% FORMAT sub_check = tmfc_LSS(tmfc,[],[],subjects_to_process)
% Process an explicit list of subject indices.
%
%   subjects_to_process - Vector of unique subject indices to process
%
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

% Check subject range and defaults
if nargin < 4 && (nargin < 2 || isempty(start_sub))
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
    error('tmfc_LSS:Headless','headless must be 0 or 1.');
end
showGUI = ~tmfc.defaults.headless && usejava('desktop');

% Check subject names
nSub = numel(tmfc.subjects);
if ~isfield(tmfc.subjects,'name')
    for iSub = 1:nSub
        tmfc.subjects(iSub).name = sprintf('Subject_%04d',iSub);
    end
end

% Check session mode
if ~isfield(tmfc,'session_mode'), tmfc.session_mode = 'strict'; end
if ~any(strcmp(tmfc.session_mode,{'strict','repeated'}))
    error('tmfc_LSS:SessionMode','session_mode must be strict or repeated.');
end

validateattributes(tmfc.defaults.parallel,{'numeric','logical'},{'real','finite','scalar'});
if tmfc.defaults.parallel ~= 0 && tmfc.defaults.parallel ~= 1
    error('tmfc_LSS:Parallel','parallel must be 0 or 1.');
end
validateattributes(tmfc.defaults.nWorkers,{'numeric'},{'real','finite','scalar','integer','positive'});
validateattributes(tmfc.defaults.maxmem,{'numeric'},{'real','finite','scalar','positive'});
nW = double(tmfc.defaults.nWorkers);
maxmem = double(tmfc.defaults.maxmem);
tmfc.defaults.maxmem = maxmem;
if nargin < 4
    if nargin < 3 || isempty(end_sub)
        end_sub = nSub;
    end
    validateattributes(start_sub,{'numeric'},{'scalar','integer','>=',1,'<=',nSub});
    validateattributes(end_sub,{'numeric'},{'scalar','integer','>=',start_sub,'<=',nSub});
    subjects_to_process = start_sub:end_sub;
else
    if ~isempty(start_sub) || ~isempty(end_sub)
        error('tmfc_LSS:InvalidSubjectSelection','Specify either a subject range or a list of subject indices.');
    end
    validateattributes(subjects_to_process,{'numeric'},{'vector','nonempty','real','finite','integer','>=',1,'<=',nSub});
    subjects_to_process = subjects_to_process(:)';
    if numel(unique(subjects_to_process)) ~= numel(subjects_to_process)
        error('tmfc_LSS:DuplicateSubjects','Subject indices must be unique.');
    end
end
nSubRun = numel(subjects_to_process);
sub_check = repmat(struct('session',[]),1,nSub);
nDoneBefore = 0;
if nargin < 4
    nDoneBefore = start_sub-1;
elseif showGUI && isfield(tmfc.defaults,'main_progress_completed')
    previous_done = logical(tmfc.defaults.main_progress_completed(:)');
    if numel(previous_done) == nSub
        previous_done(subjects_to_process) = false;
        nDoneBefore = nnz(previous_done);
    end
end

% Initialize SPM
spm('defaults','fmri');
spm_get_defaults('cmdline',true);

if showGUI
    cleanupObj = onCleanup(@unfreeze_after_ctrl_c);
end

% Select the parallelization strategy before opening a pool
% Attempt to select the optimal mode based on previous empirical tests on different PCs
useParSub = false;
useParTrial = false;
mode = 'SEQ';
cacheBytes = [];
allCached = [];
canParallel = false;
if tmfc.defaults.parallel == 1 && nW > 1
    hasPCT = (exist('parfor','builtin')==5) && license('test','Distrib_Computing_Toolbox');
    if hasPCT
        p = gcp('nocreate');
        if ~isempty(p)
            nW = min(nW,p.NumWorkers);
        else
            cluster = parcluster('local');
            nW = min(nW,cluster.NumWorkers);
        end
    end
    if ~hasPCT
        warning('tmfc_LSS:NoPCT','Parallel Computing Toolbox is unavailable. Switching to sequential computations.');
    elseif nW > 1
        [cacheBytes,allCached,S,V,R,sub] = tmfc_LSS_cache_requirements(tmfc,subjects_to_process,maxmem);
        if any(~isfinite(cacheBytes))
            warning('tmfc_LSS:UnknownWorkload','Cannot estimate subject workload from SPM.mat. Switching to sequential computations.');
        else
            canParallel = true;
            mode = tmfc_LSS_select_mode(S,V,R,sub,nSubRun,nW,maxmem);
            useParSub = strcmp(mode,'PAR_SUB');
            useParTrial = strcmp(mode,'PAR_TRIAL');
            clear S V R sub
        end
    end
end

% Check memory only for the selected parallel strategy. Do not open a pool
% for SEQ. A larger existing process pool can be reused with a parfor limit.
if useParSub || useParTrial
    if ~canParallel
        error('tmfc_LSS:ParallelUnavailable','Cannot use the selected parallel strategy.');
    end
    p = gcp('nocreate');
    if isempty(p)
        localPool = true;
    else
        tmfc_LSS_validate_pool(p,nW);
        localPool = isa(p.Cluster,'parallel.cluster.Local');
    end
    if useParSub
        mode = 'PAR_SUB';
        nActive = min(nW,nSubRun);
        sortedCache = sort(cacheBytes,'descend');
        estimatedCache = sum(sortedCache(1:nActive));
        estimatedBudget = nActive*maxmem;
    else
        mode = 'PAR_TRIAL';
        % A copy of the current session cache is retained by the client
        % and by each active process worker. Use nW as an upper bound.
        nActive = nW;
        estimatedCache = (nActive+1)*max(cacheBytes);
        estimatedBudget = nActive*maxmem+max(cacheBytes);
    end
    if localPool
        warned = tmfc_LSS_check_ram(estimatedCache,estimatedBudget,nActive,maxmem,showGUI,false);
    else
        warning('tmfc_LSS:RemoteRAM','RAM preflight is unavailable for the existing non-local pool.');
    end
    if isempty(p)
        p = tmfc_LSS_ensure_pool(nW);
        try
            % The newly started worker processes already occupy physical RAM
            tmfc_LSS_check_ram(estimatedCache,estimatedBudget,nActive,maxmem,showGUI,warned);
        catch ME
            % Close only the pool created by this invocation if preflight fails
            try, delete(p); end
            rethrow(ME);
        end
    end
end
if canParallel
    fprintf('LSS: %s; cached subjects (estimated): %d/%d; requested workers: %d.\n', ...
        mode,nnz(allCached),nSubRun,nW);
else
    fprintf('LSS: %s; requested workers: %d.\n',mode,nW);
end

% Initialize GUI progress reporting only in interactive mode
D = []; w = [];
showWaitbar = showGUI && nSubRun > 1;
start_time = tic;
if showGUI
    try, figure(findobj('Tag','TMFC_GUI')); end
    try
        main_GUI = guidata(findobj('Tag','TMFC_GUI'));
        set(main_GUI.TMFC_GUI_S6,'String','Updating...', ...
            'ForegroundColor',[0.772 0.353 0.067]);
    end
end
if showWaitbar
    if ~useParSub
        w = waitbar(0,'Please wait...','Name','LSS regression','Tag','tmfc_waitbar');
    else
        try % Waitbar for MATLAB R2017a and higher
            D = parallel.pool.DataQueue;
            w = waitbar(0,'Please wait...','Name','LSS regression','Tag','tmfc_waitbar');
            afterEach(D,@tmfc_LSS_parfor_waitbar);
            tmfc_LSS_parfor_waitbar(w,nSubRun);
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
try
    % ===================== Subjects: sequential ==========================
    if ~useParSub
        count_sub = 1;
        for kSub = 1:nSubRun
            iSub = subjects_to_process(kSub);
            sub_check(iSub) = tmfc_LSS_one_subject(tmfc,iSub,useParTrial,nW);

            % Update GUI progress
            if showGUI
                try
                    main_GUI = guidata(findobj('Tag','TMFC_GUI'));
                    set(main_GUI.TMFC_GUI_S6,'String', ...
                        sprintf('%d/%d done',nDoneBefore + kSub,nSub), ...
                        'ForegroundColor',[0.219 0.341 0.137]);
                end
            end

            % Update waitbar
            if showWaitbar
                elapsed_time = toc(start_time);
                time_per_sub = elapsed_time/count_sub;
                count_sub = count_sub+1;
                time_remaining = (nSubRun-kSub)*time_per_sub;
                hms = fix(mod(time_remaining,[0 3600 60])./[3600 60 1]);
                progress = kSub/nSubRun;
                try
                    waitbar(progress,w,[num2str(progress*100,'%.f') '%, ' ...
                        num2str(hms(1),'%02.f') ':' num2str(hms(2),'%02.f') ':' ...
                        num2str(hms(3),'%02.f') ' [hr:min:sec] remaining']);
                end
            end
            fprintf('LSS: subject %d completed (%d/%d selected, %.1f min).\n',iSub,kSub,nSubRun,toc(start_time)/60);
        end
    % ====================== Subjects: parallel ===========================    
    else
        run_check = repmat(struct('session',[]),1,nSubRun);
        parfor (kSub = 1:nSubRun,nW)
            iSub = subjects_to_process(kSub);
            run_check(kSub) = tmfc_LSS_one_subject(tmfc,iSub,false,nW);
            if showWaitbar && ~isempty(D)
                try, send(D,[]); end
            end
        end
        sub_check(subjects_to_process) = run_check;
        if showGUI
            try
                main_GUI = guidata(findobj('Tag','TMFC_GUI'));
                set(main_GUI.TMFC_GUI_S6,'String', ...
                    sprintf('%d/%d done',nDoneBefore + nSubRun,nSub), ...
                    'ForegroundColor',[0.219 0.341 0.137]);
            end
        end
        fprintf('LSS: %d subjects completed (%.1f min).\n',nSubRun,toc(start_time)/60);
    end
catch ME
    fprintf('\n%s\n  TMFC LSS FAILED\n%s\n',repmat('=',1,30),repmat('=',1,30));
    rethrow(ME);
end

% Close waitbar
if showWaitbar
    try, delete(w); end
end

function unfreeze_after_ctrl_c()
    try
        delete(findall(0,'type','figure','Tag','tmfc_waitbar'));
        GUI = guidata(findobj('Tag','TMFC_GUI'));
        set([GUI.TMFC_GUI_B1, GUI.TMFC_GUI_B2, GUI.TMFC_GUI_B3, GUI.TMFC_GUI_B4,...
            GUI.TMFC_GUI_B5a, GUI.TMFC_GUI_B5b, GUI.TMFC_GUI_B6, GUI.TMFC_GUI_B7,...
            GUI.TMFC_GUI_B8, GUI.TMFC_GUI_B9, ...
            GUI.TMFC_GUI_B12a,GUI.TMFC_GUI_B12b,GUI.TMFC_GUI_B13a,GUI.TMFC_GUI_B13b,...
            GUI.TMFC_GUI_B14a, GUI.TMFC_GUI_B14b], 'Enable','on');
    end
end
end

%% ========================================================================

%--------------------------------------------------------------------------
% LSS for one subject
%--------------------------------------------------------------------------
function out = tmfc_LSS_one_subject(tmfc,iSub,useParTrial,nW)
    tmp = load(tmfc.subjects(iSub).path,'SPM');
    SPM = tmp.SPM;
    clear tmp
    conds = tmfc.LSS.conditions;

    if strcmp(tmfc.session_mode,'repeated')
        sess_list = 1:numel(SPM.Sess);
    else
        sess_list = unique([conds.sess]);
    end

    subdir = fullfile(tmfc.project_path,'LSS_regression',tmfc.subjects(iSub).name);
    % Prepare subject output folders
    cd(tmfc.project_path);
    if exist(subdir,'dir'), rmdir(subdir,'s'); end
    mkdir(fullfile(subdir,'Betas'));
    mkdir(fullfile(subdir,'GLM_batches'));
    out.session = struct([]);

    % Check if SPM.mat has concatenated sessions 
    % (if spm_fmri_concatenate.m script was used)
    isConcat = numel(SPM.nscan) ~= numel(SPM.Sess);

    % Check rWLS
    isRWLS = strcmpi(SPM.xVi.form,'wls');

    % Loop through sessions
    for sidx = 1:numel(sess_list)
        s = sess_list(sidx);
        [trials,others] = tmfc_LSS_events(SPM,conds,s,tmfc.session_mode);
        nTrials = numel(trials.onset);
        if nTrials == 0, continue, end
        if numel(trials.onset) + numel(others.onset) < 2
            error('tmfc_LSS:Trials','At least two events are required to construct Other_trials.');
        end
        parallel_note = '';
        if useParTrial, parallel_note = ' (parallel trials)'; end
        fprintf('LSS: subject %d, session %d, %d trials%s.\n',iSub,s,nTrials,parallel_note);

        % Shared input file list and nuisance regressors for the full run
        scan_names = tmfc_LSS_scan_names(SPM,s);
        common = tmfc_LSS_spec_common(SPM,s,scan_names);

        % First trial is used to calculate SPM grand-mean scaling, thresholds
        % and image headers exactly once, via the shared helper
        firstjob = tmfc_LSS_trial_job(common,trials,others,1,subdir,s);
        SPM_LSS = tmfc_fmri_spec(firstjob);
        if isConcat, SPM_LSS = tmfc_fmri_concatenate(SPM_LSS,SPM.nscan); end
        fmriData = tmfc_LSS_cache(SPM_LSS,tmfc.defaults.maxmem);

        % Precompute the ESS baseline once per session
        if ~isRWLS
            fmriData = tmfc_LSS_prepare_rssB(fmriData,SPM_LSS);
        end
        
        % Loop through trials of interest
        condition = struct([]);
        ok = zeros(1,nTrials);
        if useParTrial && nTrials > 1
            parfor (k = 1:nTrials,nW)
                tmfc_LSS_one_trial(common,trials,others,k,subdir,s, ...
                    SPM.nscan,isConcat,isRWLS,fmriData,tmfc.defaults);
                ok(k) = 1;
            end
        else
            for k = 1:nTrials
                tmfc_LSS_one_trial(common,trials,others,k,subdir,s, ...
                    SPM.nscan,isConcat,isRWLS,fmriData,tmfc.defaults);
                ok(k) = 1;
            end
        end
        for k = 1:nTrials
            c = trials.cond(k); j = trials.number(k);
            condition(c).trials(j) = ok(k);
        end
        out.session(s).condition = condition;
        % Release the current run cache before allocating the next one.
        clear fmriData SPM_LSS
    end
end

%--------------------------------------------------------------------------
% Get trials of interest and trials of no interest
%--------------------------------------------------------------------------
function [trials,other] = tmfc_LSS_events(SPM,conds,s,mode)
    trials = struct('onset',[],'duration',[],'cond',[],'number',[],'names',{{}});
    chosen = [];
    for c = 1:numel(conds)
        if strcmp(mode,'repeated') || conds(c).sess == s
            ix = conds(c).number;
            if ix < 1 || ix > numel(SPM.Sess(s).U)
                error('tmfc_LSS:Condition','Condition %d missing in session %d.',ix,s);
            end
            U = SPM.Sess(s).U(ix);
            ons = U.ons(:);
            dur = U.dur(:);
            if numel(dur) == 1 && numel(ons) > 1, dur = repmat(dur,numel(ons),1); end
            if numel(dur) ~= numel(ons), error('tmfc_LSS:Duration','Incorrect duration count.'); end
            trials.onset = [trials.onset;ons]; 
            trials.duration = [trials.duration;dur];
            trials.cond = [trials.cond;repmat(ix,numel(ons),1)]; 
            trials.number = [trials.number;(1:numel(ons))'];
            trials.names = [trials.names;repmat(U.name(1),numel(ons),1)];
            chosen = [chosen ix]; 
        end
    end
    notChosen = setdiff(1:numel(SPM.Sess(s).U),chosen);
    other.onset = [];
    other.duration = [];
    for ix = notChosen
        ons = SPM.Sess(s).U(ix).ons(:);
        dur = SPM.Sess(s).U(ix).dur(:);
        if numel(dur) == 1 && numel(ons) > 1, dur = repmat(dur,numel(ons),1); end
        if numel(dur) ~= numel(ons), error('tmfc_LSS:Duration','Incorrect duration count.'); end
        other.onset = [other.onset;ons]; 
        other.duration = [other.duration;dur]; 
    end
end

%--------------------------------------------------------------------------
% Functional image filenames for one run
%--------------------------------------------------------------------------
function scans = tmfc_LSS_scan_names(SPM,s)
    row = SPM.Sess(s).row;
    scans = cell(numel(row),1);
    for i=1:numel(row)
        V = SPM.xY.VY(row(i));
        scans{i} = sprintf('%s,%d',V.fname,V.n(1));
    end
end

%--------------------------------------------------------------------------
% Prepare common LSS GLM specification
%--------------------------------------------------------------------------
function common = tmfc_LSS_spec_common(SPM,s,scans)
    common = struct();
    common.timing.units = SPM.xBF.UNITS;
    common.timing.RT = SPM.xY.RT;
    common.timing.fmri_t = SPM.xBF.T;
    common.timing.fmri_t0 = SPM.xBF.T0;
    common.sess.scans = scans;
    common.sess.regress = struct('name',{},'val',{});
    for i=1:numel(SPM.Sess(s).C.name)
        common.sess.regress(i).name = SPM.Sess(s).C.name{i};
        common.sess.regress(i).val = SPM.Sess(s).C.C(:,i);
    end
    common.sess.multi = {''};
    common.sess.multi_reg = {''};
    common.sess.hpf = SPM.xX.K(s).HParam;
    common.fact = struct('name',{},'levels',{});
    common.bases.hrf.derivs = [0 0];
    common.volt = 1;
    common.global = SPM.xGX.iGXcalc;
    common.mthresh = SPM.xM.gMT;
    if isfield(SPM.xM,'VM') && ~isempty(SPM.xM.VM)
        common.mask = {SPM.xM.VM.fname};
    else
        common.mask = {''};
    end
    switch lower(SPM.xVi.form)
        case {'i.i.d','none'}, common.cvi = 'None';
        case 'fast',           common.cvi = 'FAST';
        otherwise,             common.cvi = 'AR(1)';
    end
end

%--------------------------------------------------------------------------
% Specify LSS GLM batch for one trial
%--------------------------------------------------------------------------
function job = tmfc_LSS_trial_job(common,trials,other,k,subdir,s)
    job = common;
    job.dir = {fullfile(subdir,sprintf('LSS_Run_%d_Trial_%d',s,k))};
    job.sess.cond(1) = tmfc_LSS_event_cond('Current_trial',trials.onset(k),trials.duration(k));
    ix = [1:k-1 k+1:numel(trials.onset)];
    ons = [trials.onset(ix);other.onset];
    dur = [trials.duration(ix);other.duration];
    job.sess.cond(2) = tmfc_LSS_event_cond('Other_trials',ons,dur);
end

%--------------------------------------------------------------------------
% Define an LSS condition
%--------------------------------------------------------------------------
function c = tmfc_LSS_event_cond(name,ons,dur)
    c = struct('name',name,'onset',ons,'duration',dur,'tmod',0, ...
        'pmod',struct('name',{},'param',{},'poly',{}),'orth',1);
end

%--------------------------------------------------------------------------
% Specify and estimate LSS GLM for one trial
%--------------------------------------------------------------------------
function tmfc_LSS_one_trial(common,trials,other,k,subdir,s,concatN,isConcat,isRWLS,fmriData,defaults)
    job = tmfc_LSS_trial_job(common,trials,other,k,subdir,s);

    % Use in-memory SPM specification, with no data mapping or global scaling after the first trial of a run
    designJob = rmfield(job,'mask');
    designJob.sess.nscan = numel(job.sess.scans);
    designJob.sess = rmfield(designJob.sess,'scans');
    SPM_LSS = tmfc_fmri_spec(designJob);
    if isConcat, SPM_LSS = tmfc_fmri_concatenate(SPM_LSS,concatN); end
    if isRWLS
        SPM_LSS.xVi.form = 'wls';
        n = size(SPM_LSS.xX.X,1);
        SPM_LSS.xVi.Vi = cell(1,n);
        for j=1:n
            SPM_LSS.xVi.Vi{j} = sparse(j,j,1,n,n);
        end
        if isfield(SPM_LSS.xVi,'V'), SPM_LSS.xVi = rmfield(SPM_LSS.xVi,'V'); end
    end

    name = regexprep(char(trials.names{k}),' ','_');
    stem = sprintf('[Run_%d]_[Cond_%d]_[%s]_[Trial_%d]',s,trials.cond(k),name,trials.number(k));
    betaPath = fullfile(subdir,'Betas',['Beta_' stem '.nii']);
    batchPath = fullfile(subdir,'GLM_batches',['GLM_' stem '.mat']);

    % Estimate in-memory; publish a completed trial only after success
    tmpBeta = fullfile(subdir,'Betas',['_tmp_' stem '.nii']);
    try
        tmfc_LSS_estimate(SPM_LSS,fmriData,defaults,isRWLS,tmpBeta);
        [ok,msg] = movefile(tmpBeta,betaPath,'f');
        if ~ok, error('tmfc_LSS:Publish','Failed to rename beta: %s',msg); end
        matlabbatch = {struct('spm',struct('stats',struct('fmri_spec',job)))};
        save(batchPath,'matlabbatch');
    catch ME
        if exist(tmpBeta,'file'), delete(tmpBeta); end
        rethrow(ME);
    end
end

%--------------------------------------------------------------------------
% Cache functional data for LSS GLM estimation
%--------------------------------------------------------------------------
function fmriData = tmfc_LSS_cache(SPM,maxmem)
    % Read and mask one LSS run, avoiding repeated SPM global estimation.
    % When run does not fit a conservative maxmem budget, cache voxel indices
    % only, then stream the same voxel columns during trial estimation.
    
    V = SPM.xY.VY;
    if spm_mesh_detect(V)
        error('tmfc_LSS:Surface','This LSS implementation supports NIfTI volumes only.');
    end
    for j=1:numel(V)
        if ~spm_existfile(V(j).fname)
            error('tmfc_LSS:MissingFile','File not found: %s',V(j).fname);
        end
        % Same scaling propagation as tmfc_gPPI_estimate / spm_spm
        V(j).private.dat.scl_slope = V(j).pinfo(1);
        V(j).private.dat.scl_inter = V(j).pinfo(2);
    end
    spm_check_orientations(V);
    fmriData.V = V;
    fmriData.dim = V(1).dim;
    fmriData.mat = V(1).mat;
    n = numel(V);
    if numel(SPM.xM.TH) ~= n
        error('tmfc_LSS:Scans','Mask threshold vector does not match scan count.');
    end
    fmriData.nscan = n;
    fmriData.K = SPM.xX.K;
    fmriData.TH = SPM.xM.TH;
    fmriData.implicit = SPM.xM.I;
    fmriData.nanrep = spm_type(V(1).dt(1),'nanrep');
    
    % Explicit mask interpolation, identical to SPM estimation helpers
    mask = true(fmriData.dim);
    for m=1:numel(SPM.xM.VM)
        VM = SPM.xM.VM(m);
        C = spm_bsplinc(VM,[0 0 0 0 0 0]');
        v = true(fmriData.dim);
        [x1,x2] = ndgrid(1:fmriData.dim(1),1:fmriData.dim(2));
        M2 = inv(fmriData.mat\VM.mat);
        for z=1:fmriData.dim(3)
            y1 = M2(1,1)*x1+M2(1,2)*x2+(M2(1,3)*z+M2(1,4));
            y2 = M2(2,1)*x1+M2(2,2)*x2+(M2(2,3)*z+M2(2,4));
            y3 = M2(3,1)*x1+M2(3,2)*x2+(M2(3,3)*z+M2(3,4));
            v(:,:,z) = spm_bsplins(C,y1,y2,y3,[0 0 0 0 0 0]') > 0;
        end
        mask = mask & v;
    end
    
    % Keep workspace for simultaneous design, residuals and ReML matrices
    chunkVox = floor(maxmem/(8*n*8));
    if chunkVox < 1
        error('tmfc_LSS:Memory','maxmem too small even for a single scan-series voxel.');
    end
    chunkVox = min(chunkVox,prod(fmriData.dim));
    N = prod(fmriData.dim);
    nChunks = ceil(N/chunkVox);
    fmriData.blocks = repmat(struct('indices',[],'range',[],'Y',[],'KY',[]),nChunks,1);
    fmriData.inmask = 0;
    cachedBytes = 0;
    cacheLimit = 0.5*maxmem;
    keepCache = true;
    for b=1:nChunks
        ix = (b-1)*chunkVox+1:min(b*chunkVox,N);
        cmask = mask(ix);
        Y = zeros(n,numel(ix));
        for j=1:n
            if ~any(cmask), break; end
            Y(j,cmask) = spm_data_read(V(j),ix(cmask));
            cmask(cmask) = Y(j,cmask) > fmriData.TH(j);
            if fmriData.implicit && ~fmriData.nanrep && fmriData.TH(j) < 0
                cmask(cmask) = abs(Y(j,cmask)) > eps;
            end
        end
        cmask(cmask) = any(diff(Y(:,cmask),1));
        fmriData.blocks(b).indices = ix(cmask);
        fmriData.blocks(b).range = ix;
        fmriData.inmask = fmriData.inmask + nnz(cmask);
        if keepCache
            cachedBytes = cachedBytes + 16*n*nnz(cmask);
            if cachedBytes <= cacheLimit
                fmriData.blocks(b).Y = Y(:,cmask);
                fmriData.blocks(b).KY = spm_filter(fmriData.K,fmriData.blocks(b).Y);
            else
                % Switch the entire run to streaming to keep RAM bounded
                keepCache = false;
                for q=1:b
                    fmriData.blocks(q).Y = [];
                    fmriData.blocks(q).KY = [];
                end
            end
        end
    end
    if fmriData.inmask == 0
        error('tmfc_LSS:EmptyMask','Please check your data: there are no in-mask voxels.');
    end
    fmriData.cached = keepCache;
    if ~keepCache
        fprintf('LSS: memory budget exceeded; using streaming chunks (slower I/O).\n');
    end
end

%--------------------------------------------------------------------------
% Precompute the baseline residual sum of squares for ESS
%--------------------------------------------------------------------------
function D = tmfc_LSS_prepare_rssB(D,SPM)
    xX = SPM.xX;
    
    % Only the default non-rWLS effects-of-interest F-contrast
    if isfield(SPM.xVi,'V') || isfield(SPM.xVi,'Fcontrast')
        return;
    end   
    iX0 = [xX.iB xX.iG];
    if isempty(iX0), return; end
    
    X0 = xX.X(:,iX0);
    sB = spm_sp('Set',spm_filter(xX.K,X0));   
    rssB = cell(numel(D.blocks),1);
    
    for b = 1:numel(D.blocks)   
        ind = D.blocks(b).indices;
        if isempty(ind)
            rssB{b} = zeros(1,0);
            continue;
        end
        if D.cached
            KY = D.blocks(b).KY;
        else
            Y = zeros(D.nscan,numel(ind));
            for t = 1:D.nscan
                Y(t,:) = spm_data_read(D.V(t),ind);
            end
            KY = spm_filter(xX.K,Y);
        end    
        rssB{b} = sum(spm_sp('r',sB,KY).^2,1);
    end    
    D.essBaseline = struct('iX0',iX0,'X0',X0,'rssB',{rssB});
end

%--------------------------------------------------------------------------
% Estimate retained cache requirements for the requested subjects
%--------------------------------------------------------------------------
function [cacheBytes,allCached,S,V,R,sub] = tmfc_LSS_cache_requirements(tmfc,subjects_to_process,maxmem)
    nSubRun = numel(subjects_to_process);
    cacheBytes = NaN(1,nSubRun);
    allCached = false(1,nSubRun);
    S = []; V = []; R = []; sub = [];
    hasMetadata = all(isfield(tmfc.subjects,{'nScan','nVox','nSess','nTrials'}));
    printed = false;
    for k = 1:nSubRun
        iSub = subjects_to_process(k);
        subject = tmfc.subjects(iSub);
        useMetadata = false;
        if hasMetadata
            scans = subject.nScan;
            nVox = subject.nVox;
            nSess = subject.nSess;
            counts = subject.nTrials;
            useMetadata = tmfc_LSS_valid_metadata(scans,nVox,nSess,counts);
            if useMetadata
                [sess,nTrials,ok] = tmfc_LSS_selected_trials(counts,nSess,tmfc.LSS.conditions,tmfc.session_mode);
                useMetadata = ok;
            end
        end
        if ~useMetadata
            % Backward compatibility: read SPM.mat only if the stored
            % metadata are absent or invalid. Do not modify the project.
            if ~printed
                fprintf('Estimating subject workload and cache requirements.\n');
                printed = true;
            end
            tmp = load(subject.path,'SPM');
            SPM0 = tmp.SPM;
            scans = SPM0.nscan(:)';
            nSess = numel(SPM0.Sess);
            nVox = NaN;
            if isfield(SPM0,'xVol')
                if isfield(SPM0.xVol,'S') && tmfc_LSS_valid_count(SPM0.xVol.S)
                    nVox = SPM0.xVol.S;
                elseif isfield(SPM0.xVol,'XYZ')
                    nVox = size(SPM0.xVol.XYZ,2);
                end
            end
            counts = cell(1,nSess);
            for s = 1:nSess
                counts{s} = arrayfun(@(u) numel(u.ons),SPM0.Sess(s).U);
            end
            % SPM.Sess(s).row is the exact set of scans used by LSS.
            % A standard concatenated GLM has one SPM.Sess and multiple
            % temporal filter blocks, so its scan count is their sum.
            runScans = arrayfun(@(s) numel(s.row),SPM0.Sess);
            clear tmp SPM0
            if ~tmfc_LSS_valid_metadata(scans,nVox,nSess,counts) || ~all(isfinite(runScans) & runScans > 0)
                continue;
            end
            [sess,nTrials,ok] = tmfc_LSS_selected_trials(counts,nSess,tmfc.LSS.conditions,tmfc.session_mode);
            if ~ok, continue; end
        else
            if numel(scans) == nSess
                runScans = scans;
            else
                runScans = sum(double(scans));
            end
        end
        % Runs with no selected events are skipped by the estimator.
        nScan = double(runScans(sess));
        keep = nTrials > 0;
        nScan = nScan(keep); nTrials = nTrials(keep);
        if isempty(nScan)
            cacheBytes(k) = 0; allCached(k) = true;
            continue;
        end
        nVox = double(nVox);
        % Two double matrices (Y and KY); reserve half of maxmem for cache.
        % Original GLM mask count is an approximation to the LSS mask.
        bytes = 16*nScan*nVox;
        if any(~isfinite(bytes)), continue; end
        cached = bytes <= maxmem/2;
        allCached(k) = all(cached);
        bytes(~cached) = 0;
        cacheBytes(k) = max(bytes);
        S = [S;nScan(:)]; 
        V = [V;repmat(nVox,numel(nScan),1)]; 
        R = [R;nTrials(:)]; 
        sub = [sub;repmat(k,numel(nScan),1)];
    end
end

function ok = tmfc_LSS_valid_count(x)
    ok = isnumeric(x) && isreal(x) && isscalar(x) && ...
        isfinite(x) && x > 0 && x == fix(x);
end

function ok = tmfc_LSS_valid_metadata(scans,nVox,nSess,counts)
    ok = isnumeric(scans) && isreal(scans) && isrow(scans) && ...
        ~isempty(scans) && all(isfinite(scans) & scans > 0 & scans == fix(scans)) && ...
        tmfc_LSS_valid_count(nVox) && tmfc_LSS_valid_count(nSess) && ...
        (numel(scans) == nSess || nSess == 1) && ...
        iscell(counts) && numel(counts) == nSess;
    if ~ok, return; end
    for s = 1:nSess
        x = counts{s};
        if ~isnumeric(x) || ~isreal(x) || (~isempty(x) && ~isvector(x)) || ...
                any(~isfinite(x(:)) | x(:) < 0 | x(:) ~= fix(x(:)))
            ok = false; return;
        end
    end
end

function [sess,R,ok] = tmfc_LSS_selected_trials(counts,nSess,conds,session_mode)
    % Match tmfc_LSS_events: condition indices, not condition names.
    sess = []; R = []; ok = false;
    if strcmp(session_mode,'strict')
        sess = unique([conds.sess]);
        if any(~isfinite(sess) | sess < 1 | sess > nSess | sess ~= fix(sess)), return; end
    else
        sess = 1:nSess;
    end
    R = zeros(size(sess));
    for k = 1:numel(sess)
        s = sess(k);
        ix = [conds.number];
        if strcmp(session_mode,'strict'), ix = ix([conds.sess] == s); end
        if any(~isfinite(ix) | ix < 1 | ix > numel(counts{s}) | ix ~= fix(ix)), return; end
        R(k) = sum(double(counts{s}(ix)));
    end
    ok = true;
end

%--------------------------------------------------------------------------
% Automatic mode selection (empirical rule)
%--------------------------------------------------------------------------
function [mode,E,Emax,L,Rmean,allCached] = tmfc_LSS_select_mode(S,V,R,sub,nSub,nW,maxmem)
    mode = 'SEQ'; E = NaN; Emax = NaN; L = NaN; Rmean = NaN; allCached = true;
    if isempty(R) || nW <= 1, return; end
    S = double(S(:)); V = double(V(:)); R = double(R(:)); sub = double(sub(:));
    P = S.*V;
    C = R.*S.*P;
    allCached = all(32*P <= maxmem);
    % For mixed cache regimes, use the streaming rule for the whole project.
    if allCached
        loadRun = C;
    else
        loadRun = (R+1).*P;
    end
    loads = accumarray(sub,loadRun,[nSub 1]);
    buckets = zeros(min(nW,nSub),1);
    % Greedy scheduling of subjects, largest estimated load first.
    for x = sort(loads,'descend')'
        [~,k] = min(buckets);
        buckets(k) = buckets(k)+x;
    end
    E = sum(C)/sum(P);
    Emax = max(S.*R);
    L = sum(loads)/max(buckets);
    Rmean = sum(R.*P)/sum(P);
    if any(~isfinite([E Emax L Rmean])), return; end
    mode = tmfc_LSS_mode_rule(allCached,nSub,nW,E,Emax,L,Rmean,any(R>1));
end

function mode = tmfc_LSS_mode_rule(cached,nSub,nW,E,Emax,L,Rmean,hasMultipleTrials)
    % Empirical thresholds
    mode = 'SEQ';
    if nW <= 1, return; end
    if cached
        if nW >= 3 && E >= 6000 && hasMultipleTrials
            mode = 'PAR_TRIAL';
        end
        if nSub > 1 && (L >= 0.7*nW || (L >= 1.3 && Emax <= 12000))
            mode = 'PAR_SUB';
        end
    else
        if hasMultipleTrials, mode = 'PAR_TRIAL'; end
        if nSub > 1 && ((L >= 0.7*nW && Rmean <= 12) || (nW > 8 && L >= 0.65*nW && Rmean <= max(12,nW)))
            mode = 'PAR_SUB';
        end
    end
end

%--------------------------------------------------------------------------
% Reuse a compatible pool without deleting a user-owned pool
%--------------------------------------------------------------------------
function tmfc_LSS_validate_pool(p,nW)
    if isa(p,'parallel.ThreadPool')
        error('tmfc_LSS:ThreadPool', ...
            'LSS requires process workers. Close the thread pool and use a process pool.');
    end
    if p.NumWorkers < nW
        error('tmfc_LSS:PoolSize', ...
            ['The existing pool has %d workers but %d were requested. ' ...
             'Close the pool or change tmfc.defaults.nWorkers.'],p.NumWorkers,nW);
    end
end

function p = tmfc_LSS_ensure_pool(nW)
    p = gcp('nocreate');
    if isempty(p)
        p = parpool('local',nW);
    end
    tmfc_LSS_validate_pool(p,nW);
end

%--------------------------------------------------------------------------
% Conservative RAM preflight. maxmem is a budget, not a hard allocation cap.
%--------------------------------------------------------------------------
function warned = tmfc_LSS_check_ram(cacheBytes,budgetBytes,nActive,maxmem,showGUI,warned)
    availableRAM = tmfc_available_ram();
    if ~isfinite(availableRAM)
        if ~warned
            warning('tmfc_LSS:UnknownRAM','Available physical RAM could not be determined. Parallel memory has not been verified.');
            warned = true;
        end
        return;
    end
    if cacheBytes > availableRAM
        error('tmfc_LSS:InsufficientRAM', ...
            ['Estimated retained caches require %.2f GiB; only %.2f GiB physical RAM is available. ' ...
             'Reduce nWorkers or maxmem. Cache size is estimated from the original GLM mask.'], ...
            cacheBytes/2^30,availableRAM/2^30);
    end
    if budgetBytes > 0.8*availableRAM && ~warned
        msg = sprintf(['Potentially insufficient RAM for parallel LSS.\n\n' ...
            'Available physical RAM: %.2f GiB\n' ...
            'Active workers: %d\n' ...
            'maxmem per worker: %.2f GiB\n' ...
            'Estimated retained caches: %.2f GiB\n' ...
            'Estimated computational budget: %.2f GiB\n\n' ...
            'Consider reducing nWorkers or maxmem.\n' ...
            'The budget is not a hard limit on memory use.'], ...
            availableRAM/2^30,nActive,maxmem/2^30,cacheBytes/2^30,budgetBytes/2^30);
        warning('tmfc_LSS:MemoryBudget','%s',msg);
        if showGUI
            answer = questdlg(msg,'LSS memory warning','Continue','Cancel','Cancel');
            if ~strcmp(answer,'Continue')
                error('tmfc_LSS:MemoryCancelled','LSS cancelled before estimation. Adjust nWorkers or maxmem.');
            end
        end
        warned = true;
    end
end

%--------------------------------------------------------------------------
% Waitbar for parallel subject mode
%--------------------------------------------------------------------------
function tmfc_LSS_parfor_waitbar(waitbarHandle,iterations)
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
