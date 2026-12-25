function [sub_check,contrasts] = tmfc_gPPI_FIR(tmfc,ROI_set_number,start_sub,end_sub,subjects_to_process)

% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% Estimates gPPI-FIR GLMs. Saves individual connectivity matrices
% (ROI-to-ROI analysis) and connectivity images (seed-to-voxel analysis)
% for each condition of interest.
%
% The difference between classic gPPI GLM and gPPI-FIR GLM is that the
% latter uses finite impulse response (FIR) functions (instead of canonical
% HRF function) to model activations for conditions of interest and
% conditions of no interest. The FIR model allows to model activations
% with arbitrary hemodynamic response shapes.
%
% GLMs are specified and estimated in memory, avoiding redundant
% computations and intermediate disk I/O. Only the beta images required
% for gPPI analysis are estimated and saved.
%
% Note: gPPI-FIR uses FIR basis functions for psychological regressors. 
% Therefore, temporal and dispersion derivative basis functions from the
% original HRF model are not used in the gPPI-FIR GLM.
% However, PPI regressors can still be HRF-, time-derivative-, 
% or dispersion-derivative-based, depending on the
% explicitly selected condition/basis-function pairs.
% If the original GLMs contain parametric or time modulators, they
% will be included in the gPPI-FIR GLMs. 
%
% FORMAT [sub_check,contrasts] = tmfc_gPPI_FIR(tmfc)
% Run a function starting from the first subject in the list.
%
%   tmfc.subjects.path     - Paths to individual SPM.mat files
%   tmfc.subjects.name     - Subject names within the TMFC project
%   tmfc.subjects.nScan    - Optional: SPM.nscan (scan counts per run, row vector)
%   tmfc.subjects.nVox     - Optional: SPM.xVol.S (original GLM mask voxel count)
%   tmfc.subjects.nSess    - Optional: number of SPM.Sess elements
%   tmfc.project_path      - Path where all results will be saved
%   tmfc.defaults.parallel - 0 or 1 (sequential or parallel computing)
%   tmfc.defaults.nWorkers - Requested maximum number of active workers (default: 4)
%   tmfc.defaults.maxmem   - Memory budget in bytes (default: 2^32 = 4 GiB)
%   tmfc.defaults.headless - True or false (disable GUI and waitbars)
%   tmfc.defaults.ufp      - F-test p-threshold for ReML voxel selection
%                            If no voxels pass, relax to 0.05 and then 1.
%
%   tmfc.defaults.analysis - 1 (Seed-to-voxel and ROI-to-ROI analyses)
%                          - 2 (ROI-to-ROI analysis only)
%                          - 3 (Seed-to-voxel analysis only)
%
%   tmfc.session_mode      - 'strict' or 'repeated'
%                            In repeated mode, run-specific gPPI-FIR
%                            estimates are averaged across all runs
%
%   tmfc.ROI_set(ROI_set_number).gPPI_FIR.window - FIR window length (in seconds)
%   tmfc.ROI_set(ROI_set_number).gPPI_FIR.bins   - Number of FIR time bins
%
%   tmfc.ROI_set                  - List of selected ROIs
%   tmfc.ROI_set.type             - Type of the ROI set
%   tmfc.ROI_set.set_name         - Name of the ROI set
%   tmfc.ROI_set.ROIs.name        - Name of the selected ROI
%   tmfc.ROI_set.ROIs.path_masked - Paths to ROI images masked by
%                                   individual first-level masks
%
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions        - List of conditions of interest
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions.sess   - Run number (SPM session, as specified in SPM.Sess)
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions.number - Condition number (as specified in SPM.Sess.U)
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions.pmod   - Parametric/Time modulator number (see SPM.Sess.U.P)
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions.bf     - Basis function:
%                                                         1 = canonical HRF
%                                                         2 = time derivative
%                                                         3 = dispersion derivative
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions.name   - Condition name (as specified in SPM.Sess.U.name(kPmod))
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions.file_name - Condition-specific file names:
%
%   Canonical HRF file name:
%
%   ['[Run_' num2str(iSess) ']_[Cond_' num2str(jCond) ']_[' ...
%   regexprep(char(SPM.Sess(iSess).U(jCond).name(kPmod)),' ','_') ']']
%
%   Derivative file name:
%
%   ['[Run_' num2str(iSess) ']_[Cond_' num2str(jCond) ']_[' ...
%   regexprep(char(SPM.Sess(iSess).U(jCond).name(kPmod)),' ','_') ']_[' ...
%   bf_file{kBF} ']']
%
%   where bf_file{kBF} is:
%   'TimeDeriv' - time derivative
%   'DispDeriv' - dispersion derivative
%
% Run number and condition number must match the original SPM.mat file.
% Consider, for example, a task design with two runs (SPM sessions). Both runs 
% contain three task regressors for "Cond A", "Cond B" and "Errors". If
% you are only interested in comparing "Cond A" and "Cond B", the following
% structure must be specified (see tmfc_conditions_GUI and tmfc_get_conditions):
%
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).sess   = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).number = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).pmod   = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).bf     = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).name = 'Cond_A';
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(1).file_name = '[Run_1]_[Cond_1]_[Cond_A]';
%
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).sess   = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).number = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).pmod   = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).bf     = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).name = 'Cond_B';
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(2).file_name = '[Run_1]_[Cond_2]_[Cond_B]';
%
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).sess   = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).number = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).pmod   = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).bf     = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).name = 'Cond_A';
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(3).file_name = '[Run_2]_[Cond_1]_[Cond_A]';
%
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).sess   = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).number = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).pmod   = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).bf     = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).name = 'Cond_B';
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(4).file_name = '[Run_2]_[Cond_2]_[Cond_B]';
%
% If you also want to include time and dispersion derivatives for Cond_B
% in run 2, add:
%
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(5).sess   = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(5).number = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(5).pmod   = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(5).bf     = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(5).name = 'Cond_B';
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(5).file_name = '[Run_2]_[Cond_2]_[Cond_B]_[TimeDeriv]';
%
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(6).sess   = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(6).number = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(6).pmod   = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(6).bf     = 3;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(6).name = 'Cond_B';
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(6).file_name = '[Run_2]_[Cond_2]_[Cond_B]_[DispDeriv]';
%
% If GLMs contain parametric modulators, pmod selects the main condition or
% the parametric modulator, and bf selects the basis function:
%
%   pmod = 1  main condition
%   pmod = 2  first parametric modulator
%   pmod = 3  second parametric modulator
%
% Example: first parametric modulator for Cond_B, canonical HRF:
%
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(7).sess   = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(7).number = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(7).pmod   = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(7).bf     = 1;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(7).name = 'Cond_BxModulator1^1';
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(7).file_name = '[Run_2]_[Cond_2]_[Cond_BxModulator1^1]';
%
% Example: first parametric modulator for Cond_B, time derivative:
%
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(8).sess   = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(8).number = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(8).pmod   = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(8).bf     = 2;
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(8).name = 'Cond_BxModulator1^1';
%   tmfc.ROI_set(ROI_set_number).gPPI.conditions(8).file_name = '[Run_2]_[Cond_2]_[Cond_BxModulator1^1]_[TimeDeriv]';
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
% FORMAT [sub_check,contrasts] = tmfc_gPPI_FIR(tmfc,ROI_set_number,start_sub,end_sub)
% Process a specified range of subjects (inclusive).
%
%   tmfc           - As above
%   ROI_set_number - Number of the ROI set in the tmfc structure
%   start_sub      - First subject to process (default: 1)
%   end_sub        - Last subject to process (default: last subject)
%
% FORMAT [sub_check,contrasts] = tmfc_gPPI_FIR(tmfc,ROI_set_number,[],[],subjects_to_process)
% Process an explicit list of subject indices.
%
%   subjects_to_process - Vector of unique subject indices to process
%
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

if nargin == 1
   ROI_set_number = 1;
   start_sub = 1;
elseif nargin == 2
   start_sub = 1;
end

% Headless mode (default: preserve GUI behavior)
if ~isfield(tmfc.defaults,'headless') || isempty(tmfc.defaults.headless)
    tmfc.defaults.headless = false;
end
validateattributes(tmfc.defaults.headless,{'numeric','logical'},{'real','finite','scalar'});
if tmfc.defaults.headless ~= 0 && tmfc.defaults.headless ~= 1
    error('tmfc_gPPI_FIR:Headless','headless must be 0 or 1.');
