function tmfc_spikereg(SPM_paths,options)

% =======[ Task-Modulated Functional Connectivity Denoise Toolbox ]========
% 
% Creates spike regressors based on a user-defined FD threshold. For each
% flagged time point, a unit impulse function is included in the general
% linear model, with a value of 1 at that time point and 0 elsewhere
% (Lemieux et al., 2007; Satterthwaite et al., 2012).
%
% =========================================================================
% Copyright (C) 2025 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

if ~isfield(options,'spikeregFDthr') || ~isscalar(options.spikeregFDthr) || ~isnumeric(options.spikeregFDthr) || options.spikeregFDthr < 0
    error('FD threshold (FDthr) for spike regression must be a non-negative scalar.');
end

for iSub = 1:length(SPM_paths)
    GLM_subfolder = fileparts(SPM_paths{iSub});
    outdir = fullfile(GLM_subfolder,'TMFC_denoise');
    outname = sprintf('SpikeReg_[FDthr_%.2fmm].mat', options.spikeregFDthr);
    
    % Recompute spike regressors using the current FD values
    FD = load(fullfile(outdir,'FD.mat')).FramewiseDisplacement.Sess;
    for jSess = 1:length(FD)
        SpikeIdx = find(FD(jSess).FD_ts > options.spikeregFDthr);
        SpikeReg(jSess).Sess = zeros(length(FD(jSess).FD_ts),length(SpikeIdx));
        for kScan = 1:length(SpikeIdx)
            SpikeReg(jSess).Sess(SpikeIdx(kScan),kScan) = 1;
        end
        clear SpikeIdx
    end
    
    % Update the file only if spike regressors have changed
    outfile = fullfile(outdir,outname);
    changed = true;
    if exist(outfile,'file')
        old = load(outfile,'SpikeReg');
        if isfield(old,'SpikeReg')
            changed = ~isequal(old.SpikeReg,SpikeReg);
        end
    end
    if changed
        save(outfile,'SpikeReg');
    end
    clear FD SpikeReg 
    clear GLM_subfolder 
end
end
