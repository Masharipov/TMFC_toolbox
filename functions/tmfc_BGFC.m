function [sub_check] = tmfc_BGFC(tmfc,ROI_set_number,start_sub,end_sub,subjects_to_process)

% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% Calculates background functional connectivity (BGFC).
% 
% Extracts residual time series from volumes of interest (VOIs) using
% the estimated FIR GLM.
% Applies whitening and high-pass filtering and removes all FIR GLM effects.
% Calculates Pearson's correlation between residual time-series.
% Converts Pearson's r to Fisher's z.
%
% FORMAT [sub_check] = tmfc_BGFC(tmfc)
% Run the function starting from the first subject in the list.
%
%   tmfc.subjects.path            - Paths to individual SPM.mat files
%   tmfc.subjects.name            - Subject names within the TMFC project
%   tmfc.project_path             - Path where all results will be saved
%   tmfc.defaults.parallel        - 0 or 1 (sequential/parallel computing)
%   tmfc.defaults.nWorkers        - Maximum active workers (default: 4)
%   tmfc.defaults.headless        - Disable GUI and waitbars (default: false)
%   tmfc.session_mode             - 'strict' or 'repeated'
%                                   In repeated mode, run-specific Fisher-z
%                                   matrices are averaged across all runs.
%
%   tmfc.ROI_set                  - List of selected ROIs
%   tmfc.ROI_set.type             - Type of the ROI set
%   tmfc.ROI_set.set_name         - Name of the ROI set
%   tmfc.ROI_set.ROIs.name        - Name of the selected ROI
%   tmfc.ROI_set.ROIs.path_masked - Paths to ROI images masked by
%                                   individual first-level masks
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
% FORMAT [sub_check] = tmfc_BGFC(tmfc,ROI_set_number,start_sub,end_sub)
% Run the function starting from a specific subject in the path list for
% the selected ROI set (inclusive subject range).
%
%   tmfc           - As above
%   ROI_set_number - Number of the ROI set in the tmfc structure
%   start_sub      - First subject number (default: 1)
%   end_sub        - Last subject number (default: last subject)
%
% FORMAT [sub_check] = tmfc_BGFC(tmfc,ROI_set_number,[],[],subjects_to_process)
% Process an explicit list of subject indices.
%
%   subjects_to_process - Vector of unique subject indices to process
%
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

if nargin < 2 || isempty(ROI_set_number), ROI_set_number = 1; end
if nargin < 5 && (nargin < 3 || isempty(start_sub)), start_sub = 1; end
if ~isfield(tmfc,'defaults'), tmfc.defaults = struct(); end
if ~isfield(tmfc.defaults,'headless') || isempty(tmfc.defaults.headless), tmfc.defaults.headless = false; end
if ~isfield(tmfc.defaults,'parallel') || isempty(tmfc.defaults.parallel), tmfc.defaults.parallel = 0; end
if ~isfield(tmfc.defaults,'nWorkers') || isempty(tmfc.defaults.nWorkers), tmfc.defaults.nWorkers = 4; end
nSub = numel(tmfc.subjects);
if nargin < 5
    if nargin < 4 || isempty(end_sub)
        end_sub = nSub;
    end
    validateattributes(start_sub,{'numeric'},{'scalar','integer','>=',1,'<=',nSub});
    validateattributes(end_sub,{'numeric'},{'scalar','integer','>=',start_sub,'<=',nSub});
    subjects_to_process = start_sub:end_sub;
else
    if ~isempty(start_sub) || ~isempty(end_sub)
        error('tmfc_BGFC:InvalidSubjectSelection','Specify either a subject range or a list of subject indices.');
    end
    validateattributes(subjects_to_process,{'numeric'},{'vector','nonempty','real','finite','integer','>=',1,'<=',nSub});
    subjects_to_process = subjects_to_process(:)';
    if numel(unique(subjects_to_process)) ~= numel(subjects_to_process)
        error('tmfc_BGFC:DuplicateSubjects','Subject indices must be unique.');
    end