end
showGUI = ~tmfc.defaults.headless && usejava('desktop');
showMainProgress = showGUI && (~isfield(tmfc.defaults,'main_progress') || tmfc.defaults.main_progress);

% Check parallel computing option
if ~isfield(tmfc.defaults,'parallel') || isempty(tmfc.defaults.parallel)
    tmfc.defaults.parallel = 0;
end
validateattributes(tmfc.defaults.parallel,{'numeric','logical'},{'real','finite','scalar'});
if tmfc.defaults.parallel ~= 0 && tmfc.defaults.parallel ~= 1
    error('tmfc_gPPI_FIR:Parallel','parallel must be 0 or 1.');
end

% Check ufp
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

% Check analysis mode
validateattributes(tmfc.defaults.analysis,{'numeric'},{'scalar','integer','>=',1,'<=',3});

% Check subject names
if ~isfield(tmfc.subjects,'name')
    for iSub = 1:length(tmfc.subjects)
        tmfc.subjects(iSub).name = ['Subject_' num2str(iSub,'%04.f')];
    end
end

% Check session mode
if ~isfield(tmfc,'session_mode')
    session_mode = 'strict';
else
    session_mode = tmfc.session_mode;
end

nSub = length(tmfc.subjects);
if nargin < 5
    if nargin < 4 || isempty(end_sub)
        end_sub = nSub;
    end
    validateattributes(start_sub,{'numeric'},{'scalar','integer','>=',1,'<=',nSub});
    validateattributes(end_sub,{'numeric'},{'scalar','integer','>=',start_sub,'<=',nSub});
    subjects_to_process = start_sub:end_sub;
else
    if ~isempty(start_sub) || ~isempty(end_sub)
        error('tmfc_gPPI_FIR:InvalidSubjectSelection','Specify either a subject range or a list of subject indices.');
    end
    validateattributes(subjects_to_process,{'numeric'},{'vector','nonempty','real','finite','integer','>=',1,'<=',nSub});
    subjects_to_process = subjects_to_process(:)';
    if numel(unique(subjects_to_process)) ~= numel(subjects_to_process)
        error('tmfc_gPPI_FIR:DuplicateSubjects','Subject indices must be unique.');
    end
end
nSubRun = numel(subjects_to_process);
nROI = length(tmfc.ROI_set(ROI_set_number).ROIs);
cond_list = tmfc.ROI_set(ROI_set_number).gPPI.conditions;
nCond = length(cond_list);

sub_check = zeros(1,nSub);
main_progress_completed = false(1,nSub);
if isfield(tmfc.defaults,'main_progress_completed')
    main_progress_completed = logical(tmfc.defaults.main_progress_completed(:)');
elseif nargin >= 5 && showGUI
    if isfield(tmfc.ROI_set(ROI_set_number),'subjects')
        Rsub = tmfc.ROI_set(ROI_set_number).subjects;
        if isfield(Rsub,'gPPI_FIR')
            previous_done = [Rsub.gPPI_FIR] == 1;
            if numel(previous_done) == nSub
                previous_done(subjects_to_process) = false;
                main_progress_completed = previous_done;
            end
        end
    end
end
if nargin < 4 && start_sub > 1
    sub_check(1:start_sub-1) = 1; 
end

% Prepare gPPI-FIR folders
if tmfc.defaults.analysis == 1 || tmfc.defaults.analysis == 2
    if ~isdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'gPPI_FIR','ROI_to_ROI'))
        mkdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'gPPI_FIR','ROI_to_ROI','asymmetrical'));
        mkdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'gPPI_FIR','ROI_to_ROI','symmetrical'));
    end
end

if tmfc.defaults.analysis == 1 || tmfc.defaults.analysis == 3
    for iROI = 1:nROI
        if ~isdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'gPPI_FIR','Seed_to_voxel',tmfc.ROI_set(ROI_set_number).ROIs(iROI).name))
            mkdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'gPPI_FIR','Seed_to_voxel',tmfc.ROI_set(ROI_set_number).ROIs(iROI).name));
        end
    end
end

for iROI = 1:nROI
    if ~isdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'gPPI_FIR','GLM_batches',tmfc.ROI_set(ROI_set_number).ROIs(iROI).name))
        mkdir(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'gPPI_FIR','GLM_batches',tmfc.ROI_set(ROI_set_number).ROIs(iROI).name));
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
useParROI = false;
useParSub = false;
nW = 4;
if ~isfield(tmfc.defaults,'maxmem') || isempty(tmfc.defaults.maxmem)
    tmfc.defaults.maxmem = 2^32;
end
validateattributes(tmfc.defaults.maxmem,{'numeric'},{'real','finite','scalar','positive'});
maxmem = double(tmfc.defaults.maxmem);
cacheBytes = [];
mode = 'SEQ';
if tmfc.defaults.parallel == 1
    if ~isfield(tmfc.defaults,'nWorkers') || isempty(tmfc.defaults.nWorkers)
        tmfc.defaults.nWorkers = 4;
    end
    validateattributes(tmfc.defaults.nWorkers,{'numeric'},{'real','finite','scalar','integer','positive'});
    nW = double(tmfc.defaults.nWorkers);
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
        warning('tmfc_gPPI_FIR:NoPCT', 'Parallel Computing Toolbox is unavailable. Switching to sequential computations.');
    elseif nW > 1 && (nSubRun > 1 || nROI > 1)
        % Estimate the workload and the retained cache of the requested subjects.
        % Use only the runs actually selected in strict mode, except for a
        % concatenated design (the original gPPI-FIR specification uses all scans).
        cost = zeros(1,nSubRun);
        hasMetadata = all(isfield(tmfc.subjects,{'nScan','nVox','nSess'}));
        printed = false;
        for k = 1:nSubRun
            iSub = subjects_to_process(k);
            subject = tmfc.subjects(iSub);
            useMetadata = false;
            if hasMetadata
                scans = subject.nScan;
                nVox = subject.nVox;
                nSessOriginal = subject.nSess;
                useMetadata = isnumeric(scans) && isreal(scans) && ...
                    isrow(scans) && ~isempty(scans) && ...
                    all(isfinite(scans) & scans > 0 & scans == fix(scans)) && ...
                    isnumeric(nVox) && isreal(nVox) && isscalar(nVox) && ...
                    isfinite(nVox) && nVox > 0 && nVox == fix(nVox) && ...
                    isnumeric(nSessOriginal) && isreal(nSessOriginal) && ...
                    isscalar(nSessOriginal) && isfinite(nSessOriginal) && ...
                    nSessOriginal > 0 && nSessOriginal == fix(nSessOriginal);
            end
            if useMetadata
                if strcmp(session_mode,'strict') && numel(scans) == nSessOriginal
                    nScan = sum(double(scans(unique([cond_list.sess]))));
                else
                    nScan = sum(double(scans));
                end
                nVox = double(nVox);
            else
                % Backward compatibility: read metadata only for subjects
                % without valid stored values. Do not modify the project.
                if ~printed
                    fprintf('Estimating subject workload and cache requirements.\n');
                    printed = true;
                end
                tmp = load(subject.path,'SPM');
                SPM0 = tmp.SPM;
                if strcmp(session_mode,'strict') && size(SPM0.nscan,2) == size(SPM0.Sess,2)
                    nScan = sum(SPM0.nscan(unique([cond_list.sess])));
                else
                    nScan = sum(SPM0.nscan);
                end
                nVox = NaN;
                if isfield(SPM0,'xVol')
                    if isfield(SPM0.xVol,'S') && isscalar(SPM0.xVol.S)
                        nVox = double(SPM0.xVol.S);
                    elseif isfield(SPM0.xVol,'XYZ')
                        nVox = size(SPM0.xVol.XYZ,2);
                    end
                end
                clear tmp SPM0
            end
            cost(k) = double(nScan)*nVox;
        end
        if any(~isfinite(cost) | cost <= 0)
            warning('tmfc_gPPI_FIR:UnknownWorkload','Cannot estimate subject workload from SPM.mat. Switching to sequential computations.');
        else
            % Two double matrices (Y and KY): 16 bytes per scan/voxel.
            % tmfc_gPPI_FIR_cache retains them only within half of maxmem.
            cacheBytes = 16*cost;
            cached = cacheBytes <= maxmem/2;
            cacheBytes(~cached) = 0;

            % Approximate subject-level scheduling in the original order
            loads = zeros(1,min(nW,nSubRun));
            for k = 1:nSubRun
                [~,j] = min(loads);
                loads(j) = loads(j)+cost(k);
            end
            L = sum(cost)/max(loads);
            homogeneous = max(cost)/min(cost) <= 1.2;
            if all(cached)
                if nSubRun > 1 && ((L >= 1.8 && nROI <= 3) || (L >= 2.8 && nROI <= 12) || (L >= 2.8 && homogeneous) || L >= 4)
                    useParSub = true;
                elseif nROI > 1 && ((nW >= 4 && nROI >= 120) || (nW >= 6 && nROI >= 60))
                    useParROI = true;
                end
            elseif any(cached)
                % Relative workload scores for mixed cache
                weightedCost = cost.*(1+double(~cached));
                loads = zeros(1,min(nW,nSubRun));
                for k = 1:nSubRun
                    [~,j] = min(loads);
                    loads(j) = loads(j)+weightedCost(k);
                end
                Lweighted = sum(weightedCost)/max(loads);
                F = sum(cost(~cached))/sum(cost);
                kSub = min(nW,nSubRun);
                kROI = min(nW,nROI);
                K = nROI/ceil(nROI/kROI);
                h = 8.33830511;
                q = 4.6;
                a = 2.40221228;
                b = 0.2284337;
                c = 1.44251915;
                Q = nROI*(1+q*F);
                A = nROI*(a*(1-F)+(1+q)*F);
                seq = h+Q;
                scores = [1, ((h+A)/Lweighted+b*Q*(1-1/kSub))/seq, (h+A/K+b*Q*(1-1/kROI)+c*kROI*(1-F))/seq];
                if nSubRun <= 1, scores(2) = Inf; end
                if nROI <= 1, scores(3) = Inf; end
                [bestScore,bestMode] = min(scores);
                if bestScore > 1/1.15, bestMode = 1; end
                useParSub = bestMode == 2;
                useParROI = bestMode == 3;
            else
                % Streaming
                K = nROI/ceil(nROI/min(nW,nROI));
                useParSub = nSubRun > 1 && (L/nW >= 0.7 || (nROI > 1 && L >= max(2,K)));
                useParROI = ~useParSub && nROI > 1;
            end
            if useParSub
                mode = 'PAR_SUB';
            elseif useParROI
                mode = 'PAR_ROI';
            end
            fprintf('gPPI-FIR: %s; cached subjects (estimated): %d/%d; L = %.2f; requested workers: %d.\n',mode,nnz(cached),nSubRun,L,nW);
        end
    end
