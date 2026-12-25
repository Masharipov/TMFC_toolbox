function [masks] = tmfc_create_masks(SPM_paths,subject_paths,anat_paths,func_paths,options,seg_paths)

% =======[ Task-Modulated Functional Connectivity Denoise Toolbox ]========
% 
% Creates binary masks for GM (DVARS), WM/CSF (aCompCor & Phys regressors),
% and the whole brain (GSR).
%
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

% Check headless mode
%--------------------------------------------------------------------------
if ~isfield(options,'headless') || isempty(options.headless)
    options.headless = false;
end
validateattributes(options.headless,{'numeric','logical'},{'real','finite','scalar'});
if ~ismember(options.headless,[0 1])
    error('headless must be 0 or 1.');
end
showGUI = ~options.headless && usejava('desktop');

% Create mask subfolders
%--------------------------------------------------------------------------
tmfc_dir = fileparts(which('TMFC_denoise.m'));

nSub = numel(SPM_paths);
segment_paths = cell(nSub,1);
glm_paths     = cell(nSub,1);
mask_paths    = cell(nSub,1);

if nargin<6
    seg_paths = [];
end

auto_existing_seg = ischar(seg_paths) && strcmpi(seg_paths,'auto');
manual_existing_seg = isstruct(seg_paths);

if manual_existing_seg && numel(seg_paths) ~= nSub
    error(['The number of existing segmentation entries (' num2str(numel(seg_paths)) ...
           ') must match the number of subjects (' num2str(nSub) ').']);
end

native_space = isfield(options,'space') && strcmpi(options.space,'Native');
mask_folder_name = tmfc_mask_folder_name(options);
if native_space
    mask_folder_name = ['[Native]_' mask_folder_name];
end

if ~isfield(options,'reuse_existing_masks')
    options.reuse_existing_masks = 1;
end

use_existing_seg = auto_existing_seg || manual_existing_seg;

for iSub = 1:nSub
    GLM_subfolder = fileparts(SPM_paths{iSub});
    segment_paths{iSub,1} = fullfile(GLM_subfolder,'TMFC_denoise','Segment');
    glm_paths{iSub,1} = fullfile(GLM_subfolder,'TMFC_denoise',mask_folder_name);
    mask_paths{iSub,1} = fullfile(glm_paths{iSub,1},'Masks');
    if ~exist(segment_paths{iSub},'dir'); mkdir(segment_paths{iSub}); end
    if ~exist(mask_paths{iSub},'dir'); mkdir(mask_paths{iSub}); end
    clear GLM_subfolder
end
masks.glm_paths = glm_paths; 
masks.mask_paths = mask_paths;

% Validate selected functional images
%--------------------------------------------------------------------------
for iSub = 1:nSub
    SPM = load(SPM_paths{iSub}).SPM;

    if numel(func_paths(iSub).fname) ~= numel(SPM.xY.VY)
        error('Functional scan count differs from the GLM for subject %d.',iSub);
    end

    V = spm_vol(char(func_paths(iSub).fname));
    if numel(V) ~= numel(SPM.xY.VY)
        error('Select one functional volume per scan for subject %d.',iSub);
    end

    mask = spm_vol(fullfile(fileparts(SPM_paths{iSub}),'mask.nii'));
    [sts, ~] = spm_check_orientations([mask; V(:)],false);
    if ~sts
        error('Functional images and GLM mask have different geometries for subject %d.\n%s',iSub,SPM_paths{iSub});
    end
end

% Try to reuse existing final masks with identical mask parameters
%--------------------------------------------------------------------------
mask_names = {'rw_WM_mask_eroded_no_brainstem.nii', ...
              'rw_CSF_mask_eroded_only_ventricles.nii', ...
              'rw_GM_mask.nii', 'rw_Whole_brain_mask.nii'};
if native_space
    mask_names = strrep(mask_names,'rw_','r_');
end
mask_fields = {'WM','CSF','GM','WB'};
need_WM_CSF = sum(options.aCompCor)~=0 || ~strcmpi(options.WM_CSF,'none');
need_masks = [need_WM_CSF need_WM_CSF options.DVARS == 1 ~strcmpi(options.GSR,'none')];
create_final_masks = repmat(need_masks,nSub,1);

for iMask = find(need_masks)
    final_paths = cell(nSub,1);
    for iSub = 1:nSub
        final_paths{iSub,1} = fullfile(mask_paths{iSub},mask_names{iMask});
    end
    masks.(mask_fields{iMask}) = final_paths;
end

% Check current GLM and search other GLMs for missing masks
for iSub = 1:nSub
    if ~any(need_masks), break; end
    Vmask = spm_vol(fullfile(fileparts(SPM_paths{iSub}),'mask.nii'));
    GLM_mask = spm_read_vols(Vmask)>0;

    % Reuse compatible final masks in the current GLM
    for iMask = find(need_masks)
        filename = fullfile(mask_paths{iSub},mask_names{iMask});
        if tmfc_check_existing_final_mask(filename,Vmask,GLM_mask)
            create_final_masks(iSub,iMask) = false;
        end
    end

    if options.reuse_existing_masks == 1 && any(create_final_masks(iSub,:))
        create_final_masks(iSub,:) = tmfc_reuse_existing_final_masks(subject_paths{iSub},SPM_paths{iSub}, ...
            mask_folder_name,mask_paths{iSub},mask_names,create_final_masks(iSub,:),Vmask,GLM_mask);
    end
end
clear Vmask GLM_mask filename

nReused = nSub*sum(need_masks)-nnz(create_final_masks);
if nReused > 0
    fprintf('Reusing %d/%d required final masks.\n',nReused,nSub*sum(need_masks));
end

if ~any(create_final_masks(:))
    disp('All required final masks are available. Skipping mask creation.');
    return
end

create_masks = any(create_final_masks,2);

