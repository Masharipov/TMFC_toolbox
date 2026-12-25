function [sub_check,contrasts,beta_scrubbing_summary,FD_options] = ...
    tmfc_BSC(tmfc,ROI_set_number,clear_BSC,perform_beta_scrubbing,beta_scrubbing_options,motion_options, ...
    start_sub,end_sub,subjects_to_process,settings_callback)

% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% Extracts average (mean or first eigenvariate) beta series from selected
% ROIs. Correlates beta series for conditions of interest. Saves individual
% correlational matrices (ROI-to-ROI analysis) and correlational images
% (seed-to-voxel analysis) for each condition of interest. These refer to
% default contrasts, which can then be multiplied by linear contrast weights.
%
% FORMAT [sub_check,contrasts] = tmfc_BSC(tmfc)
%
%   tmfc.subjects.path     - Paths to individual SPM.mat files
%   tmfc.subjects.name     - Subject names within the TMFC project
%   tmfc.project_path      - Path where all results will be saved
%   tmfc.defaults.parallel - 0 (sequential) or 1 (automatic parallel mode)
%   tmfc.defaults.nWorkers - Maximum active workers (default: 4)
%   tmfc.defaults.headless - Disable GUI and waitbars (default: false)
%   tmfc.defaults.maxmem   - Working memory budget per worker (default: 2^32)
%   tmfc.defaults.analysis - 1 (Seed-to-voxel and ROI-to-ROI analyses)
%                          - 2 (ROI-to-ROI analysis only)
%                          - 3 (Seed-to-voxel analysis only)
%
%   tmfc.session_mode      - 'strict' or 'repeated'
%                            In repeated mode, run-specific Fisher-z
%                            correlations are averaged across all runs
%
%   tmfc.ROI_set                  - List of selected ROIs
%   tmfc.ROI_set.BSC              - 'mean' (default) or 
%                                   'first_eigenvariate' 
%   tmfc.ROI_set.type             - Type of the ROI set
%   tmfc.ROI_set.set_name         - Name of the ROI set
%   tmfc.ROI_set.ROIs.name        - Name of the selected ROI
%   tmfc.ROI_set.ROIs.path_masked - Paths to ROI images masked by
%                                   individual first-level masks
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
% Example of the ROI set (see tmfc_select_ROIs_GUI and tmfc_create_ROI_set):
%
%   tmfc.ROI_set(1).set_name = 'two_ROIs';
%   tmfc.ROI_set(1).type = 'binary_images';
%   tmfc.ROI_set(1).ROIs(1).name = 'ROI_1';
%   tmfc.ROI_set(1).ROIs(2).name = 'ROI_2';
%   tmfc.ROI_set(1).ROIs(1).path_masked(1).subjects = '...\Subject_0001\ROI_1_masked.nii';
%   tmfc.ROI_set(1).ROIs(1).path_masked(2).subjects = '...\Subject_0002\ROI_1_masked.nii';
%
% FORMAT [sub_check,contrasts] = tmfc_BSC(tmfc,ROI_set_number)
% Run the function for the selected ROI set.
%
%   tmfc                   - As above
%   ROI_set_number         - Number of the ROI set in the tmfc structure
%                            (by default, ROI_set_number = 1)
%
% FORMAT [sub_check,contrasts] = tmfc_BSC(tmfc,ROI_set_number,clear_BSC)
% Run the function for the selected ROI set.
%
%   clear_BSC              - Clear previously created BSC folders when
%                            processing covers all subjects
%                            (0 - do not clear, 1 - clear)
%                            (by default, clear_BSC = 1)
%
% FORMAT [sub_check,contrasts,beta_scrubbing_summary,FD_options] = tmfc_BSC(tmfc,ROI_set_number,clear_BSC, ...
%                                                                       perform_beta_scrubbing, ...
%                                                                       beta_scrubbing_options, ...
%                                                                       motion_options,start_sub,end_sub)
%
%   perform_beta_scrubbing - 0 (do not perform beta scrubbing, default)
%                            1 (perform beta scrubbing)
%
%   beta_scrubbing_options - Structure with fields:
%                            .FD_thr          - FD threshold in mm
%                                               (default = 0.5)
%                            .time_window     - Time window in seconds from
%                                               trial onset (default = 12)
%                            .min_flagged_TRs - Minimum number of flagged
%                                               TRs to remove beta value
%                                               (default = 1)
%
%   motion_options         - Structure used to calculate FD if valid FD.mat
%                            files are not available:
%                            .translation_idx - Columns with translations
%                            .rotation_idx    - Columns with rotations
%                            .rotation_unit   - 'rad' or 'deg'
%                            .head_radius     - Head radius in mm
%                                               (default = 50)
%                            If not specified, tmfc_motion_definition_GUI
%                            will be opened
%
%   start_sub              - Index of the first subject to process
%                            (by default, start_sub = 1)
%   end_sub                - Optional last subject (default: last in list)
%                            Only a full-range call clears the BSC folder.
%   Headless beta scrubbing requires explicit beta-scrubbing options and
%   motion options if FD.mat is missing (project FD_options are accepted).
%
% FORMAT [sub_check,contrasts,beta_scrubbing_summary,FD_options] = tmfc_BSC(tmfc,ROI_set_number,clear_BSC,perform_beta_scrubbing,beta_scrubbing_options,motion_options,[],[],subjects_to_process)
% Process an explicit list of subject indices.
%
%   subjects_to_process - Vector of unique subject indices to process
%
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru
    
if nargin < 2 || isempty(ROI_set_number)
    ROI_set_number = 1;
end

if nargin < 3 || isempty(clear_BSC)
    clear_BSC = 1;
end

if nargin < 4 || isempty(perform_beta_scrubbing)
    perform_beta_scrubbing = 0;
end

if nargin < 5
    beta_scrubbing_options = [];
end

if nargin < 6
    motion_options = [];
end

if nargin < 9 && (nargin < 7 || isempty(start_sub))
    start_sub = 1;
end

if nargin < 10
    settings_callback = [];
end

% Use project-level FD settings if available
if isempty(motion_options) && isfield(tmfc,'FD_options') && ~isempty(tmfc.FD_options)
    motion_options = tmfc.FD_options;
end

% Set default head radius if missing
if ~isempty(motion_options) && (~isfield(motion_options,'head_radius') || isempty(motion_options.head_radius))
    motion_options.head_radius = 50;
end

FD_options = motion_options;

if ~isfield(tmfc.ROI_set(ROI_set_number),'BSC')
    tmfc.ROI_set(ROI_set_number).BSC = 'mean';
elseif isempty(tmfc.ROI_set(ROI_set_number).BSC)
    tmfc.ROI_set(ROI_set_number).BSC = 'mean';
end

