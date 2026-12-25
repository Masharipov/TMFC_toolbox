function [done,contrasts,FD_options] = tmfc_default_contrasts(tmfc,ROI_set_number,type,subjects,calculate)

% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% Check default contrast files independently for ROI-to-ROI and seed-to-voxel.
% If calculate = 1, compute missing results for the requested analysis mode.
% done(:,1): ROI-to-ROI; done(:,2): seed-to-voxel (one row per subject).
% type: 1 = gPPI, 2 = gPPI-FIR, 3 = BSC-LSS.
% subjects: indices of subjects to check (default: all subjects).
%
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

nSub = length(tmfc.subjects);
if nargin < 4 || isempty(subjects), subjects = 1:nSub; end
if nargin < 5, calculate = 0; end
if ~isfield(tmfc,'session_mode'), tmfc.session_mode = 'strict'; end
R = tmfc.ROI_set(ROI_set_number);
folders = {'gPPI','gPPI_FIR','BSC_LSS'};
base = fullfile(tmfc.project_path,'ROI_sets',R.set_name,folders{type});
FD_options = [];
contrasts = struct('title',{},'weights',{});
done = false(nSub,2);

if type == 3
    if ~isfield(tmfc,'LSS') || ~isstruct(tmfc.LSS) || isempty(tmfc.LSS) || ~isfield(tmfc.LSS,'conditions'), return; end
    cond_list = tmfc.LSS.conditions;
else
    if ~isfield(R,'gPPI') || ~isstruct(R.gPPI) || isempty(R.gPPI) || ~isfield(R.gPPI,'conditions'), return; end
    cond_list = R.gPPI.conditions;
end
nCond = length(cond_list);
if nCond == 0 || ~isfield(R,'ROIs') || isempty(R.ROIs)
    if calculate, error('TMFC:DefaultContrasts','No conditions or ROIs selected.'); end
    return;
end

% Default contrast definitions
for jCond = 1:nCond
    if strcmp(tmfc.session_mode,'repeated')
        title = condition_name(cond_list(jCond),'All_Runs',type);
    elseif type == 3
        title = condition_name(cond_list(jCond),['Run_' num2str(cond_list(jCond).sess)],type);
    else
        title = cond_list(jCond).file_name;
    end
    contrasts(jCond).title = title;
    contrasts(jCond).weights = zeros(1,nCond);
    contrasts(jCond).weights(jCond) = 1;
end

% Check all expected matrices and seed images, including repeated-run means
check_subjects = subjects;
if calculate, check_subjects = 1:nSub; end
for iSub = check_subjects(:)'
    % BSC requires a completed beta-series file as well as the contrasts
    if type == 3
        beta_series_file = fullfile(base,'Beta_series',[tmfc.subjects(iSub).name '_beta_series.mat']);
        if ~nonempty_file(beta_series_file), continue; end
        if strcmp(tmfc.session_mode,'repeated')
            try
                tmp = load(beta_series_file,'beta_series');
                if ~isfield(tmp,'beta_series') || isempty(tmp.beta_series) || ~isfield(tmp.beta_series,'run')
                    continue;
                end
            catch
                continue;
            end
        end
    end
    done(iSub,:) = true;
    if strcmp(tmfc.session_mode,'repeated')
        if isfield(tmfc.subjects,'nSess') && ~isempty(tmfc.subjects(iSub).nSess) && ...
                isscalar(tmfc.subjects(iSub).nSess) && isfinite(tmfc.subjects(iSub).nSess) && ...
                tmfc.subjects(iSub).nSess >= 1 && tmfc.subjects(iSub).nSess == fix(tmfc.subjects(iSub).nSess)
            nSess = tmfc.subjects(iSub).nSess;
        else
            tmp = load(tmfc.subjects(iSub).path,'SPM');
            nSess = length(tmp.SPM.Sess);
        end
        runs = arrayfun(@(s) ['Run_' num2str(s)],1:nSess,'UniformOutput',false);
        runs{end+1} = 'All_Runs';
    else
        runs = {''};
    end
    for jCond = 1:nCond
        for kRun = 1:length(runs)
            if strcmp(tmfc.session_mode,'repeated')
                file_name = condition_name(cond_list(jCond),runs{kRun},type);
            else
                file_name = strrep(contrasts(jCond).title,'[Sess_','[Run_');
            end
            stem = [tmfc.subjects(iSub).name '_Contrast_' num2str(jCond,'%04.f') '_'];
            if done(iSub,1)
                if type == 3
                    done(iSub,1) = result_exists(fullfile(base,'ROI_to_ROI'),stem,file_name,'.mat');
                else
                    done(iSub,1) = result_exists(fullfile(base,'ROI_to_ROI','asymmetrical'),stem,file_name,'.mat') && ...
                                   result_exists(fullfile(base,'ROI_to_ROI','symmetrical'),stem,file_name,'.mat');
                end
            end
            if done(iSub,2)
                for iROI = 1:length(R.ROIs)
                    if ~result_exists(fullfile(base,'Seed_to_voxel',R.ROIs(iROI).name),stem,file_name,'.nii')
                        done(iSub,2) = false;
                        break;
                    end
                end
            end
            if ~any(done(iSub,:)), break; end
        end
        if ~any(done(iSub,:)), break; end
    end