% Copy structural T1 files
%--------------------------------------------------------------------------
for iSub = 1:nSub
    if ~create_masks(iSub), continue; end
    anat_paths{iSub} = regexprep(anat_paths{iSub}, ',\d+$', '');

    [anat_dir, anat_name, anat_ext] = fileparts(anat_paths{iSub});

    switch lower(anat_ext)
        case '.nii'
            anat_copy_paths{iSub,1} = fullfile(segment_paths{iSub},[anat_name,anat_ext]);
            if ~exist(anat_copy_paths{iSub},'file')
                copyfile(anat_paths{iSub},anat_copy_paths{iSub});
            end
            anat_file{iSub,1} = [anat_name,'.nii'];

            % Segmentation files
            source_GM{iSub,1}             = fullfile(anat_dir,['c1' anat_name '.nii']);
            source_WM{iSub,1}             = fullfile(anat_dir,['c2' anat_name '.nii']);
            source_CSF{iSub,1}            = fullfile(anat_dir,['c3' anat_name '.nii']);
            source_bias_corrected{iSub,1} = fullfile(anat_dir,['m'  anat_name '.nii']);
            source_forward_field{iSub,1}  = fullfile(anat_dir,['y_' anat_name '.nii']);

        case '.img'
            anat_file_hdr{iSub,1} = [anat_name,'.hdr'];
            anat_copy_paths{iSub,1} = fullfile(segment_paths{iSub},[anat_name,anat_ext]);
            anat_copy_paths_hdr{iSub,1} = fullfile(segment_paths{iSub},anat_file_hdr{iSub,1} );
            if ~exist(anat_copy_paths{iSub},'file')
                copyfile(anat_paths{iSub},anat_copy_paths{iSub});
            end
            if ~exist(anat_copy_paths_hdr{iSub},'file')
                try
                    copyfile(fullfile(anat_dir,anat_file_hdr{iSub}),anat_copy_paths_hdr{iSub});
                catch
                    error('Missing header file (.hdr) for %s', anat_paths{iSub});
                end
            end
            anat_file{iSub,1} = [anat_name,'.nii'];
            
            % Segmentation files
            source_GM{iSub,1}             = fullfile(anat_dir,['c1' anat_name '.nii']);
            source_WM{iSub,1}             = fullfile(anat_dir,['c2' anat_name '.nii']);
            source_CSF{iSub,1}            = fullfile(anat_dir,['c3' anat_name '.nii']);
            source_bias_corrected{iSub,1} = fullfile(anat_dir,['m'  anat_name '.nii']);
            source_forward_field{iSub,1}  = fullfile(anat_dir,['y_' anat_name '.nii']);

        case '.gz'
            % Extract inner extension from anat_name
            [~, inner_name, inner_ext] = fileparts(anat_name);
            anat_file{iSub,1} = [inner_name,'.nii'];

            switch lower(inner_ext)
                case '.nii'
                    anat_copy_paths{iSub,1} = fullfile(segment_paths{iSub},[inner_name,inner_ext]);
                    if ~exist(anat_copy_paths{iSub},'file')
                        gunzip(anat_paths{iSub},segment_paths{iSub}); 
                    end
                    
                    % Segmentation files
                    source_GM{iSub,1}             = fullfile(anat_dir,['c1' inner_name '.nii']);
                    source_WM{iSub,1}             = fullfile(anat_dir,['c2' inner_name '.nii']);
                    source_CSF{iSub,1}            = fullfile(anat_dir,['c3' inner_name '.nii']);
                    source_bias_corrected{iSub,1} = fullfile(anat_dir,['m'  inner_name '.nii']);
                    source_forward_field{iSub,1}  = fullfile(anat_dir,['y_' inner_name '.nii']);

                case '.img'
                    anat_copy_paths{iSub,1}     = fullfile(segment_paths{iSub},[inner_name,'.img']);
                    anat_copy_paths_hdr{iSub,1} = fullfile(segment_paths{iSub},[inner_name,'.hdr']);

                    if ~exist(anat_copy_paths{iSub},'file') 
                        gunzip(anat_paths{iSub},segment_paths{iSub});
                    end

                    if ~exist(anat_copy_paths_hdr{iSub},'file')
                        src_hdr_plain = fullfile(anat_dir,[inner_name,'.hdr']);
                        src_hdr_gz = [src_hdr_plain,'.gz'];
                        if exist(src_hdr_plain,'file')
                            copyfile(src_hdr_plain,anat_copy_paths_hdr{iSub});
                        elseif exist(src_hdr_gz,'file')
                            gunzip(src_hdr_gz,segment_paths{iSub});
                        else
                            error('Missing header file (.hdr) for %s', anat_paths{iSub});
                        end
                    end
                    
                    % Segmentation files
                    source_GM{iSub,1}             = fullfile(anat_dir,['c1' inner_name '.nii']);
                    source_WM{iSub,1}             = fullfile(anat_dir,['c2' inner_name '.nii']);
                    source_CSF{iSub,1}            = fullfile(anat_dir,['c3' inner_name '.nii']);
                    source_bias_corrected{iSub,1} = fullfile(anat_dir,['m'  inner_name '.nii']);
                    source_forward_field{iSub,1}  = fullfile(anat_dir,['y_' inner_name '.nii']);

                otherwise
                    error('Unknown compressed structural format: %s', anat_paths{iSub});
            end

        otherwise
            error('Unknown format of structural image: %s', anat_paths{iSub});
    end
    clear anat_dir anat_name anat_ext inner_name inner_ext
end

% Segment T1 image
%--------------------------------------------------------------------------
spm('defaults','fmri');
spm_jobman('initcfg');
spm_get_defaults('cmdline',true);

existing_seg_available = false(nSub,1);