% Check subject names
if ~isfield(tmfc.subjects,'name')
    for iSub = 1:length(tmfc.subjects)
        tmfc.subjects(iSub).name = ['Subject_' num2str(iSub,'%04.f')];
    end
end

nROI = length(tmfc.ROI_set(ROI_set_number).ROIs);
nSub = length(tmfc.subjects);
if nargin < 9
    if nargin < 8 || isempty(end_sub)
        end_sub = nSub;
    end
    validateattributes(start_sub,{'numeric'},{'scalar','integer','>=',1,'<=',nSub});
    validateattributes(end_sub,{'numeric'},{'scalar','integer','>=',start_sub,'<=',nSub});
    subjects_to_process = start_sub:end_sub;
else
    if ~isempty(start_sub) || ~isempty(end_sub)
        error('tmfc_BSC:InvalidSubjectSelection','Specify either a subject range or a list of subject indices.');
    end
    validateattributes(subjects_to_process,{'numeric'},{'vector','nonempty','real','finite','integer','>=',1,'<=',nSub});
    subjects_to_process = subjects_to_process(:)';
    if numel(unique(subjects_to_process)) ~= numel(subjects_to_process)
        error('tmfc_BSC:DuplicateSubjects','Subject indices must be unique.');
    end
end
if ~isfield(tmfc,'defaults'), tmfc.defaults = struct(); end
if ~isfield(tmfc.defaults,'parallel') || isempty(tmfc.defaults.parallel), tmfc.defaults.parallel = 0; end
if ~isfield(tmfc.defaults,'headless') || isempty(tmfc.defaults.headless), tmfc.defaults.headless = false; end
if ~isfield(tmfc.defaults,'nWorkers') || isempty(tmfc.defaults.nWorkers), tmfc.defaults.nWorkers = 4; end
if ~isfield(tmfc.defaults,'maxmem') || isempty(tmfc.defaults.maxmem), tmfc.defaults.maxmem = 2^32; end
validateattributes(tmfc.defaults.parallel,{'numeric','logical'},{'real','finite','scalar'});
validateattributes(tmfc.defaults.headless,{'numeric','logical'},{'real','finite','scalar'});
validateattributes(tmfc.defaults.nWorkers,{'numeric'},{'real','finite','scalar','integer','positive'});
validateattributes(tmfc.defaults.maxmem,{'numeric'},{'real','finite','scalar','positive'});
validateattributes(tmfc.defaults.analysis,{'numeric'},{'scalar','integer','>=',1,'<=',3});
validateattributes(clear_BSC,{'numeric','logical'},{'real','finite','scalar'});
validateattributes(perform_beta_scrubbing,{'numeric','logical'},{'real','finite','scalar'});
if ~ismember(tmfc.defaults.parallel,[0 1]) || ~ismember(tmfc.defaults.headless,[0 1]) || ...
        ~ismember(clear_BSC,[0 1]) || ~ismember(perform_beta_scrubbing,[0 1])
    error('tmfc_BSC:Defaults','parallel, headless, clear_BSC and perform_beta_scrubbing must be 0 or 1.');
end
if ~any(strcmp(tmfc.ROI_set(ROI_set_number).BSC,{'mean','first_eigenvariate'}))
    error('tmfc_BSC:Summary','BSC must be mean or first_eigenvariate.');
end
showGUI = ~tmfc.defaults.headless && usejava('desktop');
showMainProgress = showGUI && (~isfield(tmfc.defaults,'main_progress') || tmfc.defaults.main_progress);
nSubRun = numel(subjects_to_process);
sub_check = zeros(1,nSub);
main_progress_completed = false(1,nSub);
if isfield(tmfc.defaults,'main_progress_completed')
    main_progress_completed = logical(tmfc.defaults.main_progress_completed(:)');
elseif nargin >= 9 && showGUI
    if isfield(tmfc.ROI_set(ROI_set_number),'subjects')
        Rsub = tmfc.ROI_set(ROI_set_number).subjects;
        if isfield(Rsub,'BSC')
            previous_done = [Rsub.BSC] == 1;
            if numel(previous_done) == nSub
                previous_done(subjects_to_process) = false;
                main_progress_completed = previous_done;
            end
        end
    end
end
if nargin < 8 && start_sub > 1
    sub_check(1:start_sub-1) = 1;
end
cond_list = tmfc.LSS.conditions;
nCond = length(cond_list);
if nROI == 0 || nCond == 0, error('tmfc_BSC:EmptyInput','No ROIs or LSS conditions selected.'); end

if ~isfield(tmfc,'session_mode')
    session_mode = 'strict';
else
    session_mode = tmfc.session_mode;
end

if ~any(strcmp(session_mode,{'strict','repeated'}))
    error('tmfc_BSC:SessionMode','session_mode must be strict or repeated.');
end

% Initialize SPM
spm('defaults','fmri');
spm_get_defaults('cmdline',true);

% Beta scrubbing options
%--------------------------------------------------------------------------
beta_scrubbing_summary = [];

if perform_beta_scrubbing == 1

    user_provided_beta_scrubbing_options = (nargin >= 5 && ~isempty(beta_scrubbing_options));

    if ~user_provided_beta_scrubbing_options
        if ~showGUI
            error('tmfc_BSC:ScrubbingOptions','Specify beta_scrubbing_options for headless beta scrubbing.');
        end
        beta_scrubbing_options = [];
    end
    
    % Default beta-scrubbing options
    if ~isfield(beta_scrubbing_options,'FD_thr') || isempty(beta_scrubbing_options.FD_thr)
        beta_scrubbing_options.FD_thr = 0.5;
    end
    if ~isfield(beta_scrubbing_options,'time_window') || isempty(beta_scrubbing_options.time_window)
        beta_scrubbing_options.time_window = 12;
    end
    if ~isfield(beta_scrubbing_options,'min_flagged_TRs') || isempty(beta_scrubbing_options.min_flagged_TRs)
        beta_scrubbing_options.min_flagged_TRs = 1;
    end

    % Load existing FD.mat files 
    disp('Preparing FD time series...');
    FD = repmat(tmfc_empty_FD(), nSub, 1);
    missing_FD = false(nSub,1);

    % The interactive settings dialog needs the full cohort. Otherwise
    % prepare FD only for subjects included in the requested list.
    fdSubjects = subjects_to_process;
    if ~user_provided_beta_scrubbing_options, fdSubjects = 1:nSub; end
    for iSub = fdSubjects
        [FD_i, ok] = tmfc_load_subject_FD(tmfc.subjects(iSub));
        if ok
            FD(iSub) = FD_i;
        else
            missing_FD(iSub) = true;
        end
    end

    % Calculate FD only for subjects without valid FD.mat
    if any(missing_FD)

        % Define motion parameters 
        if isempty(motion_options)
            if ~showGUI
                error('tmfc_BSC:MotionOptions','Specify motion_options or provide valid FD.mat files for headless beta scrubbing.');
            end
            motion_options = tmfc_motion_definition_GUI;
        end

        % User closed motion-definition GUI
        if isempty(motion_options)
            sub_check = [];
            contrasts = [];
            beta_scrubbing_summary = [];
            disp('BSC LSS computation not initiated. Motion definition was not specified.');
            return;
        end

        if ~isfield(motion_options,'head_radius') || isempty(motion_options.head_radius)
            motion_options.head_radius = 50;
        end

        FD_options = motion_options;

        missing_idx = find(missing_FD);

        for ii = 1:numel(missing_idx)
            iSub = missing_idx(ii);
            FD(iSub) = tmfc_calculate_subject_FD(tmfc.subjects(iSub).path,motion_options);
        end
    end

    % If user did not specify options, open GUI
    if ~user_provided_beta_scrubbing_options
        beta_scrubbing_options = tmfc_beta_scrubbing_GUI(tmfc,FD,'LSS');
    end

    % User closed beta-scrubbing GUI
    if isempty(beta_scrubbing_options)
        sub_check = [];
        contrasts = [];
        beta_scrubbing_summary = [];
        disp('BSC LSS computation not initiated. Beta-scrubbing parameters were not specified.');
        return;
    end

    validateattributes(beta_scrubbing_options.FD_thr,{'numeric'},{'real','finite','scalar','nonnegative'});
    validateattributes(beta_scrubbing_options.time_window,{'numeric'},{'real','finite','scalar','nonnegative'});
    validateattributes(beta_scrubbing_options.min_flagged_TRs,{'numeric'},{'real','finite','scalar','integer','positive'});
    beta_scrubbing_summary.perform = 1;
    beta_scrubbing_summary.FD_thr = beta_scrubbing_options.FD_thr;
    beta_scrubbing_summary.time_window = beta_scrubbing_options.time_window;
    beta_scrubbing_summary.min_flagged_TRs = beta_scrubbing_options.min_flagged_TRs;
else
    FD = struct([]);
    beta_scrubbing_options = [];
    beta_scrubbing_summary.perform = 0;
    beta_scrubbing_summary.FD_thr = [];
    beta_scrubbing_summary.time_window = [];
    beta_scrubbing_summary.min_flagged_TRs = [];
end

if showGUI
    cleanupObj = onCleanup(@unfreeze_after_ctrl_c);
end

% Select sequential or parallel computations
useParSub = false;
useParCond = false;
nW = 1;
if tmfc.defaults.parallel == 1 && tmfc.defaults.nWorkers > 1
    if nSubRun > 1
        nW = tmfc_BSC_parallel_workers(tmfc.defaults,double(tmfc.defaults.maxmem),nSubRun,showGUI);
        useParSub = nW > 1;
    else
        % Check condition-level parallelism before deleting old results
        nJobs = nCond;
        if strcmp(session_mode,'repeated')
            tmp = load(tmfc.subjects(subjects_to_process(1)).path,'SPM');
            nJobs = nJobs*numel(tmp.SPM.Sess);
            clear tmp
        end
        if nJobs > 1
            nW = tmfc_BSC_parallel_workers(tmfc.defaults,double(tmfc.defaults.maxmem),nJobs,showGUI);
            useParCond = nW > 1;
        end
    end
end

% Clear previously created BSC folders
if clear_BSC == 1 && nSubRun == nSub
    if isdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'BSC_LSS'))
        rmdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'BSC_LSS'),'s');
        pause(0.1);
    end
