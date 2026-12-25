function [same_geometry,native_space] = tmfc_check_subject_geometry(SPM_paths)

% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% Checks whether subjects have the same spatial grid using the headers of
% their individual first-level mask.nii files. Also checks whether at least
% one subject is explicitly marked as Native in SPM.mat.
%
% FORMAT [same_geometry,native_space] = tmfc_check_subject_geometry(SPM_paths)
%
%   Input:
%   SPM_paths       - Cell array of full paths to subject SPM.mat files
%
%   Output:
%   same_geometry   - 1: identical dimensions and affine matrices (within
%                        a tolerance of 1e-4 for each affine matrix element)
%                     0: different spatial grids
%   native_space    - 1: at least one subject has space = 'Native' in SPM.mat
%                     0: no Native marker found or fewer than two subjects
%
% Returns same_geometry = 1 and native_space = 0 if fewer than two subjects
% are specified. Matching spatial grids do not imply that the subjects are
% in a common anatomical space. A missing space variable means that the
% anatomical space is unknown.
%
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

same_geometry = true;
native_space = false;
nSub = length(SPM_paths);

if nSub < 2
    return;
end

% Reference space
V_ref = spm_vol(fullfile(fileparts(SPM_paths{1}),'mask.nii'));

% Compare spatial grids
for iSub = 2:nSub
    V = spm_vol(fullfile(fileparts(SPM_paths{iSub}),'mask.nii'));

    if ~isequal(V.dim,V_ref.dim) || ...
            ~all(abs(V.mat(:)-V_ref.mat(:)) <= 1e-4)
        same_geometry = false;
        break;
    end
end

% Check explicit native-space markers
if nargout > 1
    for iSub = 1:nSub
        SPM = load(SPM_paths{iSub},'SPM').SPM;
        if isfield(SPM,'space') && strcmpi(SPM.space,'Native')
            native_space = true;
            break;
        end
        clear SPM
    end
end

end