batch = cell(nSub,1);
ref_paths = cell(nSub,1);
jSub = 0;
for iSub = 1:nSub
    if ~create_masks(iSub), continue; end
    ref_paths{iSub} = func_paths(iSub).fname{1};
    forward_field{iSub,1} = fullfile(segment_paths{iSub},['y_',anat_file{iSub}]);
    bias_corrected{iSub,1} = fullfile(segment_paths{iSub},['m',anat_file{iSub}]);
    GM{iSub,1} = fullfile(segment_paths{iSub},['c1',anat_file{iSub}]);
    WM{iSub,1} = fullfile(segment_paths{iSub},['c2',anat_file{iSub}]);
    CSF{iSub,1} = fullfile(segment_paths{iSub},['c3',anat_file{iSub}]);

    inverse_field{iSub,1} = fullfile(segment_paths{iSub},['iy_',anat_file{iSub}]);
    if native_space && auto_existing_seg
        inverse_src = fullfile(fileparts(source_GM{iSub}),['iy_',anat_file{iSub}]);
        if exist(inverse_src,'file')
            inverse_field{iSub} = inverse_src;
        end
    elseif native_space && manual_existing_seg
        if isfield(seg_paths,'invdef') && ~isempty(seg_paths(iSub).invdef)
            inverse_field{iSub} = regexprep(seg_paths(iSub).invdef,',\d+$','');
        elseif isfield(seg_paths,'def') && ~isempty(seg_paths(iSub).def)
            [def_dir,def_name,def_ext] = fileparts(regexprep(seg_paths(iSub).def,',\d+$',''));
            inverse_src = fullfile(def_dir,['i' def_name def_ext]);
            if exist(inverse_src,'file'), inverse_field{iSub} = inverse_src; end
        end
    end

    % Try to copy existing segmentation files (automatically)
    if auto_existing_seg

        existing_seg_available(iSub) = ...
            exist(source_GM{iSub},'file') && ...
            exist(source_WM{iSub},'file') && ...
            exist(source_CSF{iSub},'file') && ...
            (exist(source_forward_field{iSub},'file') || (native_space && exist(inverse_field{iSub},'file')));

        if existing_seg_available(iSub)

            GM{iSub,1}            = tmfc_copy_seg_file(source_GM{iSub},segment_paths{iSub});
            WM{iSub,1}            = tmfc_copy_seg_file(source_WM{iSub},segment_paths{iSub});
            CSF{iSub,1}           = tmfc_copy_seg_file(source_CSF{iSub},segment_paths{iSub});
            if exist(source_forward_field{iSub},'file')
                forward_field{iSub,1} = tmfc_copy_seg_file(source_forward_field{iSub},segment_paths{iSub});
            end

            if exist(source_bias_corrected{iSub},'file')
                bias_corrected{iSub,1} = tmfc_copy_seg_file(source_bias_corrected{iSub},segment_paths{iSub});
            else
                bias_corrected{iSub,1} = anat_copy_paths{iSub};
            end

        end
    
    % Try to copy segmentation files specified by user
    elseif manual_existing_seg

        if isfield(seg_paths,'GM') && isfield(seg_paths,'WM') && ...
           isfield(seg_paths,'CSF') && (isfield(seg_paths,'def') || native_space)

            if ~isempty(seg_paths(iSub).GM) && ~isempty(seg_paths(iSub).WM) && ...
               ~isempty(seg_paths(iSub).CSF) && ...
               exist(regexprep(seg_paths(iSub).GM, ',\d+$', ''),'file') && ...
               exist(regexprep(seg_paths(iSub).WM, ',\d+$', ''),'file') && ...
               exist(regexprep(seg_paths(iSub).CSF,',\d+$', ''),'file') && ...
               ((isfield(seg_paths,'def') && ~isempty(seg_paths(iSub).def) && ...
                 exist(regexprep(seg_paths(iSub).def,',\d+$', ''),'file')) || (native_space && exist(inverse_field{iSub},'file')))

                existing_seg_available(iSub) = true;

                GM{iSub,1}            = tmfc_copy_seg_file(seg_paths(iSub).GM, segment_paths{iSub});
                WM{iSub,1}            = tmfc_copy_seg_file(seg_paths(iSub).WM, segment_paths{iSub});
                CSF{iSub,1}           = tmfc_copy_seg_file(seg_paths(iSub).CSF,segment_paths{iSub});
                if isfield(seg_paths,'def') && ~isempty(seg_paths(iSub).def) && exist(regexprep(seg_paths(iSub).def,',\d+$',''),'file')
                    forward_field{iSub,1} = tmfc_copy_seg_file(seg_paths(iSub).def,segment_paths{iSub});
                end

                if isfield(seg_paths,'m') && ~isempty(seg_paths(iSub).m) && ...
                   exist(regexprep(seg_paths(iSub).m,',\d+$',''),'file')
                    bias_corrected{iSub,1} = tmfc_copy_seg_file(seg_paths(iSub).m,segment_paths{iSub});
                elseif isfield(seg_paths,'bias_corrected') && ~isempty(seg_paths(iSub).bias_corrected) && ...
                       exist(regexprep(seg_paths(iSub).bias_corrected,',\d+$',''),'file')
                    bias_corrected{iSub,1} = tmfc_copy_seg_file(seg_paths(iSub).bias_corrected,segment_paths{iSub});
                else
                    bias_corrected{iSub,1} = anat_copy_paths{iSub};
                end

            end
        end
    end

    if existing_seg_available(iSub)
        if native_space && exist(inverse_field{iSub},'file')
            inverse_field{iSub,1} = tmfc_copy_seg_file(inverse_field{iSub},segment_paths{iSub});
        end
        continue
    end

    if ~exist(GM{iSub},'file') || ~exist(WM{iSub},'file') || ~exist(CSF{iSub},'file') || (~exist(forward_field{iSub},'file') && ~(native_space && exist(inverse_field{iSub},'file')))
        matlabbatch{1}.spm.spatial.preproc.channel.vols = anat_copy_paths(iSub);
        matlabbatch{1}.spm.spatial.preproc.channel.biasreg = 0.001;
        matlabbatch{1}.spm.spatial.preproc.channel.biasfwhm = 60;
        matlabbatch{1}.spm.spatial.preproc.channel.write = [0 1];
        matlabbatch{1}.spm.spatial.preproc.tissue(1).tpm = {fullfile(fileparts(which('spm.m')),'tpm','TPM.nii,1')};
        matlabbatch{1}.spm.spatial.preproc.tissue(1).ngaus = 1;
        matlabbatch{1}.spm.spatial.preproc.tissue(1).native = [1 0];
        matlabbatch{1}.spm.spatial.preproc.tissue(1).warped = [0 0];
        matlabbatch{1}.spm.spatial.preproc.tissue(2).tpm = {fullfile(fileparts(which('spm.m')),'tpm','TPM.nii,2')};
        matlabbatch{1}.spm.spatial.preproc.tissue(2).ngaus = 1;
        matlabbatch{1}.spm.spatial.preproc.tissue(2).native = [1 0];
        matlabbatch{1}.spm.spatial.preproc.tissue(2).warped = [0 0];
        matlabbatch{1}.spm.spatial.preproc.tissue(3).tpm = {fullfile(fileparts(which('spm.m')),'tpm','TPM.nii,3')};
        matlabbatch{1}.spm.spatial.preproc.tissue(3).ngaus = 2;
        matlabbatch{1}.spm.spatial.preproc.tissue(3).native = [1 0];
        matlabbatch{1}.spm.spatial.preproc.tissue(3).warped = [0 0];
        matlabbatch{1}.spm.spatial.preproc.tissue(4).tpm = {fullfile(fileparts(which('spm.m')),'tpm','TPM.nii,4')};
        matlabbatch{1}.spm.spatial.preproc.tissue(4).ngaus = 3;
        matlabbatch{1}.spm.spatial.preproc.tissue(4).native = [0 0];
        matlabbatch{1}.spm.spatial.preproc.tissue(4).warped = [0 0];
        matlabbatch{1}.spm.spatial.preproc.tissue(5).tpm = {fullfile(fileparts(which('spm.m')),'tpm','TPM.nii,5')};
        matlabbatch{1}.spm.spatial.preproc.tissue(5).ngaus = 4;
        matlabbatch{1}.spm.spatial.preproc.tissue(5).native = [0 0];
        matlabbatch{1}.spm.spatial.preproc.tissue(5).warped = [0 0];
        matlabbatch{1}.spm.spatial.preproc.tissue(6).tpm = {fullfile(fileparts(which('spm.m')),'tpm','TPM.nii,6')};
        matlabbatch{1}.spm.spatial.preproc.tissue(6).ngaus = 2;
        matlabbatch{1}.spm.spatial.preproc.tissue(6).native = [0 0];
        matlabbatch{1}.spm.spatial.preproc.tissue(6).warped = [0 0];
        matlabbatch{1}.spm.spatial.preproc.warp.mrf = 1;
        matlabbatch{1}.spm.spatial.preproc.warp.cleanup = 1;
        matlabbatch{1}.spm.spatial.preproc.warp.reg = [0 0.001 0.5 0.05 0.2];
        matlabbatch{1}.spm.spatial.preproc.warp.affreg = 'mni';
        matlabbatch{1}.spm.spatial.preproc.warp.fwhm = 0;
        matlabbatch{1}.spm.spatial.preproc.warp.samp = 3;
        matlabbatch{1}.spm.spatial.preproc.warp.write = [double(native_space) 1];
        if native_space
            inverse_field{iSub} = fullfile(segment_paths{iSub},['iy_',anat_file{iSub}]);
        end
        matlabbatch{1}.spm.spatial.preproc.warp.vox = NaN;
        matlabbatch{1}.spm.spatial.preproc.warp.bb = [NaN NaN NaN
                                                      NaN NaN NaN];
        jSub = jSub + 1;
        batch{iSub} = matlabbatch;
        clear matlabbatch
    else
        % Complete segmentation already exists in TMFC_denoise/Segment
        if ~exist(bias_corrected{iSub},'file')
            bias_corrected{iSub,1} = anat_copy_paths{iSub};
        end
        if native_space && exist(inverse_field{iSub},'file')
            inverse_field{iSub,1} = tmfc_copy_seg_file(inverse_field{iSub},segment_paths{iSub});
        end
        existing_seg_available(iSub) = true;
    end