end

% Save confirmed BSC settings before starting computations
if ~isempty(settings_callback)
    settings_callback(ROI_set_number,tmfc.ROI_set(ROI_set_number).BSC,beta_scrubbing_summary,FD_options);
end

% Create BSC folders
if ~isdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'BSC_LSS','Beta_series'))
    mkdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'BSC_LSS','Beta_series'));
end

if tmfc.defaults.analysis == 1 || tmfc.defaults.analysis == 2
    if ~isdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'BSC_LSS','ROI_to_ROI'))
        mkdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'BSC_LSS','ROI_to_ROI'));
    end
end

if tmfc.defaults.analysis == 1 || tmfc.defaults.analysis == 3
    for iROI = 1:nROI
        if ~isdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'BSC_LSS','Seed_to_voxel',tmfc.ROI_set(ROI_set_number).ROIs(iROI).name))
            mkdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'BSC_LSS','Seed_to_voxel',tmfc.ROI_set(ROI_set_number).ROIs(iROI).name));
        end
    end
end

D = []; w = [];
start_time = tic;
showWaitbar = showGUI && nSubRun > 1;
if showWaitbar
    if ~useParSub
        w = waitbar(0,'Please wait...','Name','Extract and correlate beta series','Tag','tmfc_waitbar');
    else
        try
            D = parallel.pool.DataQueue;
            w = waitbar(0,'Please wait...','Name','Extract and correlate beta series','Tag','tmfc_waitbar');
            afterEach(D,@tmfc_BSC_parfor_waitbar);
            tmfc_BSC_parfor_waitbar(w,nSubRun);
        catch
            D = [];
            w = warndlg('Waitbar progress update is not available for parallel computations in MATLAB R2016b and earlier.','Please wait...');
        end
    end
end

if showMainProgress
    try
        main_GUI = guidata(findobj('Tag','TMFC_GUI'));
        set(main_GUI.TMFC_GUI_S7,'String','Updating...','ForegroundColor',[0.773, 0.353, 0.067]);
        drawnow;
    end
end

if ~useParSub
    for kSub = 1:nSubRun
        iSub = subjects_to_process(kSub);
        tmfc_BSC_one_subject(tmfc,ROI_set_number,iSub,session_mode,cond_list,FD,perform_beta_scrubbing,beta_scrubbing_options,useParCond,nW);
        sub_check(iSub) = 1;
        if showMainProgress
            try
                main_GUI = guidata(findobj('Tag','TMFC_GUI'));
                set(main_GUI.TMFC_GUI_S7,'String',sprintf('%d/%d done',nnz(main_progress_completed | sub_check),nSub), ...
                    'ForegroundColor',[0.219, 0.341, 0.137]);
                drawnow;
            end
        end
        if showWaitbar
            count_sub = kSub;
            time_remaining = toc(start_time)/count_sub*(nSubRun-kSub);
            hms = fix(mod(time_remaining,[0 3600 60])./[3600 60 1]);
            progress = count_sub/nSubRun;
            try
                waitbar(progress,w,[num2str(progress*100,'%.f') '%, ' ...
                    num2str(hms(1),'%02.f') ':' num2str(hms(2),'%02.f') ':' ...
                    num2str(hms(3),'%02.f') ' [hr:min:sec] remaining']);
            end
        end
    end