end

% Check memory only for the selected parallel strategy. Do not open a pool
% for SEQ. A larger existing process pool can be reused with a parfor limit.
if useParSub || useParROI
    p = gcp('nocreate');
    if isempty(p)
        localPool = true; % A new pool is explicitly started on the local PC
    else
        tmfc_gPPI_FIR_validate_pool(p,nW);
        localPool = isa(p.Cluster,'parallel.cluster.Local');
    end
    if useParSub
        nActive = min(nW,nSubRun);
        sortedCache = sort(cacheBytes,'descend');
        estimatedCache = sum(sortedCache(1:nActive));
        estimatedBudget = nActive*maxmem;
    else
        nActive = min(nW,nROI);
        estimatedCache = (nActive+1)*max(cacheBytes);
        estimatedBudget = nActive*maxmem+max(cacheBytes);
    end
    if localPool
        warned = tmfc_gPPI_FIR_check_ram(estimatedCache,estimatedBudget,nActive,maxmem,showGUI,false);
    else
        warning('tmfc_gPPI_FIR:RemoteRAM','RAM preflight is unavailable for the existing non-local pool.');
    end
    if isempty(p)
        p = tmfc_gPPI_FIR_ensure_pool(nW);
        try
            % The newly started worker processes already occupy physical RAM
            tmfc_gPPI_FIR_check_ram(estimatedCache,estimatedBudget,nActive,maxmem,showGUI,warned);
        catch ME
            % Close only the pool created by this invocation if preflight fails
            try, delete(p); end
            rethrow(ME);
        end
    end
end

% Initialize GUI progress reporting only in interactive mode
D = [];
showWaitbar = showGUI && nSubRun > 1;
if showGUI
    try, figure(findobj('Tag','TMFC_GUI')); end
end
if showWaitbar
    if ~useParSub
        w = waitbar(0,'Please wait...','Name','gPPI-FIR GLM estimation','Tag', 'tmfc_waitbar');
        start_time = tic;
        count_sub = 1;
    else
        try % Waitbar for MATLAB R2017a and higher
            D = parallel.pool.DataQueue;
            w = waitbar(0,'Please wait...','Name','gPPI-FIR GLM estimation','Tag','tmfc_waitbar');
            afterEach(D, @tmfc_parfor_waitbar);     % Command to update waitbar
            tmfc_parfor_waitbar(w,nSubRun,1);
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
if showMainProgress
    try
        main_GUI = guidata(findobj('Tag','TMFC_GUI'));
        set(main_GUI.TMFC_GUI_S5b,'String','Updating...','ForegroundColor',[0.773, 0.353, 0.067]);
        drawnow;
    end
end

if ~useParSub
    % ===================== Subjects: sequential ==========================  
    for kSub = 1:nSubRun
        iSub = subjects_to_process(kSub);
        sub_check(iSub) = tmfc_gPPI_FIR_one_sub(tmfc,ROI_set_number,iSub,cond_list,nCond,nROI,useParROI,nW);
        if showMainProgress
            try
                main_GUI = guidata(findobj('Tag','TMFC_GUI'));
                set(main_GUI.TMFC_GUI_S5b,'String',sprintf('%d/%d done',nnz(main_progress_completed | sub_check),nSub), ...
                    'ForegroundColor',[0.219, 0.341, 0.137]);
                drawnow;
            end
        end
        
        % Update waitbar
        if showWaitbar
            elapsed_time = toc(start_time);
            time_per_sub = elapsed_time/count_sub;
            count_sub = count_sub + 1;
            time_remaining = (nSubRun-kSub)*time_per_sub;
            hms = fix(mod((time_remaining), [0, 3600, 60]) ./ [3600, 60, 1]);
            progress = kSub/nSubRun;
            try
                waitbar(progress, w, [num2str(progress*100,'%.f') '%, ' num2str(hms(1),'%02.f') ':' num2str(hms(2),'%02.f') ':' num2str(hms(3),'%02.f') ' [hr:min:sec] remaining']);
            end
        end
    
    end
else
    % ====================== Subjects: parallel ===========================
    run_check = zeros(1,nSubRun);
    parfor (kSub = 1:nSubRun,nW)
        iSub = subjects_to_process(kSub);
        run_check(kSub) = tmfc_gPPI_FIR_one_sub(tmfc,ROI_set_number,iSub,cond_list,nCond,nROI,false,nW);
        if showWaitbar
            try, send(D,[]); end
        end
    end
    sub_check(subjects_to_process) = run_check;
    if showMainProgress
        try
            main_GUI = guidata(findobj('Tag','TMFC_GUI'));
            set(main_GUI.TMFC_GUI_S5b,'String',sprintf('%d/%d done',nnz(main_progress_completed | sub_check),nSub), ...
                'ForegroundColor',[0.219, 0.341, 0.137]);
            drawnow;
        end
    end
end

% Default contrasts info
for cond_PPI = 1:nCond
    if strcmp(session_mode,'repeated')
        contrasts(cond_PPI).title = ...
            ['[All_Runs]_[Cond_' num2str(cond_list(cond_PPI).number) ']_[' ...
            regexprep(cond_list(cond_PPI).name,' ','_') ']'];
        if isfield(cond_list,'bf') && ~isempty(cond_list(cond_PPI).bf)
            if cond_list(cond_PPI).bf == 2
                contrasts(cond_PPI).title = [contrasts(cond_PPI).title '_[TimeDeriv]'];
            elseif cond_list(cond_PPI).bf == 3
                contrasts(cond_PPI).title = [contrasts(cond_PPI).title '_[DispDeriv]'];
            end
        end
    else
        contrasts(cond_PPI).title = cond_list(cond_PPI).file_name;
    end
    contrasts(cond_PPI).weights = zeros(1,nCond);
    contrasts(cond_PPI).weights(1,cond_PPI) = 1;
end