end
validateattributes(tmfc.defaults.nWorkers,{'numeric'},{'real','finite','scalar','integer','positive'});
validateattributes(tmfc.defaults.parallel,{'numeric','logical'},{'real','finite','scalar'});
validateattributes(tmfc.defaults.headless,{'numeric','logical'},{'real','finite','scalar'});
if ~ismember(tmfc.defaults.parallel,[0 1]) || ~ismember(tmfc.defaults.headless,[0 1])
    error('tmfc_BGFC:Defaults','parallel and headless must be 0 or 1.');
end
showGUI = ~tmfc.defaults.headless && usejava('desktop');
nSubRun = numel(subjects_to_process);
nROI = numel(tmfc.ROI_set(ROI_set_number).ROIs);
if nROI == 0, error('tmfc_BGFC:EmptyROISet','No ROIs selected.'); end
sub_check = zeros(1,nSub);
nDoneBefore = 0;
if nargin < 4 && start_sub > 1
    sub_check(1:start_sub-1) = 1;
elseif nargin >= 5 && showGUI
    if isfield(tmfc.ROI_set(ROI_set_number),'subjects')
        Rsub = tmfc.ROI_set(ROI_set_number).subjects;
        if isfield(Rsub,'BGFC')
            previous_done = [Rsub.BGFC] == 1;
            if numel(previous_done) == nSub
                previous_done(subjects_to_process) = false;
                nDoneBefore = nnz(previous_done);
            end
        end
    end
end

% Check subject names and session mode
if ~isfield(tmfc.subjects,'name')
    for iSub = 1:nSub
        tmfc.subjects(iSub).name = sprintf('Subject_%04d',iSub);
    end
end
if ~isfield(tmfc,'session_mode'), tmfc.session_mode = 'strict'; end
if ~any(strcmp(tmfc.session_mode,{'strict','repeated'}))
    error('tmfc_BGFC:SessionMode','session_mode must be strict or repeated.');
end

% Check FIR GLM availability before replacing any output
for iSub = subjects_to_process
    firSPM = fullfile(tmfc.project_path,'FIR_regression',tmfc.subjects(iSub).name,'SPM.mat');
    if exist(firSPM,'file') ~= 2
        error('tmfc_BGFC:MissingFIR','FIR GLM not found: %s. Run FIR regression first.',firSPM);
    end
end

% Initialize SPM
spm('defaults','fmri');
spm_get_defaults('cmdline',true);

% Restore GUI controls even if computations are interrupted during pool setup
if showGUI
    cleanupObj = onCleanup(@unfreeze_after_ctrl_c);
end

% Select the parallelization strategy and number of active workers
useParSub = false;
useParROI = false;
nW = 1;
if tmfc.defaults.parallel == 1 && tmfc.defaults.nWorkers > 1 && (nSubRun > 1 || nROI > 1)
    [nW,bestMode] = tmfc_BGFC_parallel_workers(tmfc.defaults,nSubRun,nROI);
    useParSub = (bestMode == 2);
    useParROI = (bestMode == 3);
end

% Prepare output directories
bgfcPath = fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'BGFC');
if ~exist(fullfile(bgfcPath,'ROI_to_ROI'),'dir'), mkdir(fullfile(bgfcPath,'ROI_to_ROI')); end
if ~exist(fullfile(bgfcPath,'FIR_VOIs'),'dir'), mkdir(fullfile(bgfcPath,'FIR_VOIs')); end

% Initialize GUI progress reporting only in interactive mode
D = []; w = [];
start_time = tic;
showWaitbar = showGUI && nSubRun > 1;
if showWaitbar
    if ~useParSub
        w = waitbar(0,'Please wait...','Name','Calculating residuals and BGFC','Tag','tmfc_waitbar');
    else
        try
            D = parallel.pool.DataQueue;
            w = waitbar(0,'Please wait...','Name','Calculating residuals and BGFC','Tag','tmfc_waitbar');
            afterEach(D,@tmfc_BGFC_parfor_waitbar);
            tmfc_BGFC_parfor_waitbar(w,nSubRun);
        catch
            D = [];
            if ~isempty(w), try, delete(w); end, end
            opts = struct('WindowStyle','non-modal','Interpreter','tex');
            w = warndlg({'Waitbar progress update is not available for parallel computations in MATLAB R2016b and earlier.'},'Please wait...',opts);
            set(w,'Tag','tmfc_waitbar');
        end
    end
end