else
    run_check = zeros(1,nSubRun);
    parfor (kSub = 1:nSubRun,nW)
        iSub = subjects_to_process(kSub);
        tmfc_BSC_one_subject(tmfc,ROI_set_number,iSub,session_mode,cond_list,FD,perform_beta_scrubbing,beta_scrubbing_options,false,1);
        run_check(kSub) = 1;
        if showWaitbar && ~isempty(D)
            try, send(D,[]); end
        end
    end
    sub_check(subjects_to_process) = run_check;
    if showMainProgress
        try
            main_GUI = guidata(findobj('Tag','TMFC_GUI'));
            set(main_GUI.TMFC_GUI_S7,'String',sprintf('%d/%d done',nnz(main_progress_completed | sub_check),nSub), ...
                'ForegroundColor',[0.219, 0.341, 0.137]);
            drawnow;
        end
    end
end

% Default contrasts info
for iCond = 1:nCond
    if strcmp(session_mode,'repeated')
        contrasts(iCond).title = ...
            ['[All_Runs]_[Cond_' num2str(cond_list(iCond).number) ']_[' ...
            regexprep(cond_list(iCond).name,' ','_') ']'];
    else
        contrasts(iCond).title = ...
            ['[Run_' num2str(cond_list(iCond).sess) ']_[Cond_' ...
            num2str(cond_list(iCond).number) ']_[' ...
            regexprep(cond_list(iCond).name,' ','_') ']'];
    end
    contrasts(iCond).weights = zeros(1,nCond);
    contrasts(iCond).weights(1,iCond) = 1;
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
% Extract and correlate beta series for one subject
function tmfc_BSC_one_subject(tmfc,ROI_set_number,iSub,session_mode,cond_list,FD,perform_beta_scrubbing,beta_scrubbing_options,useParCond,nW)
    subject = tmfc.subjects(iSub).name;
    outPath = fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'BSC_LSS');
    beta_series_path = fullfile(outPath,'Beta_series',[subject '_beta_series.mat']);
    beta_series_tmp = fullfile(outPath,'Beta_series',[subject '_beta_series_tmp.mat']);

    % Preserve valid beta series only when adding a missing analysis mode
    preserve_beta_series = isfield(tmfc.defaults,'preserve_beta_series') && ...
        numel(tmfc.defaults.preserve_beta_series) >= iSub && ...
        tmfc.defaults.preserve_beta_series(iSub) && exist(beta_series_path,'file') == 2;

    % Invalidate progress before recomputing the subject
    if ~preserve_beta_series && exist(beta_series_path,'file') == 2
        delete(beta_series_path);
        if exist(beta_series_path,'file') == 2
            error('tmfc_BSC:InvalidateProgress','Cannot delete old beta series: %s',beta_series_path);
        end
    end
    if exist(beta_series_tmp,'file') == 2
        delete(beta_series_tmp);
        if exist(beta_series_tmp,'file') == 2
            error('tmfc_BSC:InvalidateProgress','Cannot delete temporary beta series: %s',beta_series_tmp);
        end
    end

    tmp = load(tmfc.subjects(iSub).path,'SPM');
    SPM = tmp.SPM;
    clear tmp
    XYZ = SPM.xVol.XYZ;
    dim = SPM.Vbeta(1).dim;
    if isempty(XYZ) || ~isequal(double(dim(:)),double(SPM.xVol.DIM(:)))
        error('tmfc_BSC:Geometry','Empty or inconsistent GLM geometry for subject %d.',iSub);
    end
    iXYZ = sub2ind(dim,XYZ(1,:),XYZ(2,:),XYZ(3,:));
    hdr = struct('dim',dim,'dt',SPM.Vbeta(1).dt,'pinfo',SPM.Vbeta(1).pinfo,'mat',SPM.Vbeta(1).mat);
    roiSet = tmfc.ROI_set(ROI_set_number);
    nROI = numel(roiSet.ROIs);
    roi_idx = cell(1,nROI);
    for kROI = 1:nROI
        maskPath = roiSet.ROIs(kROI).path_masked;
        % Support common (backward compatibility with old ROI sets) and subject-specific ROI masks 
        if ~ischar(maskPath), maskPath = maskPath(iSub).subjects; end
        Vm = spm_vol(maskPath);
        if numel(Vm) ~= 1, error('tmfc_BSC:Mask','ROI mask must be a 3D image: %s',maskPath); end
        if ~tmfc_BSC_same_grid(Vm,hdr)
            error('tmfc_BSC:MaskGeometry','ROI %s does not match subject %d GLM geometry. Recreate subject-specific ROI masks.',roiSet.ROIs(kROI).name,iSub);
        end
        m = spm_data_read(Vm,'xyz',XYZ);
        % Inclusion rule: nonzero and not NaN
        roi_idx{kROI} = find(m ~= 0 & ~isnan(m));
        if isempty(roi_idx{kROI})
            error('tmfc_BSC:EmptyROI','ROI %s has no voxels in subject %d GLM mask.',roiSet.ROIs(kROI).name,iSub);
        end
    end
    if perform_beta_scrubbing == 1
        FD_subject = FD(iSub);
    else
        FD_subject = [];
    end
    betaPath = fullfile(tmfc.project_path,'LSS_regression',subject,'Betas');
    doROI = any(tmfc.defaults.analysis == [1 2]);
    doSeed = any(tmfc.defaults.analysis == [1 3]);
    repeated = strcmp(session_mode,'repeated');
    nCond = numel(cond_list);
    beta_series = struct([]);

    % Parallel computing across runs and conditions for a single subject
    if useParCond
        beta_series = tmfc_BSC_parallel_conditions(SPM,cond_list,repeated,betaPath,XYZ,hdr,iSub, ...
            FD_subject,perform_beta_scrubbing,beta_scrubbing_options,roi_idx,roiSet,doROI,doSeed, ...
            double(tmfc.defaults.maxmem),outPath,subject,iXYZ,nW);
        if ~preserve_beta_series
            tmfc_BSC_publish_beta_series(beta_series,beta_series_tmp,beta_series_path);
        end
        return;
    end

    for jCond = 1:nCond
        iU = cond_list(jCond).number;
        if repeated
            sess = 1:numel(SPM.Sess);
            beta_series(jCond).cond_name = cond_list(jCond).name;
        else
            sess = cond_list(jCond).sess;
        end
        z_sum = []; map_sum = [];
        for iSess = sess
            if repeated
                disp(['Extracting average beta series: Subject: ' num2str(iSub) ...
                    ' || Run: ' num2str(iSess) ' || Condition: ' num2str(jCond)]);
            else
                disp(['Extracting average beta series: Subject: ' num2str(iSub) ' || Condition: ' num2str(jCond)]);
            end
            [betas,trial_idx,trial_onsets_sec,flagged_beta,file_name] = ...
                tmfc_BSC_load_condition(SPM,iSess,iU,betaPath,XYZ,hdr,iSub,FD_subject,perform_beta_scrubbing,beta_scrubbing_options);
            [bs,z_matrix,z_maps] = tmfc_BSC_condition(betas,trial_idx,trial_onsets_sec,flagged_beta, ...
                roi_idx,roiSet.BSC,perform_beta_scrubbing,beta_scrubbing_options,doROI,doSeed, ...
                double(tmfc.defaults.maxmem),iSub,file_name);
            clear betas
            if repeated
                beta_series(jCond).run(iSess) = bs;
            else
                beta_series(jCond).cond_name = cond_list(jCond).name;
                fields = fieldnames(bs);
                for k = 1:numel(fields)
                    beta_series(jCond).(fields{k}) = bs.(fields{k});
                end
            end
            tmfc_BSC_save_condition(outPath,subject,roiSet.ROIs,jCond,file_name,hdr,iXYZ,z_matrix,z_maps,doROI,doSeed);
            if repeated
                if doROI
                    if isempty(z_sum), z_sum = z_matrix; else, z_sum = z_sum + z_matrix; end
                end
                if doSeed
                    if isempty(map_sum), map_sum = z_maps; else, map_sum = map_sum + z_maps; end
                end
            end
            clear bs z_matrix z_maps
        end
        if repeated
            file_name = ['[All_Runs]_[Cond_' num2str(iU) ']_[' regexprep(cond_list(jCond).name,' ','_') ']'];
            tmfc_BSC_save_condition(outPath,subject,roiSet.ROIs,jCond,file_name,hdr,iXYZ, ...
                z_sum/numel(sess),map_sum/numel(sess),doROI,doSeed);
        end
        clear z_sum map_sum
    end
    if ~preserve_beta_series
        tmfc_BSC_publish_beta_series(beta_series,beta_series_tmp,beta_series_path);
    end