% Close waitbar
if showWaitbar
    try
        delete(w);
    end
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
% gPPI-FIR for one subject
%--------------------------------------------------------------------------
function ok = tmfc_gPPI_FIR_one_sub(tmfc,ROI_set_number,iSub,cond_list,nCond,nROI,useParROI,nW)

    ok = 0;

    if ~isfield(tmfc,'session_mode')
        session_mode = 'strict';
    else
        session_mode = tmfc.session_mode;
    end

    %=====================[ Specify gPPI-FIR GLM ]=========================
    SPM = load(tmfc.subjects(iSub).path).SPM;

    % Runs and PPI regressors for this subject
    % ---------------------------------------------------------------------
    if strcmp(session_mode,'repeated')

        sess_num = 1:length(SPM.Sess);
        nSess = length(sess_num);

        cond_in_sess = true(nSess,nCond);

    elseif strcmp(session_mode,'strict')

        sess_num = unique([cond_list.sess]);
        nSess = length(sess_num);

        cond_in_sess = false(nSess,nCond);

        for cond_PPI = 1:nCond
            kSess = find(sess_num == cond_list(cond_PPI).sess,1);
            cond_in_sess(kSess,cond_PPI) = true;
        end

    else
        error('session_mode must be ''strict'' or ''repeated''.');
    end

    PPI_num = zeros(nSess,nCond);

    for kSess = 1:nSess
        jConds = find(cond_in_sess(kSess,:));
        PPI_num(kSess,jConds) = 1:length(jConds);
    end

    % Check if SPM.mat has concatenated sessions 
    % (if spm_fmri_concatenate.m script was used)
    if size(SPM.nscan,2) == size(SPM.Sess,2)
        SPM_concat = 0;
    else
        SPM_concat = 1;
    end
    concat_scans = SPM.nscan;

    % Check for rWLS
    if strcmp(SPM.xVi.form,'wls')
        rWLS = 1;
    else
        rWLS = 0;
    end

    % Prepare common GLM specification
    base_spec = struct();
    base_spec.timing.units  = SPM.xBF.UNITS;
    base_spec.timing.RT     = SPM.xY.RT;
    base_spec.timing.fmri_t = SPM.xBF.T;
    base_spec.timing.fmri_t0 = SPM.xBF.T0;
    for kSess = 1:nSess
        % Functional images
        if SPM_concat == 0
            for image = 1:SPM.nscan(sess_num(kSess))
                base_spec.sess(kSess).scans{image,1} = [SPM.xY.VY(SPM.Sess(sess_num(kSess)).row(image)).fname ',' ...
                    num2str(SPM.xY.VY(SPM.Sess(sess_num(kSess)).row(image)).n(1))];
            end
        else
            for image = 1:size(SPM.xY.VY,1)
                base_spec.sess(kSess).scans{image,1} = [SPM.xY.VY(SPM.Sess(kSess).row(image)).fname ',' ...
                    num2str(SPM.xY.VY(SPM.Sess(kSess).row(image)).n(1))];
            end
        end
        % Conditions (including PSY regressors)
        for cond = 1:length(SPM.Sess(sess_num(kSess)).U)
            base_spec.sess(kSess).cond(cond).name = SPM.Sess(sess_num(kSess)).U(cond).name{1};
            base_spec.sess(kSess).cond(cond).onset = SPM.Sess(sess_num(kSess)).U(cond).ons;
            base_spec.sess(kSess).cond(cond).duration = SPM.Sess(sess_num(kSess)).U(cond).dur;
            base_spec.sess(kSess).cond(cond).tmod = 0;
            if length(SPM.Sess(sess_num(kSess)).U(cond).name)>1
                for PM_number = 1:length(SPM.Sess(sess_num(kSess)).U(cond).P)
                    base_spec.sess(kSess).cond(cond).pmod(PM_number).name = SPM.Sess(sess_num(kSess)).U(cond).P(PM_number).name;
                    base_spec.sess(kSess).cond(cond).pmod(PM_number).param = SPM.Sess(sess_num(kSess)).U(cond).P(PM_number).P;
                    base_spec.sess(kSess).cond(cond).pmod(PM_number).poly = SPM.Sess(sess_num(kSess)).U(cond).P(PM_number).h;
                end
            else
                base_spec.sess(kSess).cond(cond).pmod = struct('name', {}, 'param', {}, 'poly', {});
            end
            base_spec.sess(kSess).cond(cond).orth = SPM.Sess(sess_num(kSess)).U(cond).orth;
        end
        base_spec.sess(kSess).multi = {''};
        base_spec.sess(kSess).multi_reg = {''};
        base_spec.sess(kSess).hpf = SPM.xX.K(sess_num(kSess)).HParam;
    end
    base_spec.fact = struct('name', {}, 'levels', {});
    base_spec.bases.fir.length = tmfc.ROI_set(ROI_set_number).gPPI_FIR.window;
    base_spec.bases.fir.order  = tmfc.ROI_set(ROI_set_number).gPPI_FIR.bins;
    base_spec.volt = 1;
    base_spec.global = SPM.xGX.iGXcalc;
    base_spec.mthresh = SPM.xM.gMT;
    try
        base_spec.mask = {SPM.xM.VM.fname};
    catch
        base_spec.mask = {''};
    end
    if strcmp(SPM.xVi.form,'i.i.d') || strcmp(SPM.xVi.form,'none')
        base_spec.cvi = 'None';
    elseif strcmp(SPM.xVi.form,'fast') || strcmp(SPM.xVi.form,'FAST')
        base_spec.cvi = 'FAST';
    else
        base_spec.cvi = 'AR(1)';
    end

    % Load VOI time series
    VOI_Yraw = cell(nSess,nROI);
    need_Y = tmfc.defaults.analysis == 1 || tmfc.defaults.analysis == 2;
    Y = [];
    for kSess = 1:nSess
        Yraw_sess = [];
        for jROI = 1:nROI
            VOI = fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'VOIs', ...
                tmfc.subjects(iSub).name,['VOI_' tmfc.ROI_set(ROI_set_number).ROIs(jROI).name '_' num2str(sess_num(kSess)) '.mat']);
            tmp = load(VOI);
            if ~isfield(tmp,'Yraw')
                error(['The VOI file does not contain Yraw.\n' ...
                    'Please repeat VOI extraction using the latest version of the TMFC toolbox.\n' ...
                    'File: %s'],VOI);
            end
            VOI_Yraw{kSess,jROI} = tmp.Yraw;
            if need_Y
                Yraw_sess(:,jROI) = tmp.Yraw;  % Unfiltered and unwhitened data
            end
            clear VOI tmp
        end
        if need_Y
            Y = [Y; Yraw_sess];
        end
        clear Yraw_sess
    end

    % Specify gPPI-FIR GLM batches
    for jROI = 1:nROI
        matlabbatch{1}.spm.stats.fmri_spec = base_spec;
        matlabbatch{1}.spm.stats.fmri_spec.dir = {fullfile(tmfc.project_path,'ROI_sets',...
            tmfc.ROI_set(ROI_set_number).set_name,'gPPI_FIR',...
            tmfc.subjects(iSub).name,tmfc.ROI_set(ROI_set_number).ROIs(jROI).name)};

        % Loop through sessions
        for kSess = 1:nSess
   
            % Add PPI regressors
            jConds = find(cond_in_sess(kSess,:));
            for ii = 1:length(jConds)
                cond_PPI = jConds(ii);

                % Repeated runs
                if strcmp(session_mode,'repeated')
                    cond = cond_list(cond_PPI).number;

                    if isfield(cond_list,'pmod') && ~isempty(cond_list(cond_PPI).pmod)
                        pmod = cond_list(cond_PPI).pmod;
                    else
                        pmod = 1;
                    end

                    if isfield(cond_list,'bf') && ~isempty(cond_list(cond_PPI).bf)
                        bf = cond_list(cond_PPI).bf;
                    else
                        bf = 1;
                    end

                    cond_name = char(SPM.Sess(sess_num(kSess)).U(cond).name(pmod));

                    file_name = ['[Run_' num2str(sess_num(kSess)) ']_[Cond_' num2str(cond) ']_[' regexprep(cond_name,' ','_') ']'];

                    if bf == 2
                        file_name = [file_name '_[TimeDeriv]'];
                    elseif bf == 3
                        file_name = [file_name '_[DispDeriv]'];
                    end

                % Strict mode
                else
                    file_name = strrep(cond_list(cond_PPI).file_name,'[Sess_','[Run_');
                end

                file_new = fullfile(tmfc.project_path,'ROI_sets', ...
                    tmfc.ROI_set(ROI_set_number).set_name,'PPIs', ...
                    tmfc.subjects(iSub).name, ...
                    ['PPI_[' regexprep(tmfc.ROI_set(ROI_set_number).ROIs(jROI).name,' ','_') ']_' file_name '.mat']);

                % Backward compatibility
                file_old = strrep(file_new,'[Run_','[Sess_');

                if exist(file_new,'file')
                    PPI = load(file_new);
                elseif exist(file_old,'file')
                    PPI = load(file_old);
                else
                    error('PPI file not found: %s',file_new);
                end

                PPI_id = PPI_num(kSess,cond_PPI);
                matlabbatch{1}.spm.stats.fmri_spec.sess(kSess).regress(PPI_id).name = ['PPI_' PPI.PPI.name];
                matlabbatch{1}.spm.stats.fmri_spec.sess(kSess).regress(PPI_id).val = PPI.PPI.ppi;
                clear PPI
            end

            % Add PHYS regressors
            nPPI_sess = sum(cond_in_sess(kSess,:));
            matlabbatch{1}.spm.stats.fmri_spec.sess(kSess).regress(nPPI_sess+1).name = ['Seed_' tmfc.ROI_set(ROI_set_number).ROIs(jROI).name];
            matlabbatch{1}.spm.stats.fmri_spec.sess(kSess).regress(nPPI_sess+1).val = VOI_Yraw{kSess,jROI};  % Preloaded VOI time series 
            
            % Confounds       
            for conf = 1:length(SPM.Sess(sess_num(kSess)).C.name)
                matlabbatch{1}.spm.stats.fmri_spec.sess(kSess).regress(conf+nPPI_sess+1).name = SPM.Sess(sess_num(kSess)).C.name{1,conf};
                matlabbatch{1}.spm.stats.fmri_spec.sess(kSess).regress(conf+nPPI_sess+1).val = SPM.Sess(sess_num(kSess)).C.C(:,conf);
            end
        end   

        batch{jROI} = matlabbatch;
        save(fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'gPPI_FIR', ...
            'GLM_batches',tmfc.ROI_set(ROI_set_number).ROIs(jROI).name,...
            [tmfc.subjects(iSub).name '_gPPI_FIR_GLM.mat']),'matlabbatch');
        clear matlabbatch PPI   
    end
    
    % Specify all ROI GLMs, reuse common design across ROIs
    if SPM_concat == 1
        designs = tmfc_gPPI_FIR_design(batch,concat_scans);
    else
        designs = tmfc_gPPI_FIR_design(batch);
    end
    clear batch

    %=====================[ Estimate gPPI-FIR GLM ]========================
    tmfc_gPPI_FIR_run_estimation(tmfc,ROI_set_number,iSub,designs, ...
        PPI_num,cond_in_sess,sess_num,cond_list,Y,rWLS,useParROI,nW);

    ok = 1;