end

if ~calculate, return; end

% Determine missing analysis modes separately for each subject
missing = false(nSub,2);
if tmfc.defaults.analysis == 1 || tmfc.defaults.analysis == 2
    missing(subjects,1) = ~done(subjects,1);
end
if tmfc.defaults.analysis == 1 || tmfc.defaults.analysis == 3
    missing(subjects,2) = ~done(subjects,2);
end

% Preserve the original BSC settings when adding a missing analysis mode
perform_beta_scrubbing = 0;
beta_scrubbing_options = [];
if type == 3 && isfield(R,'BSC_beta_scrubbing') && ~isempty(R.BSC_beta_scrubbing)
    if isfield(R.BSC_beta_scrubbing,'perform')
        perform_beta_scrubbing = R.BSC_beta_scrubbing.perform;
        if perform_beta_scrubbing == 1
            beta_scrubbing_options = R.BSC_beta_scrubbing;
        end
    end
end

% Keep the Main GUI frozen between successive calls to the computation functions
buttons = [];
try
    GUI = guidata(findobj('Tag','TMFC_GUI'));
    buttons = [GUI.TMFC_GUI_B1, GUI.TMFC_GUI_B2, GUI.TMFC_GUI_B3, GUI.TMFC_GUI_B4,...
               GUI.TMFC_GUI_B5a, GUI.TMFC_GUI_B5b, GUI.TMFC_GUI_B6, GUI.TMFC_GUI_B7,...
               GUI.TMFC_GUI_B8, GUI.TMFC_GUI_B9,...
               GUI.TMFC_GUI_B12a,GUI.TMFC_GUI_B12b,GUI.TMFC_GUI_B13a,GUI.TMFC_GUI_B13b,...
               GUI.TMFC_GUI_B14a,GUI.TMFC_GUI_B14b];
    if ~all(strcmp(get(buttons,'Enable'),'off')), buttons = []; end
catch
    buttons = [];
end

% Process lists of subjects with the same missing analysis mode
mode = zeros(1,nSub);
mode(missing(:,1) & missing(:,2)) = 1;
mode(missing(:,1) & ~missing(:,2)) = 2;
mode(~missing(:,1) & missing(:,2)) = 3;
for iMode = 1:3
    subjects_to_process = find(mode == iMode);
    if isempty(subjects_to_process), continue; end
    tmfc_run = tmfc;
    tmfc_run.defaults.analysis = iMode;
    % The GUI status describes the whole cohort, not the current range
    tmfc_run.defaults.main_progress = any(~any(done(subjects_to_process,:),2));
    tmfc_run.defaults.main_progress_completed = any(done,2)';
    % Preserve a valid beta-series file when only a missing modality is added
    tmfc_run.defaults.preserve_beta_series = any(done,2);
    fprintf('Calculating missing default contrasts: %d subject(s), analysis mode %d.\n',numel(subjects_to_process),iMode);
    switch type
        case 1
            sub_check = tmfc_gPPI(tmfc_run,ROI_set_number,[],[],subjects_to_process);
        case 2
            sub_check = tmfc_gPPI_FIR(tmfc_run,ROI_set_number,[],[],subjects_to_process);
        case 3
            [sub_check,~,~,FD_new] = tmfc_BSC(tmfc_run,ROI_set_number,0, ...
                perform_beta_scrubbing,beta_scrubbing_options,[],[],[],subjects_to_process);
            if ~isempty(FD_new)
                FD_options = FD_new;
                tmfc.FD_options = FD_new;
            end
    end
    if ~isempty(buttons), set(buttons,'Enable','off'); end
    if isempty(sub_check) || any(sub_check(subjects_to_process) ~= 1)
        error('TMFC:DefaultContrasts','Missing default contrasts were not calculated.');
    end
    % Preserve completed subjects in the next list's Main GUI counter
    done(subjects_to_process,:) = done(subjects_to_process,:) | missing(subjects_to_process,:);
end
end

% -------------------------------------------------------------------------
function name = condition_name(cond,run,type)
    name = ['[' run ']_[Cond_' num2str(cond.number) ']_[' regexprep(cond.name,' ','_') ']'];
    if type ~= 3 && isfield(cond,'bf') && ~isempty(cond.bf)
        if cond.bf == 2
            name = [name '_[TimeDeriv]'];
        elseif cond.bf == 3
            name = [name '_[DispDeriv]'];
        end
    end
end

% -------------------------------------------------------------------------
function ok = result_exists(folder,stem,name,ext)
    path = fullfile(folder,[stem name ext]);
    ok = nonempty_file(path);
    if ~ok && strncmp(name,'[Run_',5)
        path = fullfile(folder,[stem strrep(name,'[Run_','[Sess_') ext]);
        ok = nonempty_file(path);
    end
end

% -------------------------------------------------------------------------
function ok = nonempty_file(path)
    ok = false;
    if exist(path,'file') ~= 2, return; end
    d = dir(path);
    ok = numel(d) == 1 && ~d.isdir && d.bytes > 0;
end