end

% =========================================================================
% Publish beta series only after all subject-level results are saved
function tmfc_BSC_publish_beta_series(beta_series,beta_series_tmp,beta_series_path)
    save(beta_series_tmp,'beta_series');
    [ok,msg] = movefile(beta_series_tmp,beta_series_path,'f');
    if ~ok
        error('tmfc_BSC:PublishFailed','Cannot publish beta series %s: %s',beta_series_path,msg);
    end
end

% =========================================================================
% Load one run/condition
function [betas,trial_idx,trial_onsets_sec,flagged_beta,file_name] = tmfc_BSC_load_condition(SPM,iSess,iU,betaPath,XYZ,hdr,iSub,FD_subject,perform_beta_scrubbing,beta_scrubbing_options)
    name = regexprep(char(SPM.Sess(iSess).U(iU).name(1)),' ','_');
    file_name = ['[Run_' num2str(iSess) ']_[Cond_' num2str(iU) ']_[' name ']'];
    file_name_old = ['[Sess_' num2str(iSess) ']_[Cond_' num2str(iU) ']_[' name ']'];
    RT = SPM.xY.RT;
    runScans = tmfc_BSC_run_scans(SPM,iSess);
    ons = SPM.Sess(iSess).U(iU).ons;
    if strcmpi(SPM.xBF.UNITS,'scans'), ons_sec = ons*RT; else, ons_sec = ons; end
    keep = tmfc_BSC_keep_trials(ons_sec,RT,runScans);
    trial_idx = find(keep);
    trial_onsets_sec = ons_sec(keep);
    if isempty(trial_idx)
        error('Condition has no usable trials: all onsets are too close to run start or end (Sub %d, %s).',iSub,file_name);
    end
    betas = zeros(numel(trial_idx),size(XYZ,2));
    for kk = 1:numel(trial_idx)
        kTrial = trial_idx(kk);
        suffix = ['_[Trial_' num2str(kTrial) '].nii'];
        beta_file = fullfile(betaPath,['Beta_' file_name suffix]);
        if exist(beta_file,'file') ~= 2
            beta_file = fullfile(betaPath,['Beta_' file_name_old suffix]);
        end
        if exist(beta_file,'file') ~= 2
            error('LSS beta image not found: Subject %d, Run %d, Condition %d, Trial %d.',iSub,iSess,iU,kTrial);
        end
        V = spm_vol(beta_file);
        if numel(V) ~= 1 || ~tmfc_BSC_same_grid(V,hdr)
            error('tmfc_BSC:BetaGeometry','LSS beta image does not match the subject GLM grid: %s',beta_file);
        end
        betas(kk,:) = spm_data_read(V,'xyz',XYZ);
    end
    if perform_beta_scrubbing == 1
        flagged_beta = tmfc_flag_betas_from_FD(FD_subject.Sess(iSess).FD_ts,trial_onsets_sec,RT,beta_scrubbing_options,runScans);
    else
        flagged_beta = zeros(numel(trial_idx),1);
    end
end

% =========================================================================
% Shared numerical kernel for strict and repeated modes
function [beta_series,z_matrix,z_maps] = tmfc_BSC_condition(betas,trial_idx,trial_onsets_sec,flagged_beta, ...
        roi_idx,summary_method,perform_beta_scrubbing,beta_scrubbing_options,doROI,doSeed,maxmem,iSub,file_name)
    z_matrix = []; z_maps = [];
    tmp_betas = betas;
    tmp_betas(:,all(isnan(tmp_betas),1)) = [];
    isZeroRow = all(tmp_betas == 0,2);
    idxZero = find(isZeroRow);
    rowNorm = sqrt(sum(tmp_betas.^2,2));
    clear tmp_betas
    validRows = ~isZeroRow & isfinite(rowNorm);
    if nnz(validRows) < 3
        badRows = idxZero;
    else
        mu = mean(rowNorm(validRows));
        sd = std(rowNorm(validRows));
        idxOut2SD = find(validRows & (rowNorm > mu+2*sd));
        badRows = unique([idxZero;idxOut2SD]);
    end
    betas(badRows,:) = [];
    trial_idx(badRows) = [];
    trial_onsets_sec(badRows) = [];
    flagged_beta(badRows) = [];

    beta_series.trial_numbers = trial_idx(:);
    beta_series.trial_onsets_sec = trial_onsets_sec(:);
    beta_series.beta_flagged = logical(flagged_beta(:));
    beta_series.FD_thr = [];
    if perform_beta_scrubbing == 1
        keep_beta = ~logical(flagged_beta(:));
        beta_series.FD_thr = beta_scrubbing_options.FD_thr;
    else
        keep_beta = true(size(betas,1),1);
    end
    noScrubbedTrials = all(keep_beta);
    nKeep = nnz(keep_beta);
    if nKeep < 3
        error('Condition has fewer than 3 usable beta values (Sub %d, %s).',iSub,file_name);
    end
    nROI = numel(roi_idx);
    nTrial = size(betas,1);
    beta_series.beta_values = zeros(nTrial,nROI);
    beta_series.beta_values_thresholded = zeros(nKeep,nROI);
    if perform_beta_scrubbing == 1
        beta_series.time_window = beta_scrubbing_options.time_window;
        beta_series.min_flagged_TRs = beta_scrubbing_options.min_flagged_TRs;
    end
    for kROI = 1:nROI
        b = betas(:,roi_idx{kROI});
        y = tmfc_BSC_summarize(b,summary_method);
        beta_series.beta_values(:,kROI) = y;
        if noScrubbedTrials || strcmp(summary_method,'mean')
            beta_series.beta_values_thresholded(:,kROI) = y(keep_beta);
        else
            % Scrubbing changes the eigenvariate; recompute on kept trials
            beta_series.beta_values_thresholded(:,kROI) = tmfc_BSC_summarize(b(keep_beta,:),summary_method);
        end
    end
    clear b
    Y = beta_series.beta_values_thresholded;
    if doROI
        z_matrix = atanh(tmfc_corr(Y));
        z_matrix(1:size(z_matrix,1)+1:end) = NaN;
    end
    if doSeed
        if ~noScrubbedTrials, betas = betas(keep_beta,:); end
        z_maps = tmfc_BSC_seed_maps(Y,betas,maxmem);
    end