end

if use_existing_seg
    fprintf('Existing complete SPM segmentation found for %d/%d subjects.\n', ...
        sum(existing_seg_available), sum(create_masks));

    if jSub > 0
        fprintf('SPM segmentation will be run for %d subject(s) with incomplete segmentation files.\n',jSub);
    end
end

% Create masks for subjects with missing final masks
%--------------------------------------------------------------------------
sub_list = find(create_masks);
nJobs = numel(sub_list);

% Select computational mode
nW = 1;
if nJobs > 1
    [nAvailable,p] = tmfc_parallel_pool(options,false);
    if nAvailable > 1
        % Check the remaining computational workload
        need_segmentation = any(~cellfun(@isempty,batch(sub_list)));
        % Check whether intermediate tissue masks need to be created
        intermediate_masks = {'Skull_stripped_T1.nii', ...
            'Whole_brain_mask.nii', ...
            'GM_mask.nii', ...
            'WM_mask.nii', ...
            'CSF_mask.nii'};
        need_intermediate_masks = false;
        for kSub = 1:nJobs
            iSub = sub_list(kSub);
            for kMask = 1:numel(intermediate_masks)
                if ~exist(fullfile(mask_paths{iSub},intermediate_masks{kMask}),'file')
                    need_intermediate_masks = true;
                    break
                end
            end
            if need_intermediate_masks, break; end
        end
        need_WM_CSF = any(any(create_final_masks(sub_list,1:2)));
        use_parallel = false;
        if need_segmentation || need_intermediate_masks || need_WM_CSF
            % Computationally intensive mask creation
            use_parallel = true;
        elseif ~native_space
            % Partial restoration of MNI GM/WB masks
            if isempty(p)
                use_parallel = nJobs >= 16;
            else
                use_parallel = nJobs >= 8;
            end
        end
        if use_parallel
            nW = tmfc_parallel_pool(options,true);
            nW = min(nW,nJobs);
        end
    end
end

% Waitbar
w = [];
D = [];
if showGUI
    if nJobs == 1
        w = waitbar(0,'Please wait...','Name','Creating masks');
        progressCleanup = onCleanup(@() tmfc_close_mask_waitbar(w));
    else
        tmfc_progress('init', nJobs, 'Creating masks');
        progressCleanup = onCleanup(@() tmfc_progress('done'));
        if nW > 1
            % DataQueue requires R2017a+
            try
                D = parallel.pool.DataQueue;
                afterEach(D, @(~) tmfc_progress('tick'));
            catch
                D = [];
            end
        end
    end
end

if nW > 1
    % Init SPM
    spmSetup = parallel.pool.Constant(@() init_spm());
    parfor (jSub = 1:nJobs,nW) % ---- Parallel mode ----
        spmSetup.Value;
        iSub = sub_list(jSub);
        tmfc_create_subject_masks(iSub,batch{iSub},SPM_paths{iSub},ref_paths{iSub}, ...
            mask_paths{iSub},anat_copy_paths{iSub},forward_field{iSub},inverse_field{iSub}, ...
            bias_corrected{iSub},GM{iSub},WM{iSub},CSF{iSub},options,native_space,tmfc_dir, ...
            masks,mask_fields,create_final_masks,[]);
        if ~isempty(D)
            try, send(D,[]); end % Update waitbar
        end
    end
else
    for jSub = 1:nJobs    % ---- Serial mode ----
        iSub = sub_list(jSub);
        tmfc_create_subject_masks(iSub,batch{iSub},SPM_paths{iSub},ref_paths{iSub}, ...
            mask_paths{iSub},anat_copy_paths{iSub},forward_field{iSub},inverse_field{iSub}, ...
            bias_corrected{iSub},GM{iSub},WM{iSub},CSF{iSub},options,native_space,tmfc_dir, ...
            masks,mask_fields,create_final_masks,w);
        if showGUI && nJobs > 1
            tmfc_progress('tick'); % Update waitbar
        end
    end
end
end

% Create masks for one subject
%--------------------------------------------------------------------------
function tmfc_create_subject_masks(iSub,seg_batch,SPM_path,ref,mask_path,anat_copy_path, ...
    forward_field,inverse_field,bias_corrected,GM,WM,CSF,options,native_space,tmfc_dir, ...
    masks,mask_fields,create_final_masks,w)

create_WM = create_final_masks(iSub,1);
create_CSF = create_final_masks(iSub,2);
create_GM = create_final_masks(iSub,3);
create_WB = create_final_masks(iSub,4);
create_WM_CSF = create_WM | create_CSF;

% Number of stages for a single-subject waitbar
iStage = 0;
nStages = double(~isempty(seg_batch)) + 1 + double(create_WM_CSF) + 1;
if native_space
    nStages = nStages + 1;
else
    nStages = nStages + double(create_WM_CSF) + double(create_GM) + double(create_WB);
end

% Segment T1 image
%--------------------------------------------------------------------------
if ~isempty(seg_batch)
    iStage = tmfc_mask_stage(w,iStage,nStages,'Segmentation');
    spm_jobman('run',seg_batch);
end