end

%--------------------------------------------------------------------------
% Specify gPPI-FIR GLM designs for all ROIs
%--------------------------------------------------------------------------
function designs = tmfc_gPPI_FIR_design(batch,concat_scans)
    if nargin < 2, concat_scans = []; end
    designs = cell(size(batch));
    if isempty(batch), return; end
    first_job = batch{1}{1}.spm.stats.fmri_spec;
    template = tmfc_fmri_spec(first_job);
    if ~isempty(concat_scans)
        template = tmfc_fmri_concatenate(template,concat_scans);
    end
    for jROI = 1:numel(batch)
        job = batch{jROI}{1}.spm.stats.fmri_spec;
        designs{jROI} = reuse_design(template,job);
        designs{jROI}.swd = job.dir{1};
    end
    end
    
    function SPM = reuse_design(template,job)
    % Reuse FIR/task design, filtering, covariance, headers and global scaling
    % Only the ROI-dependent nuisance (PPI, PHYS) columns are replaced
    SPM = template;
    if numel(job.sess) ~= numel(SPM.Sess)
        error('tmfc_gPPI_FIR_reuse_design:SessionCount','Session count changed across ROIs.');
    end
    for s = 1:numel(job.sess)
        regress = job.sess(s).regress;
        nR = numel(regress);
        if nR ~= numel(SPM.Sess(s).C.name)
            error('tmfc_gPPI_FIR_reuse_design:RegressorCount', ...
                'Number of user regressors changed for session %d.',s);
        end
        nRows = numel(SPM.Sess(s).row);
        C = [];
        names = cell(1,nR);
        for k = 1:nR
            if numel(regress(k).val) ~= nRows
                error('Length of regressor is not commensurate with data points.');
            end
            C = [C, regress(k).val(:)]; 
            names{k} = regress(k).name;
        end
        cols = SPM.Sess(s).col;
        cCols = cols(end-nR+1:end);
        SPM.Sess(s).C.C = C;
        SPM.Sess(s).C.name = names;
        % Mean-center user regressors, as in spm_fMRI_design
        if nR > 0
            SPM.xX.X(SPM.Sess(s).row,cCols) = spm_detrend(C);
            for k = 1:nR
                SPM.xX.name{cCols(k)} = [sprintf('Sn(%i) ',s) names{k}];
            end
        end
    end
end

%--------------------------------------------------------------------------
% Run gPPI-FIR GLM estimation for all ROIs
%--------------------------------------------------------------------------
function tmfc_gPPI_FIR_run_estimation(tmfc,ROI_set_number,iSub,designs,PPI_num,cond_in_sess,sess_num,cond_list,Y,rWLS,useParROI,nW)

    nROI = numel(designs);
    need_Y = tmfc.defaults.analysis == 1 || tmfc.defaults.analysis == 2;
    need_images = tmfc.defaults.analysis == 1 || tmfc.defaults.analysis == 3;
    roi_beta = cell(1,nROI);
    
    % Collect final NIfTI paths; estimation writes to temporary _tmp.nii files
    image_paths = cell(1,nROI);
    if need_images
        for jROI = 1:nROI
            [~,beta_paths,~,mean_paths] = tmfc_gPPI_FIR_get_beta_output_info( ...
                tmfc,ROI_set_number,iSub,jROI,PPI_num,cond_in_sess, ...
                sess_num,cond_list,designs{jROI});
            image_paths{jROI} = [beta_paths mean_paths(~cellfun('isempty',mean_paths))];
        end
    end
    
    % Remove previous completion indicators to prevent false GUI progress
    tmfc_gPPI_FIR_invalidate_progress(tmfc,ROI_set_number,iSub,numel(cond_list));
    
    % Cache functional data once per subject and reuse across ROI GLMs.
    % If the data exceed maxmem, retain voxel indices and stream in chunks.
    fmriData = tmfc_gPPI_FIR_cache(designs{1},tmfc.defaults.maxmem);

    % Run estimation
    if useParROI
        % Reopen the requested pool if it expired during subject preparation
        p = tmfc_gPPI_FIR_ensure_pool(nW);
        % The client already holds the actual cache. Check the additional
        % copies required by active local process workers before broadcasting.
        if fmriData.cached && isa(p.Cluster,'parallel.cluster.Local')
            actualCache = 0;
            for b = 1:numel(fmriData.blocks)
                actualCache = actualCache + 8*(numel(fmriData.blocks(b).Y) + numel(fmriData.blocks(b).KY));
            end
            availableRAM = tmfc_available_ram();
            if isfinite(availableRAM) && min(nW,nROI)*actualCache > availableRAM
                error('tmfc_gPPI_FIR:InsufficientRAM', ...
                    ['Actual cache copies for PAR_ROI require approximately %.2f GiB; ' ...
                     'only %.2f GiB physical RAM is available. Reduce nWorkers or maxmem.'], ...
                    min(nW,nROI)*actualCache/2^30,availableRAM/2^30);
            end
        end
        parfor (jROI = 1:nROI,nW)
            roi_beta{jROI} = tmfc_gPPI_FIR_one_roi(tmfc,ROI_set_number,iSub,jROI, ...
                designs{jROI},PPI_num,cond_in_sess,sess_num,cond_list,Y,rWLS,fmriData);
        end
    else
        for jROI = 1:nROI
            roi_beta{jROI} = tmfc_gPPI_FIR_one_roi(tmfc,ROI_set_number,iSub,jROI, ...
                designs{jROI},PPI_num,cond_in_sess,sess_num,cond_list,Y,rWLS,fmriData);
        end
    end
    
    % Save gPPI-FIR matrices
    asym_paths = {};
    sym_paths = {};
    if need_Y
        beta = cat(3,roi_beta{:});
        [asym_paths,sym_paths] = tmfc_save_gPPI_FIR_matrices(tmfc,ROI_set_number,iSub,beta, ...
            PPI_num,cond_in_sess,sess_num,cond_list,designs{1});
    end
    
    % Publish completed results, keeping GUI completion indicators last
    tmfc_gPPI_FIR_publish_files(asym_paths);
    tmfc_gPPI_FIR_publish_files(sym_paths);
    if need_images
        for jROI = 1:nROI-1
            tmfc_gPPI_FIR_publish_files(image_paths{jROI});
        end
        tmfc_gPPI_FIR_publish_files(image_paths{nROI});
    end