end

% =========================================================================
% Parallel computing across runs and conditions
% Process jobs in batches and average Fisher-z values in a fixed run order
function beta_series = tmfc_BSC_parallel_conditions(SPM,cond_list,repeated,betaPath,XYZ,hdr,iSub, ...
        FD_subject,perform_beta_scrubbing,beta_scrubbing_options,roi_idx,roiSet,doROI,doSeed, ...
        maxmem,outPath,subject,iXYZ,nW)
    jobs = zeros(0,2); lastRun = false(1,0);
    for jCond = 1:numel(cond_list)
        if repeated, sess = 1:numel(SPM.Sess); else, sess = cond_list(jCond).sess; end
        jobs = [jobs; [repmat(jCond,numel(sess),1),sess(:)]];
        lastRun = [lastRun false(1,numel(sess)-1) true]; 
    end
    beta_series = struct([]); z_sum = []; map_sum = [];
    for first = 1:nW:size(jobs,1)
        wave = first:min(first+nW-1,size(jobs,1));
        work = jobs(wave,:);
        B = cell(1,numel(wave)); Z = B; M = B;
        parfor (k = 1:numel(wave),nW)
            jCond = work(k,1); iSess = work(k,2); iU = cond_list(jCond).number;
            if repeated
                disp(['Extracting average beta series: Subject: ' num2str(iSub) ' || Run: ' num2str(iSess) ' || Condition: ' num2str(jCond)]);
            else
                disp(['Extracting average beta series: Subject: ' num2str(iSub) ' || Condition: ' num2str(jCond)]);
            end
            [betas,trial_idx,onsets,flagged,file_name] = tmfc_BSC_load_condition( ...
                SPM,iSess,iU,betaPath,XYZ,hdr,iSub,FD_subject,perform_beta_scrubbing,beta_scrubbing_options);
            [bs,z,maps] = tmfc_BSC_condition(betas,trial_idx,onsets,flagged, ...
                roi_idx,roiSet.BSC,perform_beta_scrubbing,beta_scrubbing_options,doROI,doSeed,maxmem,iSub,file_name);
            tmfc_BSC_save_condition(outPath,subject,roiSet.ROIs,jCond,file_name,hdr,iXYZ,z,maps,doROI,doSeed);
            B{k} = bs;
            if repeated, Z{k} = z; M{k} = maps; else, Z{k} = []; M{k} = []; end
        end
        for k = 1:numel(wave)
            jCond = work(k,1); iSess = work(k,2);
            beta_series(jCond).cond_name = cond_list(jCond).name;
            if repeated
                beta_series(jCond).run(iSess) = B{k};
                if doROI
                    if isempty(z_sum), z_sum = Z{k}; else, z_sum = z_sum + Z{k}; end
                end
                if doSeed
                    if isempty(map_sum), map_sum = M{k}; else, map_sum = map_sum + M{k}; end
                end
                if lastRun(wave(k))
                    nSess = numel(SPM.Sess);
                    name = ['[All_Runs]_[Cond_' num2str(cond_list(jCond).number) ']_[' regexprep(cond_list(jCond).name,' ','_') ']'];
                    tmfc_BSC_save_condition(outPath,subject,roiSet.ROIs,jCond,name,hdr,iXYZ,z_sum/nSess,map_sum/nSess,doROI,doSeed);
                    z_sum = []; map_sum = [];
                end
            else
                fields = fieldnames(B{k});
                for f = 1:numel(fields), beta_series(jCond).(fields{f}) = B{k}.(fields{f}); end
            end
        end
        clear B Z M
    end
end