% Apply thresholds to tissue probability maps
%--------------------------------------------------------------------------
iStage = tmfc_mask_stage(w,iStage,nStages,'Applying tissue probability thresholds');
skull_stripped = fullfile(mask_path,'Skull_stripped_T1.nii');
WB_mask = fullfile(mask_path,'Whole_brain_mask.nii');
GM_mask = fullfile(mask_path,'GM_mask.nii');
WM_mask = fullfile(mask_path,'WM_mask.nii');
CSF_mask = fullfile(mask_path,'CSF_mask.nii');
% Skull-stripped T1
if ~exist(skull_stripped,'file')        
    input_images{1,1} = bias_corrected;
    input_images{2,1} = GM;
    input_images{3,1} = WM;
    input_images{4,1} = CSF;
    spm_imcalc(input_images,skull_stripped, ...
        ['i1.*(((i2>0)+(i3>' num2str(options.WMmask.prob) ')+(i4>' num2str(options.CSFmask.prob) '))>0)'],{0,0,1,4});
    clear input_images
end
% Whole-brain binary mask
if ~exist(WB_mask,'file')           
    input_images{1,1} = GM;
    input_images{2,1} = WM;
    input_images{3,1} = CSF;
    spm_imcalc(input_images,WB_mask, ...
        ['((i1>0)+(i2>' num2str(options.WMmask.prob) ')+(i3>' num2str(options.CSFmask.prob) '))>0'],{0,0,0,2});
    clear input_images
end
% GM binary mask
if ~exist(GM_mask,'file')           
    spm_imcalc(GM,GM_mask,['i1>' num2str(options.GMmask.prob)],{0,0,0,2});
end
% WM binary mask
if ~exist(WM_mask,'file')           
    spm_imcalc(WM,WM_mask,['i1>' num2str(options.WMmask.prob)],{0,0,0,2});
end
% CSF binary mask 
if ~exist(CSF_mask,'file')             
    spm_imcalc(CSF,CSF_mask,['i1>' num2str(options.CSFmask.prob)],{0,0,0,2});
end

%==========================================================================
% Creating WM and CSF masks
%--------------------------------------------------------------------------
if create_WM_CSF
    iStage = tmfc_mask_stage(w,iStage,nStages,'Erosion and dilation of tissue masks');

    % Erode WM masks
    %----------------------------------------------------------------------
    if create_WM
        if options.WMmask.erode == 0
            WM_eroded = fullfile(mask_path,'WM_mask_eroded.nii');
            copyfile(WM_mask,WM_eroded); % Erode = 0: WM_mask_eroded is just a copy of WM_mask (no erosion)
        else
            WM_eroded = fullfile(mask_path,'WM_mask_eroded.nii');
            if options.WMmask.erode > 0
                if ~exist(WM_eroded,'file')
                    V = spm_vol(WM_mask);
                    ima = spm_read_vols(V);
                    for iCycle = 1:options.WMmask.erode
                        ima = spm_erode(ima);
                    end
                    V.fname = WM_eroded;
                    spm_write_vol(V,ima);
                    clear V ima
                end
            end
        end
    end

    % Dilate liberal GM mask
    %----------------------------------------------------------------------
    if create_CSF
        if options.GMmask.dilate == 0
            GM_dilated = GM_mask;
        else
            GM_dilated = fullfile(mask_path,'GM_mask_dilated.nii');
            if options.GMmask.dilate > 0
                if ~exist(GM_dilated,'file')
                    V = spm_vol(GM_mask);
                    ima = spm_read_vols(V);
                    for iCycle = 1:options.GMmask.dilate
                        ima = spm_dilate(ima);
                    end
                    V.fname = GM_dilated;
                    spm_write_vol(V,ima);
                    clear V ima
                end
            end
        end
    end

    % Subtract dilated GM masks from CSF mask
    %----------------------------------------------------------------------
    if create_CSF
        CSF_mask_GM_removed = fullfile(mask_path,'CSF_mask_GM_removed.nii');
        if ~exist(CSF_mask_GM_removed,'file')        
            input_images{1,1} = CSF_mask;
            input_images{2,1} = GM_dilated;
            spm_imcalc(input_images,CSF_mask_GM_removed,'(i1-i2)>0',{0,0,0,2});
            clear input_images
        end
    end

    % Erode CSF masks
    %----------------------------------------------------------------------
    if create_CSF
        if options.CSFmask.erode == 0
            CSF_eroded = fullfile(mask_path,'CSF_mask_eroded.nii');
            copyfile(CSF_mask_GM_removed,CSF_eroded); % Erode = 0: CSF_mask_eroded is just a copy of CSF_mask_GM_removed (no erosion)
        else
            CSF_eroded = fullfile(mask_path,'CSF_mask_eroded.nii');
            if options.CSFmask.erode > 0
                if ~exist(CSF_eroded,'file')
                    V = spm_vol(CSF_mask_GM_removed);
                    ima = spm_read_vols(V);
                    for iCycle = 1:options.CSFmask.erode
                        ima = spm_erode(ima);
                    end
                    V.fname = CSF_eroded;
                    spm_write_vol(V,ima);
                    clear V ima
                end
            end
        end
    end
end

% Resample native masks to the individual functional grid
%--------------------------------------------------------------------------
if native_space
    iStage = tmfc_mask_stage(w,iStage,nStages,'Creating native masks');
    native_job.ref = ref;
    native_job.mask = fullfile(fileparts(SPM_path),'mask.nii');
    native_job.folder = mask_path;
    native_job.anat = anat_copy_path;
    native_job.forward = forward_field;
    native_job.inverse = inverse_field;
    native_job.skull_stripped = skull_stripped;
    native_job.create = create_final_masks(iSub,:);
    native_job.tissue = cell(1,4);
    native_job.final = cell(1,4);
    if create_WM, native_job.tissue{1} = WM_eroded; end
    if create_CSF, native_job.tissue{2} = CSF_eroded; end
    if create_GM, native_job.tissue{3} = GM_mask; end
    if create_WB, native_job.tissue{4} = WB_mask; end
    for iMask = find(native_job.create)
        native_job.final{iMask} = masks.(mask_fields{iMask}){iSub};
    end
    tmfc_create_native_masks(native_job,tmfc_dir);
    iStage = tmfc_mask_stage(w,iStage,nStages,'Checking final masks');
    tmfc_check_nonempty_masks(masks,mask_fields,create_final_masks,iSub);
    return
end