end

%--------------------------------------------------------------------------
% Cache functional data for all ROI GLMs of the current subject
%--------------------------------------------------------------------------
function fmriData = tmfc_gPPI_FIR_cache(SPM,maxmem)
    V = SPM.xY.VY;
    for j=1:numel(V)
        if ~spm_existfile(V(j).fname)
            error('tmfc_gPPI_FIR:MissingFile','File not found: %s',V(j).fname);
        end
        if ~spm_mesh_detect(V)
            V(j).private.dat.scl_slope = V(j).pinfo(1);
            V(j).private.dat.scl_inter = V(j).pinfo(2);
        end
    end
    spm_check_orientations(V);
    fmriData.V = V;
    fmriData.dim = V(1).dim;
    fmriData.mat = V(1).mat;
    fmriData.nscan = numel(V);
    fmriData.K = SPM.xX.K;
    fmriData.TH = SPM.xM.TH;
    fmriData.implicit = SPM.xM.I;
    if isempty(SPM.xM.VM)
        fmriData.maskFiles = {};
    else
        fmriData.maskFiles = {SPM.xM.VM.fname};
    end
    fmriData.nanrep = spm_type(V(1).dt(1),'nanrep');
    if numel(fmriData.TH) ~= fmriData.nscan
        error('tmfc_gPPI_FIR:Threshold','Mask thresholds do not match scan count.');
    end

    % Explicit masks are common to all ROI designs
    mask = true(fmriData.dim);
    for m=1:numel(SPM.xM.VM)
        VM = SPM.xM.VM(m);
        if ~(isfield(SPM,'xVol') && isfield(SPM.xVol,'G'))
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
        elseif spm_mesh_detect(VM)
            v = full(VM.private.cdata) > 0;
        else
            v = spm_mesh_project(gifti(SPM.xVol.G),VM) > 0;
        end
        mask = mask & reshape(v,size(mask));
    end

    % Reserve RAM for intermediate arrays and ReML estimation
    n = fmriData.nscan;
    chunkVox = floor(maxmem/(8*n*8));
    if chunkVox < 1
        error('tmfc_gPPI_FIR:Memory','maxmem is too small for one voxel time series.');
    end
    N = prod(fmriData.dim);
    chunkVox = min(chunkVox,N);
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
                keepCache = false;
                for q=1:b
                    fmriData.blocks(q).Y = [];
                    fmriData.blocks(q).KY = [];
                end
            end
        end
    end
    if fmriData.inmask == 0
        error('tmfc_gPPI_FIR:EmptyMask','Please check your data: there are no in-mask voxels.');
    end
    fmriData.cached = keepCache;
    if ~keepCache
        fprintf('gPPI-FIR: memory budget exceeded; using streaming chunks (slower I/O).\n');
    end
end

%--------------------------------------------------------------------------
% Estimate gPPI-FIR GLM for a single ROI
%--------------------------------------------------------------------------
function roi_beta = tmfc_gPPI_FIR_one_roi(tmfc,ROI_set_number,iSub,jROI,SPM,PPI_num,cond_in_sess,sess_num,cond_list,Y,isRWLS,fmriData)

    roi_beta = [];

    % Use the same rWLS covariance model for all analysis types
    if isRWLS
        SPM.xVi.form = 'wls';
        nScan = sum(SPM.nscan);
        for jScan = 1:nScan
            SPM.xVi.Vi{jScan} = sparse(nScan,nScan);
            SPM.xVi.Vi{jScan}(jScan,jScan) = 1;
        end
    end

    % Single-voxel seed: exclude it from ReML covariance estimation
    seed_idx = [];
    if isRWLS || ~any(strcmpi(SPM.xVi.form,{'i.i.d','none'}))
        roi = tmfc.ROI_set(ROI_set_number).ROIs(jROI);
        if ischar(roi.path_masked) || ~isfield(roi,'masked_size_subjects') || ...
                numel(roi.masked_size_subjects) < iSub || ...
                ~isfinite(roi.masked_size_subjects(iSub)) || ...
                roi.masked_size_subjects(iSub) <= 1
            if ischar(roi.path_masked)
                maskPath = roi.path_masked;
            else
                maskPath = roi.path_masked(iSub).subjects;
            end
            Vm = spm_vol(maskPath);
            idx = find(spm_read_vols(Vm) > 0.1,2);
            if numel(idx) == 1
                if ~isequal(Vm.dim,fmriData.dim) || ...
                        max(abs(Vm.mat(:)-fmriData.mat(:))) > 1e-4
                    error('tmfc_gPPI_FIR:SeedGeometry','ROI "%s" has incompatible image geometry.',roi.name);
                end
                seed_idx = idx;
            end
        end
    end

    % ROI-to-ROI-only 
    %----------------------------------------------------------------------
    if tmfc.defaults.analysis == 2
        if ~isRWLS && isfield(SPM.xX,'W')
            SPM.xX = rmfield(SPM.xX,'W');
        end
        if ~isRWLS && isfield(SPM.xVi,'V') && ~any(strcmpi(SPM.xVi.form,{'i.i.d','none'}))
            SPM.xVi = rmfield(SPM.xVi,'V');
        end
        [pKX,W] = tmfc_gPPI_estimate(SPM,[],{},tmfc,fmriData,isRWLS,seed_idx);

    % Seed-to-voxel  
    %----------------------------------------------------------------------
    else
        [beta_idx,beta_paths,run_paths,mean_paths,mean_names] = ...
            tmfc_gPPI_FIR_get_beta_output_info(tmfc,ROI_set_number,iSub,jROI, ...
                PPI_num,cond_in_sess,sess_num,cond_list,SPM);
        % Use temporary NIfTI filenames until all ROIs have been processed
        for k = 1:numel(beta_paths)
            beta_paths{k} = tmfc_gPPI_FIR_tmp_path(beta_paths{k});
        end
        for c = 1:numel(mean_paths)
            if isempty(mean_paths{c}), continue; end
            for kSess = 1:numel(run_paths{c})
                run_paths{c}{kSess} = tmfc_gPPI_FIR_tmp_path(run_paths{c}{kSess});
            end
            mean_paths{c} = tmfc_gPPI_FIR_tmp_path(mean_paths{c});
        end
        % Estimate
        [pKX,W] = tmfc_gPPI_estimate(SPM,beta_idx,beta_paths,tmfc,fmriData,isRWLS,seed_idx);
        % Mean over runs (session_mode = 'repeated')
        for c = 1:numel(mean_paths)
            if isempty(mean_paths{c}), continue; end
            V = spm_vol(run_paths{c}{1});
            image = spm_read_vols(V);
            for kSess = 2:numel(run_paths{c})
                image = image + spm_read_vols(spm_vol(run_paths{c}{kSess}));
            end
            image = image/numel(run_paths{c});
            V.fname = mean_paths{c};
            V.descrip = ['gPPI-FIR beta: ' mean_names{c}];
            spm_write_vol(V,image);
        end
    end

    % ROI-to-ROI
    %----------------------------------------------------------------------
    if tmfc.defaults.analysis == 1 || tmfc.defaults.analysis == 2
        roi_beta = pKX*spm_filter(SPM.xX.K,W*Y);
    end
end