% =========================================================================
% Extract mean or first eigenvariate of ROI beta series
function y = tmfc_BSC_summarize(b,method)
    if strcmp(method,'mean')
        y = mean(b,2);
    else
        b = bsxfun(@minus,b,mean(b,1));
        [m,n] = size(b);
        if m > n
            [v,s,v] = svd(b'*b);
            s = diag(s);
            v = v(:,1);
            u = b*v/sqrt(s(1));
        else
            [u,s,u] = svd(b*b');
            s = diag(s);
            u = u(:,1);
            v = b'*u/sqrt(s(1));
        end
        d = sign(sum(v));
        u = u*d;
        y = u*sqrt(s(1)/n);
    end
end

% =========================================================================
% Seed-to-voxel correlations in memory-limited blocks
function Z = tmfc_BSC_seed_maps(Y,betas,maxmem)
    [nTrial,nROI] = size(Y);
    nVox = size(betas,2);
    Z = zeros(nROI,nVox);
    % Estimate temporary memory required for correlation computations
    budget = max(1,floor(0.5*maxmem/8));
    rBlock = min(nROI,max(1,floor(budget/max(1,8*nTrial+8*nVox))));
    vBlock = min(nVox,max(1,floor((budget-4*nTrial*rBlock)/max(1,8*nTrial+8*rBlock))));
    nearPerfect = false(1,nROI);
    for r1 = 1:rBlock:nROI
        rr = r1:min(nROI,r1+rBlock-1);
        for v1 = 1:vBlock:nVox
            vv = v1:min(nVox,v1+vBlock-1);
            r = tmfc_corr(Y(:,rr),betas(:,vv));
            nearPerfect(rr) = nearPerfect(rr) | any(abs(r) >= 1-1e-6,2)';
            Z(rr,vv) = r;
        end
    end
    % Recompute correlations separately for ROIs with r close to +/-1
    % to avoid amplifying rounding errors during Fisher-z transformation.
    for kROI = find(nearPerfect)
        Z(kROI,:) = tmfc_corr(Y(:,kROI),betas);
    end
    for kROI = 1:nROI
        Z(kROI,:) = atanh(Z(kROI,:));
    end
end

% =========================================================================
% Save run-specific and across-run BSC results
function tmfc_BSC_save_condition(outPath,subject,ROIs,jCond,file_name,hdr,iXYZ,z_matrix,z_maps,doROI,doSeed)
    stem = [subject '_Contrast_' num2str(jCond,'%04.f') '_' file_name];
    if doROI
        path = fullfile(outPath,'ROI_to_ROI',[stem '.mat']);
        temporary = [tempname(fileparts(path)) '.mat'];
        cleanupObj = onCleanup(@() tmfc_BSC_remove_temporary(temporary));
        save(temporary,'z_matrix');
        [ok,msg] = movefile(temporary,path,'f');
        if ~ok, error('tmfc_BSC:PublishFailed','%s',msg); end
        clear cleanupObj
    end
    if doSeed
        for kROI = 1:numel(ROIs)
            hdr.fname = fullfile(outPath,'Seed_to_voxel',ROIs(kROI).name,[stem '.nii']);
            hdr.descrip = ['z-value map: ' file_name];
            image = NaN(hdr.dim);
            image(iXYZ) = z_maps(kROI,:);
            path = hdr.fname;
            temporary = [tempname(fileparts(path)) '.nii'];
            cleanupObj = onCleanup(@() tmfc_BSC_remove_temporary(temporary));
            hdr.fname = temporary;
            Vout = spm_write_vol(hdr,image);
            clear Vout
            [ok,msg] = movefile(temporary,path,'f');
            if ~ok, error('tmfc_BSC:PublishFailed','%s',msg); end
            clear cleanupObj
        end
    end
end

% =========================================================================
% Remove an incomplete temporary result
function tmfc_BSC_remove_temporary(path)
    if exist(path,'file'), try, delete(path); end, end
end

% =========================================================================
% Check voxel-grid compatibility (not anatomical correspondence)
function ok = tmfc_BSC_same_grid(V,hdr)
    ok = isequal(double(V.dim(:)),double(hdr.dim(:))) && all(abs(V.mat(:)-hdr.mat(:)) <= 1e-4);
end

%--------------------------------------------------------------------------
% Select the number of parallel workers
%--------------------------------------------------------------------------
function nW = tmfc_BSC_parallel_workers(defaults,maxmem,nJobs,showGUI)
    requested = min(double(defaults.nWorkers),nJobs);
    [nW,p] = tmfc_parallel_pool(defaults,false);
    nW = min(nW,nJobs);
    if nW < 2, nW = 1; return; end

    % Check RAM before opening a pool (or when reusing an existing pool)
    warned = [false false];
    if isempty(p) || isa(p.Cluster,'parallel.cluster.Local')
        warned = tmfc_BSC_check_ram(nW,maxmem,showGUI,warned);
    else
        warning('tmfc_BSC:RemoteRAM','RAM preflight is unavailable for the existing non-local pool.');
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
                tmfc_BSC_check_ram(nW,maxmem,showGUI,warned);
            catch ME
                % Cancellation is not a pool failure: do not switch to SEQ
                try, delete(p); end
                rethrow(ME);
            end
        end
    end
    if nW < requested
        fprintf('BSC: number of active workers reduced from %d to %d.\n',requested,nW);
    end
end

%--------------------------------------------------------------------------
% Conservative RAM preflight. maxmem is a budget, not a hard allocation cap.
%--------------------------------------------------------------------------
function warned = tmfc_BSC_check_ram(nActive,maxmem,showGUI,warned)
    availableRAM = tmfc_available_ram();
    % Track unknown-RAM and memory-budget warnings separately
    if ~isfinite(availableRAM)
        if ~warned(1)
            warning('tmfc_BSC:UnknownRAM','Available physical RAM could not be determined. Parallel memory has not been verified.');
            warned(1) = true;
        end
        return;
    end
    budgetBytes = nActive*maxmem;
    if budgetBytes > 0.8*availableRAM && ~warned(2)
        msg = sprintf(['Potentially insufficient RAM for parallel BSC.\n\n' ...
            'Available physical RAM: %.2f GiB\n' ...
            'Active workers: %d\n' ...
            'maxmem per worker: %.2f GiB\n' ...
            'Estimated computational budget: %.2f GiB\n\n' ...
            'Consider reducing nWorkers or maxmem.\n' ...
            'The budget is not a hard limit on memory use.'], ...
            availableRAM/2^30,nActive,maxmem/2^30,budgetBytes/2^30);
        warning('tmfc_BSC:MemoryBudget','%s',msg);
        if showGUI
            answer = questdlg(msg,'BSC memory warning','Continue','Cancel','Cancel');
            if ~strcmp(answer,'Continue')
                error('tmfc_BSC:MemoryCancelled','BSC cancelled before estimation. Adjust nWorkers or maxmem.');
            end
        end
        warned(2) = true;
    end
end

%--------------------------------------------------------------------------
% Waitbar for parallel mode
%--------------------------------------------------------------------------
function tmfc_BSC_parfor_waitbar(waitbarHandle,iterations)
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

% =========================================================================
% Empty FD structure
function FD_subject = tmfc_empty_FD()
    FD_subject = struct;
    FD_subject.Sess = struct([]);
    FD_subject.FD_mean = NaN;
    FD_subject.FD_max = NaN;
end

% =========================================================================
% Load existing FD.mat
function [FD_subject, ok] = tmfc_load_subject_FD(subject)

    FD_subject = tmfc_empty_FD();
    ok = false;

    FD_path = fullfile(tmfc_get_TMFC_denoise_dir(subject.path),'FD.mat');

    if ~exist(FD_path,'file')
        return
    end

    tmp = load(FD_path);

    if ~isfield(tmp,'FramewiseDisplacement')
        return
    end

    FD_loaded = tmp.FramewiseDisplacement;

    if ~isfield(FD_loaded,'Sess') || isempty(FD_loaded.Sess)
        return
    end

    % Use subject metadata if available
    if isfield(subject,'nScan') && isnumeric(subject.nScan) && ...
            isreal(subject.nScan) && ~isempty(subject.nScan) && isvector(subject.nScan) && ...
            all(isfinite(subject.nScan(:)) & subject.nScan(:) > 0 & mod(subject.nScan(:),1) == 0) && ...
            isfield(subject,'nSess') && isnumeric(subject.nSess) && ...
            isreal(subject.nSess) && isscalar(subject.nSess) && ...
            isfinite(subject.nSess) && subject.nSess > 0 && mod(subject.nSess,1) == 0
        nScan = double(subject.nScan(:)');
        nSess = double(subject.nSess);
    else
        SPM = load(subject.path,'SPM');
        SPM = SPM.SPM;
        nScan = double(SPM.nscan(:)');
        nSess = numel(SPM.Sess);
        if numel(nScan) ~= nSess
            nScan = tmfc_BSC_run_scans(SPM,1);
        end
    end
    isConcat = numel(nScan) ~= nSess;
    fd = cell(1,numel(FD_loaded.Sess));
    for jSess = 1:numel(fd)
        if ~isfield(FD_loaded.Sess(jSess),'FD_ts') || ...
                ~isnumeric(FD_loaded.Sess(jSess).FD_ts) || ...
                ~isvector(FD_loaded.Sess(jSess).FD_ts)
            return
        end
        fd{jSess} = FD_loaded.Sess(jSess).FD_ts(:);
    end

    % Accept FD stored per SPM session or per original run
    if isConcat
        if nSess ~= 1
            error('Invalid concatenated GLM scan counts.');
        end
        runScans = nScan;
        if numel(fd) == numel(runScans) && isequal(cellfun(@numel,fd),runScans)
            fd = {vertcat(fd{:})};
        end
        if numel(fd) ~= 1 || numel(fd{1}) ~= sum(runScans)
            return
        end
        fd{1}([1 1+cumsum(runScans(1:end-1))]) = 0;
    elseif numel(fd) ~= nSess || ~isequal(cellfun(@numel,fd),nScan)
        return
    end

    for jSess = 1:nSess
        FD_subject.Sess(jSess).FD_ts = fd{jSess};
        FD_subject.Sess(jSess).FD_mean = mean(fd{jSess});
        FD_subject.Sess(jSess).FD_max = max(fd{jSess});
    end
    FD_subject.FD_mean = mean([FD_subject.Sess.FD_mean]);
    FD_subject.FD_max = max([FD_subject.Sess.FD_max]);

    ok = true;
end

% =========================================================================
% Find TMFC_denoise folder for original or denoised GLM paths
function denoise_dir = tmfc_get_TMFC_denoise_dir(SPM_path)

    glm_dir = fileparts(SPM_path);

    % Case 1:
    % SPM_path is already inside ...\TMFC_denoise\...
    tok = regexpi(glm_dir, '^(.*?[\\/]TMFC_denoise)([\\/].*)?$', 'tokens', 'once');

    if ~isempty(tok)
        denoise_dir = tok{1};
    else
        % Case 2:
        % SPM_path is original GLM path, so FD.mat should be in:
        % original_GLM\TMFC_denoise\FD.mat
        denoise_dir = fullfile(glm_dir,'TMFC_denoise');
    end
end

% =========================================================================
% Calculate FD time series from SPM.mat
function FD_subject = tmfc_calculate_subject_FD(SPM_path,motion_options)

    FD_subject = tmfc_empty_FD();

    options = motion_options;

    SPM = load(SPM_path).SPM;

    sub_FD_mean = nan(1,length(SPM.Sess));
    sub_FD_max  = nan(1,length(SPM.Sess));

    for jSess = 1:length(SPM.Sess)

        if size(SPM.Sess(jSess).C.C,2) < 6
            error('The original model contains fewer than six confound regressors. It must include six head motion regressors. Please check:\n%s',SPM_path);
        end

        HMP = SPM.Sess(jSess).C.C(:,[options.translation_idx options.rotation_idx]);
        HMP_diff = [zeros(1,6); diff(HMP)];
        runScans = tmfc_BSC_run_scans(SPM,jSess);
        HMP_diff(1+cumsum(runScans(1:end-1)),:) = 0;

        HMP_diff_xyz = HMP_diff(:,1:3);
        HMP_diff_rot = HMP_diff(:,4:6);

        if strcmpi(options.rotation_unit,'rad')
            HMP_diff_rot = options.head_radius * HMP_diff_rot;
        elseif strcmpi(options.rotation_unit,'deg')
            HMP_diff_rot = options.head_radius * pi/180 * HMP_diff_rot;
        end

        ts_FD = sum(abs(HMP_diff_xyz),2) + sum(abs(HMP_diff_rot),2);

        FD_subject.Sess(jSess).FD_ts = ts_FD;
        FD_subject.Sess(jSess).FD_mean = mean(ts_FD);
        FD_subject.Sess(jSess).FD_max  = max(ts_FD);

        sub_FD_mean(jSess) = FD_subject.Sess(jSess).FD_mean;
        sub_FD_max(jSess)  = FD_subject.Sess(jSess).FD_max;
    end

    FD_subject.FD_mean = mean(sub_FD_mean);
    FD_subject.FD_max  = max(sub_FD_max);
end

% =========================================================================
% Scan counts of the original runs within an SPM session
function runScans = tmfc_BSC_run_scans(SPM,iSess)
    if numel(SPM.nscan) ~= numel(SPM.Sess)
        runScans = double(SPM.nscan(:)');
        if numel(SPM.Sess) ~= 1 || sum(runScans) ~= numel(SPM.Sess(iSess).row)
            error('Invalid concatenated GLM scan counts.');
        end
    else
        runScans = numel(SPM.Sess(iSess).row);
    end
end

% =========================================================================
% Exclude trials within 8 seconds of each original run end
function keep = tmfc_BSC_keep_trials(ons_sec,RT,runScans)
    tStart = [0 cumsum(runScans(1:end-1))]*RT;
    tMax = (cumsum(runScans)-1)*RT - 8;
    keep = false(size(ons_sec));
    for jRun = 1:numel(runScans)
        keep = keep | (ons_sec >= tStart(jRun) & ons_sec <= tMax(jRun));
    end
end

% =========================================================================
% Flag beta values based on FD in post-onset time window
function flagged_beta = tmfc_flag_betas_from_FD(FD_ts,trial_onsets_sec,RT,beta_scrubbing_options,runScans)

    flagged_beta = zeros(length(trial_onsets_sec),1);
    scan_times = (0:length(FD_ts)-1)' * RT;
    runEnds = cumsum(runScans)*RT;

    for kTrial = 1:length(trial_onsets_sec)
        t1 = trial_onsets_sec(kTrial);
        jRun = find(t1 < runEnds,1);
        if isempty(jRun) || t1 < 0, continue; end
        t2 = min(t1 + beta_scrubbing_options.time_window,runEnds(jRun)-RT);

        idx = find(scan_times >= t1 & scan_times <= t2);

        if isempty(idx)
            continue
        end

        nFlagged = sum(FD_ts(idx) > beta_scrubbing_options.FD_thr);

        if nFlagged >= beta_scrubbing_options.min_flagged_TRs
            flagged_beta(kTrial) = 1;
        end
    end
end