if create_WM_CSF
    % Normalization and resampling to fMRI resolution
    %----------------------------------------------------------------------
    iStage = tmfc_mask_stage(w,iStage,nStages,'Normalization: WM and CSF masks');
    V = spm_vol(ref);
    [BB,vx] = spm_get_bbox(V);
    vx = abs(vx);
    wWM_eroded = fullfile(mask_path,   'w_WM_mask_eroded.nii');
    wCSF_eroded = fullfile(mask_path,  'w_CSF_mask_eroded.nii');
    wskull_stripped = fullfile(mask_path,'w_Skull_stripped_T1.nii');
    matlabbatch{1}.spm.spatial.normalise.write.subj.def = {forward_field};
    source = {}; warped = {};
    if create_WM
        source{end+1,1} = WM_eroded;
        warped{end+1,1} = wWM_eroded;
    end
    if create_CSF
        source{end+1,1} = CSF_eroded;
        warped{end+1,1} = wCSF_eroded;
    end
    if ~exist(wskull_stripped,'file') || ~exist(fullfile(mask_path,'rw_Skull_stripped_T1.nii'),'file')
        source{end+1,1} = skull_stripped;
        warped{end+1,1} = wskull_stripped;
    end
    matlabbatch{1}.spm.spatial.normalise.write.subj.resample = source;
    matlabbatch{1}.spm.spatial.normalise.write.woptions.bb = BB;
    matlabbatch{1}.spm.spatial.normalise.write.woptions.vox = vx;
    matlabbatch{1}.spm.spatial.normalise.write.woptions.interp = 4;
    matlabbatch{1}.spm.spatial.normalise.write.woptions.prefix = 'w_';
    matlabbatch{2}.spm.spatial.coreg.write.ref{1,1} = ref;
    matlabbatch{2}.spm.spatial.coreg.write.source = warped;
    matlabbatch{2}.spm.spatial.coreg.write.roptions.interp = 4;
    matlabbatch{2}.spm.spatial.coreg.write.roptions.wrap = [0 0 0];
    matlabbatch{2}.spm.spatial.coreg.write.roptions.mask = 0;
    matlabbatch{2}.spm.spatial.coreg.write.roptions.prefix = 'r';
    spm_jobman('run',matlabbatch);
    clear matlabbatch
    wWM_eroded = fullfile(mask_path,   'rw_WM_mask_eroded.nii');
    wCSF_eroded = fullfile(mask_path,  'rw_CSF_mask_eroded.nii');
    wskull_stripped = fullfile(mask_path,'rw_Skull_stripped_T1.nii');
    clear V BB vx source warped

    % Remove brainstem voxels from WM mask and apply implicit SPM mask
    %----------------------------------------------------------------------
    if create_WM
        wWM_eroded_final = fullfile(mask_path,'rw_WM_mask_eroded_no_brainstem.nii');
        SPM = load(SPM_path).SPM;
        input_images{1,1} = wWM_eroded;
        input_images{2,1} = fullfile(tmfc_dir,'functions','masks','Harvard_Oxford_Brainstem_mask.nii');
        input_images{3,1} = fullfile(SPM.swd,SPM.VM.fname); 
        spm_imcalc(input_images,wWM_eroded_final,'(i1-i2).*i3>0.5',{0,0,0,2});
        clear input_images SPM
    end

    % Remove non-ventricle voxels from CSF masks and apply the implicit SPM mask
    %----------------------------------------------------------------------
    if create_CSF
        wCSF_eroded_final = fullfile(mask_path,'rw_CSF_mask_eroded_only_ventricles.nii');
        SPM = load(SPM_path).SPM;
        input_images{1,1} = wCSF_eroded;
        input_images{2,1} = fullfile(tmfc_dir,'functions','masks','ALVIN_mask.nii');
        input_images{3,1} = fullfile(SPM.swd,SPM.VM.fname); 
        spm_imcalc(input_images,wCSF_eroded_final,'(i1.*(i2>50).*i3)>0.5',{0,0,0,2});
        clear input_images SPM
    end
end

%==========================================================================
% Creating GM masks
%--------------------------------------------------------------------------
if create_GM

    % Normalization and resampling to fMRI resolution
    %----------------------------------------------------------------------
    iStage = tmfc_mask_stage(w,iStage,nStages,'Creating GM masks');
    V = spm_vol(ref);
    [BB,vx] = spm_get_bbox(V);
    vx = abs(vx);
    coreg = 0;
    wGM_mask = fullfile(mask_path,     'w_GM_mask.nii');
    wskull_stripped = fullfile(mask_path,'w_Skull_stripped_T1.nii');
    SPM = load(SPM_path).SPM;
    matlabbatch{1}.spm.spatial.normalise.write.subj.def = {forward_field};
    matlabbatch{1}.spm.spatial.normalise.write.subj.resample{1,1} = GM_mask;
    if ~exist(wskull_stripped,'file') || ~exist(fullfile(mask_path,'rw_Skull_stripped_T1.nii'),'file')
        matlabbatch{1}.spm.spatial.normalise.write.subj.resample{2,1} = skull_stripped;
        coreg = 1;
    end
    matlabbatch{1}.spm.spatial.normalise.write.woptions.bb = BB;
    matlabbatch{1}.spm.spatial.normalise.write.woptions.vox = vx;
    matlabbatch{1}.spm.spatial.normalise.write.woptions.interp = 4;
    matlabbatch{1}.spm.spatial.normalise.write.woptions.prefix = 'w_';
    matlabbatch{2}.spm.spatial.coreg.write.ref{1,1} = ref;
    matlabbatch{2}.spm.spatial.coreg.write.source{1,1} = wGM_mask;
    if coreg == 1
        matlabbatch{2}.spm.spatial.coreg.write.source{2,1} = wskull_stripped;
    end
    matlabbatch{2}.spm.spatial.coreg.write.roptions.interp = 4;
    matlabbatch{2}.spm.spatial.coreg.write.roptions.wrap = [0 0 0];
    matlabbatch{2}.spm.spatial.coreg.write.roptions.mask = 0;
    matlabbatch{2}.spm.spatial.coreg.write.roptions.prefix = 'r';
    wGM_mask = fullfile(mask_path,     'rw_GM_mask.nii');
    matlabbatch{3}.spm.util.imcalc.input{1,1} = wGM_mask;
    matlabbatch{3}.spm.util.imcalc.input{2,1} = fullfile(SPM.swd,SPM.VM.fname); 
    matlabbatch{3}.spm.util.imcalc.output = 'rw_GM_mask';
    matlabbatch{3}.spm.util.imcalc.outdir = {mask_path};
    matlabbatch{3}.spm.util.imcalc.expression = '(i1.*i2)>0.5';
    matlabbatch{3}.spm.util.imcalc.var = struct('name', {}, 'value', {});
    matlabbatch{3}.spm.util.imcalc.options.dmtx = 0;
    matlabbatch{3}.spm.util.imcalc.options.mask = 0;
    matlabbatch{3}.spm.util.imcalc.options.interp = 0;
    matlabbatch{3}.spm.util.imcalc.options.dtype = 2;
    spm_jobman('run',matlabbatch);
    clear matlabbatch SPM
    wGM_mask = fullfile(mask_path,     'rw_GM_mask.nii');
    wskull_stripped = fullfile(mask_path,'rw_Skull_stripped_T1.nii');
    clear V BB vx coreg
end