% Subject loop
if showGUI
    try
        main_GUI = guidata(findobj('Tag','TMFC_GUI'));
        set(main_GUI.TMFC_GUI_S9,'String','Updating...','ForegroundColor',[0.773, 0.353, 0.067]);
        drawnow;
    end
end

if ~useParSub
    for kSub = 1:nSubRun
        iSub = subjects_to_process(kSub);
        sub_check(iSub) = tmfc_BGFC_one_subject(tmfc,ROI_set_number,iSub,bgfcPath,useParROI,nW);
        if showGUI
            try
                main_GUI = guidata(findobj('Tag','TMFC_GUI'));
                set(main_GUI.TMFC_GUI_S9,'String',sprintf('%d/%d done',nDoneBefore + nnz(sub_check),nSub), ...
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
        run_check(kSub) = tmfc_BGFC_one_subject(tmfc,ROI_set_number,iSub,bgfcPath,false,nW);
        if showWaitbar && ~isempty(D)
            try, send(D,[]); end
        end
    end
    sub_check(subjects_to_process) = run_check;
    if showGUI
        try
            main_GUI = guidata(findobj('Tag','TMFC_GUI'));
            set(main_GUI.TMFC_GUI_S9,'String',sprintf('%d/%d done',nDoneBefore + nnz(sub_check),nSub), ...
                'ForegroundColor',[0.219, 0.341, 0.137]);
            drawnow;
        end
    end
end
if showWaitbar
    try, delete(w); end
end

function unfreeze_after_ctrl_c()
    try
        delete(findall(0,'type','figure','Tag','tmfc_waitbar'));
        GUI = guidata(findobj('Tag','TMFC_GUI'));
        set([GUI.TMFC_GUI_B1, GUI.TMFC_GUI_B2, GUI.TMFC_GUI_B3, GUI.TMFC_GUI_B4,...
            GUI.TMFC_GUI_B5a, GUI.TMFC_GUI_B5b, GUI.TMFC_GUI_B6, GUI.TMFC_GUI_B7,...
            GUI.TMFC_GUI_B8, GUI.TMFC_GUI_B9,...
            GUI.TMFC_GUI_B12a, GUI.TMFC_GUI_B12b, GUI.TMFC_GUI_B13a, GUI.TMFC_GUI_B13b,...
            GUI.TMFC_GUI_B14a, GUI.TMFC_GUI_B14b], 'Enable','on');
    end
end
end

%--------------------------------------------------------------------------
% BGFC for one subject
%--------------------------------------------------------------------------
function ok = tmfc_BGFC_one_subject(tmfc,ROI_set_number,iSub,bgfcPath,useParROI,nW)
    ok = 0;
    subject = tmfc.subjects(iSub).name;
    firPath = fullfile(tmfc.project_path,'FIR_regression',subject);
    tmp = load(fullfile(firPath,'SPM.mat'),'SPM'); SPM = tmp.SPM;
    clear tmp
    % Use the FIR GLM
    D.VY = SPM.xY.VY;
    D.Vbeta = SPM.Vbeta;
    D.K = SPM.xX.K;
    D.W = SPM.xX.W;
    D.X = SPM.xX.xKXs.X;
    D.XYZ = SPM.xVol.XYZ;
    D.M = SPM.xVol.M;
    D.rows = {SPM.Sess.row};
    D.X0 = D.X(:,[SPM.xX.iB SPM.xX.iG]);
    % Locate beta images in the current FIR folder
    betaFiles = cell(numel(D.Vbeta),1);
    for j = 1:numel(D.Vbeta)
        [~,name,ext] = fileparts(D.Vbeta(j).fname);
        f = fullfile(firPath,[name ext]);
        if exist(f,'file') ~= 2
            error('tmfc_BGFC:MissingBeta','FIR beta not found: %s',f);
        end
        betaFiles{j} = f;
    end
    D.Vbeta = spm_vol(char(betaFiles));
    clear SPM
    nSess = numel(D.rows);
    nROI = numel(tmfc.ROI_set(ROI_set_number).ROIs);
    if size(D.X,1) ~= numel(D.VY) || size(D.X,2) ~= numel(D.Vbeta)
        error('tmfc_BGFC:DesignMismatch','Inconsistent FIR GLM for %s.',subject);
    end
    if isempty(D.XYZ), error('tmfc_BGFC:EmptyMask','FIR GLM mask is empty for %s.',subject); end
    outPath = fullfile(bgfcPath,'FIR_VOIs',subject);
    matrixPath = fullfile(bgfcPath,'ROI_to_ROI');
    % Delete run-specific matrices, including legacy Session filenames
    for s = 1:nSess
        f = fullfile(matrixPath,[subject '_Run_' num2str(s) '.mat']);
        if exist(f,'file'), delete(f); end
        f = fullfile(matrixPath,[subject '_Session_' num2str(s) '.mat']);
        if exist(f,'file'), delete(f); end
    end
    f = fullfile(matrixPath,[subject '_All_Runs.mat']);
    if exist(f,'file'), delete(f); end
    if exist(outPath,'dir'), rmdir(outPath,'s'); end
    mkdir(outPath);

    names = {tmfc.ROI_set(ROI_set_number).ROIs.name};
    masks = cell(1,nROI);
    for j = 1:nROI
        path_masked = tmfc.ROI_set(ROI_set_number).ROIs(j).path_masked;
        if ischar(path_masked)
            masks{j} = path_masked;
        else
            masks{j} = path_masked(iSub).subjects;
        end
    end
    Yroi = cell(1,nROI);
    if useParROI
        parfor (j = 1:nROI,nW)
            disp(['Extracting residual time series: Subject: ' num2str(iSub) ' || ROI: ' num2str(j)]);
            Yroi{j} = tmfc_BGFC_one_roi(D,names{j},masks{j},outPath);
        end
    else
        for j = 1:nROI
            disp(['Extracting residual time series: Subject: ' num2str(iSub) ' || ROI: ' num2str(j)]);
            Yroi{j} = tmfc_BGFC_one_roi(D,names{j},masks{j},outPath);
        end
    end

    z_matrix_sum = [];
    for s = 1:nSess
        disp(['Calculating BGFC: Subject: ' num2str(iSub) ' || Run: ' num2str(s)]);
        Y = zeros(numel(D.rows{s}),nROI);
        for j = 1:nROI, Y(:,j) = Yroi{j}{s}; end
        z_matrix = atanh(tmfc_corr(Y));
        z_matrix(1:size(z_matrix,1)+1:end) = NaN;
        save(fullfile(matrixPath,[subject '_Run_' num2str(s) '.mat']),'z_matrix');
        if strcmp(tmfc.session_mode,'repeated')
            if isempty(z_matrix_sum), z_matrix_sum = z_matrix;
            else, z_matrix_sum = z_matrix_sum+z_matrix; end
        end
    end
    if strcmp(tmfc.session_mode,'repeated')
        z_matrix = z_matrix_sum/nSess;
        save(fullfile(matrixPath,[subject '_All_Runs.mat']),'z_matrix');
    end
    ok = 1;
end

%--------------------------------------------------------------------------
% Extract adjusted time series once for all sessions of one ROI
%--------------------------------------------------------------------------
function Yroi = tmfc_BGFC_one_roi(D,name,maskPath,outPath)
    Vm = spm_vol(maskPath);
    % Intersect the ROI with the actual FIR analysis mask, as in SPM VOI
    mm = D.M*[D.XYZ;ones(1,size(D.XYZ,2))];
    vox = Vm.mat\mm;
    m = spm_sample_vol(Vm,vox(1,:),vox(2,:),vox(3,:),0);
    keep = isfinite(m) & m > 0.1;
    if ~any(keep), error('tmfc_BGFC:EmptyROI','ROI "%s" has no voxels in the FIR mask.',name); end
    XYZ = D.XYZ(:,keep);
    mm = mm(1:3,keep);

    % Same operations as spm_regions with Ic = NaN (adjust for everything)
    y = spm_data_read(D.VY,'xyz',XYZ);
    y = spm_filter(D.K,D.W*y);
    beta = spm_data_read(D.Vbeta,'xyz',XYZ);
    y = y-D.X*beta;
    if any(~isfinite(y(:))), error('tmfc_BGFC:NonFinite','Non-finite residuals in ROI "%s".',name); end

    nSess = numel(D.rows);
    Yroi = cell(1,nSess);
    for s = 1:nSess
        rows = D.rows{s};
        yr = y(rows,:);
        [n,nVox] = size(yr);
        if n > nVox
            [~,ss,v] = svd(yr'*yr);
            ss = diag(ss); v = v(:,1);
            if ss(1) <= 0, error('tmfc_BGFC:DegenerateROI','Zero residual variance in ROI "%s".',name); end
            u = yr*v/sqrt(ss(1));
        else
            [~,ss,u] = svd(yr*yr');
            ss = diag(ss); u = u(:,1);
            if ss(1) <= 0, error('tmfc_BGFC:DegenerateROI','Zero residual variance in ROI "%s".',name); end
            v = yr'*u/sqrt(ss(1));
        end
        d = sign(sum(v));
        Y = u*d*sqrt(ss(1)/nVox);
        Yroi{s} = Y;
        % Construct the SPM VOI structure
        X0 = D.X0(rows,:);
        if isstruct(D.K)
            if nSess == 1 && numel(D.K) > 1
                X0 = [X0 blkdiag(D.K.X0)];
            else
                X0 = [X0 D.K(s).X0];
            end
        end
        xY = struct('xyz',mean(mm,2),'name',name,'Ic',NaN,'Sess',s, ...
            'def','mask','spec',Vm,'str',['mask: ' maskPath], ...
            'XYZmm',mm,'y',yr,'u',Y,'v',v*d,'s',ss,'X0',X0(:,any(X0)));
        save(fullfile(outPath,sprintf('VOI_%s_%d.mat',name,s)),'Y','xY');
    end
end

%--------------------------------------------------------------------------
% Select the number of parallel workers and the computation mode
%--------------------------------------------------------------------------
function [nW,bestMode] = tmfc_BGFC_parallel_workers(defaults,nSubRun,nROI)
    requested = double(defaults.nWorkers);
    [nW,p] = tmfc_parallel_pool(defaults,false);
    nW = min(nW,max(nSubRun,nROI));

    % Open a pool only if the selected computation mode is parallel
    bestMode = tmfc_BGFC_select_mode(nSubRun,nROI,nW);
    if bestMode ~= 1 && isempty(p)
        nW = tmfc_parallel_pool(defaults,true);
        nW = min(nW,max(nSubRun,nROI));
        bestMode = tmfc_BGFC_select_mode(nSubRun,nROI,nW);
    end

    % Limit active workers to the tasks of the selected mode
    if bestMode == 1
        nW = 1;
    elseif bestMode == 2
        nW = min(nW,nSubRun);
    else
        nW = min(nW,nROI);
    end
    if bestMode ~= 1 && nW < requested
        fprintf('BGFC: number of active workers reduced from %d to %d.\n',requested,nW);
    end
end

%--------------------------------------------------------------------------
% Select sequential, subject-parallel or ROI-parallel computations
%--------------------------------------------------------------------------
function bestMode = tmfc_BGFC_select_mode(nSubRun,nROI,nW)
    bestMode = 1;
    if nW > 1
        costSEQ = nSubRun*nROI;
        costSUB = Inf;
        costROI = Inf;
        if nSubRun > 1
            costSUB = ceil(nSubRun/nW)*nROI;
        end
        if nROI > 1
            costROI = nSubRun*(ceil(nROI/nW)+1);
        end
        [~,bestMode] = min([costSEQ costSUB costROI]);
    end
end

%--------------------------------------------------------------------------
% Waitbar for parallel subject mode
%--------------------------------------------------------------------------
function tmfc_BGFC_parfor_waitbar(waitbarHandle,iterations)
    persistent w nSub start_time count_sub
    if nargin == 2
        w = waitbarHandle; nSub = iterations; start_time = tic; count_sub = 0;
    else
        count_sub = count_sub+1;
        if ~isempty(w) && ishandle(w)
            time_remaining = toc(start_time)/count_sub*(nSub-count_sub);
            hms = fix(mod(time_remaining,[0 3600 60])./[3600 60 1]);
            try
                waitbar(count_sub/nSub,w,[num2str(count_sub/nSub*100,'%.f') '%, ' ...
                    num2str(hms(1),'%02.f') ':' num2str(hms(2),'%02.f') ':' ...
                    num2str(hms(3),'%02.f') ' [hr:min:sec] remaining']);
            end
        end
    end
end