%--------------------------------------------------------------------------
% Define gPPI-FIR beta image indices and output filenames
%--------------------------------------------------------------------------
function [beta_idx,beta_paths,run_paths,mean_paths,mean_names] = ...
    tmfc_gPPI_FIR_get_beta_output_info(tmfc,ROI_set_number,iSub,jROI,PPI_num,cond_in_sess,sess_num,cond_list,SPM)

    base = fullfile(tmfc.project_path,'ROI_sets', ...
        tmfc.ROI_set(ROI_set_number).set_name,'gPPI_FIR','Seed_to_voxel', ...
        tmfc.ROI_set(ROI_set_number).ROIs(jROI).name);
    subject_name = tmfc.subjects(iSub).name;
    nCond = numel(cond_list);
    beta_idx = [];
    beta_paths = {};
    run_paths = cell(1,nCond);
    mean_paths = cell(1,nCond);
    mean_names = cell(1,nCond);
    if isfield(tmfc,'session_mode')
        session_mode = tmfc.session_mode;
    else
        session_mode = 'strict';
    end
    for cond_PPI = 1:nCond
        if strcmp(session_mode,'strict')
            kSess = find(cond_in_sess(:,cond_PPI),1);
            idx = tmfc_gPPI_FIR_ppi_beta_idx(SPM,kSess,PPI_num(kSess,cond_PPI));
            fpath = fullfile(base,[subject_name '_Contrast_' num2str(cond_PPI,'%04.f') '_' cond_list(cond_PPI).file_name '.nii']);
            beta_idx(end+1) = idx;
            beta_paths{end+1} = fpath;
        elseif strcmp(session_mode,'repeated')
            if isfield(cond_list,'bf') && ~isempty(cond_list(cond_PPI).bf)
                bf = cond_list(cond_PPI).bf;
            else
                bf = 1;
            end
            run_paths{cond_PPI} = cell(1,numel(sess_num));
            for kSess = 1:numel(sess_num)
                idx = tmfc_gPPI_FIR_ppi_beta_idx(SPM,kSess,PPI_num(kSess,cond_PPI));
                file_name = ['[Run_' num2str(sess_num(kSess)) ']_[Cond_' ...
                    num2str(cond_list(cond_PPI).number) ']_[' ...
                    regexprep(cond_list(cond_PPI).name,' ','_') ']'];
                if bf == 2
                    file_name = [file_name '_[TimeDeriv]'];
                elseif bf == 3
                    file_name = [file_name '_[DispDeriv]'];
                end
                fpath = fullfile(base,[subject_name '_Contrast_' num2str(cond_PPI,'%04.f') '_' file_name '.nii']);
                beta_idx(end+1) = idx;
                beta_paths{end+1} = fpath;
                run_paths{cond_PPI}{kSess} = fpath;
            end
            mean_name = ['[All_Runs]_[Cond_' ...
                num2str(cond_list(cond_PPI).number) ']_[' ...
                regexprep(cond_list(cond_PPI).name,' ','_') ']'];
            if bf == 2
                mean_name = [mean_name '_[TimeDeriv]'];
            elseif bf == 3
                mean_name = [mean_name '_[DispDeriv]'];
            end
            mean_paths{cond_PPI} = fullfile(base,[subject_name '_Contrast_' num2str(cond_PPI,'%04.f') '_' mean_name '.nii']);
            mean_names{cond_PPI} = mean_name;
        else
            error('session_mode must be ''strict'' or ''repeated''.');
        end
    end
end

%--------------------------------------------------------------------------
% Resolve gPPI-FIR PPI regressor columns from the SPM design 
%--------------------------------------------------------------------------
function idx = tmfc_gPPI_FIR_ppi_beta_idx(SPM,kSess,ppi_id)
    % PPI regressors are the FIRST user-specified regressors in each
    % session. In spm_fMRI_design, user regressors are at the END of
    % SPM.Sess(kSess).col, after all FIR-expanded task regressors.
    % Reuse the same mapping as tmfc_gPPI_FIR_design/reuse_design.
    sess = SPM.Sess(kSess);
    nR = numel(sess.C.name);
    if ppi_id < 1 || ppi_id > nR || ppi_id ~= fix(ppi_id) || nR > numel(sess.col)
        error('tmfc_gPPI_FIR:InvalidPPIIndex', ...
            'Invalid PPI regressor %g in session %d (user regressors: %d).', ...
            ppi_id,kSess,nR);
    end
    local_name = sess.C.name{ppi_id};
    if ~ischar(local_name) || ~strncmp(local_name,'PPI_',4)
        error('tmfc_gPPI_FIR:InvalidPPIRegressor', ...
            'User regressor %d in session %d is not a PPI regressor.',ppi_id,kSess);
    end
    idx = sess.col(end-nR+ppi_id);
    expected_name = [sprintf('Sn(%i) ',kSess) local_name];
    if idx > numel(SPM.xX.name) || idx < 1 || ...
            ~strcmp(SPM.xX.name{idx},expected_name)
        error('tmfc_gPPI_FIR:PPIDesignMismatch', ...
            'PPI regressor mapping mismatch: session %d, regressor %d.', ...
            kSess,ppi_id);
    end
end