%==========================================================================
% Creating whole-brain masks
%--------------------------------------------------------------------------
if create_WB

    % Normalization and resampling to fMRI resolution
    %----------------------------------------------------------------------
    iStage = tmfc_mask_stage(w,iStage,nStages,'Creating whole-brain masks');
    V = spm_vol(ref);
    [BB,vx] = spm_get_bbox(V);
    vx = abs(vx);
    coreg = 0;
    wWB_mask = fullfile(mask_path,     'w_Whole_brain_mask.nii');
    wskull_stripped = fullfile(mask_path,'w_Skull_stripped_T1.nii');
    SPM = load(SPM_path).SPM;
    matlabbatch{1}.spm.spatial.normalise.write.subj.def = {forward_field};
    matlabbatch{1}.spm.spatial.normalise.write.subj.resample{1,1} = WB_mask;
    if ~exist(wskull_stripped,'file') || ~exist(fullfile(mask_path,'rw_Skull_stripped_T1.nii'),'file')
        matlabbatch{1}.spm.spatial.normalise.write.subj.resample{2,1} = skull_stripped;
        coreg = 1;
    end
    matlabbatch{1}.spm.spatial.normalise.write.woptions.bb = BB;
    matlabbatch{1}.spm.spatial.normalise.write.woptions.vox = vx;
    matlabbatch{1}.spm.spatial.normalise.write.woptions.interp = 4;
    matlabbatch{1}.spm.spatial.normalise.write.woptions.prefix = 'w_';
    matlabbatch{2}.spm.spatial.coreg.write.ref{1,1} = ref;
    matlabbatch{2}.spm.spatial.coreg.write.source{1,1} = wWB_mask;
    if coreg == 1
        matlabbatch{2}.spm.spatial.coreg.write.source{2,1} = wskull_stripped;
    end
    matlabbatch{2}.spm.spatial.coreg.write.roptions.interp = 4;
    matlabbatch{2}.spm.spatial.coreg.write.roptions.wrap = [0 0 0];
    matlabbatch{2}.spm.spatial.coreg.write.roptions.mask = 0;
    matlabbatch{2}.spm.spatial.coreg.write.roptions.prefix = 'r';
    wWB_mask = fullfile(mask_path,     'rw_Whole_brain_mask.nii');
    matlabbatch{3}.spm.util.imcalc.input{1,1} = wWB_mask;
    matlabbatch{3}.spm.util.imcalc.input{2,1} = fullfile(SPM.swd,SPM.VM.fname); 
    matlabbatch{3}.spm.util.imcalc.output = 'rw_Whole_brain_mask';
    matlabbatch{3}.spm.util.imcalc.outdir = {mask_path};
    matlabbatch{3}.spm.util.imcalc.expression = '(i1.*i2)>0.5';
    matlabbatch{3}.spm.util.imcalc.var = struct('name', {}, 'value', {});
    matlabbatch{3}.spm.util.imcalc.options.dmtx = 0;
    matlabbatch{3}.spm.util.imcalc.options.mask = 0;
    matlabbatch{3}.spm.util.imcalc.options.interp = 0;
    matlabbatch{3}.spm.util.imcalc.options.dtype = 2;
    spm_jobman('run',matlabbatch);
    clear matlabbatch SPM
    wWB_mask = fullfile(mask_path,     'rw_Whole_brain_mask.nii');
    wskull_stripped = fullfile(mask_path,'rw_Skull_stripped_T1.nii');
    clear V BB vx
end

iStage = tmfc_mask_stage(w,iStage,nStages,'Checking final masks');
tmfc_check_nonempty_masks(masks,mask_fields,create_final_masks,iSub);
end

% Update single-subject waitbar
%--------------------------------------------------------------------------
function iStage = tmfc_mask_stage(w,iStage,nStages,stage)
if ~isempty(w)
    try
        set(w,'Name',stage);
        waitbar(iStage/nStages,w,stage);
    end
end
iStage = iStage + 1;
end

% Close single-subject waitbar
%--------------------------------------------------------------------------
function tmfc_close_mask_waitbar(w)
try, if ishghandle(w), close(w); end, end
end

% Create native masks for one subject
%--------------------------------------------------------------------------
function tmfc_create_native_masks(native_job,tmfc_dir)

ref = native_job.ref;
mask = native_job.mask;
folder = native_job.folder;
create = native_job.create;

spm_imcalc({ref; native_job.skull_stripped},fullfile(folder,'r_Skull_stripped_T1.nii'),'i2',{0,0,1,16});

if any(create(1:2))
    [def_dir,def_name] = fileparts(native_job.forward);
    cached_inverse = fullfile(def_dir,['i' def_name '.nii']);
    if exist(native_job.inverse,'file')
        inverse = native_job.inverse;
    elseif exist(cached_inverse,'file')
        inverse = cached_inverse;
    else
        % Invert the forward field on the structural image grid
        job = struct;
        job.comp{1}.inv.comp{1}.def = {native_job.forward};
        job.comp{1}.inv.space = {native_job.anat};
        job.out{1}.savedef.ofname = 'inverse';
        job.out{1}.savedef.savedir.saveusr = {folder};
        out = spm_deformations(job);
        movefile(out.def{1},cached_inverse,'f');
        inverse = cached_inverse;
    end

    % Warp MNI atlases directly to the structural grid for QC
    job = struct;
    job.comp{1}.def = {inverse};
    N = nifti(inverse);
    V = spm_vol(native_job.anat);
    if ~isequal(N.dat.dim(1:3),V.dim) || ~isequal(N.mat,V.mat)
        job.comp{2}.id.space = {native_job.anat};
    end
    clear N V
    atlas_files = {fullfile(tmfc_dir,'functions','masks','Harvard_Oxford_Brainstem_mask.nii')
                   fullfile(tmfc_dir,'functions','masks','ALVIN_mask.nii')};
    job.out{1}.pull.fnames = atlas_files(create(1:2));
    job.out{1}.pull.savedir.saveusr = {folder};
    job.out{1}.pull.interp = 0;
    job.out{1}.pull.mask = 0;
    job.out{1}.pull.fwhm = [0 0 0];
    job.out{1}.pull.prefix = 'native_';
    out_native = spm_deformations(job);

    % Save high-resolution anatomical masks for QC (without the GLM mask)
    if create(1)
        spm_imcalc({native_job.tissue{1}; out_native.warped{1}}, ...
            fullfile(folder,'WM_mask_eroded_no_brainstem.nii'),'(i1>0).*(i2<0.5)',{0,0,0,2});
    end
    if create(2)
        spm_imcalc({native_job.tissue{2}; out_native.warped{1+double(create(1))}}, ...
            fullfile(folder,'CSF_mask_eroded_only_ventricles.nii'),'(i1>0).*(i2>50)',{0,0,0,2});
    end

    % Warp the original MNI atlases directly to the functional grid
    job.comp{2}.id.space = {mask};
    job.out{1}.pull.prefix = 'rnative_';
    out = spm_deformations(job);

    % Create final masks on the functional grid and apply the GLM mask
    if create(1)
        spm_imcalc({mask; native_job.tissue{1}; out.warped{1}},native_job.final{1},'(i1>0).*(i2>0).*(i3<0.5)',{0,0,0,2});
    end
    if create(2)
        spm_imcalc({mask; native_job.tissue{2}; out.warped{1+double(create(1))}},native_job.final{2},'(i1>0).*(i2>0).*(i3>50)',{0,0,0,2});
    end
end
if create(3)
    spm_imcalc({mask; native_job.tissue{3}},native_job.final{3},'(i1>0).*(i2>0)',{0,0,0,2});
end
if create(4)
    spm_imcalc({mask; native_job.tissue{4}},native_job.final{4},'(i1>0).*(i2>0)',{0,0,0,2});
end
end

% SPM initialization
%--------------------------------------------------------------------------
function c = init_spm()
    spm('defaults','fmri');
    spm_jobman('initcfg');
    spm_get_defaults('cmdline', true);
    c = onCleanup(@() []); 
end

% Copy segmentation files
%--------------------------------------------------------------------------
function dst = tmfc_copy_seg_file(src,dst_dir)

src = regexprep(src, ',\d+$', '');

if ~exist(src,'file')
    error('File not found: %s', src);
end

[src_dir,src_name,src_ext] = fileparts(src);

if ~ismember(lower(src_ext),{'.nii','.img'})
    error('Unsupported segmentation file format: %s', src);
end

dst = fullfile(dst_dir,[src_name src_ext]);

if ~exist(dst,'file')
    copyfile(src,dst);
end

% Copy Analyze header if needed
if strcmpi(src_ext,'.img')
    src_hdr = fullfile(src_dir,[src_name '.hdr']);
    dst_hdr = fullfile(dst_dir,[src_name '.hdr']);

    if ~exist(src_hdr,'file')
        error('Missing header file: %s', src_hdr);
    end

    if ~exist(dst_hdr,'file')
        copyfile(src_hdr,dst_hdr);
    end
end

end

% Mask folder name
%--------------------------------------------------------------------------
function mask_folder_name = tmfc_mask_folder_name(options)

mask_folder_name = ['[WM' num2str(round(options.WMmask.prob*100)) 'e' num2str(options.WMmask.erode) ...
                    ']_[CSF' num2str(round(options.CSFmask.prob*100)) 'e' num2str(options.CSFmask.erode) ...
                    ']_[GM' num2str(round(options.GMmask.prob*100)) 'd' num2str(options.GMmask.dilate) ']'];

end

% Reuse compatible final masks from other GLMs
%--------------------------------------------------------------------------
function missing = tmfc_reuse_existing_final_masks(subject_path,current_SPM_path,mask_folder_name,new_mask_dir,mask_names,missing,Vmask,GLM_mask)

current_GLM_dir = fileparts(current_SPM_path);
current_tmfc_dir = fullfile(current_GLM_dir,'TMFC_denoise');
tmfc_dirs = tmfc_find_dirs_by_name(subject_path,'TMFC_denoise');

for iDir = 1:numel(tmfc_dirs)

    candidate_tmfc_dir = tmfc_dirs{iDir};

    % Skip current GLM's TMFC_denoise folder
    if strcmpi(candidate_tmfc_dir,current_tmfc_dir)
        continue
    end

    % Exact folder name ensures identical space and mask parameters
    candidate_mask_dir = fullfile(candidate_tmfc_dir,mask_folder_name,'Masks');
    if ~exist(candidate_mask_dir,'dir')
        continue
    end

    % Final masks must have been restricted to an identical GLM mask
    candidate_GLM_mask = fullfile(fileparts(candidate_tmfc_dir),'mask.nii');
    if ~exist(candidate_GLM_mask,'file')
        continue
    end
    try
        V = spm_vol(candidate_GLM_mask);
        if numel(V) ~= 1, continue; end
        [sts, ~] = spm_check_orientations([Vmask; V],false);
        if ~sts || ~isequal(spm_read_vols(V)>0,GLM_mask)
            continue
        end
    catch
        continue
    end

    % Reuse individual masks and continue searching for missing masks
    for iMask = find(missing)
        filename = fullfile(candidate_mask_dir,mask_names{iMask});
        if tmfc_check_existing_final_mask(filename,Vmask,GLM_mask)
            copyfile(filename,fullfile(new_mask_dir,mask_names{iMask}));
            missing(iMask) = false;
        end
    end

    if ~any(missing)
        return
    end
end

end

% Recursively find folders by name
%--------------------------------------------------------------------------
function out_dirs = tmfc_find_dirs_by_name(root_dir,target_name)

out_dirs = {};

if ~exist(root_dir,'dir')
    return
end

items = dir(root_dir);

for iItem = 1:numel(items)

    name = items(iItem).name;

    if ~items(iItem).isdir || strcmp(name,'.') || strcmp(name,'..')
        continue
    end

    full_dir = fullfile(root_dir,name);

    if strcmpi(name,target_name)
        out_dirs{end+1,1} = full_dir; 
        continue
    end

    % Optional: skip folders that are usually large and irrelevant
    if strcmpi(name,'Raw') || strcmpi(name,'DICOM') || strcmpi(name,'dicom')
        continue
    end

    nested_dirs = tmfc_find_dirs_by_name(full_dir,target_name);

    if ~isempty(nested_dirs)
        out_dirs = [out_dirs; nested_dirs(:)]; 
    end
end

end

% Check existing final mask
%--------------------------------------------------------------------------
function mask_ok = tmfc_check_existing_final_mask(filename,Vmask,GLM_mask)

mask_ok = false;
if ~exist(filename,'file')
    return
end

try
    V = spm_vol(filename);
    if numel(V) ~= 1, return; end
    [sts, ~] = spm_check_orientations([Vmask; V],false);
    if ~sts, return; end
    ima = spm_read_vols(V);
    mask_ok = any(ima(:)>0) && ~any(ima(~GLM_mask)>0);
catch
    mask_ok = false;
end

end


% Check newly created final masks for empty masks
%--------------------------------------------------------------------------
function tmfc_check_nonempty_masks(masks,mask_fields,create_final_masks,iSub)

for iMask = find(create_final_masks(iSub,:))
    filename = masks.(mask_fields{iMask}){iSub};
    ima = spm_read_vols(spm_vol(filename));
    if ~any(ima(:)>0)
        error(['Empty %s mask for subject %d.\n%s\n' ...
               'Please use more liberal tissue probability thresholds and/or ' ...
               'reduce the number of erosion or GM dilation cycles (where applicable).'], ...
               mask_fields{iMask},iSub,filename);
    end
end

end