%--------------------------------------------------------------------------
% Save gPPI-FIR matrices
%--------------------------------------------------------------------------
function [asym_paths,sym_paths] = tmfc_save_gPPI_FIR_matrices(tmfc,ROI_set_number,iSub,beta,PPI_num,cond_in_sess,sess_num,cond_list,SPM)

    asym_paths = {};
    sym_paths = {};
    gPPI_path = fullfile(tmfc.project_path,'ROI_sets',tmfc.ROI_set(ROI_set_number).set_name,'gPPI_FIR');

    nCond = length(cond_list);

    if ~isfield(tmfc,'session_mode')
        session_mode = 'strict';
    else
        session_mode = tmfc.session_mode;
    end

    for cond_PPI = 1:nCond

        % Strict mode
        % -----------------------------------------------------------------
        if strcmp(session_mode,'strict')

            kSess = find(cond_in_sess(:,cond_PPI),1);

            beta_number = tmfc_gPPI_FIR_ppi_beta_idx(SPM,kSess,PPI_num(kSess,cond_PPI));

            ppi_matrix = squeeze(beta(beta_number,:,:));
            ppi_matrix(1:size(ppi_matrix,1)+1:end) = nan;

            symm_ppi_matrix = (ppi_matrix + ppi_matrix')/2;

            output_path = fullfile(gPPI_path,'ROI_to_ROI','asymmetrical', ...
                [tmfc.subjects(iSub).name '_Contrast_' ...
                num2str(cond_PPI,'%04.f') '_' ...
                cond_list(cond_PPI).file_name '.mat']);
            save(tmfc_gPPI_FIR_tmp_path(output_path),'ppi_matrix');
            asym_paths{end+1} = output_path;

            output_path = fullfile(gPPI_path,'ROI_to_ROI','symmetrical', ...
                [tmfc.subjects(iSub).name '_Contrast_' ...
                num2str(cond_PPI,'%04.f') '_' ...
                cond_list(cond_PPI).file_name '.mat']);
            save(tmfc_gPPI_FIR_tmp_path(output_path),'symm_ppi_matrix');
            sym_paths{end+1} = output_path;

        % Repeated runs
        % -----------------------------------------------------------------
        elseif strcmp(session_mode,'repeated')

            nSess = length(sess_num);
            ppi_matrix_all = [];

            if isfield(cond_list,'bf') && ~isempty(cond_list(cond_PPI).bf)
                bf = cond_list(cond_PPI).bf;
            else
                bf = 1;
            end

            for kSess = 1:nSess

                beta_number = tmfc_gPPI_FIR_ppi_beta_idx(SPM,kSess,PPI_num(kSess,cond_PPI));

                ppi_matrix = squeeze(beta(beta_number,:,:));
                ppi_matrix(1:size(ppi_matrix,1)+1:end) = nan;

                symm_ppi_matrix = (ppi_matrix + ppi_matrix')/2;

                file_name = ...
                    ['[Run_' num2str(sess_num(kSess)) ']_[Cond_' ...
                    num2str(cond_list(cond_PPI).number) ']_[' ...
                    regexprep(cond_list(cond_PPI).name,' ','_') ']'];

                if bf == 2
                    file_name = [file_name '_[TimeDeriv]'];
                elseif bf == 3
                    file_name = [file_name '_[DispDeriv]'];
                end

                output_path = fullfile(gPPI_path,'ROI_to_ROI','asymmetrical', ...
                    [tmfc.subjects(iSub).name '_Contrast_' ...
                    num2str(cond_PPI,'%04.f') '_' file_name '.mat']);
                save(tmfc_gPPI_FIR_tmp_path(output_path),'ppi_matrix');
                asym_paths{end+1} = output_path;

                output_path = fullfile(gPPI_path,'ROI_to_ROI','symmetrical', ...
                    [tmfc.subjects(iSub).name '_Contrast_' ...
                    num2str(cond_PPI,'%04.f') '_' file_name '.mat']);
                save(tmfc_gPPI_FIR_tmp_path(output_path),'symm_ppi_matrix');
                sym_paths{end+1} = output_path;

                if kSess == 1
                    ppi_matrix_all = ppi_matrix;
                else
                    ppi_matrix_all = ppi_matrix_all + ppi_matrix;
                end
            end

            % Equal-weight mean across runs
            ppi_matrix = ppi_matrix_all/nSess;
            symm_ppi_matrix = (ppi_matrix + ppi_matrix')/2;

            file_name = ...
                ['[All_Runs]_[Cond_' num2str(cond_list(cond_PPI).number) ']_[' ...
                regexprep(cond_list(cond_PPI).name,' ','_') ']'];

            if bf == 2
                file_name = [file_name '_[TimeDeriv]'];
            elseif bf == 3
                file_name = [file_name '_[DispDeriv]'];
            end

            output_path = fullfile(gPPI_path,'ROI_to_ROI','asymmetrical', ...
                [tmfc.subjects(iSub).name '_Contrast_' ...
                num2str(cond_PPI,'%04.f') '_' file_name '.mat']);
            save(tmfc_gPPI_FIR_tmp_path(output_path),'ppi_matrix');
            asym_paths{end+1} = output_path;

            output_path = fullfile(gPPI_path,'ROI_to_ROI','symmetrical', ...
                [tmfc.subjects(iSub).name '_Contrast_' ...
                num2str(cond_PPI,'%04.f') '_' file_name '.mat']);
            save(tmfc_gPPI_FIR_tmp_path(output_path),'symm_ppi_matrix');
            sym_paths{end+1} = output_path;

            clear ppi_matrix_all

        else
            error('session_mode must be ''strict'' or ''repeated''.');
        end

        clear ppi_matrix symm_ppi_matrix
    end
end


%--------------------------------------------------------------------------
% Temporary file naming 
%--------------------------------------------------------------------------
function temp_path = tmfc_gPPI_FIR_tmp_path(final_path)
    [folder,name,ext] = fileparts(final_path);
    temp_path = fullfile(folder,[name '_tmp' ext]);
end

%--------------------------------------------------------------------------
% Remove previous gPPI-FIR files used by TMFC.m to check completion
% Preserve custom contrasts (indices greater than nCond)
%-------------------------------------------------------------------------
function tmfc_gPPI_FIR_invalidate_progress(tmfc,ROI_set_number,iSub,nCond)
    gPPI_path = fullfile(tmfc.project_path,'ROI_sets', ...
        tmfc.ROI_set(ROI_set_number).set_name,'gPPI_FIR');
    if tmfc.defaults.analysis == 2
        folder = fullfile(gPPI_path,'ROI_to_ROI','symmetrical');
        ext = '.mat';
    else
        lastROI = tmfc.ROI_set(ROI_set_number).ROIs(end).name;
        folder = fullfile(gPPI_path,'Seed_to_voxel',lastROI);
        ext = '.nii';
    end
    if ~exist(folder,'dir'), return; end
    prefix = [tmfc.subjects(iSub).name '_Contrast_'];
    listing = dir(folder);
    for j = 1:numel(listing)
        filename = listing(j).name;
        if listing(j).isdir || ~strncmp(filename,prefix,numel(prefix))
            continue;
        end
        rest = filename(numel(prefix)+1:end);
        token = regexp(rest,'^(\d+)_','tokens','once');
        if isempty(token), continue; end
        cond_idx = str2double(token{1});
        if cond_idx < 1 || cond_idx > nCond, continue; end
        if numel(filename) < numel(ext) || ~strcmpi(filename(end-numel(ext)+1:end),ext)
            continue;
        end
        old_path = fullfile(folder,filename);
        delete(old_path);
        if exist(old_path,'file')
            error('tmfc_gPPI_FIR:InvalidateFailed','Cannot invalidate previous gPPI-FIR completion file: %s',old_path);
        end
    end
end

%--------------------------------------------------------------------------
% Publish completed gPPI-FIR output files
%--------------------------------------------------------------------------
function tmfc_gPPI_FIR_publish_files(final_paths)
    for j = 1:numel(final_paths)
        final_path = final_paths{j};
        temp_path = tmfc_gPPI_FIR_tmp_path(final_path);
        if exist(temp_path,'file') ~= 2
            error('tmfc_gPPI_FIR:MissingTemporaryFile','Completed gPPI-FIR output is missing: %s',temp_path);
        end
        [ok,msg] = movefile(temp_path,final_path,'f');
        if ~ok
            error('tmfc_gPPI_FIR:PublishFailed','Cannot publish gPPI-FIR output %s: %s',final_path,msg);
        end
    end
end

%--------------------------------------------------------------------------
% Reuse a compatible pool without deleting a user-owned pool
%--------------------------------------------------------------------------
function tmfc_gPPI_FIR_validate_pool(p,nW)
    if isa(p,'parallel.ThreadPool')
        error('tmfc_gPPI_FIR:ThreadPool', ...
            'gPPI-FIR requires process workers. Close the thread pool and use a process pool.');
    end
    if p.NumWorkers < nW
        error('tmfc_gPPI_FIR:PoolSize', ...
            ['The existing pool has %d workers but %d were requested. ' ...
             'Close the pool or change tmfc.defaults.nWorkers.'],p.NumWorkers,nW);
    end
end

function p = tmfc_gPPI_FIR_ensure_pool(nW)
    p = gcp('nocreate');
    if isempty(p)
        p = parpool('local',nW);
    end
    tmfc_gPPI_FIR_validate_pool(p,nW);
end

%--------------------------------------------------------------------------
% Conservative RAM preflight. maxmem is a budget, not a hard allocation cap.
%--------------------------------------------------------------------------
function warned = tmfc_gPPI_FIR_check_ram(cacheBytes,budgetBytes,nActive,maxmem,showGUI,warned)
    availableRAM = tmfc_available_ram();
    if ~isfinite(availableRAM)
        if ~warned
            warning('tmfc_gPPI_FIR:UnknownRAM','Available physical RAM could not be determined. Parallel memory has not been verified.');
            warned = true;
        end
        return;
    end
    if cacheBytes > availableRAM
        error('tmfc_gPPI_FIR:InsufficientRAM', ...
            ['Estimated retained caches require %.2f GiB; only %.2f GiB physical RAM is available. ' ...
             'Reduce nWorkers or maxmem. Cache size is estimated from the original GLM mask.'], ...
            cacheBytes/2^30,availableRAM/2^30);
    end
    if budgetBytes > 0.8*availableRAM && ~warned
        msg = sprintf(['Potentially insufficient RAM for parallel gPPI-FIR.\n\n' ...
            'Available physical RAM: %.2f GiB\n' ...
            'Active workers: %d\n' ...
            'maxmem per worker: %.2f GiB\n' ...
            'Estimated retained caches: %.2f GiB\n' ...
            'Estimated computational budget: %.2f GiB\n\n' ...
            'Consider reducing nWorkers or maxmem.\n' ...
            'The budget is not a hard limit on memory use.'], ...
            availableRAM/2^30,nActive,maxmem/2^30,cacheBytes/2^30,budgetBytes/2^30);
        warning('tmfc_gPPI_FIR:MemoryBudget','%s',msg);
        if showGUI
            answer = questdlg(msg,'gPPI-FIR memory warning','Continue','Cancel','Cancel');
            if ~strcmp(answer,'Continue')
                error('tmfc_gPPI_FIR:MemoryCancelled','gPPI-FIR cancelled before estimation. Adjust nWorkers or maxmem.');
            end
        end
        warned = true;
    end
end

%--------------------------------------------------------------------------
% Waitbar for parallel mode
%--------------------------------------------------------------------------
function tmfc_parfor_waitbar(waitbarHandle,iterations,firstsub)
    persistent w nSub start_sub start_time count_sub 
    if nargin == 3
        w = waitbarHandle;
        nSub = iterations;
        start_sub = firstsub - 1;
        start_time = tic;
        count_sub = 1;
    else
        if isvalid(w)         
            elapsed_time = toc(start_time);
            time_per_sub = elapsed_time/count_sub;
            iSub = start_sub + count_sub;
            time_remaining = (nSub-iSub)*time_per_sub;
            hms = fix(mod((time_remaining), [0, 3600, 60]) ./ [3600, 60, 1]);
            waitbar(iSub/nSub, w, [num2str(iSub/nSub*100,'%.f') '%, ' num2str(hms(1),'%02.f') ':' num2str(hms(2),'%02.f') ':' num2str(hms(3),'%02.f') ' [hr:min:sec] remaining']);
            count_sub = count_sub + 1;
        end
    end
end
